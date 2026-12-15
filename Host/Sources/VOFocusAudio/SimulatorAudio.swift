import CoreAudio
import Foundation
import VOFocusKit

/// The two Simulator processes whose audio VOFocus records, found through the
/// Simulator's own launchd so only the chosen Simulator is recorded, even when several
/// are booted.
public enum SimulatorAudioSource: String, CaseIterable, Sendable, Codable {
    /// VoiceOver itself (`vot`), which speaks.
    case speech = "com.apple.VoiceOverTouch"
    /// The system sound server, which plays VoiceOver's sounds.
    case sounds = "com.apple.audio.systemsoundserver-simd"

    /// The executable's name.
    var executableName: String { self == .speech ? "vot" : "systemsoundserver-simd" }

    /// Each source's process ID in the Simulator, for those that are running.
    static func processIDs(simulator udid: String) async throws -> [SimulatorAudioSource: pid_t] {
        let output = try await Shell.run(["xcrun", "simctl", "spawn", udid, "launchctl", "list"])
        guard output.status == 0 else {
            throw SimulatorAudioError("Couldn't list the Simulator's processes: \(output.text)")
        }
        var result: [SimulatorAudioSource: pid_t] = [:]
        for line in output.text.split(separator: "\n") {
            let fields = line.split(separator: "\t")
            guard fields.count == 3, let pid = pid_t(fields[0]),
                  let source = SimulatorAudioSource(rawValue: String(fields[2])) else { continue }
            result[source] = pid
        }
        return result
    }

    /// `VoiceOverTouch.app/Sounds` in the Simulator's runtime: the sound files VoiceOver
    /// plays, which the sound detector matches against. Read in place, never copied.
    public static func soundsFolder(simulator udid: String) async throws -> URL {
        try await soundsFolder(runtime: { runtimes, devices in
            devices.first { $0.value.contains { $0.udid == udid } }?.key
        })
    }

    /// The sound files from an installed iOS Simulator runtime with this iOS version
    /// ("27.2"), or the newest iOS runtime when none matches, for a device.
    public static func soundsFolder(iOSVersion version: String?) async throws -> URL {
        try await soundsFolder(runtime: { runtimes, _ in
            let ios = runtimes.filter { $0.identifier.contains(".iOS-") && $0.runtimeRoot != nil }
            let wanted = version.map { "iOS-" + $0.split(separator: ".").prefix(2).joined(separator: "-") }
            return (wanted.flatMap { wanted in ios.last { $0.identifier.hasSuffix(wanted) } } ?? ios.last)?.identifier
        })
    }

    /// The sound files for a connected device (a name or UDID), from the Simulator
    /// runtime with the device's iOS version.
    public static func soundsFolder(device: String) async throws -> URL {
        try await soundsFolder(iOSVersion: await iOSVersion(device))
    }

    /// The device's iOS version ("27.2"), or nil if devicectl can't say.
    static func iOSVersion(_ device: String) async -> String? {
        let json = FileManager.default.temporaryDirectory.appending(path: "vofocus-device-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: json) }
        _ = try? await Shell.run(["xcrun", "devicectl", "device", "info", "details", "--device", device,
                                  "--json-output", json.path])
        guard let data = try? Data(contentsOf: json),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let result = root["result"] as? [String: Any],
              let properties = result["deviceProperties"] as? [String: Any] else { return nil }
        return properties["osVersionNumber"] as? String
    }

    private struct Devices: Decodable {
        struct Device: Decodable { let udid: String }
        let devices: [String: [Device]]
    }

    struct Runtime: Decodable { let identifier: String; let runtimeRoot: String? }

    private static func soundsFolder(
        runtime choose: ([Runtime], [String: [Devices.Device]]) -> String?
    ) async throws -> URL {
        struct Runtimes: Decodable { let runtimes: [Runtime] }
        let devices = try await Shell.run(["xcrun", "simctl", "list", "devices", "-j"])
        let runtimes = try await Shell.run(["xcrun", "simctl", "list", "runtimes", "-j"])
        let runtimeList = try JSONDecoder().decode(Runtimes.self, from: Data(runtimes.text.utf8)).runtimes
        let deviceList = try JSONDecoder().decode(Devices.self, from: Data(devices.text.utf8)).devices
        guard let identifier = choose(runtimeList, deviceList),
              let root = runtimeList.first(where: { $0.identifier == identifier })?.runtimeRoot
        else { throw SimulatorAudioError("Couldn't find an iOS Simulator runtime for VoiceOver's sound files.") }
        return URL(filePath: root).appending(path: "System/Library/CoreServices/VoiceOverTouch.app/Sounds")
    }
}

public struct SimulatorAudioError: Error, CustomStringConvertible {
    public let description: String
    public init(_ description: String) { self.description = description }
}

/// What a recorder saved.
public struct AudioRecording: Sendable {
    /// When time 0 in the files was, and when recording stopped.
    public let started: Date
    public let stopped: Date
    public let folder: URL
    /// Nil when VoiceOver said nothing.
    public let speech: URL?
    /// Nil when nothing played. For a screen recording, the same file as `speech`: its
    /// sound track arrives mixed.
    public let sounds: URL?
    /// Problems while recording, and why it stopped if not on request.
    public let notes: [String]
    /// What to say if the recording is silent, when it isn't the usual reason for its
    /// source (a screen recording's sound track).
    public let silentHint: String?

