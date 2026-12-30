import AVFoundation

/// The 3D room: every voice is a point around the listener, mixed binaurally on headphones.
/// Call from the main thread.
final class AudioStage {
    static let sampleRate = 44_100.0
    static let mono = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1)!
    /// The audio clock, in seconds.
    static var now: Double { AVAudioTime.seconds(forHostTime: mach_absolute_time()) }

    private let engine = AVAudioEngine()
    private let room = AVAudioEnvironmentNode()
    private let limiter = AVAudioUnitEffect(audioComponentDescription: AudioComponentDescription(
        componentType: kAudioUnitType_Effect, componentSubType: kAudioUnitSubType_PeakLimiter,
        componentManufacturer: kAudioUnitManufacturer_Apple, componentFlags: 0, componentFlagsMask: 0))

    private(set) var voices: [UUID: Voice] = [:]
    private var fading: [(players: [AVAudioPlayerNode], level: Float)] = []
    private var observers: [NSObjectProtocol] = []

    /// A call or another app took over the sound.
    var onInterrupt: () -> Void = {}
    /// Headphones were unplugged or ran flat.
    var onUnplug: () -> Void = {}
    /// Asks the owner to resume after an interruption.
    var onResume: () -> Void = {}
    /// The output changed, so all voices must be created again.
    var onRebuild: () -> Void = {}

    var isRunning: Bool { engine.isRunning }
    var volume: Double = 0 { didSet { room.outputVolume = Float(volume) } }

    init() {
        engine.attach(room)
        engine.attach(limiter)
        connectOutput()
        room.reverbParameters.enable = true
        room.reverbParameters.loadFactoryReverbPreset(.mediumHall2)
        room.reverbParameters.level = -6
        room.outputVolume = 0
        observe()
    }

    private func connectOutput() {
        let stereo = AVAudioFormat(standardFormatWithSampleRate: Self.sampleRate, channels: 2)
        engine.connect(room, to: limiter, format: stereo)
        engine.connect(limiter, to: engine.mainMixerNode, format: stereo)
    }

    // MARK: Session

    func start(alongsideOthers: Bool) throws {
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playback, mode: .default, options: alongsideOthers ? [.mixWithOthers] : [])
        try session.setActive(true)
        guard !engine.isRunning else { return }
        engine.prepare()
        try engine.start()
    }

    func halt() {
        removeAll()
        fading.flatMap(\.players).forEach(engine.detach)
        fading = []
        engine.pause()
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    /// Turning your head in AirPods keeps each sound fixed in the world. Degrees, clockwise.
    func face(yaw: Double) {
        room.listenerAngularOrientation = AVAudio3DAngularOrientation(yaw: Float(yaw), pitch: 0, roll: 0)
    }

    private var onHeadphones: Bool {
        let personal: [AVAudioSession.Port] = [.headphones, .bluetoothA2DP, .bluetoothLE, .bluetoothHFP, .usbAudio]
        return AVAudioSession.sharedInstance().currentRoute.outputs.contains { personal.contains($0.portType) }
    }
    private var algorithm: AVAudio3DMixingRenderingAlgorithm { onHeadphones ? .HRTFHQ : .equalPowerPanning }

    // MARK: Voices

    func add(_ sound: Sound, as key: UUID, fired: @escaping (Double?) -> Void) {
        let urls = sound.files.compactMap { Bundle.main.url(forResource: $0, withExtension: "mp3") }
        guard let first = urls.first else { return assertionFailure("No audio for \(sound.id)") }
        voices[key] = sound.kind == .bed
            ? BedVoice(sound, url: first, stage: self)
            : EventVoice(sound, urls: urls, stage: self, fired: fired)
    }

    func remove(_ key: UUID) { voices.removeValue(forKey: key)?.stop() }
    func removeAll() { voices.values.forEach { $0.stop() }; voices = [:] }

    func makePlayer() -> AVAudioPlayerNode {
        let player = AVAudioPlayerNode()
        engine.attach(player)
        engine.connect(player, to: room, format: Self.mono)
        player.renderingAlgorithm = algorithm
        player.volume = 0
        return player
    }

    /// One stroke of the singing bowl, close in front of you, to mark a change.
    func ring() {
        guard engine.isRunning, let url = Bundle.main.url(forResource: "bowl-1", withExtension: "mp3"),
              let file = try? AVAudioFile(forReading: url),
              let clip = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length)),
              (try? file.read(into: clip)) != nil, let source = clip.floatChannelData,
              let buffer = AVAudioPCMBuffer(pcmFormat: Self.mono, frameCapacity: clip.frameLength), let target = buffer.floatChannelData else { return }
        buffer.frameLength = clip.frameLength
        target[0].update(from: source[0], count: Int(clip.frameLength))
        let player = makePlayer()
        player.volume = 0.5
        player.reverbBlend = 0.25
        player.place(deg: 0, r: 0.15)
        player.scheduleBuffer(buffer, completionHandler: nil)
        player.play()
        DispatchQueue.main.asyncAfter(deadline: .now() + Double(clip.frameLength) / Self.sampleRate + 0.5) { [weak self] in self?.retire([player]) }
    }

    /// Players fade out over about a second before they are removed.
    func retire(_ players: [AVAudioPlayerNode]) { fading.append((players, 1)) }

    /// Advances fade-outs. Called on every tick.
    func tick() {
        for i in fading.indices {
            fading[i].level -= 0.05
            fading[i].players.forEach { $0.volume *= 0.82 }
        }
        for done in fading where done.level <= 0 {
            for player in done.players { player.stop(); engine.detach(player) }
        }
        fading.removeAll { $0.level <= 0 }
    }

    // MARK: Interruptions

    private func observe() {
        let center = NotificationCenter.default
        observers.append(center.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] note in
            guard let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
                  let type = AVAudioSession.InterruptionType(rawValue: raw) else { return }
            if type == .began { self?.onInterrupt(); return }
            let options = AVAudioSession.InterruptionOptions(rawValue: note.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0)
            if options.contains(.shouldResume) { self?.onResume() }
        })
        observers.append(center.addObserver(forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main) { [weak self] note in
            guard let self else { return }
            let raw = note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt ?? 0
            if AVAudioSession.RouteChangeReason(rawValue: raw) == .oldDeviceUnavailable { self.onUnplug() }
            self.voices.values.forEach { $0.use(self.algorithm) }
        })
        observers.append(center.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main) { [weak self] _ in
            guard let self else { return }
            self.connectOutput()
            self.onRebuild()
        })
    }
}
