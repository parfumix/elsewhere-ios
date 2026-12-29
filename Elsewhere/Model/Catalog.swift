import Foundation

/// One entry in the sound library. Beds play continuously; events fire now and then.
struct Sound: Codable, Identifiable, Hashable {
    enum Kind: String, Codable { case bed, event }
    enum Effect: String, Codable { case rain, lightning, waves, bubbles, fire, fireflies, train }

    let id: String
    let name: String
    let group: String
    let kind: Kind
    let stereo: Bool
    let clips: Int
    let symbol: String
    /// How strongly gusts of wind push this sound around, 0...1.
    let gust: Double
    let fx: Effect?
    /// Shortest and longest wait between events, in seconds. Equal values mean a steady beat.
    let every: [Double]

    var isSteady: Bool { kind == .event && every[0] == every[1] }
    var files: [String] { kind == .bed ? [id] : (1...clips).map { "\(id)-\($0)" } }
}

/// Where a sound sits: `deg` clockwise from straight ahead, `r` from 0 (beside you) to 1 (the horizon).
struct Spot: Codable, Hashable {
    var id: String
    var deg: Double
    var r: Double
    var often: Double?
    var wander: Bool?
}

struct Place: Codable, Identifiable, Hashable {
    enum Shape: String, Codable { case pines, hills, dunes, city, peaks, reef, shelves }
    struct Moon: Codable, Hashable { let x, y, size: Double; let color: String }

    var id: String
    var name: String
    var line: String
    var mix: [Spot]
    let sky: [String]
    let ridges: [String]
    let ground: [String]
    let accent: String
    let ink: String
    let shape: Shape
    var wild: Double
    let moon: Moon?
    let stars: Double
    let snow: Bool
}

struct Catalog: Codable {
    let sounds: [Sound]
    let places: [Place]

    static let shared: Catalog = {
        guard let url = Bundle.main.url(forResource: "catalog", withExtension: "json") else {
            fatalError("catalog.json is missing from the app bundle")
        }
        do { return try JSONDecoder().decode(Catalog.self, from: Data(contentsOf: url)) }
        catch { fatalError("catalog.json could not be read: \(error)") }
    }()

    func sound(_ id: String) -> Sound? { sounds.first { $0.id == id } }

    var groups: [(name: String, sounds: [Sound])] {
        var order: [String] = []
        for sound in sounds where !order.contains(sound.group) { order.append(sound.group) }
        return order.map { name in (name, sounds.filter { $0.group == name }) }
    }
}