    public init(
        started: Date, stopped: Date, folder: URL, speech: URL?, sounds: URL?, notes: [String],
        silentHint: String? = nil
    ) {
        self.started = started
        self.stopped = stopped
        self.folder = folder
        self.speech = speech
        self.sounds = sounds
        self.notes = notes
        self.silentHint = silentHint
    }

    public func adding(note: String) -> AudioRecording {
        AudioRecording(started: started, stopped: stopped, folder: folder, speech: speech, sounds: sounds, notes: notes + [note],
                       silentHint: silentHint)
    }
}

/// Records VoiceOver while a test runs (SimulatorAudioRecorder, for a screen recording's sound).
public protocol VoiceOverAudioRecorder: Actor {
    func start() async throws
    /// Waits until VoiceOver has been quiet for `quiet` seconds, at most `limit`.
    func waitUntilQuiet(quiet: Double, limit: Double) async
    func stop() async -> AudioRecording
}

/// Records a Simulator's VoiceOver speech and VoiceOver sounds into two WAV files, with
/// a process tap on each source. Nothing is recorded from the microphone or from any
/// other app. macOS asks once for permission to record system audio.
///
/// VoiceOver's process changes when VoiceOver restarts, and a process can only be
/// tapped once it has played something, so the recorder re-checks the processes
/// whenever Core Audio's process list changes.
@available(macOS 14.2, *)
public actor SimulatorAudioRecorder: VoiceOverAudioRecorder {
    public typealias Recording = AudioRecording

    private let udid: String
    private let started: Date
    private let streams: [SimulatorAudioSource: ProcessTapStream]
    private var listener: AudioObjectPropertyListenerBlock?
    private var notes: [String] = []
    private var refreshing = false
    private var refreshAgain = false
    /// The Simulator's launchd_sim, the parent of the processes recorded.
    private var simulatorLaunchd: pid_t?

    /// Files are `<directory>/<name>-speech.wav` and `<name>-sounds.wav`.
    public init(simulator udid: String, directory: URL, name: String) {
        self.udid = udid
        let origin = CoreAudioProperty.nowNanos
        started = Date()
        streams = Dictionary(uniqueKeysWithValues: SimulatorAudioSource.allCases.map { source in
            let suffix = source == .speech ? "speech" : "sounds"
            return (source, ProcessTapStream(url: directory.appending(path: "\(name)-\(suffix).wav"), origin: origin))
        })
    }

    public func start() async throws {
        try FileManager.default.createDirectory(
            at: streams[.speech]!.url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let listener: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            guard let self else { return }
            Task { await self.refresh() }
        }
        var address = CoreAudioProperty.address(kAudioHardwarePropertyProcessObjectList)
        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, nil, listener)
        self.listener = listener
        await refresh()
    }

