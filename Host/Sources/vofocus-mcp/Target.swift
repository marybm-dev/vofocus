import Foundation
import VOFocusKit

/// Which Simulator or device the server's tools act on. It starts as the server's
/// default (the Simulator, or VOFOCUS_DEVICE) and changes when runner_start names
/// another one; nothing is saved between sessions. VOFOCUS_DEVICES, when set, limits
/// the devices an agent can choose.
actor Target {
    private let base: RunnerManager.Configuration
    /// The devices (names or UDIDs) an agent may choose, or nil for any ready one.
    let allowedDevices: [String]?
    private(set) var manager: RunnerManager
    private(set) var audio: AudioTools
    private(set) var recording: RecordingTools
    /// The last call queued through `serialized`.
    private var queue: Task<Void, Never>?

    init(_ configuration: RunnerManager.Configuration, allowedDevices: [String]? = nil) {
        base = configuration
        self.allowedDevices = allowedDevices
        manager = RunnerManager(configuration: configuration)
        audio = AudioTools(manager: manager, buildDirectory: configuration.installation.buildDirectory)
        recording = RecordingTools(manager: manager, buildDirectory: configuration.installation.buildDirectory)
    }

    var current: (RunnerManager, AudioTools, RecordingTools) { (manager, audio, recording) }

    /// The server's default device (nil for the Simulator).
    var defaultDevice: String? { base.device }

    /// Runs `body` after every earlier call to it has finished. Switching, starting and
    /// stopping go through here, so two at once can't leave a runner nobody can stop.
    func serialized<T: Sendable>(_ body: @escaping @Sendable () async -> T) async -> T {
        let previous = queue
        let task = Task {
            await previous?.value
            return await body()
        }
        queue = Task { _ = await task.value }
        return await task.value
    }

    /// Whether VOFOCUS_DEVICES lets an agent choose this device. The server's default
    /// device is always allowed: whoever registered the server chose it.
    func allows(_ device: DeviceCheck.Device) -> Bool {
        DeviceCheck.allows(device, allowlist: allowedDevices, fixed: base.device)
    }

    enum Selection {
        case unchanged
        case switched(String)
        case refused(String)
    }

    /// Switches to `device` (a name or UDID; "simulator" for the Simulator; nil for the
    /// server's default). The device is checked first, so a typo or a locked phone
    /// leaves the current runner alone. A runner this server started on the old target
    /// is then stopped, which puts back the Navigation Style and turns VoiceOver off.
    func select(_ device: String?) async -> Selection {
        let wanted: String?
        switch device?.lowercased() {
        case nil: wanted = base.device
        case "simulator": wanted = nil
        default: wanted = device
        }
        guard wanted != manager.configuration.device else { return .unchanged }
        if let wanted, wanted != base.device {
            let known = (try? await DeviceCheck.physicalDevices()) ?? []
            if let found = known.first(where: { $0.udid == wanted || $0.name == wanted }), !allows(found) {
                return .refused("""
                    \(found.name) isn't one of the devices this server allows (VOFOCUS_DEVICES). \
                    Ask the user to add it to the server's configuration, or use the Simulator.
                    """)
            }
            let problems = await DeviceCheck.problems(for: wanted)
            if !problems.isEmpty {
                return .refused(RunnerManager.Failure.deviceNotReady(problems).description
                                + " The runner on \(manager.configuration.targetDescription) was left as it was.")
            }
        }
        let old = manager.configuration.targetDescription
        let oldWasUp: Bool
        switch await manager.state() {
        case .ready(owned: true), .starting, .waitingForUser: oldWasUp = true  // shutdownIfOwned stops it
        default: oldWasUp = false
        }
        await audio.stop(reason: "Stopped listening because the runner moved to another device.")
        await recording.stop(reason: "Recording stopped because the runner moved to another device.")
        await manager.shutdownIfOwned()
        var configuration = base
        configuration.device = wanted
        manager = RunnerManager(configuration: configuration)
        audio = AudioTools(manager: manager, buildDirectory: configuration.installation.buildDirectory)
        recording = RecordingTools(manager: manager, buildDirectory: configuration.installation.buildDirectory)
        return .switched(oldWasUp
            ? "Stopped the runner on \(old) and switched to \(configuration.targetDescription)."
            : "Switched from \(old) to \(configuration.targetDescription).")
    }

    func shutdown(progress: (@Sendable (String) -> Void)? = nil) async {
        await serialized { [self] in await self.stopEverything(progress: progress) }
    }

    private func stopEverything(progress: (@Sendable (String) -> Void)?) async {
        await audio.stop(reason: "Stopped listening because the server exited.")
        await recording.stop(reason: "Recording stopped because the server exited.")
        await manager.shutdownIfOwned(progress: progress)
    }
}
