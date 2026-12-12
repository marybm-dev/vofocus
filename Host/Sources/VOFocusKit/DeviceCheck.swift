import Foundation

/// What a physical device needs before the runner can start on it, and the Apple
/// developer teams Xcode knows, for `vofocus setup` and runner_start.
public enum DeviceCheck {
    public struct Device: Sendable, Equatable {
        public let name: String
        public let udid: String
        public let osVersion: String?
        /// The device trusts this Mac.
        public let paired: Bool
        public let developerMode: Bool
        /// What kind of device it is, such as "iPhone 17e" (devicectl's marketing name, or
        /// its product type like "iPhone18,5" when it has none).
        public var model: String? = nil

        /// "Test iPhone (iPhone 17e)", or just the name when it already says the model.
        public var nameAndModel: String {
            guard let model, !name.localizedCaseInsensitiveContains(model) else { return name }
            return "\(name) (\(model))"
        }
    }

    /// Physical iPhones and iPads that devicectl knows (connected now or not).
    public static func physicalDevices() async throws -> [Device] {
        guard let data = try await devicectlJSON(["list", "devices"]) else { return [] }
        return try parseDevices(data)
    }

    static func parseDevices(_ data: Data) throws -> [Device] {
        struct Listing: Decodable {
            struct Result: Decodable { let devices: [Entry] }
            struct Entry: Decodable {
                struct Hardware: Decodable {
                    let reality: String?; let platform: String?; let udid: String?
                    let marketingName: String?; let productType: String?
                }
                struct Properties: Decodable { let name: String?; let osVersionNumber: String?; let developerModeStatus: String? }
                struct Connection: Decodable { let pairingState: String? }
                let hardwareProperties: Hardware
                let deviceProperties: Properties
                let connectionProperties: Connection
            }
            let result: Result
        }
        return try JSONDecoder().decode(Listing.self, from: data).result.devices.compactMap { entry in
            let hardware = entry.hardwareProperties
            guard hardware.reality == "physical", ["iOS", "iPadOS"].contains(hardware.platform ?? ""),
                  let udid = hardware.udid else { return nil }
            return Device(name: entry.deviceProperties.name ?? udid, udid: udid,
                          osVersion: entry.deviceProperties.osVersionNumber,
                          paired: entry.connectionProperties.pairingState == "paired",
                          developerMode: entry.deviceProperties.developerModeStatus == "enabled",
                          model: hardware.marketingName ?? hardware.productType)
        }
    }

    /// Everything that would stop the runner from starting on `device` (a name or
    /// UDID), each with what to do about it. Empty when it's ready.
    public static func problems(for device: String) async -> [String] {
        let devices = (try? await physicalDevices()) ?? []
        guard let found = devices.first(where: { $0.udid == device || $0.name == device }) else {
            let known = devices.map { "\($0.name) (\($0.udid))" }.joined(separator: ", ")
            return ["""
                No iPhone or iPad named or with UDID "\(device)" is known to this Mac\
                \(known.isEmpty ? "" : "; known: \(known)"). Connect it with USB and unlock it.
                """]
        }
        var problems: [String] = []
        if !found.paired {
            problems.append("\(found.name) doesn't trust this Mac yet: unlock it, connect it with USB and tap Trust.")
        }
        if !found.developerMode {
            problems.append("""
                Developer Mode is off on \(found.name): turn it on in Settings > Privacy & Security > \
                Developer Mode (the device restarts).
                """)
        }
        guard problems.isEmpty else { return problems }
        switch await lockState(found.udid) {
        case .locked: problems.append("""
            \(found.name) is locked: unlock it and keep it unlocked while the runner starts (a runner \
            that's starting waits for it).
            """)
        case .tunnelBroken:
            problems.append("""
                \(found.name)'s developer connection to this Mac is broken (devicectl: "Failed to allocate \
                RSD device"). Restart \(found.name), then unlock it; unplugging it and plugging it back \
                in usually doesn't fix this.
                """)
        case .unreachable(let reason):
            problems.append("""
                Can't reach \(found.name) (\(reason)). Connect it with USB, unlock it, and if it still \
                fails, unplug it and plug it back in.
                """)
        case .unlocked: break
        }
        return problems
    }

    enum LockState: Equatable { case unlocked, locked, tunnelBroken, unreachable(String) }

    /// Asking for the lock state also opens the connection to the device, so it doubles
    /// as a reachability check.
    static func lockState(_ udid: String) async -> LockState {
        var failure = ""
        guard let data = try? await devicectlJSON(["device", "info", "lockState", "--device", udid], timeout: 15,
                                                  failure: &failure) else {
            return isTunnelBroken(failure) ? .tunnelBroken : .unreachable("devicectl couldn't connect to it")
        }
        struct Reply: Decodable {
            struct Result: Decodable { let passcodeRequired: Bool? }
            let result: Result?
        }
        guard let result = try? JSONDecoder().decode(Reply.self, from: data).result else {
            return .unreachable("devicectl gave no lock state")
        }
        return result.passcodeRequired == true ? .locked : .unlocked
    }

