import Combine
import SwiftUI
import CoreMotion
import AVFoundation

struct Lift {
    var armed = false
    var count = 0
    // Require four samples in a stable orientation. Opening upright never starts capture.
    mutating func update(y: Double, recording: Bool) -> Bool {
        let low = y > -0.67
        let level = y < -0.94
        let matches = recording ? low && armed : (armed ? level : low)
        count = matches ? count + 1 : 0
        guard count >= 4 else { return false }
        count = 0
        if !armed { armed = true; return false }
        armed = !recording
        return true
    }
}

@MainActor
final class CameraModel: ObservableObject {
    enum State { case loading, idle, starting, recording, finishing, review, edit, unavailable }
    @Published var state: State = .loading
    @Published var camera: Capture?
    @Published private(set) var transitionFeed: PreviewFeed?
    private var requestedFront = false
    private var raiseEnabled = true
    @Published var problem = ""
    @Published var settings = false
    @Published var previewing = false
    @Published var factor: CGFloat = 1
    @Published var startTime = Date()
    @Published var turn = 0
    var info = Take()
    var clip: URL?
    var active = true
    private var generation = 0
    private let hardware = DispatchQueue(label: "cam.configuration", qos: .userInitiated)
    private let motion = CMMotionManager()
    private var lift = Lift()
    private var automatic = false
    private var observers = [NSObjectProtocol]()
    var enabled: Bool { active && !settings && !previewing && (state == .idle || state == .recording) }

    // Only turning front capture on/off changes the hardware graph. Hidden
    // still records, so Hidden/Bubble/Split share the exact same session.
    func applySettings(_ options: Options) async {
        guard active else { return }
        guard camera != nil, state == .idle else {
            if state == .loading { await open(options) }
            return
        }
        if requestedFront != (options.face != .off) {
            await open(options, keepingPreview: true)
            return
        }
        lift = Lift()
        raiseEnabled = options.raise
    }

    func open(_ options: Options, keepingPreview: Bool = false) async {
        let face = options.face
        let previous = keepingPreview ? camera?.rearFeed : nil
        close()
        guard active else { return }
        // Publish the first rear frame as soon as it arrives, even while
        // the session is still waiting for the second camera to be ready.
        let preview = PreviewFeed()
        transitionFeed = previous ?? preview
        let token = generation
        defer { if token == generation { transitionFeed = nil } }
        if !keepingPreview { turn = 0 }
        requestedFront = face != .off
        raiseEnabled = options.raise
        factor = 1
        problem = ""
        state = .loading
        #if targetEnvironment(simulator)
        state = .unavailable
        problem = "Use an iPhone for live video and motion capture."
        return
        #else
        guard await AVCaptureDevice.requestAccess(for: .video),
              await AVCaptureDevice.requestAccess(for: .audio) else {
            state = .unavailable
            problem = "Allow Camera and Microphone access in Settings."
            return
        }
        guard token == generation else { return }
        let result: Result<Capture,Error> = await withCheckedContinuation { continuation in
            hardware.async { continuation.resume(returning: Result { try Capture.open(face: face, look: options.look, preview: preview) }) }
        }
        guard token == generation else {
            if case .success(let old) = result { hardware.async { old.session.stopRunning() } }
            return
        }
        switch result {
        case .success(let device):
            camera = device
            state = .idle
            for notification in [AVCaptureSession.runtimeErrorNotification, AVCaptureSession.wasInterruptedNotification] {
                observers.append(NotificationCenter.default.addObserver(forName: notification, object: device.session,
                                                                        queue: .main) { [weak self] _ in
                    Task { @MainActor in
                        guard let self, token == self.generation else { return }
                        if self.state == .recording || self.state == .starting { self.stop() }
                        else if self.state == .idle {
                            self.close()
                            self.state = .unavailable
                            self.problem = "Camera interrupted. Tap Retry when ready."
                        }
                    }
                })
            }
            #if DEBUG
            if CommandLine.arguments.contains("-previewOnly") { return }
            #endif
            listen()
        case .failure(let error):
            state = .unavailable
            problem = error.localizedDescription
        }
        #endif
    }

    func close() {
        generation += 1
        transitionFeed = nil
        motion.stopDeviceMotionUpdates()
        lift = Lift()
        observers.forEach { NotificationCenter.default.removeObserver($0) }
        observers.removeAll()
        if let old = camera {
            camera = nil
            hardware.async { old.session.stopRunning() }
        }
    }

    func background() {
        active = false
        if state == .recording || state == .starting { stop() }
        if state == .idle || state == .loading { state = .loading; close() }
    }

    private func listen() {
        guard motion.isDeviceMotionAvailable else { return }
        motion.deviceMotionUpdateInterval = 0.08
        motion.startDeviceMotionUpdates(using: .xArbitraryZVertical, to: .main) { [weak self] sample, _ in
            guard let sample else { return }
            let x = sample.gravity.x, y = sample.gravity.y
            let level = -sqrt(x*x + y*y)
            Task { @MainActor in
                guard let self, self.active else { return }
                if self.state == .idle && level < -0.65 {
                    let direction = abs(x) > abs(y) + 0.1 ? (x < 0 ? 1 : -1) : (abs(y) > abs(x) + 0.1 ? 0 : self.turn)
                    if direction != self.turn { self.turn = direction }
                }
                if !self.enabled || !self.raiseEnabled || (self.state == .recording && !self.automatic) { return }
                if self.lift.update(y: level, recording: self.state == .recording) {
                    if self.state == .idle { self.start(auto: true) }
                    else { self.stop() }
                }
            }
        }
    }

    func zoom(_ value: CGFloat) {
        guard let camera else { return }
        factor = min(camera.maxZoom, max(1, value))
        let target = factor
        hardware.async { camera.zoom(target) }
    }

    func toggle() {
        guard enabled else { return }
        if state == .idle { start(auto: false) } else { stop() }
    }

    func start(auto: Bool) {
        guard let camera, state == .idle else { return }
        state = .starting
        automatic = auto
        startTime = Date()
        info = Take(dual: camera.frontFeed != nil, turn: turn, date: startTime,
                    zoom: factor * camera.base)
        camera.start { error in
            Task { @MainActor in
                guard self.state == .starting else { return }
                if let error { self.fail(error) }
                else { self.state = .recording }
            }
        }
    }

    func stop() {
        guard let camera, state == .recording || state == .starting else { return }
        state = .finishing
        camera.stop { result in
            Task { @MainActor in
                self.transitionFeed = nil
                switch result {
                case .success(let url):
                    self.clip = url
                    self.state = .review
                case .failure(let error): self.fail(error)
                }
            }
        }
        close()
        transitionFeed = camera.rearFeed
    }

    private func fail(_ error: Error) {
        close()
        Clips.clear()
        state = .unavailable
        problem = error.localizedDescription
    }
}
