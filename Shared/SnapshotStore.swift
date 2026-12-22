import Foundation

/// Where the last good copy lives, so that both the app and the widgets can read it.
enum SnapshotStore {
    static let group = "group.com.serrofis.workalarm"

    /// Signing tools for free Apple accounts may rename the app group, so the name
    /// this copy was really signed with is read from its provisioning profile first.
    static let sharedFolder: URL? = {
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

    private static var file: URL {
        (sharedFolder ?? URL.applicationSupportDirectory).appending(path: "snapshot.json")
    }

    static func load() -> Snapshot? {
        guard let data = try? Data(contentsOf: file) else { return nil }
        return try? JSONDecoder().decode(Snapshot.self, from: data)
    }

    static func save(_ snapshot: Snapshot) {
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        // Readable after the first unlock, because widgets and alarms also update while the iPhone is locked.
        try? JSONEncoder().encode(snapshot).write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }
}
