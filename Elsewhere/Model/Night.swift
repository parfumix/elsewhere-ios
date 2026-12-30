import Foundation

/// One night: the sounds drift away, silence holds, then a morning place drifts in.
/// Only arithmetic on dates, so it can be checked without a phone.
struct Night: Codable, Equatable {
    enum Phase { case falling, quiet, waking, over }

    /// "All night": until the morning begins, or eight hours if there is no wake time.
    static let allNight = 480
    /// How long the morning keeps playing if nobody stops it.
    static let linger = 1800.0
    /// The backup alarm rings this long after the wake time.
    static let grace = 120.0

    let minutes: Int
    let wakeAt: Date?
    let wakePlace: String
    /// When the morning starts to drift in: ten minutes early, or less for a short nap.
    let riseAt: Date?
    private(set) var soundEndsAt: Date

    var alarmAt: Date? { wakeAt?.addingTimeInterval(Self.grace) }

    init(minutes: Int, wakeAt: Date?, wakePlace: String, now: Date = .now) {
        self.minutes = minutes
        self.wakeAt = wakeAt
        self.wakePlace = wakePlace
        riseAt = wakeAt.map { $0.addingTimeInterval(-min(600, max(0, $0.timeIntervalSince(now)) * 0.35)) }
        soundEndsAt = now
        restart(at: now)
    }

    /// Plays the bedtime sounds again, for as long as was first asked.
    mutating func restart(at now: Date) {
        let asked = now.addingTimeInterval(Double(minutes) * 60)
        guard let riseAt else { soundEndsAt = asked; return }
        soundEndsAt = minutes == Self.allNight ? riseAt : min(asked, riseAt)
    }

    /// Cuts the bedtime sounds short. The morning still comes.
    mutating func hush(at now: Date) { soundEndsAt = min(soundEndsAt, now) }

    func phase(at now: Date) -> Phase {
        if let wakeAt, let riseAt {
            if now >= wakeAt.addingTimeInterval(Self.linger) { return .over }
            if now >= riseAt { return .waking }
        }
        return now < soundEndsAt ? .falling : .quiet
    }

    /// 0 as the morning begins, 1 from the wake time on.
    func risen(at now: Date) -> Double {
        guard let wakeAt, let riseAt else { return 0 }
        let length = wakeAt.timeIntervalSince(riseAt)
        guard length > 0 else { return now >= wakeAt ? 1 : 0 }
        return min(1, max(0, now.timeIntervalSince(riseAt) / length))
    }

    /// The next time the clock shows this many minutes past midnight.
    static func next(minuteOfDay: Int, after now: Date = .now, calendar: Calendar = .current) -> Date? {
        calendar.nextDate(after: now, matching: DateComponents(hour: minuteOfDay / 60, minute: minuteOfDay % 60, second: 0),
                          matchingPolicy: .nextTime)
    }
}
