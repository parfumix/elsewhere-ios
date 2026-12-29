import AVFoundation

/// A sound playing somewhere around the listener. Call from the main thread.
protocol Voice: AnyObject {
    func update(deg: Double, r: Double, gain: Double, pace: Double)
    func use(_ algorithm: AVAudio3DMixingRenderingAlgorithm)
    func stop()
}

extension AVAudioPlayerNode {
    func place(deg: Double, r: Double) {
        let a = deg * .pi / 180
        position = AVAudio3DPoint(x: Float(sin(a)), y: 0, z: Float(-cos(a)))
        obstruction = Float(Distance.muffle(r))
    }
}

/// A continuous sound, streamed from disk through `LoopWeaver`.
/// Each channel of a stereo recording gets its own position, which keeps its width in 3D.
final class BedVoice: Voice, @unchecked Sendable {
    private unowned let stage: AudioStage
    private let url: URL
    private let players: [AVAudioPlayerNode]
    private let queue = DispatchQueue(label: "elsewhere.bed", qos: .userInitiated)
    private var level: Double = 0

    // Everything below is touched only on `queue`.
    private var weaver: LoopWeaver?
    private var readers: [Int: AVAudioFile] = [:]
    private var position = 0
    private var waiting = 0
    private var alive = true
    private let chunk = 2 * Int(AudioStage.sampleRate)

    init(_ sound: Sound, url: URL, stage: AudioStage) {
        self.stage = stage
        self.url = url
        players = (0..<(sound.stereo ? 2 : 1)).map { _ in stage.makePlayer() }
        queue.async { [weak self] in self?.begin() }
    }

    private func begin() {
        guard let file = try? AVAudioFile(forReading: url) else { return }
        let margin = Int(0.3 * AudioStage.sampleRate)
        weaver = LoopWeaver(sourceFrames: max(1, Int(file.length) - margin), sampleRate: AudioStage.sampleRate)
        fill()
        DispatchQueue.main.async { [weak self] in
            guard let self, self.stage.isRunning else { return }
            // Same start time on both sides, so left and right stay locked together.
            let when = AVAudioTime(hostTime: mach_absolute_time() + AVAudioTime.hostTime(forSeconds: 0.12))
            self.players.forEach { $0.play(at: when) }
        }
    }

    private func fill() {
        while alive, waiting < 3, let buffers = render() {
            waiting += 1
            for (i, player) in players.enumerated() {
                guard i == 0 else { player.scheduleBuffer(buffers[i], completionHandler: nil); continue }
                player.scheduleBuffer(buffers[i]) { [weak self] in
                    guard let self else { return }
                    self.queue.async { self.waiting -= 1; self.fill() }
                }
            }
        }
    }

    private func render() -> [AVAudioPCMBuffer]? {
        guard var plan = weaver else { return nil }
        let range = position..<(position + chunk)
        let grains = plan.grains(covering: range)
        weaver = plan

        var out: [AVAudioPCMBuffer] = []
        for _ in players {
            guard let buffer = AVAudioPCMBuffer(pcmFormat: AudioStage.mono, frameCapacity: AVAudioFrameCount(chunk)),
                  let data = buffer.floatChannelData else { return nil }
            buffer.frameLength = AVAudioFrameCount(chunk)
            data[0].update(repeating: 0, count: chunk)
            out.append(buffer)
        }

        for grain in grains {
            // One reader per passage, reading straight through: seeking mid-passage could click.
            if readers[grain.index] == nil {
                guard let file = try? AVAudioFile(forReading: url) else { continue }
                file.framePosition = AVAudioFramePosition(grain.source)
                readers[grain.index] = file
            }
            guard let file = readers[grain.index] else { continue }
            let from = max(grain.start, range.lowerBound), to = min(grain.end, range.upperBound)
            guard to > from,
                  let part = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(to - from)),
                  (try? file.read(into: part, frameCount: AVAudioFrameCount(to - from))) != nil,
                  let source = part.floatChannelData else { continue }
            let channels = Int(part.format.channelCount)
            for (c, buffer) in out.enumerated() {
                guard let target = buffer.floatChannelData else { continue }
                let input = source[min(c, channels - 1)], output = target[0] + (from - range.lowerBound)
                for i in 0..<Int(part.frameLength) { output[i] += input[i] * grain.gain(at: from + i) }
            }
        }
        for grain in grains where grain.end <= range.upperBound { readers[grain.index] = nil }
        position = range.upperBound
        return out
    }

    func update(deg: Double, r: Double, gain: Double, pace: Double) {
        level += (Distance.gain(r) * gain - level) * 0.18
        let spread = Distance.spread(r)
        for (i, player) in players.enumerated() {
            player.volume = Float(level)
            player.reverbBlend = Float(0.04 + r * 0.26)
            player.place(deg: players.count == 1 ? deg : deg + (i == 0 ? -spread : spread), r: r)
        }
    }

    func use(_ algorithm: AVAudio3DMixingRenderingAlgorithm) { players.forEach { $0.renderingAlgorithm = algorithm } }

    func stop() {
        queue.async { self.alive = false; self.readers = [:] }
        stage.retire(players)
    }
}

