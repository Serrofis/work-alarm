import Foundation

/// Events that are left out everywhere because of what they are called, such as a daily stand-up.
enum HiddenEvents {
    /// Until the settings say otherwise. Widgets with an older key use this too.
    static let usual = ["Live Ops stand"]

    /// Whether every word of a hidden name is in the title. Capitals, accents, spaces and dashes don't matter,
    /// so "live ops stand" also finds "LiveOps Daily Stand-up".
    static func hides(_ names: [String]?, _ title: String) -> Bool {
        let title = plain(title).joined()
        return (names ?? usual).contains { name in
            let words = plain(name)
            return !words.isEmpty && words.allSatisfy(title.contains)
        }
    }

    private static func plain(_ text: String) -> [String] {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).split { !$0.isLetter && !$0.isNumber }.map(String.init)
    }
}

extension [CalendarEvent] {
    /// Without what the settings hide. Shifts are never hidden by name.
    func shown(hiding calendars: Set<String>, names: [String]?) -> [CalendarEvent] {
        filter { !calendars.contains($0.calendarID) && ($0.isRota || !HiddenEvents.hides(names, $0.title)) }
    }
}
