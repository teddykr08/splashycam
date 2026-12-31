import AVFoundation
import CoreImage
import Combine

// One pending image per view. Drop stale preview frames rather than queuing work
// behind the UI. The recorder continues to use the original full-size buffer.
// The semaphore serializes frame work. Only the main queue publishes
// images to SwiftUI, including while the session is starting.
final class PreviewFeed: ObservableObject, @unchecked Sendable {
    @Published private(set) var image: CGImage?
    #if DEBUG && targetEnvironment(simulator)
    init(image: CGImage? = nil) { self.image = image }
    #endif
    private let pending = DispatchSemaphore(value: 1)
    private let display = DispatchQueue(label: "cam.preview", qos: .userInitiated)
    private var count = 0

    func present(_ source: CIImage, context: CIContext, front: Bool, look: Look) {
        guard pending.wait(timeout: .now()) == .success else { return }
        // Keep a slow display conversion off the audio and video writer queue.
        display.async { [self] in
            render(source, context: context, front: front, look: look)
        }
    }

    private func render(_ source: CIImage, context: CIContext, front: Bool, look: Look) {
        let output = look.apply(front ? CameraFrame.render(source, width: 540) : source)
        guard let bitmap = context.createCGImage(output, from: output.extent.integral, format: .RGBA8,
                                                 colorSpace: CGColorSpaceCreateDeviceRGB(), deferred: false) else {
            pending.signal()
            return
        }
        #if DEBUG
        count += 1
        if !front && CommandLine.arguments.contains("-previewOnly") && [5, 45, 120, 240, 450].contains(count) {
            var pixel = [UInt8](repeating: 0, count: 4)
            let avg = output.applyingFilter("CIAreaAverage", parameters: [kCIInputExtentKey: CIVector(cgRect: output.extent)])
            context.render(avg, toBitmap: &pixel, rowBytes: 4, bounds: CGRect(x: 0,y: 0,width: 1,height: 1),
                           format: .RGBA8, colorSpace: CGColorSpaceCreateDeviceRGB())
            print("SplashyPreview: frame=\(count), brightness=\(pixel.prefix(3).map(Int.init).reduce(0,+)/3)")
        }
        #endif
        DispatchQueue.main.async { [self] in
            image = bitmap
            pending.signal()
        }
    }
}


// Combine zero, zoom and sensor reduction in one transform. At 2× a UHD
// source can supply an entire HD frame before any sight adjustment.
enum CameraFrame {
    static func scopePreview(_ source: CIImage, window: CGRect) -> CIImage {
        let k = min(1, 1080 / window.width)
        let size = CGSize(width: (window.width * k).rounded(), height: (window.height * k).rounded())
        let transform = CGAffineTransform(a: k, b: 0, c: 0, d: k,
                                          tx: size.width/2 - window.midX*k, ty: size.height/2 - window.midY*k)
        return source.clampedToExtent().transformed(by: transform, highQualityDownsample: k < 1)
            .cropped(to: CGRect(origin: .zero, size: size))
    }

    static func render(_ source: CIImage, width: Int = 1080, crop: SightCrop? = nil) -> CIImage {
        let input = source.extent
        let ratio = min(1, CGFloat(width) / input.width)
        let size = CGSize(width: (input.width * ratio).rounded(), height: (input.height * ratio).rounded())
        let transform = crop?.transform(from: input, to: size) ?? CGAffineTransform(scaleX: ratio, y: ratio)
        if transform.isIdentity { return source }
        return source.clampedToExtent().transformed(by: transform, highQualityDownsample: transform.a < 1)
            .cropped(to: CGRect(origin: .zero, size: size))
    }
}

