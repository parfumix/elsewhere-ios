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

    var places: [Place] { Catalog.shared.places + mine }
    var headTrackingAvailable: Bool { head.isAvailable }

    init() {
        let catalog = Catalog.shared
        let saved = UserDefaults.standard.data(forKey: "state").flatMap { try? JSONDecoder().decode(Saved.self, from: $0) }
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
        audio.onPause = { [weak self] in MainActor.assumeIsolated { self?.pause() } }
        audio.onResume = { [weak self] in MainActor.assumeIsolated { self?.play() } }
        audio.onRebuild = { [weak self] in MainActor.assumeIsolated { self?.rebuild() } }
        connectRemote()
        let timer = Timer(timeInterval: 0.05, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        RunLoop.main.add(timer, forMode: .common)
        clock = timer
    }

    private static func item(_ spot: Spot) -> Item? {
        guard let sound = Catalog.shared.sound(spot.id) else { return nil }
        return Item(sound: sound, deg: spot.deg, r: spot.r, often: spot.often ?? 0.5, wander: spot.wander ?? false, shown: spot.r)
    }

    // MARK: Places

    func go(to next: Place) {
        items.forEach { audio.remove($0.id) }
        place = next
        wild = next.wild
        items = next.mix.compactMap(Self.item)
        if playing { items.forEach(speak) }
        if !items.isEmpty { play() }
        save()
        describe()
    }

    func step(_ by: Int) {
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
        copy.name = clean.isEmpty ? "My place \(mine.count + 1)" : clean
        copy.line = "Your place."
        copy.wild = wild
        copy.mix = items.map(\.spot)
        mine.append(copy)
        place = copy
        save()
        describe()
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

    func togglePlay() { playing ? pause() : play() }

    func play() {
        guard !playing, !items.isEmpty else { return }
        playing = true
        let wasRunning = audio.isRunning
        guard startEngine() else { return }
        // After a call or a change of output the old players are dead, so start fresh.
        if !wasRunning { audio.removeAll() }
        items.forEach { if audio.voices[$0.id] == nil { speak($0) } }
        if headTracking { head.start() }
        describe()
    }

    func pause() {
        guard playing else { return }
        playing = false
        endsAt = nil
        timerMinutes = 0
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
            problem = "Sound couldn’t start. Close other audio apps and try again."
            return false
        }
    }

    private func rebuild() {
        audio.removeAll()
        guard playing, startEngine() else { return }
        items.forEach(speak)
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
        timerMinutes = minutes
        endsAt = minutes > 0 ? .now.addingTimeInterval(Double(minutes) * 60) : nil
        if minutes > 0 { play() }
    }

    /// 0 until the closing stretch, then up to 1 as everything leaves for the horizon.
    private var leaving: Double {
        guard let endsAt else { return 0 }
        let fade = min(600, Double(timerMinutes) * 60 * 0.35)
        return min(1, max(0, 1 - endsAt.timeIntervalSinceNow / fade))
    }

    // MARK: The living part

    private func tick() {
        let t = ProcessInfo.processInfo.systemUptime
        gust = drift(t * (0.6 + wild), 3)

        let target = playing ? loudness : 0
        volume += (target - volume) * (playing ? 0.06 : 0.12)
        if playing || volume > 0.005 { audio.volume = volume }
        if !playing, volume <= 0.005, audio.isRunning || !audio.voices.isEmpty { audio.halt() }
        audio.tick()

        if let endsAt, endsAt <= .now { return pause() }
        let gone = leaving

        for i in items.indices {
            if items[i].wander, items[i].held == nil { items[i].deg = HeadTracker.wrap(items[i].deg + 0.27) }
            let shown = items[i].r + (1 - items[i].r) * gone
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

    func save() {
        let state = Saved(place: place.id, wild: wild, mix: items.map(\.spot), mine: mine)
        UserDefaults.standard.set(try? JSONEncoder().encode(state), forKey: "state")
    }

    private func describe() {
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: place.name,
            MPMediaItemPropertyArtist: items.map(\.sound.name).joined(separator: ", "),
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
