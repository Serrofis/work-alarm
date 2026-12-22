import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// What the box answers at /api/cal/shifts.
struct ShiftFeed: Decodable, Equatable {
    struct Item: Decodable, Equatable {
        var start: Date
        var end: Date
    }
    /// When the box last read the sheet.
    var updated: Date?
    var items: [Item]

    static func decode(_ data: Data) throws -> ShiftFeed {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let text = try decoder.singleValueContainer().decode(String.self)
            let format = ISO8601DateFormatter()
            if let date = format.date(from: text) { return date }
            format.formatOptions.insert(.withFractionalSeconds)
            if let date = format.date(from: text) { return date }
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Not a date: \(text)"))
        }
        return try decoder.decode(ShiftFeed.self, from: data)
    }
}

/// Where to read the shifts, and the token that allows it.
/// Comes from the calendar web app as workalarm://connect?url=...&token=...
struct Connection: Codable, Equatable {
    var base: URL
    var token: String

    init?(link: URL) {
        guard link.scheme?.lowercased() == "workalarm", link.host?.lowercased() == "connect",
              let items = URLComponents(url: link, resolvingAgainstBaseURL: false)?.queryItems,
              let address = items.first(where: { $0.name == "url" })?.value,
              let base = URL(string: address), base.scheme?.lowercased() == "https", base.host?.isEmpty == false,
              let token = items.first(where: { $0.name == "token" })?.value, !token.isEmpty
        else { return nil }
        self.base = base
        self.token = token
    }

    var request: URLRequest {
        var request = URLRequest(url: base.appendingPathComponent("api/cal/shifts"),
                                 cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        return request
    }
}
