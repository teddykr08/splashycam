import Combine
import Photos
import SwiftUI
import CoreMotion
import AVFoundation

struct RecordingBudget {
    let seconds: Int
    let low: Bool
    init(bytes: Int64, width: Int, dual: Bool, cleanCopy: Bool, elapsed: Double) {
        // Match Movie's 12 bits per pixel per second. Include overhead and two
        // polling intervals, and leave room for the rendered file and Photos.
        let capture = Double(width * (width * 16 / 9)) * (dual ? 3 : 1.5) * 1.1 + 32_000
        let export = cleanCopy ? 9_000_000.0 : 6_000_000.0
        let free = Double(bytes) - 180_000_000 - 4 * capture - max(0, elapsed) * export
        seconds = Int(max(0, free / (capture + export)))
        low = bytes < 1_000_000_000 || seconds < 90
    }
}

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
    @Published private(set) var frontPaused = false
    private var requestedFront = false
    private var raiseEnabled = false
    @Published var endingMissing = false
    @Published var problem = ""
    @Published var settings = false
    @Published var factor: CGFloat = 1
    @Published var startTime = Date()
    @Published var turn = 0 { didSet { refreshSight() } }
    @Published var zeroing = false
    @Published var sightMessage = ""
    private var preferences = Options()
    var sightKey: String { "\(Sight.model).\(camera?.lens ?? "main").\(turn)" }

    var scopeWindow: CGSize {
        guard let camera else { return CGSize(width: 1080, height: 960) }
        let angle = preferences.sights?[sightKey] ?? Sight.automatic(lens: camera.lens, turn: turn)
        let crop = camera.crop(zoom: factor, sight: angle, turn: turn)
        return crop.window(from: CGRect(origin: .zero, size: crop.size)).size
    }

    func refreshSight(_ options: Options? = nil) {
        if let options { preferences = options }
        guard let camera else { return }
        let angle = preferences.scope ? (preferences.sights?[sightKey] ?? Sight.automatic(lens: camera.lens, turn: turn)) : nil
        let crop = camera.crop(zoom: factor, sight: angle, turn: preferences.scope ? turn : nil)
        camera.frame(crop)
        sightMessage = crop.limited ? "Straighten the phone in its mount and try again." : ""
    }

    var checkAimOnOpen = false
    @Published private(set) var draftSight: Sight?
    private var aimHistory: [Sight?] = []

    func undoAdjustment(_ options: Options) {
        guard let previous = aimHistory.popLast(), let camera else { return }
        draftSight = previous
        if let previous {
            let crop = camera.crop(zoom: factor, sight: previous, turn: turn)
            camera.frame(crop)
            sightMessage = crop.limited ? "Straighten the phone in its mount and try again." : "Spray again to check."
        } else {
            refreshSight(options)
        }
    }

    func beginCalibration() {
        aimHistory.removeAll()
        draftSight = nil
        sightMessage = ""
        zeroing = true
    }

    func finishCalibration(_ options: inout Options, commit: Bool) {
        if commit, let draftSight {
            options.setAim(draftSight, for: sightKey)
        }
        aimHistory.removeAll()
        draftSight = nil
        zeroing = false
        refreshSight(options)
        sightMessage = ""
    }

    func calibrate(_ tap: CGPoint, size: CGSize, options: Options) {
        guard options.scope, let camera, state == .idle else { return }
        let angle = draftSight ?? options.sights?[sightKey] ?? Sight.automatic(lens: camera.lens, turn: turn)
        let (result, limited) = camera.crop(zoom: factor, sight: angle, turn: turn).calibrate(tap, in: size, turn: turn)
        aimHistory.append(draftSight)
        draftSight = result
        camera.frame(camera.crop(zoom: factor, sight: result, turn: turn))
        sightMessage = limited ? "Straighten the phone in its mount and try again." : "Spray again to check"
    }
    enum ClipAction { case play, edit, save }
    var action: ClipAction?
    @Published var lowStorage = false
    @Published var remainingSeconds: Int?
    var storageBlocked: Bool { remainingSeconds.map { $0 < 5 } == true && state == .idle }

    func retryFront(_ options: Options) async {
        guard state == .idle, active, frontPaused, !settings, options.captureFace != .off else { return }
        await open(options, keepingPreview: true, magnification: factor * (camera?.base ?? 1))
    }

    @Published var showingRecent = false
    @Published var recent = [RecentClip]()
    @Published var recentSelection: URL?
    @Published var recentError = ""
    private var finishTask = UIBackgroundTaskIdentifier.invalid

    @Published var recovered: RecentClip?
    @Published private(set) var delivering = Set<URL>()
    @Published private(set) var deliveryMessages = [URL: String]()
    private var draining = false
    private var retryRequested = false

    func acknowledge(_ item: RecentClip) {
        try? Data().write(to: item.acknowledged, options: .atomic)
        recovered = nil
    }

    func resumeDeliveries() {
        let interrupted = recent.filter { $0.take.interrupted == true }
        if sceneReady && recovered == nil {
            recovered = interrupted.first { !FileManager.default.fileExists(atPath: $0.acknowledged.path) }
        }
        guard !interrupted.isEmpty else { return }
        if draining { retryRequested = true; return }
        draining = true
        Task {
            defer {
                draining = false
                if retryRequested { retryRequested = false; resumeDeliveries() }
            }
            for item in interrupted where FileManager.default.fileExists(atPath: item.url.path) {
                await deliver(item)
            }
        }
    }

    func deliver(_ item: RecentClip) async {
        guard item.take.interrupted == true, delivering.insert(item.url).inserted else { return }
        defer { delivering.remove(item.url) }
        if let status = item.status {
            deliveryMessages[item.url] = status == "saved" ? "Saved to Photos" : "Check Photos before saving another copy."
            return
        }
        var permission = PHPhotoLibrary.authorizationStatus(for: .addOnly)
        if permission == .notDetermined && sceneReady && UIApplication.shared.applicationState == .active {
            permission = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        }
        guard permission == .authorized else {
            deliveryMessages[item.url] = "Allow Photos access to finish saving."
            return
        }
        deliveryMessages[item.url] = "Saving to Photos…"
        let task = Task { try await item.deliver() }
        let token = UIApplication.shared.beginBackgroundTask(withName: "Save interrupted clip") { task.cancel() }
        defer { if token != .invalid { UIApplication.shared.endBackgroundTask(token) } }
        do {
            try await task.value
            deliveryMessages[item.url] = "Saved to Photos"
        } catch {
            deliveryMessages[item.url] = "Photos save pending. Free space if needed and reopen the app."
        }
    }

    private func returnAfterInterruption() async {
        transitionFeed = nil
        clip = nil
        state = .loading
        resumeDeliveries()
        if active && sceneReady { await open(preferences) }
        else { active = false }
    }

    func refreshRecent() {
        do {
            let previous = recent.firstIndex { $0.id == recentSelection } ?? 0
            recent = try RecentClips.shared.list(protecting: clip)
            if !recent.contains(where: { $0.id == recentSelection }) {
                recentSelection = recent.isEmpty ? nil : recent[min(previous, recent.count - 1)].id
            }
            if let item = recovered, !recent.contains(where: { $0.id == item.id }) { recovered = nil }
            recentError = ""
        } catch { recentError = error.localizedDescription }
    }

    func reopen(_ item: RecentClip, action: ClipAction) {
        guard item.expires > Date(), FileManager.default.fileExists(atPath: item.url.path) else {
            refreshRecent()
            recentError = "This clip is no longer available."
            return
        }
        endingMissing = false
        self.action = action
        recentSelection = item.id
        state = .finishing
        showingRecent = false
        settings = false
        close()
        info = item.take
        clip = item.url
        Task {
            await preparePlaybackAudio()
            state = action == .play ? .review : .edit
        }
    }

    @discardableResult
    func checkStorage() -> Bool {
        guard let bytes = RecentClips.availableBytes() else {
            remainingSeconds = nil
            lowStorage = false
            return true
        }
        let running = state == .recording || state == .starting || state == .finishing
        let budget = RecordingBudget(bytes: bytes, width: camera?.width ?? 1080,
                                     dual: running ? info.dual : camera?.frontFeed != nil && !frontPaused,
                                     cleanCopy: preferences.saveCleanCopy, elapsed: running ? Date().timeIntervalSince(startTime) : 0)
        lowStorage = budget.low
        remainingSeconds = budget.low ? budget.seconds : nil
        if budget.seconds == 0 && state == .recording {
            stop(notice: "Recording stopped early to leave space for saving.")
        }
        return budget.seconds >= (state == .idle || state == .finishing ? 5 : 1)
    }

    @Published var agreement = HostAgreement.load() {
        didSet { HostAgreement.store(agreement) }
    }
    @Published var targetName = RecentClips.shared.loadTarget()
    @Published var targetError = ""

    func updateTarget(_ input: String) {
        targetName = input.components(separatedBy: .newlines).joined(separator: " ")
        do {
            try RecentClips.shared.saveTarget(targetName.trimmingCharacters(in: .whitespacesAndNewlines))
            targetError = ""
        } catch {
            targetError = "Couldn’t save this name for next time."
        }
    }

    var info = Take()
    var clip: URL?
    var active = true
    private var generation = 0
    private let hardware = DispatchQueue(label: "cam.configuration", qos: .userInitiated)
    private let motion = CMMotionManager()
    private var lift = Lift()
    private var automatic = false
    private var observers = [NSObjectProtocol]()
    @Published private(set) var sceneReady = false
    func setSceneReady(_ ready: Bool) {
        sceneReady = ready
        if !ready {
            stop(notice: "Recording stopped when the app became inactive.")
            lift = Lift()
            // An ongoing automatic take must still stop on lowering.
            lift.armed = automatic && (state == .recording || state == .starting)
        }
    }
    var enabled: Bool {
        guard active, !zeroing, !settings, !showingRecent else { return false }
        return (sceneReady && state == .idle && !storageBlocked) || state == .starting || state == .recording
    }

    // Bubble and Split share a session. Switching to or from Off rebuilds it.
    func applySettings(_ options: Options) async {
        guard active else { return }
        guard camera != nil, state == .idle else {
            if state == .loading { await open(options) }
            return
        }
        if requestedFront != (options.captureFace != .off) || camera?.scope != options.scope {
            await open(options, keepingPreview: true, magnification: factor * (camera?.base ?? 1))
            return
        }
        lift = Lift()
        raiseEnabled = options.raise
    }

    static func requestCaptureAccess() async -> Bool {
        guard await AVCaptureDevice.requestAccess(for: .video) else { return false }
        return await AVCaptureDevice.requestAccess(for: .audio)
    }

    func open(_ options: Options, keepingPreview: Bool = false, magnification: CGFloat = 1) async {
        let face = options.captureFace
        let magnification = options.scope && face != .off ? 0.5 : magnification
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
        frontPaused = false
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
        guard await Self.requestCaptureAccess() else {
            state = .unavailable
            problem = "Allow Camera and Microphone access in Settings."
            return
        }
        guard token == generation else { return }
        let result: Result<Capture,Error> = await withCheckedContinuation { continuation in
            hardware.async { continuation.resume(returning: Result { try Capture.open(face: face, look: options.look, preview: preview, magnification: magnification, scope: options.scope) }) }
        }
        guard token == generation else {
            if case .success(let old) = result { hardware.async { old.session.stopRunning() } }
            return
        }
        switch result {
        case .success(let device):
            camera = device
            if requestedFront {
                frontPaused = device.frontFeed == nil
                device.monitorFront(on: hardware) { [weak self] in
                    Task { @MainActor in
                        guard let self, token == self.generation else { return }
                        self.frontPaused = true
                    }
                }
            }
            factor = max(1, magnification / device.base)
            refreshSight(options)
            state = .idle
            checkStorage()
            if checkAimOnOpen && options.scope { beginCalibration() }
            checkAimOnOpen = false
            for notification in [AVCaptureSession.runtimeErrorNotification, AVCaptureSession.wasInterruptedNotification] {
                observers.append(NotificationCenter.default.addObserver(forName: notification, object: device.session,
                                                                        queue: .main) { [weak self] _ in
                    Task { @MainActor in
                        guard let self, token == self.generation else { return }
                        if self.state == .recording || self.state == .starting { self.stop(notice: "The camera was interrupted. Check the end of your clip.") }
                        else if self.state == .idle {
                            self.zeroing = false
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

    @Published private(set) var endingPending = false
    @Published private(set) var endingStart: Date?
    @Published private(set) var savingEnding = false
    private var endingSkipped = false
    private var endingTimer: Task<Void, Never>?
    private var endingCamera: Capture?
    var endingFeed: PreviewFeed? { endingCamera?.rearFeed }

    func background() {
        endingPending = false
        endingTimer?.cancel()
        zeroing = false
        active = false
        if state == .recording || state == .starting { stop(notice: "Recording stopped when Splashy Cam left the screen.") }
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
                if self.state == .idle && (!self.zeroing || self.draftSight == nil) && level < -0.65 {
                    let direction = abs(x) > abs(y) + 0.1 ? (x < 0 ? 1 : -1) : (abs(y) > abs(x) + 0.1 ? 0 : self.turn)
                    if direction != self.turn { self.turn = direction }
                }
                guard self.sceneReady, self.enabled, self.raiseEnabled,
                      self.state == .idle || (self.state == .recording && self.automatic) else { return }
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
        refreshSight()
    }

    func select(_ value: CGFloat, options: Options) {
        guard let camera, enabled else { return }
        let target: CGFloat = value == Capture.teleZoom ? value : value < 1 ? 0.5 : 1
        if state == .idle && camera.base != target && !(camera.scope && requestedFront) {
            Task {
                guard enabled, state == .idle else { return }
                await open(options, keepingPreview: true, magnification: value)
            }
        } else {
            zoom(value / camera.base)
        }
    }

    func toggle() {
        guard enabled else { return }
        if state == .idle { start(auto: false) } else { stop(manual: true) }
    }

    func start(auto: Bool) {
        guard enabled, let camera, state == .idle else { return }
        guard checkStorage() else { return }
        guard ProcessInfo.processInfo.thermalState != .critical else {
            fail(Failure("Let your iPhone cool down before recording again."))
            return
        }
        action = nil
        endingMissing = false
        state = .starting
        automatic = auto
        startTime = Date()
        info = Take(dual: camera.frontFeed != nil && !frontPaused, turn: turn, date: startTime,
                    zoom: factor * camera.base, targetName: preferences.recordingTarget(targetName, host: host))
        info.appearance = preferences.recordingAppearance(host: host)
        if camera.scope {
            let angle = preferences.sights?[sightKey] ?? Sight.automatic(lens: camera.lens, turn: turn)
            info.scope = ScopeRecording(sight: angle, field: camera.crop(zoom: factor, sight: angle, turn: turn).field, zoom: factor)
        }
        camera.start(take: info, interrupted: { [weak self] in
            Task { @MainActor in self?.stop(notice: "Recording stopped early because the recorder encountered an error.") }
        }) { error in
            Task { @MainActor in
                guard self.state == .starting else { return }
                if let error { self.fail(error) }
                else { self.state = .recording }
            }
        }
    }

    // close() queues stopRunning() here first. Wait for the session handoff
    // before presenting the player, without blocking the main thread.
    func preparePlaybackAudio() async {
        await withCheckedContinuation { continuation in
            hardware.async {
                dispatchPrecondition(condition: .notOnQueue(.main))
                try? AVAudioSession.sharedInstance().setCategory(.playback)
                continuation.resume()
            }
        }
    }

    func stop(manual: Bool = false, notice: String? = nil) {
        guard let camera, state == .recording || state == .starting else { return }
        state = .finishing
        let wantsEnding = manual && active && sceneReady && preferences.endOnMe
        endingSkipped = false
        savingEnding = false
        endingPending = wantsEnding && checkStorage()
        // Also cover a normal stop immediately followed by locking the phone.
        finishTask = UIApplication.shared.beginBackgroundTask(withName: "Finish recording") { [weak self] in
            self?.endFinishTask()
        }
        info.stopNotice = notice
        // Capture serializes start and stop on its frame queue, including
        // a second tap while Movie is still being constructed.
        camera.stop(notice: notice) { result in
            Task { @MainActor in
                defer { self.endFinishTask() }
                self.refreshRecent()
                switch result {
                case .success(let url):
                    if let saved = self.recent.first(where: { $0.url == url }) { self.info = saved.take }
                    if notice != nil {
                        await self.returnAfterInterruption()
                        return
                    }
                    self.clip = url
                    if self.endingPending && self.active {
                        self.endFinishTask()
                        await self.recordEnding(for: url)
                    }
                    await self.preparePlaybackAudio()
                    self.endingPending = false
                    self.transitionFeed = nil
                    self.endingMissing = wantsEnding && !self.endingSkipped && !FileManager.default.fileExists(atPath: Ending.url(for: url).path)
                    self.state = .review
                case .failure(is Movie.EmptyTake):
                    self.endingPending = false
                    self.transitionFeed = nil
                    self.state = .loading
                    if self.active { await self.open(self.preferences) }
                case .failure(let error):
                    self.endingPending = false
                    let previous = Set(self.recent.map(\.id))
                    try? await RecentClips.shared.recover()
                    self.refreshRecent()
                    if self.recent.contains(where: { !previous.contains($0.id) && $0.take.interrupted == true }) {
                        await self.returnAfterInterruption()
                        return
                    }
                    self.fail(Failure([notice, error.localizedDescription, "Reopen Splashy Cam and check Recent clips for a partial recording."].compactMap { $0 }.joined(separator: " ")))
                }
            }
        }
        close()
        transitionFeed = camera.rearFeed
    }

    func stopEnding() {
        if let endingTimer { endingTimer.cancel() }
        else {
            endingSkipped = true
            endingPending = false
        }
    }

    // Called only after RecentClips.commit. No failure here can affect the original.
    private func recordEnding(for original: URL) async {
        let front: Capture? = await withCheckedContinuation { continuation in
            hardware.async { continuation.resume(returning: try? Capture.openEnding()) }
        }
        guard let front else { return }
        let interruptions = [AVCaptureSession.runtimeErrorNotification, AVCaptureSession.wasInterruptedNotification].map { name in
            NotificationCenter.default.addObserver(forName: name, object: front.session, queue: .main) { [weak self] _ in
                Task { @MainActor in
                    self?.endingPending = false
                    self?.endingTimer?.cancel()
                }
            }
        }
        defer {
            interruptions.forEach { NotificationCenter.default.removeObserver($0) }
            endingStart = nil
            endingCamera = nil
            endingTimer = nil
            hardware.async { front.session.stopRunning() }
        }
        guard active, endingPending else { return }
        let ready: Bool = await withCheckedContinuation { continuation in
            front.start(take: Take(turn: info.turn), interrupted: { [weak self] in
                Task { @MainActor in
                    self?.endingPending = false
                    self?.endingTimer?.cancel()
                }
            }) { continuation.resume(returning: $0 == nil) }
        }
        guard ready else { return }
        endingCamera = front
        if active && endingPending {
            endingStart = Date()
            let timer = Task<Void, Never> { try? await Task.sleep(for: .seconds(3)) }
            endingTimer = timer
            await timer.value
        }
        savingEnding = true
        endingStart = nil
        let file: URL? = await withCheckedContinuation { continuation in
            front.stop { continuation.resume(returning: try? $0.get()) }
        }
        guard let file else { return }
        defer { try? FileManager.default.removeItem(at: file) }
        guard active, endingPending, (try? await Ending.load(file)) != nil,
              active, endingPending else { return }
        try? FileManager.default.moveItem(at: file, to: Ending.url(for: original))
    }

    private func endFinishTask() {
        guard finishTask != .invalid else { return }
        UIApplication.shared.endBackgroundTask(finishTask)
        finishTask = .invalid
    }

    private func fail(_ error: Error) {
        close()
        if delivering.isEmpty { Clips.clear() }
        state = .unavailable
        problem = error.localizedDescription
    }
}
