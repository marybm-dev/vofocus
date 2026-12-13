import Foundation

/// The demo app and its scenarios, for `vofocus demo`: `DemoApp/` and `scenarios/demo`
/// in a checkout or in an installed copy's `share/vofocus`.
public enum Demo {
    /// The folder of demo scenarios in an installation.
    public static func scenarios(in installation: Installation) -> URL {
        installation.root.appending(path: "scenarios/demo")
    }

    /// The script that builds the demo app (see scripts/build-demo.sh).
    public static func buildScript(in installation: Installation) -> URL {
        installation.root.appending(path: "scripts/build-demo.sh")
    }

    public struct UnknownScenarios: Error, CustomStringConvertible {
        public let names: [String]
        public let available: [String]
        public var description: String {
            let list = available.isEmpty ? "none found" : available.joined(separator: ", ")
            return "no demo scenario named \(names.joined(separator: ", ")). The demo scenarios are: \(list)"
        }
    }

    /// The demo scenario names in `folder` (file names without .yml or .yaml), sorted.
    public static func scenarioNames(in folder: URL) -> [String] {
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        return files.filter { ["yml", "yaml"].contains($0.pathExtension) }
            .map { $0.deletingPathExtension().lastPathComponent }
            .sorted()
    }

    /// The scenario files to run: the folder for no names, else each named scenario
    /// (with or without its extension). Throws for names that aren't there.
    public static func scenarioPaths(_ names: [String], in folder: URL) throws -> [String] {
        guard !names.isEmpty else { return [folder.path] }
        let available = scenarioNames(in: folder)
        var paths: [String] = [], unknown: [String] = []
        for name in names {
            let base = name.hasSuffix(".yml") || name.hasSuffix(".yaml")
                ? URL(filePath: name).deletingPathExtension().lastPathComponent : name
            guard !base.contains("/"), let file = ["yml", "yaml"].lazy
                .map({ folder.appending(path: "\(base).\($0)") })
                .first(where: { FileManager.default.fileExists(atPath: $0.path) })
            else {
                unknown.append(name)
                continue
            }
            paths.append(file.path)
        }
        guard unknown.isEmpty else { throw UnknownScenarios(names: unknown, available: available) }
        return paths
    }

    /// Where the demo app was built: build-demo.sh's `DEMO_BUNDLE_ID=` and `DEMO_APP=`
    /// lines, as environment variables for the scenarios. Nil if either is missing.
    public static func buildResult(_ output: String) -> [String: String]? {
        var result: [String: String] = [:]
        for line in output.split(whereSeparator: \.isNewline) {
            for key in ["DEMO_BUNDLE_ID", "DEMO_APP"] where line.hasPrefix(key + "=") {
                let value = String(line.dropFirst(key.count + 1))
                if !value.isEmpty { result[key] = value }
            }
        }
        return result.count == 2 ? result : nil
    }
}
