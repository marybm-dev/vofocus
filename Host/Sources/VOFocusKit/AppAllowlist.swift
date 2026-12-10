import Foundation

/// VOFOCUS_APPS: the apps an agent may launch, install and close, by bundle ID.
/// Entries are comma-separated; one ending in ".*" allows that prefix and everything
/// under it ("com.example.*" allows com.example and com.example.app). Unset or empty
/// allows any app.
public struct AppAllowlist: Sendable, Equatable {
    public let entries: [String]

    public init?(_ value: String?) {
        let entries = (value ?? "").split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        guard !entries.isEmpty else { return nil }
        self.entries = entries
    }

    /// Bundle IDs aren't case-sensitive on iOS, so neither is this.
    public func allows(_ bundleId: String) -> Bool {
        let id = bundleId.lowercased()
        return entries.contains { entry in
            let entry = entry.lowercased()
            if entry.hasSuffix(".*") {
                let prefix = String(entry.dropLast(2))
                return id == prefix || id.hasPrefix(prefix + ".")
            }
            return id == entry
        }
    }

    /// Why `bundleId` is refused, for the agent.
    public func refusal(_ bundleId: String) -> String {
        """
        \(bundleId) isn't one of the apps this server allows (VOFOCUS_APPS: \(entries.joined(separator: ", "))). \
        Ask the user to add it to the server's configuration if it should be tested.
        """
    }

    /// The bundle ID in a built .app's Info.plist, or nil if there isn't one.
    public static func bundleId(ofAppAt path: String) -> String? {
        let plist = URL(filePath: path).appending(path: "Info.plist")
        guard let data = try? Data(contentsOf: plist),
              let info = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
        else { return nil }
        return info["CFBundleIdentifier"] as? String
    }
}
