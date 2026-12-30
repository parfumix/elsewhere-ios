import Foundation

/// Asks the Elsewhere server (see `server/`) to turn a description into a place.
enum PlaceMaker {
    struct Made: Decodable {
        var place: Place
        /// Set when something they asked for isn't in the library.
        let missing: String?
    }

    enum Trouble: Error {
        case offline, tooFast, doneForToday, declined, failed

        var text: String {
            switch self {
            case .offline: String(localized: "You’re offline. Connect to the internet and try again.")
            case .tooFast: String(localized: "That’s a lot of places at once. Wait a minute, then try again.")
            case .doneForToday: String(localized: "No more places can be made today. Try again tomorrow.")
            case .declined: String(localized: "That one can’t be made. Try describing it another way.")
            case .failed: String(localized: "The place couldn’t be made. Try again.")
            }
        }
    }

    static let longest = 300

    private static let server = (Bundle.main.object(forInfoDictionaryKey: "PlaceServer") as? String).flatMap(URL.init(string:))
    /// From `Resources/PlaceToken.txt`, which is kept out of git.
    private static let token = Bundle.main.url(forResource: "PlaceToken", withExtension: "txt")
        .flatMap { try? String(contentsOf: $0, encoding: .utf8) }?
        .trimmingCharacters(in: .whitespacesAndNewlines)

    /// Without a server and a token, the feature stays hidden.
    static var isReady: Bool { server != nil && token?.isEmpty == false }

    static func make(_ wish: String) async throws -> Made {
        guard let server, let token else { throw Trouble.failed }
        var request = URLRequest(url: server.appending(path: "place"), timeoutInterval: 90)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.httpBody = try JSONEncoder().encode(["wish": String(wish.prefix(longest))])

        let data: Data, response: URLResponse
        do { (data, response) = try await URLSession.shared.data(for: request) }
        catch let error as URLError where [.notConnectedToInternet, .networkConnectionLost, .dataNotAllowed].contains(error.code) {
            throw Trouble.offline
        }
        switch (response as? HTTPURLResponse)?.statusCode {
        case 200: break
        case 422: throw Trouble.declined
        case 429: throw Trouble.tooFast
        case 503: throw Trouble.doneForToday
        default: throw Trouble.failed
        }
        guard var made = try? JSONDecoder().decode(Made.self, from: data) else { throw Trouble.failed }
        // The server may know sounds this version of the app doesn't.
        made.place.mix = made.place.mix.filter { Catalog.shared.sound($0.id) != nil }
        guard made.place.isDrawable, !made.place.mix.isEmpty else { throw Trouble.failed }
        return made
    }
}

private extension Place {
    var isDrawable: Bool { sky.count == 3 && ridges.count == 3 && ground.count == 2 }
}
