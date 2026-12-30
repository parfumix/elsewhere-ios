import Foundation
import MediaPlayer
import Observation
import UIKit

/// Everything on the stage and everything that moves it.
@MainActor
@Observable
final class Field {
    struct Item: Identifiable, Equatable {
        let id = UUID()
        let sound: Sound
        var deg: Double
        var r: Double
        var often = 0.5
        var wander = false
        /// Where it is drawn and heard: `r`, plus the drift outwards as the timer ends.
        var shown: Double
        /// Set while a finger holds it; may pass 1 when dragged off the stage.
        var held: Double?
        /// Counts events, so the view can ripple each time one fires.
        var pings = 0
        let seed = Double.random(in: 0..<40)

        var spot: Spot { Spot(id: sound.id, deg: deg.rounded(), r: r, often: often, wander: wander) }
    }
    struct Saved: Codable { var place: String; var wild: Double; var mix: [Spot]; var mine: [Place] }

    static let limit = 9
    static let removeAt = 1.25

    private(set) var place: Place
    private(set) var mine: [Place] = []
    private(set) var items: [Item] = []
    private(set) var playing = false
    private(set) var gust = 0.0
    private(set) var yaw = 0.0
    private(set) var endsAt: Date?
    private(set) var timerMinutes = 0
    private(set) var struck = Date.distantPast
    private(set) var strikeStrength = 0.0
    private(set) var problem: String?
    /// A passing remark about the place just made.
    private(set) var notice: String?
    /// Set while sleep mode is on.
    private(set) var night: Night?
    private(set) var phase = Night.Phase.falling
    /// Whether a system alarm stands behind tonight's wake time. Nil until iOS has answered.
    private(set) var backup: Bool?
    /// Set while focus or zen mode is on.
    private(set) var session: Session?
    var wild = 0.5

    var headTracking = UserDefaults.standard.bool(forKey: "headTracking") {
        didSet {
            UserDefaults.standard.set(headTracking, forKey: "headTracking")
            if headTracking, playing { head.start() } else { head.stop() }
        }
    }
    var alongsideOthers = UserDefaults.standard.bool(forKey: "alongsideOthers") {
        didSet {
            UserDefaults.standard.set(alongsideOthers, forKey: "alongsideOthers")
            if playing { startEngine() }
        }
    }

    @ObservationIgnored private let audio = AudioStage()
    @ObservationIgnored private let head = HeadTracker()
    @ObservationIgnored private var clock: Timer?
    @ObservationIgnored private var volume = 0.0
    @ObservationIgnored private let loudness = 2.0
    /// How long the closing stretch lasts, in seconds.
    @ObservationIgnored private var fade = 0.0
    @ObservationIgnored private var retryAt = Date.distantPast
    @ObservationIgnored private var sessionPhase: Session.Phase?
    /// How far a break has carried the sounds off, 0...1.
    @ObservationIgnored private var resting = 0.0
    /// How far a breath draws the sounds in.
    @ObservationIgnored private var drawn = 0.0

    var places: [Place] { Catalog.shared.places + mine }
    var headTrackingAvailable: Bool { head.isAvailable }