/// A sound that happens now and then: thunder, an owl, the tick of a clock.
final class EventVoice: Voice, @unchecked Sendable {
    private unowned let stage: AudioStage
    private let sound: Sound
    private let players: [AVAudioPlayerNode]
    private var clips: [AVAudioPCMBuffer] = []
    private var turn = 0
    private var last = -1
    private var due: Double
    /// Called as the event begins, with its brightness if it is lightning.
    private let fired: (Double?) -> Void

    init(_ sound: Sound, urls: [URL], stage: AudioStage, fired: @escaping (Double?) -> Void) {
        self.sound = sound
        self.stage = stage
        self.fired = fired
        players = (0..<4).map { _ in stage.makePlayer() }
        due = AudioStage.now + (sound.isSteady ? 0.5 : Double.random(in: 1.2...5))
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let loaded = urls.compactMap { url -> AVAudioPCMBuffer? in
                guard let file = try? AVAudioFile(forReading: url),
                      let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length)),
                      (try? file.read(into: buffer)) != nil else { return nil }
                return buffer
            }
            DispatchQueue.main.async { [weak self] in self?.clips = loaded }
        }
    }

    /// Brings the next event forward after the person changes how often it should happen.
    func hurry() { due = min(due, AudioStage.now + Double.random(in: 3...9)) }

    func update(deg: Double, r: Double, gain: Double, pace: Double) {
        let now = AudioStage.now
        guard !clips.isEmpty, stage.isRunning, now >= due - 0.15 else { return }

        var pick = Int.random(in: 0..<clips.count)
        if clips.count > 1, pick == last { pick = (pick + 1) % clips.count }
        last = pick

        let loose = sound.isSteady ? 0.0 : 1.0
        let bearing = deg + Double.random(in: -22...22) * loose
        let away = min(1, max(0, r + Double.random(in: -0.1...0.12) * loose))
        let lightning = sound.fx == .lightning
        // Light first, then sound: the further the strike, the longer the wait.
        let start = max(now + 0.02, due) + (lightning ? 0.25 + away * 2.6 : 0)

        guard let buffer = varied(clips[pick], rate: sound.isSteady ? 1 : Double.random(in: 0.94...1.05)) else { return }
        let player = players[turn % players.count]
        turn += 1
        player.stop()
        player.volume = Float(Distance.gain(away) * gain)
        player.reverbBlend = Float(0.1 + away * 0.45)
        player.place(deg: bearing, r: away)
        player.scheduleBuffer(buffer, completionHandler: nil)
        player.play(at: AVAudioTime(hostTime: AVAudioTime.hostTime(forSeconds: start)))
        fired(lightning ? 1 - away * 0.6 : nil)

        due = sound.isSteady ? due + sound.every[0] : now + Double.random(in: sound.every[0]...sound.every[1]) * pace
        if due < now { due = now + sound.every[0] }
    }

    private func varied(_ clip: AVAudioPCMBuffer, rate: Double) -> AVAudioPCMBuffer? {
        guard let source = clip.floatChannelData else { return nil }
        let samples = Varispeed.resample(UnsafeBufferPointer(start: source[0], count: Int(clip.frameLength)), rate: rate)
        guard let buffer = AVAudioPCMBuffer(pcmFormat: AudioStage.mono, frameCapacity: AVAudioFrameCount(samples.count)),
              let target = buffer.floatChannelData else { return nil }
        buffer.frameLength = AVAudioFrameCount(samples.count)
        for i in samples.indices { target[0][i] = samples[i] }
        return buffer
    }

    func use(_ algorithm: AVAudio3DMixingRenderingAlgorithm) { players.forEach { $0.renderingAlgorithm = algorithm } }
    func stop() { stage.retire(players) }
}