// Session changes run on the hardware queue. Only the frames queue touches the writer and latest image.
final class Capture: NSObject, @unchecked Sendable, AVCaptureVideoDataOutputSampleBufferDelegate, AVCaptureAudioDataOutputSampleBufferDelegate {
    let session: AVCaptureSession
    let rear: AVCaptureDevice
    let rearFeed: PreviewFeed
    let frontFeed: PreviewFeed?
    let frames = DispatchQueue(label: "cam.frames", qos: .userInitiated)
    private let context = CIContext(options: [.cacheIntermediates: false])
    private let back = AVCaptureVideoDataOutput()
    private let front = AVCaptureVideoDataOutput()
    private let mic = AVCaptureAudioDataOutput()
    private let ready = DispatchSemaphore(value: 0)
    private var gotRear = false
    private var gotFront = false
    private var look = Look.none
    // Bound retained camera buffers. A front frame may arrive before the
    // corresponding rear callback even when its presentation time is later.
    private var selfies: [(time: CMTime, image: CIImage)] = []
    private var movie: Movie?
    private var interrupted: (() -> Void)?
    private(set) var width = 720
    var ultra: Bool { rear.deviceType == .builtInUltraWideCamera }
    static let mainType = AVCaptureDevice.DeviceType.builtInWideAngleCamera
    static let ultraType = AVCaptureDevice.DeviceType.builtInUltraWideCamera
    static let teleType = AVCaptureDevice.DeviceType.builtInTelephotoCamera
    static let available = [ultraType, mainType, teleType].compactMap {
        AVCaptureDevice.default($0, for: .video, position: .back)
    }
    private static func dualWidths(_ device: AVCaptureDevice) -> [Int32] {
        let widths = device.formats.compactMap { format -> Int32? in
            let d = format.formatDescription.dimensions
            guard format.isMultiCamSupported, d.width <= 1920, d.width * 9 == d.height * 16,
                  format.videoSupportedFrameRateRanges.contains(where: { $0.minFrameRate <= 30 && $0.maxFrameRate >= 30 })
            else { return nil }
            return d.width
        }
        return Set(widths).sorted(by: >)
    }

    static let supportsScopePair: Bool = {
        guard AVCaptureMultiCamSession.isMultiCamSupported,
              let ultra = available.first(where: { $0.deviceType == ultraType }),
              let selfie = AVCaptureDevice.default(mainType, for: .video, position: .front),
              !dualWidths(ultra).isEmpty, !dualWidths(selfie).isEmpty else { return false }
        let discovery = AVCaptureDevice.DiscoverySession(deviceTypes: [ultraType, mainType],
                                                         mediaType: .video, position: .unspecified)
        return discovery.supportedMultiCamDeviceSets.contains { $0.contains(ultra) && $0.contains(selfie) }
    }()

    static var supportsHandheldPair: Bool {
        AVCaptureMultiCamSession.isMultiCamSupported
    }

    static let teleZoom: CGFloat? = {
        guard let main = available.first(where: { $0.deviceType == mainType }),
              let tele = available.first(where: { $0.deviceType == teleType }) else { return nil }
        func tangent(_ device: AVCaptureDevice) -> CGFloat {
            tan(CGFloat(device.activeFormat.videoFieldOfView) * .pi / 360)
        }
        let ratio = tangent(main) / tangent(tele)
        return ratio >= 2.5 ? min(6, ratio.rounded()) : nil
    }()
    var lens: String { ultra ? "ultra" : rear.deviceType == Self.teleType ? "tele" : "main" }
    var base: CGFloat { ultra ? 0.5 : lens == "tele" ? Self.teleZoom ?? 3 : 1 }
    var maxZoom: CGFloat { 6 / base }
    private var framing: SightCrop?
    struct Viewport: Equatable {
        let view: CGSize
        let sideways: Bool
        let panel: CGSize
        func preview(_ available: CGRect) -> ScopeGuide.Preview {
            ScopeGuide.Preview(available: available, view: view, sideways: sideways, panel: panel)
        }
    }
    private var viewport: Viewport?
    func setViewport(_ value: Viewport?) {
        frames.async { [self] in
            viewport = value.flatMap { $0.view.width > 0 && $0.view.height > 0 ? $0 : nil }
        }
    }
    func crop(zoom: CGFloat, sight: Sight?, turn: Int? = nil) -> SightCrop {
        let format = rear.activeFormat
        let d = format.formatDescription.dimensions
        return SightCrop(size: CGSize(width: Int(d.height), height: Int(d.width)),
                         field: CGFloat(rear.isGeometricDistortionCorrectionEnabled ? format.geometricDistortionCorrectedVideoFieldOfView : format.videoFieldOfView), zoom: zoom, sight: sight, turn: turn)
    }
    func frame(_ crop: SightCrop) {
        frames.async { [self] in framing = crop }
    }

