import Foundation

/// Notices when the executable a long-running process was started from is replaced on
/// disk, as `brew upgrade` or a rebuild does. The running process keeps its old code
/// until restarted, which nothing else tells an agent.
public struct ExecutableStamp: Equatable, Sendable {
    /// The file the path leads to, after symlinks (Homebrew's `bin` links into a
    /// versioned Cellar folder, which an upgrade replaces).
    public let resolvedPath: String
    public let modified: Date?
    public let size: Int?

    /// Nil when nothing is at `url`.
    public static func of(_ url: URL) -> ExecutableStamp? {
        let resolved = url.resolvingSymlinksInPath()
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: resolved.path) else { return nil }
        return ExecutableStamp(resolvedPath: resolved.path,
                               modified: attributes[.modificationDate] as? Date,
                               size: (attributes[.size] as? NSNumber)?.intValue)
    }
}

/// Watches one executable and says, once, when it has changed.
public actor UpdateWatch {
    private let url: URL
    private let original: ExecutableStamp?
    private var told = false

    public init(_ url: URL) {
        self.url = url
        original = ExecutableStamp.of(url)
    }

    /// Whether the file at the path is now different (or gone).
    public func hasChanged() -> Bool {
        guard let original else { return false }
        return ExecutableStamp.of(url) != original
    }

    /// True the first time `hasChanged` is seen, then false, unless `always`.
    public func shouldTell(always: Bool = false) -> Bool {
        guard hasChanged() else { return false }
        defer { told = true }
        return always || !told
    }
}
