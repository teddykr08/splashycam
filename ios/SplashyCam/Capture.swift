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
    private var count = 0

    func present(_ buffer: CVPixelBuffer, context: CIContext, front: Bool, look: Look) {
        guard pending.wait(timeout: .now()) == .success else { return }
        let source = CIImage(cvPixelBuffer: buffer)
        let scale = min(1, (front ? 240 : 720) / source.extent.width)
        let output = look.apply(source.transformed(by: CGAffineTransform(scaleX: scale, y: scale)))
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
    private var showsFront = false
    private var look = Look.none
    private var latest: CIImage?
    private var movie: Movie?
    private var width = 720
    var ultra: Bool { rear.deviceType == .builtInUltraWideCamera }
    var base: CGFloat { ultra ? 0.5 : 1 }
    var maxZoom: CGFloat { min(rear.maxAvailableVideoZoomFactor, 6 / base) }

    static func open(face: Face, look: Look, preview: PreviewFeed) throws -> Capture {
        var cameras = [AVCaptureDevice.DeviceType.builtInUltraWideCamera, .builtInWideAngleCamera]
            .compactMap { AVCaptureDevice.default($0, for: .video, position: .back) }
        #if DEBUG
        if CommandLine.arguments.contains("-wideOnly") { cameras = cameras.filter { $0.deviceType == .builtInWideAngleCamera } }
        #endif
        let selfie = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .front)
        var last: Error = Failure("No rear camera available.")
        for pair in [true, false] {
            #if DEBUG
            if pair && CommandLine.arguments.contains("-wideOnly") { continue }
            #endif
            if pair && (face == .off || selfie == nil || !AVCaptureMultiCamSession.isMultiCamSupported) { continue }
            for device in cameras {
                do {
                    let capture = try Capture(rear: device, selfie: pair ? selfie : nil, preview: preview)
                    capture.look = look
                    capture.showsFront = face == .bubble || face == .split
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

    private init(rear: AVCaptureDevice, selfie: AVCaptureDevice?, preview: PreviewFeed) throws {
        let graph = selfie == nil ? AVCaptureSession() : AVCaptureMultiCamSession()
        session = graph
        self.rear = rear
        rearFeed = preview
        frontFeed = selfie == nil ? nil : PreviewFeed()
        super.init()
        graph.beginConfiguration()
        do {
            if selfie == nil { graph.sessionPreset = .inputPriority }
            try attach(rear, output: back)
            if let selfie { try attach(selfie, output: front) }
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
        if let multi = graph as? AVCaptureMultiCamSession, multi.hardwareCost > 1 {
            throw Failure("Camera combination exceeds available resources.")
        }
    }

    private func attach(_ device: AVCaptureDevice, output: AVCaptureVideoDataOutput) throws {
        let dual = frontFeed != nil
        let input = try AVCaptureDeviceInput(device: device)
        guard session.canAddInput(input) else { throw Failure("Camera combination unavailable.") }
        session.addInputWithNoConnections(input)
        let options = device.formats.filter { format in
            let d = format.formatDescription.dimensions
            return (!dual || format.isMultiCamSupported) && d.width * 9 == d.height * 16 &&
                d.width <= (dual ? 1280 : 1920) &&
                format.videoSupportedFrameRateRanges.contains { $0.minFrameRate <= 30 && $0.maxFrameRate >= 30 }
        }
        let fast = options.filter { $0.videoSupportedFrameRateRanges.contains { $0.maxFrameRate >= 60 && $0.minFrameRate <= 60 } && $0.formatDescription.dimensions.width == 1920 }
        let highRate = !dual && !fast.isEmpty
        guard let format = (highRate ? fast : options).max(by: { $0.formatDescription.dimensions.width < $1.formatDescription.dimensions.width })
        else { throw Failure("No compatible portrait video format.") }
        let frame = CMTime(value: 1, timescale: highRate ? 60 : 30)
        try device.lockForConfiguration()
        device.activeFormat = format
        device.activeVideoMinFrameDuration = frame
        device.activeVideoMaxFrameDuration = frame
        device.videoZoomFactor = 1
        device.unlockForConfiguration()
        if dual { input.videoMinFrameDurationOverride = frame }
        if output === back { width = Int(format.formatDescription.dimensions.height) }
        output.alwaysDiscardsLateVideoFrames = true
        output.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
        output.setSampleBufferDelegate(self, queue: frames)
        guard session.canAddOutput(output), let port = input.ports.first(where: { $0.mediaType == .video }) else {
            throw Failure("Camera output unavailable.")
        }
        session.addOutputWithNoConnections(output)
        let link = AVCaptureConnection(inputPorts: [port], output: output)
        do {
            guard session.canAddConnection(link) else { throw Failure("Cannot connect camera.") }
            session.addConnection(link)
            if link.isVideoRotationAngleSupported(90) { link.videoRotationAngle = 90 }
            if link.isVideoMirroringSupported {
                link.automaticallyAdjustsVideoMirroring = false
                link.isVideoMirrored = device.position == .front
            }
        }
    }

    func zoom(_ factor: CGFloat) {
        guard (try? rear.lockForConfiguration()) != nil else { return }
        rear.videoZoomFactor = min(maxZoom, max(rear.minAvailableVideoZoomFactor, factor))
        rear.unlockForConfiguration()
    }

    func updatePreview(face: Face, look: Look) {
        frames.async { [self] in
            self.look = look
            showsFront = face == .bubble || face == .split
        }
    }

    func start(ready: @escaping (Error?) -> Void) {
        frames.async { [self] in
            do {
                movie = try Movie(width: width, dual: frontFeed != nil)
                ready(nil)
            } catch { ready(error) }
        }
    }

    func stop(_ done: @escaping (Result<URL, Error>) -> Void) {
        frames.async { [self] in
            guard let current = movie else { done(.failure(Failure("No active recording."))); return }
            movie = nil
            latest = nil
            current.finish(done)
        }
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer,
                       from connection: AVCaptureConnection) {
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
        if !isFront || showsFront {
            let feed = isFront ? frontFeed : rearFeed
            feed?.present(buffer, context: context, front: isFront, look: look)
        }
        if !gotRear || (frontFeed != nil && !gotFront) {
            if isFront { gotFront = true } else { gotRear = true }
            if gotRear && (frontFeed == nil || gotFront) { ready.signal() }
        }
        guard let movie else { return }
        let image = CIImage(cvPixelBuffer: buffer)
        if output === front { latest = image; return }
        guard frontFeed == nil || latest != nil else { return }
        movie.append(image, face: latest, time: sampleBuffer.presentationTimeStamp, context: context)
    }
}
