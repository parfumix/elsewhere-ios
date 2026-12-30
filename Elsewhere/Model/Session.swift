import Foundation

/// Focused work with breaks, or a sitting with guided breathing.
/// Only arithmetic on dates, so it can be checked without a phone.
struct Session: Equatable {
    enum Kind: Equatable {
        /// Minutes of work and rest. No minutes means open-ended work without breaks.
        case focus(work: Int, rest: Int)
        case zen(minutes: Int, breath: Breath)
    }
    enum Phase: Equatable { case active(round: Int), rest(round: Int), done }
    struct Step: Equatable {
        let phase: Phase
        /// Seconds left in this phase, and how long it is in all. Nil when open-ended.
        let left: Double?
        let length: Double?
    }

    let kind: Kind
    private var startedAt: Date
    private(set) var pausedAt: Date?

    init(_ kind: Kind, now: Date = .now) {
        self.kind = kind
        startedAt = now
    }

    var isZen: Bool { if case .zen = kind { true } else { false } }
    var breath: Breath? { if case .zen(_, let breath) = kind { breath } else { nil } }

    func elapsed(at now: Date) -> Double { max(0, (pausedAt ?? now).timeIntervalSince(startedAt)) }

    func step(at now: Date) -> Step {
        let t = elapsed(at: now)
        switch kind {
        case .zen(let minutes, _):
            let length = Double(minutes) * 60
            return t < length ? Step(phase: .active(round: 1), left: length - t, length: length) : Step(phase: .done, left: 0, length: length)
        case .focus(let work, let rest):
            guard work > 0 else { return Step(phase: .active(round: 1), left: nil, length: nil) }
            let working = Double(work) * 60, resting = Double(rest) * 60, cycle = working + resting
            let round = Int(t / cycle), into = t - Double(round) * cycle
            return into < working
                ? Step(phase: .active(round: round + 1), left: working - into, length: working)
                : Step(phase: .rest(round: round + 1), left: cycle - into, length: resting)
        }
    }

    mutating func pause(at now: Date) { if pausedAt == nil { pausedAt = now } }

    mutating func resume(at now: Date) {
        guard let pausedAt else { return }
        startedAt = startedAt.addingTimeInterval(now.timeIntervalSince(pausedAt))
        self.pausedAt = nil
    }

    /// Goes straight to the next break, or back to work.
    mutating func skip(at now: Date) {
        guard let left = step(at: now).left else { return }
        startedAt = startedAt.addingTimeInterval(-left)
    }
}

/// Seconds to breathe in, hold, breathe out and hold again.
struct Breath: Equatable, Identifiable {
    enum Cue {
        case inward, hold, out

        var text: String {
            switch self {
            case .inward: String(localized: "Breathe in")
            case .hold: String(localized: "Hold")
            case .out: String(localized: "Breathe out")
            }
        }
    }

    let id: String
    let name: String
    let counts: [Double]

    static let all = [
        Breath(id: "calm", name: String(localized: "Calm 4-6"), counts: [4, 0, 6, 0]),
        Breath(id: "box", name: String(localized: "Box 4-4-4-4"), counts: [4, 4, 4, 4]),
        Breath(id: "478", name: "4-7-8", counts: [4, 7, 8, 0]),
    ]

    /// How full the lungs are, 0...1, and what to do now.
    func moment(at t: Double) -> (full: Double, cue: Cue) {
        var into = max(0, t).truncatingRemainder(dividingBy: counts.reduce(0, +))
        func eased(_ x: Double) -> Double { (1 - cos(x * .pi)) / 2 }
        if into < counts[0] { return (eased(into / counts[0]), .inward) }
        into -= counts[0]
        if into < counts[1] { return (1, .hold) }
        into -= counts[1]
        if into < counts[2] { return (1 - eased(into / counts[2]), .out) }
        return (0, .hold)
    }
}
