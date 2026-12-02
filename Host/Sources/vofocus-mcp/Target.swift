import Foundation
import VOFocusKit

/// Which Simulator or device the server's tools act on. It starts as the server's
/// default (the Simulator, or VOFOCUS_DEVICE) and changes when runner_start names
/// another one; nothing is saved between sessions.
actor Target {
    private let base: RunnerManager.Configuration
    private(set) var manager: RunnerManager
    private(set) var audio: AudioTools

    init(_ configuration: RunnerManager.Configuration) {
        base = configuration
        manager = RunnerManager(configuration: configuration)
        audio = AudioTools(manager: manager, buildDirectory: configuration.installation.buildDirectory)
    }

    var current: (RunnerManager, AudioTools) { (manager, audio) }

    /// The server's default device (nil for the Simulator).
    var defaultDevice: String? { base.device }

    /// Switches to `device` (a name or UDID; "simulator" for the Simulator; nil for the
    /// server's default). A runner this server started on the old target is stopped
    /// first, which turns VoiceOver off there. Returns a note when it switched.
    func select(_ device: String?) async -> String? {
        let wanted: String?
        switch device?.lowercased() {
        case nil: wanted = base.device
        case "simulator": wanted = nil
        default: wanted = device
        }
        guard wanted != manager.configuration.device else { return nil }
        let old = manager.configuration.targetDescription
        await audio.stop(reason: "Stopped listening because the runner moved to another device.")
        await manager.shutdownIfOwned()
        var configuration = base
        configuration.device = wanted
        manager = RunnerManager(configuration: configuration)
        audio = AudioTools(manager: manager, buildDirectory: configuration.installation.buildDirectory)
        return "Switched from \(old) to \(configuration.targetDescription)."
    }

    func shutdown() async {
        await audio.stop(reason: "Stopped listening because the server exited.")
        await manager.shutdownIfOwned()
    }
}
