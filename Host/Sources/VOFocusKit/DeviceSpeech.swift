import Foundation

/// On a device, the speech XCUIVoiceOverService reports stops at 64 characters (seen on
/// iOS 27.2.1 and 27.3; the iOS 27.2 Simulator reports it whole). Cut-off speech reads
/// like something else: "Character mode" came back as "Character m", which an agent
/// took for a typed "m".
public enum DeviceSpeech {
    public static let limit = 64

    public static let note = """
        Speech marked here is exactly \(limit) characters, where a device stops reporting \
        VoiceOver's speech, so it's probably cut off. ui_tree shows the element's full label \
        and value.
        """

    /// Adds `speechCutOff` (the speech that's probably cut off) to a runner response
    /// that has any in its `utterance`, `heard`, `stops` or `items` fields, anywhere in it. Nil when
    /// there's none, or the body isn't a JSON object. The rest of the response is kept
    /// byte for byte (re-encoding it would turn 2.8 into 2.7999999999999998).
    public static func marking(_ body: Data) -> Data? {
        guard let object = (try? JSONSerialization.jsonObject(with: body)) as? [String: Any],
              object["speechCutOff"] == nil else { return nil }
        var cut: [String] = []
        func scan(_ value: Any, key: String?) {
            switch value {
            case let string as String:
                if ["utterance", "heard", "stops", "items"].contains(key), string.count == limit, !cut.contains(string) {
                    cut.append(string)
                }
            case let array as [Any]:
                array.forEach { scan($0, key: key) }
            case let dictionary as [String: Any]:
                dictionary.forEach { scan($1, key: $0) }
            default:
                break
            }
        }
        scan(object, key: nil)
        guard !cut.isEmpty,
              let text = String(data: body, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines),
              text.hasSuffix("}"),
              let added = try? JSONSerialization.data(
                withJSONObject: ["speech": cut, "note": note] as [String: Any],
                options: [.sortedKeys, .withoutEscapingSlashes]),
              let addedText = String(data: added, encoding: .utf8) else { return nil }
        let start = text.dropLast().trimmingCharacters(in: .whitespacesAndNewlines)
        let separator = start.hasSuffix("{") ? "" : ","
        return Data("\(start)\(separator)\n  \"speechCutOff\" : \(addedText)\n}".utf8)
    }
}
