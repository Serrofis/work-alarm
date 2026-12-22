import Foundation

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
            if let date = Day.instant(text) { return date }
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Not a date: \(text)"))
        }
        return try decoder.decode(ShiftFeed.self, from: data)
    }
}

/// Where to read the shifts, and the token that allows it.
/// Comes from the calendar web app as workalarm://connect?url=...&token=...&scope=calendar
struct Connection: Codable, Equatable {
    var base: URL
    var token: String
    /// Keys made for the first version of the app open only the shifts.
    var opensCalendar: Bool

    #if DEBUG
    private static let schemes = ["https", "http"]   // The UI test's stand-in for the hub has no certificate.
    #else
    private static let schemes = ["https"]
    #endif

    init?(link: URL) {
        guard link.scheme?.lowercased() == "workalarm", link.host?.lowercased() == "connect",
              let items = URLComponents(url: link, resolvingAgainstBaseURL: false)?.queryItems,
              let address = items.first(where: { $0.name == "url" })?.value,
              let base = URL(string: address), Self.schemes.contains(base.scheme?.lowercased() ?? ""), base.host?.isEmpty == false,
              let token = items.first(where: { $0.name == "token" })?.value, !token.isEmpty
        else { return nil }
        self.base = base
        self.token = token
        opensCalendar = items.first { $0.name == "scope" }?.value == "calendar"
    }

    enum CodingKeys: CodingKey { case base, token, opensCalendar }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        base = try values.decode(URL.self, forKey: .base)
        token = try values.decode(String.self, forKey: .token)
        opensCalendar = try values.decodeIfPresent(Bool.self, forKey: .opensCalendar) ?? false
    }
}
