import Foundation

/// What the widgets need to read the hub on their own, when the install gives them no folder to share with the app.
struct WidgetAccess: Codable, Equatable {
    var connection: Connection
    var hidden: Set<String>
    var leads: [Int]
    var skipped: Set<Date>
    var alarmsOff: Set<Date>
    var theme: Theme?
    var hidesNames: Bool?
    var hiddenNames: [String]?

    /// The key as text, to copy from the app into a widget.
    var code: String { ((try? JSONEncoder().encode(self)) ?? Data()).base64EncodedString() }
}

extension WidgetAccess {
    init?(code: String) {
        guard let data = Data(base64Encoded: code, options: .ignoreUnknownCharacters),
              let access = try? JSONDecoder().decode(WidgetAccess.self, from: data) else { return nil }
        self = access
    }
}
