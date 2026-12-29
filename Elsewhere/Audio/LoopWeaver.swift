import Foundation

/// Plans an endless stream from a finite recording without ever looping it.
///
/// Passages of random length are taken from random points and overlapped with
/// equal-power fades, so there is no seam and no pattern for the ear to learn.
struct LoopWeaver {
    struct Grain: Equatable {
        let index: Int
        /// First output frame of this passage.
        let start: Int
        /// First frame read from the recording.
        let source: Int
        let length: Int
        let fadeIn: Int
        let fadeOut: Int

        var end: Int { start + length }

        func gain(at frame: Int) -> Float {
            let i = frame - start
            if i < 0 || i >= length { return 0 }
            if i < fadeIn { return Float(sin(Double(i) / Double(fadeIn) * .pi / 2)) }
            let left = length - i
            if left <= fadeOut { return Float(cos(Double(fadeOut - left) / Double(fadeOut) * .pi / 2)) }
            return 1
        }
    }

    let sourceFrames: Int
    let sampleRate: Double
    private var random: () -> Double
    private var planned: [Grain] = []
    private var nextStart = 0
    private var nextIndex = 0
    private var fade = 0

    init(sourceFrames: Int, sampleRate: Double, random: @escaping () -> Double = { Double.random(in: 0..<1) }) {
        self.sourceFrames = max(1, sourceFrames)
        self.sampleRate = sampleRate
        self.random = random
    }

    /// Every passage that is audible somewhere in `range`. Ranges must move forward.
    mutating func grains(covering range: Range<Int>) -> [Grain] {
        planned.removeAll { $0.end <= range.lowerBound }
        while nextStart < range.upperBound { plan() }
        return planned.filter { $0.start < range.upperBound }
    }

    private mutating func plan() {
        let longest = 24 * sampleRate
        let length = Int(min(longest, Double(sourceFrames) * (0.45 + 0.3 * random())))
        // The fade out of one passage is exactly the fade in of the next.
        let previousFade = fade
        fade = max(1, Int(min(3.5 * sampleRate, Double(length) * 0.3)))
        let opening = min(Int(1.2 * sampleRate), length / 3)
        let grain = Grain(
            index: nextIndex,
            start: nextStart,
            source: Int(random() * Double(max(0, sourceFrames - length))),
            length: length,
            fadeIn: max(1, nextIndex == 0 ? opening : min(previousFade, length / 2)),
            fadeOut: fade
        )
        planned.append(grain)
        nextStart = grain.end - fade
        nextIndex += 1
    }
}

enum Varispeed {
    /// Plays samples back slightly faster or slower so a repeated clip never sounds identical.
    static func resample(_ input: UnsafeBufferPointer<Float>, rate: Double) -> [Float] {
        guard input.count > 1, rate > 0 else { return Array(input) }
        let count = Int(Double(input.count - 1) / rate)
        return (0..<count).map { i in
            let x = Double(i) * rate
            let k = Int(x)
            let f = Float(x - Double(k))
            return input[k] * (1 - f) + input[k + 1] * f
        }
    }
}

/// How distance changes a sound.
enum Distance {
    static func gain(_ r: Double) -> Double { 0.04 + 0.96 * pow(1 - min(1, max(0, r)), 1.5) }
    /// Air soaks up detail first, so far sounds are muffled (in dB for the 3D mixer's obstruction filter).
    static func muffle(_ r: Double) -> Double { -14 * min(1, max(0, r)) }
    /// A stereo bed wraps around you when close and narrows to a point far away.
    static func spread(_ r: Double) -> Double { 82 - 56 * min(1, max(0, r)) }
}

/// Smooth, never-repeating movement between -1 and 1.
func drift(_ t: Double, _ seed: Double) -> Double {
    (sin(t * 0.31 + seed) + sin(t * 0.73 + seed * 2.3) * 0.6 + sin(t * 1.37 + seed * 4.1) * 0.3) / 1.9
}