    init() {
        let catalog = Catalog.shared
        let saved = Self.saved
        let own = saved?.mine ?? []
        mine = own
        if let saved, let last = (catalog.places + own).first(where: { $0.id == saved.place }) {
            place = last
            wild = saved.wild
            items = saved.mix.compactMap(Self.item)
        } else {
            place = catalog.places[0]
            wild = catalog.places[0].wild
            items = catalog.places[0].mix.compactMap(Self.item)
        }
        audio.onInterrupt = { [weak self] in MainActor.assumeIsolated { self?.interrupted() } }
        audio.onUnplug = { [weak self] in MainActor.assumeIsolated { self?.unplugged() } }
        audio.onResume = { [weak self] in MainActor.assumeIsolated { self?.resumed() } }
        audio.onRebuild = { [weak self] in MainActor.assumeIsolated { self?.rebuild() } }
        connectRemote()
        let timer = Timer(timeInterval: 0.05, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        RunLoop.main.add(timer, forMode: .common)
        clock = timer
        reopenNight()
    }

    private static func item(_ spot: Spot) -> Item? {
        guard let sound = Catalog.shared.sound(spot.id) else { return nil }
        return Item(sound: sound, deg: spot.deg, r: spot.r, often: spot.often ?? 0.5, wander: spot.wander ?? false, shown: spot.r)
    }

    // MARK: Places

    func go(to next: Place) {
        items.forEach { audio.remove($0.id) }
        notice = nil
        place = next
        wild = next.wild
        items = next.mix.compactMap(Self.item)
        if playing { items.forEach(speak) }
        if !items.isEmpty { play() }
        save()
        describe()
    }

    func step(_ by: Int) {
        guard night == nil || phase == .falling else { return }
        let playable = places.filter { !$0.mix.isEmpty }
        guard !playable.isEmpty else { return }
        let here = playable.firstIndex { $0.id == place.id } ?? 0
        go(to: playable[(here + by + playable.count) % playable.count])
    }

    func savePlace(named name: String) {
        guard !items.isEmpty else { return }
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        var copy = place
        copy.id = UUID().uuidString
        copy.name = clean.isEmpty ? String(localized: "My place \(mine.count + 1)") : clean
        copy.line = String(localized: "Your place.")
        copy.wild = wild
        copy.mix = items.map(\.spot)
        mine.append(copy)
        place = copy
        save()
        describe()
    }

    /// Keeps a place made from a description, and goes there.
    func welcome(_ made: PlaceMaker.Made) {
        mine.append(made.place)
        go(to: made.place)
        guard let missing = made.missing, !missing.isEmpty else { return }
        notice = missing
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(12))
            if self?.notice == missing { self?.notice = nil }
        }
    }

    func deletePlace(_ gone: Place) {
        mine.removeAll { $0.id == gone.id }
        if place.id == gone.id { place = Catalog.shared.places[0] }
        save()
    }

    // MARK: Sounds

    func toggle(_ sound: Sound) {
        if let item = items.first(where: { $0.sound.id == sound.id }) { return remove(item.id) }
        guard items.count < Self.limit else { return }
        let item = Item(sound: sound, deg: widestGap(), r: 0.55, shown: 0.55)
        items.append(item)
        if playing { speak(item) } else { play() }
        save()
    }

    /// The middle of the emptiest stretch around you.
    private func widestGap() -> Double {
        let angles = items.map { HeadTracker.wrap($0.deg) + 180 }.sorted()
        guard let first = angles.first else { return 0 }
        var best = (gap: -1.0, middle: 0.0)
        for (i, a) in angles.enumerated() {
            let next = i + 1 < angles.count ? angles[i + 1] : first + 360
            if next - a > best.gap { best = (next - a, a + (next - a) / 2 - 180) }
        }
        return best.middle
    }

    func remove(_ id: UUID) {
        audio.remove(id)
        items.removeAll { $0.id == id }
        save()
    }

    func item(_ id: UUID) -> Item? { items.first { $0.id == id } }

    private func edit(_ id: UUID, _ change: (inout Item) -> Void) {
        guard let i = items.firstIndex(where: { $0.id == id }) else { return }
        change(&items[i])
    }

    func drag(_ id: UUID, deg: Double, distance: Double) {
        edit(id) { $0.deg = deg; $0.r = min(1, distance); $0.held = distance; $0.wander = false }
    }

    func drop(_ id: UUID) {
        if let held = item(id)?.held, held > Self.removeAt { return remove(id) }
        edit(id) { $0.held = nil }
        save()
    }

    func nudge(_ id: UUID, closer: Bool) {
        edit(id) { $0.r = min(1, max(0, $0.r + (closer ? -0.1 : 0.1))) }
        save()
    }

    func setOften(_ id: UUID, _ value: Double) {
        edit(id) { $0.often = value }
        (audio.voices[id] as? EventVoice)?.hurry()
        save()
    }

    func setWander(_ id: UUID, _ on: Bool) {
        edit(id) { $0.wander = on }
        save()
    }

    // MARK: Playing

    func togglePlay() { playing && !hushed ? pause() : play() }

    func play() {
        if hushed { return playAgain() }
        guard !playing, !items.isEmpty else { return }
        playing = true
        let wasRunning = audio.isRunning
        guard startEngine() else { return }
        // After a call or a change of output the old players are dead, so start fresh.
        if !wasRunning { audio.removeAll() }
        items.forEach { if audio.voices[$0.id] == nil { speak($0) } }
        if headTracking { head.start() }
        session?.resume(at: .now)
        describe()
    }

    func pause() {
        guard playing else { return }
        // At night this only cuts the sound short, so the morning still comes.
        if night != nil {
            if phase == .waking { return endNight() }
            night?.hush(at: .now)
            return advanceNight()
        }
        session?.pause(at: .now)
        stopPlaying()
    }

    private func stopPlaying() {
        playing = false
        setEnd(nil)
        head.stop()
        describe()
    }

    @discardableResult private func startEngine() -> Bool {
        do {
            try audio.start(alongsideOthers: alongsideOthers)
            problem = nil
            return true
        } catch {
            playing = false
            problem = String(localized: "Sound couldn’t start. Close other audio apps and try again.")
            return false
        }
    }

    private func rebuild() {
        audio.removeAll()
        guard playing, startEngine(), !hushed else { return }
        items.forEach(speak)
    }

    /// A call or another app took over the sound.
    private func interrupted() {
        if night == nil { pause() }
    }

    private func resumed() {
        guard let night else { return play() }
        // The backup alarm has rung, so the night is done.
        if let alarmAt = night.alarmAt, alarmAt <= .now { return endNight() }
        if playing { rebuild() }
    }

    /// Headphones that run flat at dawn must not cancel the morning.
    private func unplugged() {
        if night == nil || phase != .waking { pause() }
    }

    private func speak(_ item: Item) {
        let id = item.id, steady = item.sound.isSteady
        audio.add(item.sound, as: id) { [weak self] strike in
            MainActor.assumeIsolated {
                if let strike { self?.struck = .now; self?.strikeStrength = strike }
                if !steady { self?.edit(id) { $0.pings += 1 } }
            }
        }
    }

    // MARK: Sleep timer

    func sleep(in minutes: Int) {
        setEnd(minutes > 0 ? .now.addingTimeInterval(Double(minutes) * 60) : nil, minutes: minutes)
        if minutes > 0 { play() }
    }

    private func setEnd(_ end: Date?, minutes: Int = 0) {
        endsAt = end
        timerMinutes = minutes
        fade = end.map { min(600, max(1, $0.timeIntervalSinceNow) * 0.35) } ?? 0
    }

    /// 0 until the closing stretch, then up to 1 as everything leaves for the horizon.
    /// In the morning it runs the other way.
    private var leaving: Double {
        if let night, phase == .waking { return 1 - night.risen(at: .now) }
        guard let endsAt else { return resting }
        return min(1, max(0, 1 - endsAt.timeIntervalSinceNow / fade))
    }

    // MARK: Sleep mode

    /// Silent, but holding on until the morning (or until sleep mode is closed).
    private var hushed: Bool { night != nil && phase == .quiet }

    func startNight(minutes: Int, wakeAt: Date?, wakePlace: String) {
        session = nil
        play()
        guard playing else { return }
        // The morning borrows the stage, so keep tonight's mix to come back to.
        save()
        let night = Night(minutes: minutes, wakeAt: wakeAt, wakePlace: wakePlace)
        self.night = night
        phase = .falling
        backup = nil
        setEnd(night.soundEndsAt, minutes: minutes)
        keepNight()
        guard let alarmAt = night.alarmAt else { return }
        Task {
            let isSet = await WakeAlarm.set(for: alarmAt)
            // Sleep mode may have been closed while iOS was asking for permission.
            if self.night?.alarmAt == alarmAt { backup = isSet } else if self.night == nil { WakeAlarm.cancel() }
        }
    }

    /// For waking in the small hours: the same sounds, for the same time.
    func playAgain() {
        guard hushed else { return }
        night?.restart(at: .now)
        phase = .falling
        setEnd(night?.soundEndsAt, minutes: night?.minutes ?? 0)
        keepNight()
        playing = false
        play()
    }

    /// Closes sleep mode and cancels the alarm. Bedtime sounds that are still playing carry on.
    func endNight() {
        guard night != nil else { return }
        let last = phase
        night = nil
        phase = .falling
        backup = nil
        keepNight()
        WakeAlarm.cancel()
        guard last != .falling else { return }
        audio.removeAll()
        stopPlaying()
        if last != .quiet { restoreBedtime() }
    }

    /// The app is on screen again: close a finished night, or pick up sound that was cut off.
    func returned() {
        guard let night else { return }
        if night.wakeAt == nil, !playing { return endNight() }
        if !audio.isRunning { resumed() }
    }

    private func advanceNight() {
        guard let night else { return }
        let next = night.phase(at: .now)
        // Something else had the sound when the morning began; keep trying until the alarm takes over.
        if next == .waking, phase == .waking, !audio.isRunning, retryAt <= .now, let alarmAt = night.alarmAt, alarmAt > .now {
            return rise()
        }
        guard next != phase else { return }
        phase = next
        switch next {
        case .falling: break
        case .quiet: hush()
        case .waking: rise()
        case .over: endNight()
        }
    }

    private func hush() {
        audio.removeAll()
        if night?.wakeAt == nil { return stopPlaying() }
        // The engine keeps running in silence: iOS would suspend the app otherwise.
        setEnd(nil)
        head.stop()
        describe()
    }

    private func rise() {
        guard let night else { return }
        retryAt = .now.addingTimeInterval(5)
        setEnd(nil)
        audio.removeAll()
        if place.id != night.wakePlace, let morning = places.first(where: { $0.id == night.wakePlace && !$0.mix.isEmpty }) {
            place = morning
            wild = morning.wild
            items = morning.mix.compactMap(Self.item)
        }
        playing = true
        guard startEngine() else { return }
        items.forEach(speak)
        describe()
    }

    /// The morning borrows the stage; the mix you fell asleep to comes back afterwards.
    private func restoreBedtime() {
        guard let saved = Self.saved, let last = places.first(where: { $0.id == saved.place }) else { return }
        place = last
        wild = saved.wild
        items = saved.mix.compactMap(Self.item)
        describe()
    }

    private func keepNight() {
        UserDefaults.standard.set(night.flatMap { try? JSONEncoder().encode($0) }, forKey: "night")
    }

    /// If iOS closed the app overnight, opening it picks the night up where it should be.
    private func reopenNight() {
        guard var last = UserDefaults.standard.data(forKey: "night").flatMap({ try? JSONDecoder().decode(Night.self, from: $0) }) else { return }
        last.hush(at: .now)
        guard let alarmAt = last.alarmAt, alarmAt > .now else {
            keepNight()
            return WakeAlarm.cancel()
        }
        night = last
        backup = WakeAlarm.isSet
        playing = true
        phase = .quiet
        startEngine()
        playing = true
        advanceNight()
        describe()
    }

    // MARK: Focus and zen

    func startSession(_ kind: Session.Kind) {
        setEnd(nil)
        play()
        guard playing else { return }
        session = Session(kind)
        sessionPhase = nil
    }

    func skipPhase() {
        session?.skip(at: .now)
        if !playing { play() }
    }

    /// Back to the stage. The sounds carry on, unless they were paused.
    func endSession() { session = nil }

    private func advanceSession() {
        let step = session?.step(at: .now)
        let isAway = switch step?.phase { case .rest, .done: true; default: false }
        // About eight seconds to drift off for a break, and to come back.
        resting = min(1, max(0, resting + (isAway ? 0.006 : -0.006)))

        let full = step?.phase == .done ? 0 : session?.breath?.moment(at: session?.elapsed(at: .now) ?? 0).full ?? 0
        drawn += (full * 0.3 - drawn) * 0.12

        guard playing, let session, let step else { return }
        if step.phase != sessionPhase {
            // Wait for the sound to come up, so the first stroke is heard.
            guard sessionPhase != nil || volume > loudness * 0.5 else { return }
            let begins = sessionPhase == nil
            sessionPhase = step.phase
            if !begins || session.isZen { audio.ring() }
            describe()
        }
        // Let the last stroke die away before the silence.
        if step.phase == .done, case .zen(let minutes, _) = session.kind, session.elapsed(at: .now) > Double(minutes) * 60 + 14 {
            self.session = nil
            // Voices go first, or they would hurry back from the horizon as the sound fades.
            audio.removeAll()
            stopPlaying()
        }
    }

    // MARK: The living part

    private func tick() {
        let t = ProcessInfo.processInfo.systemUptime
        gust = drift(t * (0.6 + wild), 3)

        advanceNight()
        advanceSession()

        let target = playing && !hushed ? loudness : 0
        volume += (target - volume) * (playing ? 0.06 : 0.12)
        if playing || volume > 0.005 { audio.volume = volume }
        if !playing, volume <= 0.005, audio.isRunning || !audio.voices.isEmpty { audio.halt() }
        audio.tick()

        if hushed { return }
        if night == nil, let endsAt, endsAt <= .now { return pause() }
        let gone = leaving

        for i in items.indices {
            if items[i].wander, items[i].held == nil { items[i].deg = HeadTracker.wrap(items[i].deg + 0.27) }
            let near = items[i].r * (1 - drawn)
            let shown = near + (1 - near) * gone
            if shown != items[i].shown { items[i].shown = shown }
            guard playing, let voice = audio.voices[items[i].id] else { continue }

            let item = items[i], sound = item.sound
            // One gust moves the wind, the trees, the rain and the chimes together.
            let db = gust * sound.gust * (1.5 + wild * 7) + (wild - 0.5) * sound.gust * 5 + drift(t * 0.4, item.seed) * 1.4
            let storm = sound.fx == .lightning ? 1.7 - wild * 1.3 : 1
            let out = gone > 0.7 ? (1 - gone) / 0.3 : 1
            voice.update(deg: item.deg + drift(t * 0.2, item.seed) * 5, r: shown,
                         gain: pow(10, db / 20) * out, pace: pow(2, (0.5 - item.often) * 3) * storm)
        }

        if playing, headTracking {
            audio.face(yaw: head.yaw)
            if abs(yaw - head.yaw) > 0.5 { yaw = head.yaw }
        } else if yaw != 0 {
            yaw = 0
            audio.face(yaw: 0)
        }
    }

    // MARK: Keeping things

    private static var saved: Saved? {
        UserDefaults.standard.data(forKey: "state").flatMap { try? JSONDecoder().decode(Saved.self, from: $0) }
    }

    func save() {
        guard night == nil || phase == .falling else { return }
        let state = Saved(place: place.id, wild: wild, mix: items.map(\.spot), mine: mine)
        UserDefaults.standard.set(try? JSONEncoder().encode(state), forKey: "state")
    }

    private func describe() {
        let wakes = hushed ? night?.wakeAt.map { String(localized: "Wakes you at \($0.formatted(date: .omitted, time: .shortened))") } : nil
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: wakes == nil ? place.name : String(localized: "Quiet"),
            MPMediaItemPropertyArtist: wakes ?? items.map(\.sound.name).joined(separator: ", "),
            MPNowPlayingInfoPropertyIsLiveStream: true,
            MPNowPlayingInfoPropertyPlaybackRate: playing ? 1.0 : 0.0,
        ]
        if let cover = UIImage(named: "Cover") {
            info[MPMediaItemPropertyArtwork] = MPMediaItemArtwork(boundsSize: cover.size) { _ in cover }
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
        MPNowPlayingInfoCenter.default().playbackState = playing ? .playing : .paused
    }

    private func connectRemote() {
        let remote = MPRemoteCommandCenter.shared()
        func on(_ command: MPRemoteCommand, _ action: @escaping @MainActor (Field) -> Void) {
            command.addTarget { [weak self] _ in
                Task { @MainActor in if let self { action(self) } }
                return .success
            }
        }
        on(remote.playCommand) { $0.play() }
        on(remote.pauseCommand) { $0.pause() }
        on(remote.togglePlayPauseCommand) { $0.togglePlay() }
        on(remote.nextTrackCommand) { $0.step(1) }
        on(remote.previousTrackCommand) { $0.step(-1) }
    }
}