    /// devicectl's error when the device's developer tunnel (Remote Service Discovery)
    /// is broken: basic device details still work, anything needing the tunnel fails,
    /// and restarting the device fixes it.
    static func isTunnelBroken(_ text: String) -> Bool {
        text.contains("Failed to allocate RSD device") || text.contains("0xE8000003")
            || text.contains("-402653181")
    }

    private static func devicectlJSON(_ arguments: [String], timeout: TimeInterval = 60) async throws -> Data? {
        var failure = ""
        return try await devicectlJSON(arguments, timeout: timeout, failure: &failure)
    }

    /// Runs devicectl with JSON output and returns the JSON, or nil if it failed, with
    /// what it printed and wrote in `failure`.
    private static func devicectlJSON(
        _ arguments: [String], timeout: TimeInterval = 60, failure: inout String
    ) async throws -> Data? {
        let json = FileManager.default.temporaryDirectory.appending(path: "vofocus-devicectl-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: json) }
        let output = try await Shell.run(["xcrun", "devicectl"] + arguments + ["-q", "-j", json.path,
                                          "--timeout", String(Int(timeout))])
        guard output.status == 0 else {
            failure = output.text + ((try? String(contentsOf: json, encoding: .utf8)) ?? "")
            return nil
        }
        return try? Data(contentsOf: json)
    }

    // MARK: - Allowed devices

    /// Parses an allowlist such as VOFOCUS_DEVICES: names or UDIDs separated by commas.
    /// Unset or empty allows any device (nil); "simulator" alone allows none.
    public static func allowlist(_ value: String?) -> [String]? {
        let entries = (value ?? "").split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        return entries.isEmpty ? nil : entries
    }

    /// Whether `allowlist` (nil: anything) lets `device` be chosen. `fixed`, a device
    /// configured by whoever set up the server, is always allowed.
    public static func allows(_ device: Device, allowlist: [String]?, fixed: String? = nil) -> Bool {
        guard let allowlist else { return true }
        let ids = [device.name, device.udid]
        if let fixed, ids.contains(fixed) { return true }
        return allowlist.contains { ids.contains($0) }
    }

    // MARK: - Teams

    public struct Team: Sendable, Equatable {
        public let id: String
        public let name: String
        /// "Individual", "Personal Team" or an organization's type, as Xcode reports it.
        public let type: String
        public let isFree: Bool

        /// Someone's own account, rather than an organization's.
        public var isPersonal: Bool { isFree || type == "Individual" }

        /// What choosing this team means, for the setup prompt.
        public var note: String {
            if isFree {
                return "free personal team: its profiles expire after 7 days, then VOFocus rebuilds the runner"
            }
            if type == "Individual" { return "your own paid account" }
            return "an organization's account: signing registers an App ID for the runner in it"
        }
    }

    /// The teams of the accounts signed in to Xcode, best choice for VOFocus first:
    /// your own paid account, then a free personal team, then organizations'.
    public static func xcodeTeams() async -> [Team] {
        guard let output = try? await Shell.run(["defaults", "export", "com.apple.dt.Xcode", "-"]),
              output.status == 0 else { return [] }
        return recommendedOrder(parseTeams(Data(output.text.utf8)))
    }

    static func parseTeams(_ plist: Data) -> [Team] {
        guard let root = try? PropertyListSerialization.propertyList(from: plist, format: nil) as? [String: Any],
              let byAccount = root["IDEProvisioningTeamByIdentifier"] as? [String: Any] else { return [] }
        var teams: [Team] = []
        for case let entries as [[String: Any]] in byAccount.values {
            for entry in entries {
                guard let id = entry["teamID"] as? String, !teams.contains(where: { $0.id == id }) else { continue }
                teams.append(Team(id: id, name: entry["teamName"] as? String ?? id,
                                  type: entry["teamType"] as? String ?? "",
                                  isFree: (entry["isFreeProvisioningTeam"] as? NSNumber)?.boolValue ?? false))
            }
        }
        return teams
    }

    static func recommendedOrder(_ teams: [Team]) -> [Team] {
        func rank(_ team: Team) -> Int { team.type == "Individual" && !team.isFree ? 0 : team.isFree ? 1 : 2 }
        return teams.enumerated().sorted { (rank($0.element), $0.offset) < (rank($1.element), $1.offset) }.map(\.element)
    }
}