    /// Waits until VoiceOver has been quiet for `quiet` seconds, at most `limit`
    /// seconds, so the last step's speech is recorded in full.
    /// The default allows for the pause before VoiceOver reads a hint.
    public func waitUntilQuiet(quiet: Double = 2.5, limit: Double = 15) async {
        let deadline = Date().addingTimeInterval(limit)
        while Date() < deadline {
            let since = streams.values.compactMap(\.secondsSinceHeard).min()
            if since.map({ $0 >= quiet }) ?? true { return }
            try? await Task.sleep(for: .milliseconds(200))
        }
        note("VoiceOver was still playing audio \(Int(limit)) s after the last step; the recording stops there.")
    }

    public func stop() -> Recording {
        if let listener {
            var address = CoreAudioProperty.address(kAudioHardwarePropertyProcessObjectList)
            AudioObjectRemovePropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, nil, listener)
        }
        listener = nil
        var files: [SimulatorAudioSource: URL] = [:]
        for (source, stream) in streams {
            stream.finish()
            if FileManager.default.fileExists(atPath: stream.url.path) { files[source] = stream.url }
        }
        return AudioRecording(started: started, stopped: Date(), folder: streams[.speech]!.url.deletingLastPathComponent(),
                         speech: files[.speech], sounds: files[.sounds], notes: notes)
    }

    /// Points each tap at its source's current process. VoiceOver restarts as a new
    /// process when an app launches with VoiceOver, and starts speaking at once, so
    /// new processes are recognized directly (by executable and parent: the
    /// Simulator's launchd_sim); asking the Simulator (simctl) is too slow for that.
    private func refresh() async {
        var missing = simulatorLaunchd == nil
        if let launchd = simulatorLaunchd {
            for (source, stream) in streams {
                if let object = Self.processObject(named: source.executableName, parent: launchd) {
                    do { try stream.retarget([object]) } catch { note("\(source): \(error)") }
                } else {
                    missing = true
                }
            }
        }
        // Not found (not playing yet, or the Simulator restarted with a new launchd_sim).
        if missing { await refreshFromSimulator() }
    }

    /// The newest process object whose executable is `name` and parent is `parent`.
    private static func processObject(named name: String, parent: pid_t) -> AudioObjectID? {
        var address = CoreAudioProperty.address(kAudioHardwarePropertyProcessObjectList)
        var size: UInt32 = 0
        AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size)
        var objects = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &objects)
        var best: (object: AudioObjectID, pid: pid_t)?
        for object in objects {
            let pid: pid_t = CoreAudioProperty.get(object, kAudioProcessPropertyPID, default: 0)
            guard pid > 0, parentPID(pid) == parent else { continue }
            var path = [CChar](repeating: 0, count: Int(MAXPATHLEN))
            guard proc_pidpath(pid, &path, UInt32(path.count)) > 0,
                  (String(decoding: path.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self) as NSString).lastPathComponent == name else { continue }
            if best == nil || pid > best!.pid { best = (object, pid) }
        }
        return best?.object
    }

    static func parentPID(_ pid: pid_t) -> pid_t? {
        var info = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size else { return nil }
        return pid_t(info.pbi_ppid)
    }

    /// Finds the processes by asking the Simulator, and remembers its launchd_sim.
    private func refreshFromSimulator() async {
        if refreshing { refreshAgain = true; return }
        refreshing = true
        defer { refreshing = false }
        repeat {
            refreshAgain = false
            guard listener != nil else { return }
            let pids: [SimulatorAudioSource: pid_t]
            do {
                pids = try await SimulatorAudioSource.processIDs(simulator: udid)
            } catch {
                note("\(error)")
                return
            }
            if let pid = pids.values.first, let parent = Self.parentPID(pid) { simulatorLaunchd = parent }
            for (source, stream) in streams {
                // Keep the current tap until the new process has played something.
                guard let pid = pids[source], let object = CoreAudioProperty.processObject(pid: pid) else { continue }
                do {
                    try stream.retarget([object])
                } catch {
                    note("\(source): \(error)")
                }
            }
        } while refreshAgain
    }

    private func note(_ message: String) {
        if !notes.contains(message) { notes.append(message) }
    }
}

extension VoiceOverAudioRecorder {
    /// The defaults allow for the pause before VoiceOver reads a hint.
    public func waitUntilQuiet() async { await waitUntilQuiet(quiet: 2.5, limit: 15) }
}