    static func open(face: Face, look: Look, preview: PreviewFeed, magnification: CGFloat, scope: Bool) throws -> Capture {
        let pairedScope = scope && face != .off && supportsScopePair
        let preferred = pairedScope || magnification < 1 ? ultraType : magnification == teleZoom ? teleType : mainType
        var cameras = available.filter { $0.deviceType == preferred } +
            available.filter { $0.deviceType != preferred && $0.deviceType != teleType }
        #if DEBUG
        if CommandLine.arguments.contains("-wideOnly") { cameras = cameras.filter { $0.deviceType == .builtInWideAngleCamera } }
        #endif
        let selfie = face == .off ? nil : AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .front)
        var last: Error = Failure("No rear camera available.")
        // Prefer a native main lens at 1× over a digital ultrawide crop.
        for device in cameras {
            // Maximize rear detail first. A failed dual start stays in HD until switched off.
            var attempts: [(Int32, Int32?)] = [(3840, nil), (1920, nil)]
            if pairedScope {
                attempts = [(1920, nil), (1280, nil)]
                if device.deviceType == ultraType, let selfie {
                    let fronts = dualWidths(selfie)
                    attempts = dualWidths(device).flatMap { width in
                        fronts.map { (width, Optional($0)) }
                    } + attempts
                }
            } else if !scope {
                attempts = [(1920, 1280), (1280, 1280)] + attempts
            }
            for (limit, frontLimit) in attempts {
                let pair = frontLimit != nil
                #if DEBUG
                if pair && CommandLine.arguments.contains("-wideOnly") { continue }
                #endif
                if pair && (selfie == nil || !AVCaptureMultiCamSession.isMultiCamSupported) { continue }
                do {
                    let capture = try Capture(rear: device, selfie: pair ? selfie : nil, preview: preview, limit: limit, scope: scope, frontLimit: frontLimit ?? 1280)
                    capture.look = look
                    capture.session.startRunning()
                    if capture.session.isRunning {
                        // A running session can still have inactive camera outputs.
                        if capture.ready.wait(timeout: .now() + 2.5) == .success {
                            #if DEBUG
                            print("SplashyPreview: receiving video, dual=\(pair), ultra=\(capture.ultra)")
                            #endif
                            return capture
                        }
                        capture.session.stopRunning()
                        last = Failure("Camera opened but no video arrived. Tap Retry.")
                        continue
                    }
                    last = Failure("Camera busy. Close other camera apps and retry.")
                } catch {
                    #if DEBUG
                    print("SplashyPreview: camera configuration failed: \(error.localizedDescription)")
                    #endif
                    last = error
                }
            }
        }
        throw last
    }

    // Use the primary stream alone so this also works without MultiCam.
    static func openEnding() throws -> Capture {
        guard let front = AVCaptureDevice.default(mainType, for: .video, position: .front) else {
            throw Failure("No front camera.")
        }
        let capture = try Capture(rear: front, selfie: nil, preview: PreviewFeed(), limit: 1920, scope: false)
        capture.session.startRunning()
        guard capture.session.isRunning, capture.ready.wait(timeout: .now() + 2) == .success else {
            capture.session.stopRunning()
            throw Failure("Front camera unavailable.")
        }
        return capture
    }

    let scope: Bool
    private init(rear: AVCaptureDevice, selfie: AVCaptureDevice?, preview: PreviewFeed, limit: Int32, scope: Bool, frontLimit: Int32 = 1280) throws {
        self.scope = scope
        let graph = selfie == nil ? AVCaptureSession() : AVCaptureMultiCamSession()
        session = graph
        self.rear = rear
        rearFeed = preview
        frontFeed = selfie == nil ? nil : PreviewFeed()
        super.init()
        graph.beginConfiguration()
        do {
            if selfie == nil { graph.sessionPreset = .inputPriority }
            try attach(rear, output: back, limit: limit)
            if let selfie { try attach(selfie, output: front, limit: frontLimit) }
            guard let device = AVCaptureDevice.default(for: .audio) else { throw Failure("Microphone unavailable.") }
            let input = try AVCaptureDeviceInput(device: device)
            guard graph.canAddInput(input) else { throw Failure("Cannot connect microphone.") }
            graph.addInput(input)
            guard graph.canAddOutput(mic) else { throw Failure("Cannot capture sound.") }
            graph.addOutput(mic)
            mic.setSampleBufferDelegate(self, queue: frames)
            guard mic.connection(with: .audio) != nil else { throw Failure("Microphone disconnected.") }
        } catch {
            graph.commitConfiguration()
            throw error
        }
        graph.commitConfiguration()
        if let multi = graph as? AVCaptureMultiCamSession, multi.hardwareCost > 1 || (scope && multi.systemPressureCost > 1) {
            throw Failure("Camera combination exceeds available resources.")
        }
    }

    private func attach(_ device: AVCaptureDevice, output: AVCaptureVideoDataOutput, limit: Int32) throws {
        let dual = frontFeed != nil
        let input = try AVCaptureDeviceInput(device: device)
        guard session.canAddInput(input) else { throw Failure("Camera combination unavailable.") }
        session.addInputWithNoConnections(input)
        let options = device.formats.filter { format in
            let d = format.formatDescription.dimensions
            return (!dual || format.isMultiCamSupported) && d.width * 9 == d.height * 16 &&
                d.width <= limit &&
                format.videoSupportedFrameRateRanges.contains { $0.minFrameRate <= 30 && $0.maxFrameRate >= 30 }
        }
        // Preserve motion detail. Prefer 4K at the same frame rate, then
        // non-binned formats and the lowest sufficient sensor readout rate.
        let fast = options.filter { format in
            format.formatDescription.dimensions.width >= 1920 &&
            format.videoSupportedFrameRateRanges.contains { $0.minFrameRate <= 60 && $0.maxFrameRate >= 60 }
        }
        let highRate = device.position == .back && !scope && !dual && !fast.isEmpty
        let yuv = [kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange, kCVPixelFormatType_420YpCbCr8BiPlanarFullRange]
        func rank(_ format: AVCaptureDevice.Format) -> (Int32, Int, Int, Double) {
            (format.formatDescription.dimensions.width, format.isVideoBinned ? 0 : 1,
             yuv.contains(CMFormatDescriptionGetMediaSubType(format.formatDescription)) ? 1 : 0,
             -(format.videoSupportedFrameRateRanges.map(\.maxFrameRate).max() ?? 0))
        }
        guard let format = (highRate ? fast : options).max(by: { rank($0) < rank($1) })
        else { throw Failure("No compatible portrait video format.") }
        if (limit == 3840 || (scope && output === back)) && format.formatDescription.dimensions.width != limit {
            throw Failure("Use the HD camera format.")
        }
        let frame = CMTime(value: 1, timescale: highRate ? 60 : 30)
        try device.lockForConfiguration()
        device.activeFormat = format
        device.activeVideoMinFrameDuration = frame
        device.activeVideoMaxFrameDuration = frame
        if device.isGeometricDistortionCorrectionSupported {
            device.isGeometricDistortionCorrectionEnabled = true
        }
        if device.isFocusModeSupported(.continuousAutoFocus) { device.focusMode = .continuousAutoFocus }
        if device.isExposureModeSupported(.continuousAutoExposure) { device.exposureMode = .continuousAutoExposure }
        if device.isWhiteBalanceModeSupported(.continuousAutoWhiteBalance) {
            device.whiteBalanceMode = .continuousAutoWhiteBalance
        }
        device.videoZoomFactor = 1
        device.unlockForConfiguration()
        if dual { input.videoMinFrameDurationOverride = frame }
        if output === back { width = min(scope ? 2160 : 1080, Int(format.formatDescription.dimensions.height)) }
        output.automaticallyConfiguresOutputBufferDimensions = false
        output.deliversPreviewSizedOutputBuffers = false
        output.alwaysDiscardsLateVideoFrames = true
        output.setSampleBufferDelegate(self, queue: frames)
        guard session.canAddOutput(output), let port = input.ports.first(where: { $0.mediaType == .video }) else {
            throw Failure("Camera output unavailable.")
        }
        session.addOutputWithNoConnections(output)
        let link = AVCaptureConnection(inputPorts: [port], output: output)
        do {
            guard session.canAddConnection(link) else { throw Failure("Cannot connect camera.") }
            session.addConnection(link)
            // Avoid converting a full UHD buffer to BGRA before the crop.
            let native = CMFormatDescriptionGetMediaSubType(format.formatDescription)
            let supported = output.availableVideoPixelFormatTypes
            let pixel = ([native] + yuv).first { yuv.contains($0) && supported.contains($0) }
            output.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: pixel ?? kCVPixelFormatType_32BGRA]
            if link.isVideoRotationAngleSupported(90) { link.videoRotationAngle = 90 }
            if link.isVideoMirroringSupported {
                link.automaticallyAdjustsVideoMirroring = false
                link.isVideoMirrored = device.position == .front
            }
        }
    }

    // State below is owned by frames. Disabling the only front connection
    // powers down that sensor without interrupting the rear or microphone.
    private var pressureObservers = [NSKeyValueObservation]()
    private var thermalObserver: NSObjectProtocol?
    private var disableFront: (() -> Void)?
    private var frontStopped = false
    private var lastWritten: CMTime?
    private var slowFrames = 0

    deinit {
        if let thermalObserver { NotificationCenter.default.removeObserver(thermalObserver) }
    }

    func monitorFront(on hardware: DispatchQueue, paused: @escaping @Sendable () -> Void) {
        guard frontFeed != nil else { return }
        frames.async { [self] in
            disableFront = { [weak self] in
                paused()
                hardware.async { [weak self] in self?.front.connection(with: .video)?.isEnabled = false }
            }
        }
        for case let input as AVCaptureDeviceInput in session.inputs where input.device.hasMediaType(.video) {
            pressureObservers.append(input.device.observe(\.systemPressureState, options: [.initial, .new]) { [weak self] device, _ in
                switch device.systemPressureState.level {
                case .serious, .critical, .shutdown: self?.requestRearOnly()
                default: break
                }
            })
        }
        thermalObserver = NotificationCenter.default.addObserver(forName: ProcessInfo.thermalStateDidChangeNotification,
                                                                  object: nil, queue: nil) { [weak self] _ in
            if ProcessInfo.processInfo.thermalState.rawValue >= ProcessInfo.ThermalState.serious.rawValue {
                self?.requestRearOnly()
            }
        }
        if ProcessInfo.processInfo.thermalState.rawValue >= ProcessInfo.ThermalState.serious.rawValue {
            requestRearOnly()
        }
    }

    private func requestRearOnly() {
        frames.async { [weak self] in self?.dropFront() }
    }

    private func dropFront() {
        guard !frontStopped else { return }
        frontStopped = true
        selfies.removeAll()
        disableFront?()
        disableFront = nil
    }

    func updatePreview(look: Look) {
        frames.async { [self] in self.look = look }
    }

    func start(take: Take, interrupted: @escaping () -> Void, ready: @escaping (Error?) -> Void) {
        frames.async { [self] in
            do {
                var take = take
                if frontStopped { take.dual = false }
                lastWritten = nil
                slowFrames = 0
                movie = try Movie(width: width, take: take, temporary: rear.position == .front)
                self.interrupted = interrupted
                ready(nil)
            } catch { ready(error) }
        }
    }

    func stop(notice: String? = nil, _ done: @escaping (Result<URL, Error>) -> Void) {
        frames.async { [self] in
            guard let current = movie else { done(.failure(Failure("No active recording."))); return }
            movie = nil
            interrupted = nil
            selfies.removeAll()
            current.finish(notice: notice, done)
        }
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer,
                       from connection: AVCaptureConnection) {
        defer {
            if let movie, movie.failed || movie.writer.status == .failed {
                interrupted?()
                interrupted = nil
            }
        }
        if output === mic {
            guard let movie else { return }
            if movie.started && movie.audio.isReadyForMoreMediaData {
                if !movie.audio.append(sampleBuffer) { movie.failed = true }
            }
            return
        }
        guard let buffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        // Use the exact rotated, mirrored buffers going to the movie. No second
        // camera connection or frame conversion is needed for live display.
        let isFront = output === front
        if isFront && frontStopped { return }
        let feed = isFront ? frontFeed : rearFeed
        var image = CIImage(cvPixelBuffer: buffer)
        let source = image
        if !isFront {
            if scope, let framing {
                let window = viewport?.preview(framing.available(from: source.extent)).window
                    ?? framing.window(from: source.extent)
                image = CameraFrame.scopePreview(source, window: window)
            } else {
                image = CameraFrame.render(source, width: min(width, 1080), crop: framing)
            }
        }
        defer { feed?.present(image, context: context, front: isFront, look: look) }
        if !gotRear || (frontFeed != nil && !gotFront) {
            if isFront { gotFront = true } else { gotRear = true }
            if gotRear && (frontFeed == nil || gotFront) { ready.signal() }
        }
        let time = sampleBuffer.presentationTimeStamp
        if isFront {
            if selfies.count == (scope ? 3 : 1) { selfies.removeFirst() }
            selfies.append((time, image))
            return
        }
        guard let movie else { return }
        if scope {
            // Both outputs use the session clock. Never wait for a selfie or
            // replay a stalled feed. Count sustained rear or encoder gaps.
            let nearest = selfies.min { abs((time - $0.time).seconds) < abs((time - $1.time).seconds) }
            if movie.dual && !frontStopped {
                let skew = nearest.map { abs((time - $0.time).seconds) } ?? .infinity
                let gap = lastWritten.map { (time - $0).seconds } ?? 0
                if gap > 0.055 || skew > 0.05 || !movie.video.isReadyForMoreMediaData {
                    slowFrames += 2
                } else {
                    slowFrames = max(0, slowFrames - 1)
                }
                if slowFrames >= 10 || skew > 0.15 { dropFront() }
            }
            if movie.append(source, face: frontStopped ? nil : nearest?.image, time: time, context: context, zoom: framing?.zoom) != nil {
                lastWritten = time
            }
        } else {
            if movie.dual && !frontStopped {
                let skew = selfies.last.map { abs((time - $0.time).seconds) } ?? .infinity
                if skew > 0.15 { dropFront() }
            }
            guard let recorded = movie.append(image, face: frontStopped ? nil : selfies.last?.image,
                                              time: time, context: context) else { return }
            // Reuse the HD render for display instead of sampling UHD twice.
            image = CIImage(cvPixelBuffer: recorded).cropped(to: movie.bounds)
        }
    }
}
