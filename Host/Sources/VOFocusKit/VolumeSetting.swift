import Foundation

/// VOFOCUS_VOLUME: how loud a device may be while VOFocus tests on it, as a percentage
/// (default 25), or "keep" to leave the volume alone. iOS moves the volume in steps of
/// 1/16, so the device lands on the nearest step.
public enum VolumeSetting {
    public static let defaultLevel = 0.25

    /// The level to lower a device to (0 to 1), or nil to leave the volume alone.
    public static func level(_ value: String?) -> Double? {
        let text = (value ?? "").trimmingCharacters(in: .whitespaces)
        if text.isEmpty { return defaultLevel }
        if text.lowercased() == "keep" { return nil }
        guard let percent = Double(text.replacingOccurrences(of: "%", with: "")) else { return defaultLevel }
        return min(max(percent, 0), 100) / 100
    }
}
