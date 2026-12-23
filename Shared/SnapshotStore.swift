import Foundation

/// Where the last good copy lives, so that both the app and the widgets can read it.
enum SnapshotStore {
    static let group = "group.com.serrofis.workalarm"

    /// Signing tools for free Apple accounts may rename the app group, so the name
    /// this copy was really signed with is read from its provisioning profile first.
    static let sharedFolder: URL? = {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-noGroup") { return nil }   // What some signing tools leave.
        #endif
        for name in signedGroups + [group] {
            if let url = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: name) { return url }
        }
        return nil
    }()

    private static var signedGroups: [String] {
        guard let url = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision"),
              let data = try? Data(contentsOf: url),
              let from = data.range(of: Data("<?xml".utf8)), let to = data.range(of: Data("</plist>".utf8)),
              from.lowerBound < to.upperBound,
              let plist = try? PropertyListSerialization.propertyList(from: data[from.lowerBound..<to.upperBound], format: nil),
              let entitlements = (plist as? [String: Any])?["Entitlements"] as? [String: Any]
        else { return [] }
        let groups = entitlements["com.apple.security.application-groups"] as? [String] ?? []
        return groups.sorted { $0.contains("workalarm") && !$1.contains("workalarm") }
    }

    /// `widgets` is the copy they read themselves, when there is no shared folder.
    enum Copy: String { case app = "snapshot.json", widgets = "widgets.json" }

    private static func file(_ copy: Copy) -> URL {
        (sharedFolder ?? URL.applicationSupportDirectory).appending(path: copy.rawValue)
    }

    static func load(_ copy: Copy = .app) -> Snapshot? {
        guard let data = try? Data(contentsOf: file(copy)) else { return nil }
        return try? JSONDecoder().decode(Snapshot.self, from: data)
    }

    private static let writing = DispatchQueue(label: "snapshot", qos: .utility)
    /// Writes one after another, without holding up the screen.
    static func saveSoon(_ snapshot: Snapshot) { writing.async { save(snapshot) } }

    static func save(_ snapshot: Snapshot, _ copy: Copy = .app) {
        let file = file(copy)
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        // Readable after the first unlock, because widgets and alarms also update while the iPhone is locked.
        try? JSONEncoder().encode(snapshot).write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }
}
