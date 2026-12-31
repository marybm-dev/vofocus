import Foundation

/// Starts, watches and stops the runner (scripts/runner.sh, which builds the runner
/// and serves until POST /shutdown) on a Simulator or a connected device.
public actor RunnerManager {
    public struct Configuration: Sendable {
        public var installation: Installation
        public var port: Int
        public var simulator: String
        /// A connected device's name or UDID. When set, the runner runs there instead of
        /// on the Simulator and is reached over the CoreDevice tunnel (USB or Wi-Fi).
        public var device: String?
        /// On a device, put VOFocus's broadcast extension in the runner app, for screen
        /// recordings (scripts/embed-broadcast.sh). Without it, the runner has none.
        public var broadcast: Bool

        public init(installation: Installation, port: Int = 8740, simulator: String = "iPhone 18 Pro", device: String? = nil,
                    broadcast: Bool = false) {
            self.installation = installation
            self.port = port
            self.simulator = simulator
            self.device = device
            self.broadcast = broadcast
        }

        /// "device <name>" or "Simulator <name>", for messages.
        public var targetDescription: String {
            device.map { "device \($0)" } ?? "Simulator \(simulator)"
        }

        public var logURL: URL {
            installation.buildDirectory.appending(path: "runner-mcp\(RunnerClient.fileSuffix(device: device)).log")
        }

        /// runner.sh's full log (xcodebuild's output).
        var fullLogURL: URL {
            installation.buildDirectory.appending(path: "runner\(RunnerClient.fileSuffix(device: device)).log")
        }

        /// runner.sh's process ID while it runs, so another VOFocus (or this one, after
        /// a restart) can tell a runner is still starting or finishing on this target.
        var pidURL: URL {
            installation.buildDirectory.appending(path: "runner-\(port)\(RunnerClient.fileSuffix(device: device)).pid")
        }

        /// What the person at the device needs to know while the runner starts there.
        public var startNote: String? {
            device.map { device in
                """
                Watch \(device): it may ask for its passcode to allow UI automation, usually on the \
                first start after it was locked or restarted, and the start fails if nobody answers.
                """
            }
        }
    }

    public enum State: Sendable, Equatable {
        case stopped
        case starting
        /// Starting, but blocked until someone acts, such as unlocking the device.
        case waitingForUser(String)
        /// Answering on its port. `owned` is false when someone else started it.
        case ready(owned: Bool)
        /// The runner process exited before it was ready; the log tail says why.
        case failed(logTail: String)
        /// The runner stopped (VoiceOver is off), but xcodebuild is still wrapping up
        /// with the device. Starting another now would cut it off.
        case finishing
        /// The runner was ready, then exited without being asked to stop: XCTest or the
        /// system ended it (on the Simulator, when its test daemon is stopped). VoiceOver
        /// may still be on. The reason comes from xcodebuild's log.
        case stoppedUnexpectedly(reason: String)
    }

    public enum Failure: Error, CustomStringConvertible {
        case deviceUnreachable(String)
        /// The device isn't ready for the runner; each entry says what to do.
        case deviceNotReady([String])
        /// Another runner already answers on the port, so starting one would end it
        /// (a second `xcodebuild test` on a device stops the one running there).
        case portInUse(target: String, port: Int, reason: RunnerClient.Reachability)

        public var description: String {
            switch self {
            case .deviceUnreachable(let device):
                "Can't reach device \(device). Is it connected (by cable or Wi-Fi), unlocked and trusted?"
            case .deviceNotReady(let problems):
                "The device isn't ready for VOFocus yet:\n" + problems.map { "- \($0)" }.joined(separator: "\n")
                    + "\nThen start again. (`vofocus setup` checks all of this.)"
            case let .portInUse(target, port, reason):
                (reason == .busy
                    ? "A runner is already running on \(target), port \(port), and is busy with a request. "
                    : "A runner is already running on \(target), port \(port), but it doesn't accept this token: another VOFocus (a terminal, an MCP server, another agent) started it. ")
                + "Starting another would stop it. Stop that one where it was started, wait for it to finish, or use a different port (--port, or VOFOCUS_PORT for the MCP server)."
            }
        }
    }

    nonisolated public let configuration: Configuration
    private var cachedClient: RunnerClient?
    private var process: Process?
    private var exitedEarly = false
    private var launchedAt: Date?
    /// A runner.sh this manager told to stop because its runner can't come up, or
    /// because it was still finishing long after the runner stopped.
    private var stoppedProcessID: pid_t?
    /// Lets a stopped runner's xcodebuild finish (see finishInBackground).
    private var finishing: Task<Void, Never>?
    /// The Navigation Style to put back, when this manager changed it.
    private var originalNavigationStyle: String?
    /// The orientation and hinge before this manager changed them, put back at stop.
    private var originalOrientation: String?
    private var originalHinge: String?
    /// The Caption Panel's setting before this manager turned it on, put back at stop.
    private var originalCaptionPanel: Bool?
    /// The device's volume before this manager lowered it, put back at stop.
    private var originalVolume: Double?
    public private(set) var volumeChecked = false
    /// Whether this manager started the runner (rather than attaching to one already up).
    public var launchedRunner: Bool { process != nil }
    /// Whether this runner has turned the Caption Panel on (or found it on).
    public private(set) var captionPanelChecked = false
    /// Whether the runner found VoiceOver already on when it started (read once).
    private var voiceOverAtStart: Bool?
    /// Whether VoiceOver was on before the first runner of this session started, kept
    /// until a normal stop. A runner started again after one stopped unexpectedly gets
    /// it (VOFOCUS_VOICEOVER_AT_START): it would find VoiceOver on, left on by the
    /// runner that stopped, and otherwise leave it on.
    private var sessionVoiceOverAtStart: Bool?
    /// This manager's runner has answered since it was launched.
    private var wasReady = false
    /// Why this manager's runner stopped without being asked, until the next start.
    private var unexpectedStop: String?

    /// Once per runner: says so if VoiceOver was already on before the runner started,
    /// which runner_stop then leaves on.
    public func voiceOverAtStartNote() async -> String? {
        guard voiceOverAtStart == nil, let status = try? await client().status() else { return nil }
        let atStart = status.voiceOverAtStart
        voiceOverAtStart = atStart
        return atStart
            ? "VoiceOver was already on before the runner started, so stopping leaves it on."
            : nil
    }

    public init(configuration: Configuration) {
        self.configuration = configuration
    }

    /// The client for the runner. On a device this looks up the tunnel address, which
    /// changes if the device reconnects, and every start makes a new token, so both are
    /// re-read whenever the runner isn't up.
    public func client() async throws -> RunnerClient {
        if let cachedClient { return cachedClient }
        let client: RunnerClient
        let token = RunnerClient.savedToken(buildDirectory: configuration.installation.buildDirectory,
                                            port: configuration.port, device: configuration.device)
        if let device = configuration.device {
            guard let address = try await Shell.deviceTunnelAddress(device) else {
                throw Failure.deviceUnreachable(device)
            }
            client = RunnerClient(host: address, port: configuration.port, token: token)
        } else {
            client = RunnerClient(port: configuration.port, token: token)
        }
        cachedClient = client
        return client
    }

    private func isUp() async -> Bool {
        guard let client = try? await client() else { return false }
        if await client.isUp() { return true }
        cachedClient = nil
        return false
    }

    public func state() async -> State {
        if await isUp() {
            let owned = process?.isRunning == true
            if owned, !wasReady {
                wasReady = true
                if sessionVoiceOverAtStart == nil {
                    sessionVoiceOverAtStart = try? await client().status().voiceOverAtStart
                }
            }
            return .ready(owned: owned)
        }
        if let unexpectedStop, process == nil {
            return .stoppedUnexpectedly(reason: unexpectedStop)
        }
        if wasReady, let process, process.isRunning, !runnerReportedStop(),
           await (try? await client())?.reachability() == .down {
            // It was ready and nothing listens now (busy would still accept the
            // connection). When XCTest's test process ends unexpectedly, xcodebuild
            // can restart it, run no tests and keep going, so runner.sh doesn't exit
            // by itself: stop it.
            // xcodebuild logs why a few seconds after the runner stops answering.
            var cause = lastLogError() ?? Self.restartedTestProcess(inLog: fullLogText())
            for _ in 0..<10 where cause == nil {
                try? await Task.sleep(for: .seconds(1))
                cause = lastLogError() ?? Self.restartedTestProcess(inLog: fullLogText())
            }
            let reason = Self.unexpectedStopReason(logError: cause, exitStatus: nil)
            unexpectedStop = reason
            wasReady = false
            self.process = nil
            process.terminate()
            await waitForExit(process, seconds: 45)
            return .stoppedUnexpectedly(reason: reason)
        }
        if let pid = await runnerProcessID() {
            if runnerReportedStop() {
                // Nothing interrupts a finishing xcodebuild whose VOFocus has exited, so
                // whoever looks next does, on the same schedule as finishInBackground.
                if process == nil, let stopped = modified(configuration.logURL),
                   Date().timeIntervalSince(stopped) > Self.finishLimit {
                    stopRunnerProcess(pid)
                }
                return .finishing
            }
            if testSessionFailed() {
                // xcodebuild says the test failed, so the runner won't come up, but on some
                // devices it doesn't exit. Stop it rather than wait on it forever.
                stopRunnerProcess(pid)
                return .failed(logTail: failureReport())
            }
            if let reason = blockingReason() { return .waitingForUser(reason) }
            return .starting
        }
        if exitedEarly {
            return .failed(logTail: failureReport())
        }
        return .stopped
    }

    private func failureReport() -> String {
        logTail() + (lastLogError().map { "\n\nCause (from xcodebuild's log): \($0)" } ?? "")
    }

    /// runner.sh's process for this target: this manager's, or one another VOFocus
    /// started (or left behind when it exited), found through the pid file.
    private func runnerProcessID() async -> pid_t? {
        if let process, process.isRunning { return process.processIdentifier }
        guard let text = try? String(contentsOf: configuration.pidURL, encoding: .utf8) else { return nil }
        guard let pid = pid_t(text.trimmingCharacters(in: .whitespacesAndNewlines)), pid > 1, kill(pid, 0) == 0 else {
            try? FileManager.default.removeItem(at: configuration.pidURL)  // Left by a runner that's gone.
            return nil
        }
        guard let command = try? await Shell.run(["ps", "-p", String(pid), "-o", "command="]),
              command.status == 0, command.text.contains("scripts/runner.sh")
        else { return nil }
        // Only while nothing answers on the port: a runner that answers with another
        // token or is busy is someone else's to use, which start() reports.
        if let client = try? await client(), await client.reachability() != .down { return nil }
        return pid
    }

    /// Asks runner.sh to stop (SIGTERM: it asks the runner to shut down, then stops
    /// xcodebuild), once per process.
    private func stopRunnerProcess(_ pid: pid_t) {
        guard stoppedProcessID != pid else { return }
        stoppedProcessID = pid
        kill(pid, SIGTERM)
    }

    /// When this start's runner was launched, or another VOFocus's (its pid file).
    private var launchTime: Date? {
        launchedAt ?? modified(configuration.pidURL)
    }

    private func modified(_ url: URL) -> Date? {
        try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
    }

    /// What a starting runner is doing, from its logs, for runner_status.
    public func startingStage() -> String {
        let log = fullLogText()
        let waited = modified(configuration.fullLogURL).map { Date().timeIntervalSince($0) } ?? 0
        return Self.startingStage(fullLog: log, quietFor: waited, onDevice: configuration.device != nil)
    }

    /// runner.sh writes xcodebuild's test log only once the build is done, and XCTest
    /// logs "Running tests..." once the device allows UI automation and the runner app
    /// opens. Waiting for automation logs nothing, however long it takes: on a device
    /// that's usually a passcode prompt nobody has answered.
    static func startingStage(fullLog: String?, quietFor seconds: TimeInterval, onDevice: Bool) -> String {
        guard let fullLog else {
            return "building the runner (a first build takes a few minutes)."
        }
        guard fullLog.contains("Running tests...") else {
            guard onDevice else { return "installing the runner and opening it." }
            var stage = "installed; waiting for the device to allow UI automation"
            if seconds >= 30 {
                stage += """
                     (for \(Int(seconds)) s). This step normally takes seconds; if it's waiting, the \
                    device is probably locked or showing a passcode prompt for UI automation: ask the \
                    user to unlock it and enter the passcode. If nothing is on the device, check \
                    Settings > Developer > Enable UI Automation.
                    """
            } else {
                stage += "."
            }
            return stage
        }
        return "the runner app is open and turning VoiceOver on."
    }

    /// This start's full log, or nil if there's none newer than the launch.
    private func fullLogText() -> String? {
        guard let launchTime, let changed = modified(configuration.fullLogURL), changed >= launchTime else { return nil }
        return try? String(contentsOf: configuration.fullLogURL, encoding: .utf8)
    }

    /// xcodebuild reported the test as failed: the runner is gone or never came up.
    private func testSessionFailed() -> Bool {
        guard let text = fullLogText() else { return false }
        return Self.testFailed(inLog: text)
    }

    static func testFailed(inLog text: String) -> Bool {
        ["Testing failed:", "** TEST EXECUTE FAILED **", "** TEST FAILED **"].contains { text.contains($0) }
    }

    /// Starts the runner if needed and waits up to `wait` seconds for it. A first
    /// start (Simulator restart plus build) often takes longer; in that case this
    /// returns `.starting` and the runner keeps coming up in the background.
    public func start(wait: TimeInterval, freshSimulator: Bool = true) async throws -> State {
        var current = await state()
        if case .ready = current { return current }
        // A device can't take a second xcodebuild while the last one is still wrapping
        // up: both would be killed. Give the last one time to finish.
        let finishDeadline = Date().addingTimeInterval(max(wait, 60))
        while current == .finishing, Date() < finishDeadline {
            try await Task.sleep(for: .seconds(1))
            current = await state()
        }
        if current == .finishing { return current }
        if case .failed = current {
            // A runner.sh that was just told to stop may still be stopping xcodebuild;
            // a second xcodebuild on the same device would cut it off.
            let exitDeadline = Date().addingTimeInterval(60)
            while await runnerProcessID() != nil, Date() < exitDeadline {
                try await Task.sleep(for: .seconds(1))
            }
        }
        if current != .starting {
            // Not ours and not answering with our token: make sure nothing else is
            // there before starting a runner that would stop it.
            if process == nil, let client = try? await client() {
                let reachability = await client.reachability()
                if reachability == .wrongToken || reachability == .busy {
                    throw Failure.portInUse(target: configuration.targetDescription, port: configuration.port,
                                            reason: reachability)
                }
            }
            // Before a build that takes minutes, check what would stop it on a device:
            // connected, trusted, Developer Mode on, unlocked.
            if process == nil, let device = configuration.device {
                let problems = await DeviceCheck.problems(for: device)
                if !problems.isEmpty { throw Failure.deviceNotReady(problems) }
            }
            try launch(freshSimulator: freshSimulator)
        }
        let deadline = Date().addingTimeInterval(wait)
        while Date() < deadline {
            let now = await state()
            switch now {
            case .ready, .failed: return now
            case .starting, .stopped, .waitingForUser, .finishing, .stoppedUnexpectedly:
                try await Task.sleep(for: .seconds(1))
            }
        }
        return await state()
    }

    /// Asks the runner to shut down and waits for xcodebuild to exit, so whatever
    /// runs next (another runner, a Simulator restart) doesn't cut it short.
    public func stop(timeout: TimeInterval = 90) async -> String {
        let reachability = await (try? await client())?.reachability() ?? .down
        if reachability != .up { cachedClient = nil }
        let wasUp = reachability == .up
        let ours = process?.isRunning == true
        // Ours and still building or starting: nothing to shut down yet, and VoiceOver
        // isn't on. runner.sh stops xcodebuild on SIGTERM.
        if ours, reachability == .down, !runnerReportedStop(), let process {
            process.terminate()
            await waitForExit(process, seconds: 45)
            self.process = nil
            return "Stopped the runner, which wasn't answering yet (runner.sh asks it to shut down first, in case it is up)."
        }
        // Ours but busy with a request (Ctrl-C mid-walk): the runner handles one at a
        // time, so the shutdown waits behind it.
        let busy = ours && reachability == .busy
        var restored = ""
        if wasUp, voiceOverAtStart == nil, let status = try? await client().status() {
            voiceOverAtStart = status.voiceOverAtStart
        }
        let keepsVoiceOver = voiceOverAtStart == true
        let leftVoiceOverOn = !wasUp && unexpectedStop != nil && sessionVoiceOverAtStart != true
        voiceOverAtStart = nil
        sessionVoiceOverAtStart = nil
        unexpectedStop = nil
        if leftVoiceOverOn {
            return """
                The runner had already stopped unexpectedly, so nothing turned VoiceOver off: it may \
                still be on. Start the runner again and stop it to turn it off, or turn it off in \
                Settings > Accessibility > VoiceOver.
                """
        }
        if wasUp || busy {
            restored += await restoreNavigationStyle().map { $0 + " " } ?? ""
            restored += await restorePosture().map { $0 + " " } ?? ""
            restored += await restoreCaptionPanel().map { $0 + " " } ?? ""
            restored += await restoreVolume().map { $0 + " " } ?? ""
        }
        if wasUp || busy, let client = try? await client() {
            _ = try? await client.send("POST", "/shutdown", timeout: busy ? 60 : 10)
        }
        if keepsVoiceOver {
            restored += "VoiceOver was on before the runner started, so it's left on. "
        }
        return restored + (await finishStopping(wasUp: wasUp, keepsVoiceOver: keepsVoiceOver, timeout: timeout))
    }

    private func finishStopping(wasUp: Bool, keepsVoiceOver: Bool = false, timeout: TimeInterval) async -> String {
        guard let process else {
            return wasUp ? "Asked the runner to shut down (it was started elsewhere)." : "No runner was running."
        }
        let deadline = Date().addingTimeInterval(timeout)
        while process.isRunning, Date() < deadline {
            try? await Task.sleep(for: .milliseconds(500))
        }
        guard process.isRunning else {
            self.process = nil
            return "Runner stopped (exit status \(process.terminationStatus))."
        }
        if runnerReportedStop() {
            // The runner is done and VoiceOver is off; xcodebuild is still finishing its
            // test session with the device, which on some devices takes minutes. Killing
            // it mid-conversation can leave the device's connection stuck, so let it be.
            finishInBackground(process)
            return """
                Runner stopped\(keepsVoiceOver ? "" : " and VoiceOver is off"). xcodebuild is still wrapping up its test \
                session with the device; VOFocus lets it finish (up to 5 more minutes) instead \
                of cutting it off. runner_status says "finishing" until then.
                """
        }
        // SIGTERM to runner.sh, which tries the shutdown once more, then stops xcodebuild.
        // Wait for it, so a host that exits next doesn't leave it running.
        process.terminate()
        await waitForExit(process, seconds: 45)
        self.process = nil
        return """
            The runner didn't answer the shutdown within \(Int(timeout)) s, so it was terminated. \
            VoiceOver may still be on: check Settings > Accessibility > VoiceOver.
            """
    }

    private func waitForExit(_ process: Process, seconds: TimeInterval) async {
        let deadline = Date().addingTimeInterval(seconds)
        while process.isRunning, Date() < deadline {
            try? await Task.sleep(for: .milliseconds(500))
        }
    }

    /// How long a stopped runner's xcodebuild may take to finish with the device.
    static let finishLimit: TimeInterval = 300

    /// Waits for a stopped runner's xcodebuild to exit, and stops it if it's still
    /// running after five minutes. A host that exits waits for this first
    /// (shutdownIfOwned), so xcodebuild isn't left running with no limit.
    private func finishInBackground(_ process: Process) {
        finishing = Task {
            let deadline = Date().addingTimeInterval(Self.finishLimit)
            while process.isRunning, Date() < deadline {
                try? await Task.sleep(for: .seconds(2))
            }
            if process.isRunning {
                // SIGTERM, which runner.sh passes on to xcodebuild.
                process.terminate()
                let log = configuration.logURL
                let note = """
                    VOFocus: xcodebuild was still running 5 minutes after the runner stopped, so it \
                    was interrupted. If the device stops responding (devicectl fails), unplug it and \
                    plug it back in.\n
                    """
                if let handle = try? FileHandle(forWritingTo: log) {
                    handle.seekToEndOfFile()
                    handle.write(Data(note.utf8))
                    try? handle.close()
                }
            }
            self.clearFinished(process)
        }
    }

    private func clearFinished(_ finished: Process) {
        if process === finished, !finished.isRunning { process = nil }
        finishing = nil
    }

    /// Whether this run's runner said it stopped, which it does after turning
    /// VoiceOver off.
    private func runnerReportedStop() -> Bool {
        guard let text = try? String(contentsOf: configuration.logURL, encoding: .utf8) else { return false }
        return Self.reportedStop(inLog: text)
    }

    /// The runner's own line, not a mention of it: other log lines can carry text
    /// from requests.
    static func reportedStop(inLog text: String) -> Bool {
        text.split(whereSeparator: \.isNewline).contains { $0.trimmingCharacters(in: .whitespaces) == "VOFOCUS_STOPPED" }
    }

    private func launch(freshSimulator: Bool) throws {
        let log = configuration.logURL
        try FileManager.default.createDirectory(at: log.deletingLastPathComponent(), withIntermediateDirectories: true)
        FileManager.default.createFile(atPath: log.path, contents: nil)
        let handle = try FileHandle(forWritingTo: log)

        let process = Process()
        process.executableURL = URL(filePath: "/bin/bash")
        process.arguments = [configuration.installation.root.appending(path: "scripts/runner.sh").path]
            + (configuration.device.map { ["--device", $0] } ?? [])
        process.currentDirectoryURL = configuration.installation.root
        process.environment = Shell.environment(adding: [
            "PORT": String(configuration.port),
            "VOFOCUS_BUILD_DIR": configuration.installation.buildDirectory.path,
            "SIM_NAME": configuration.simulator,
            "FRESH_SIM": freshSimulator ? "1" : "0",
            "VOFOCUS_BROADCAST": configuration.broadcast ? "1" : "0",
            // After an unexpected stop: whether VoiceOver was on before the first runner.
            "VOFOCUS_VOICEOVER_AT_START": sessionVoiceOverAtStart.map { $0 ? "1" : "0" } ?? "",
            // The host handles Ctrl-C itself: it puts settings back before stopping.
            "VOFOCUS_HOST_HANDLES_INT": "1",
        ])
        // Never inherit stdout: for an MCP server it carries the protocol.
        process.standardOutput = handle
        process.standardError = handle
        process.standardInput = FileHandle.nullDevice
        process.terminationHandler = { [weak self] exited in
            try? handle.close()
            Task { await self?.markExited(exited) }
        }
        exitedEarly = false
        unexpectedStop = nil
        wasReady = false
        launchedAt = Date()
        try process.run()
        self.process = process
        try? String(process.processIdentifier).write(to: configuration.pidURL, atomically: true, encoding: .utf8)
    }

    /// xcodebuild's line for a test process that ended unexpectedly, if the log has it.
    static func restartedTestProcess(inLog text: String?) -> String? {
        guard let text, text.contains("Restarting after unexpected exit, crash, or test timeout") else { return nil }
        return "the test process exited unexpectedly, and xcodebuild restarted it without the runner."
    }

    static func unexpectedStopReason(logError: String?, exitStatus: Int32?) -> String {
        let cause = logError.map { "From xcodebuild's log: \($0)" }
            ?? exitStatus.map { "xcodebuild exited with status \($0)." } ?? "Its log doesn't say why."
        return """
            The runner stopped unexpectedly: it was ready, then exited without being asked to \
            stop. \(cause) On the Simulator, this happens when the system stops its test \
            daemon (testmanagerd). The app's state and VoiceOver's focus are lost, and \
            VoiceOver may still be on.
            """
    }

    /// Called when `exited` ends. By then a new runner may have replaced it (a restart),
    /// and that one is still running: reading its terminationStatus would crash, and its
    /// state isn't this one's to change.
    private func markExited(_ exited: Process) async {
        guard let process, process === exited else { return }
        if (try? String(contentsOf: configuration.pidURL, encoding: .utf8)) == String(process.processIdentifier) {
            try? FileManager.default.removeItem(at: configuration.pidURL)
        }
        let up = await isUp()
        // isUp() waited: a new runner may have started meanwhile; it's not this one's.
        guard self.process === exited else { return }
        if wasReady {
            // It was ready: exiting without saying it stopped (which it does after a
            // shutdown) means something else ended it.
            if !up && !runnerReportedStop() {
                unexpectedStop = Self.unexpectedStopReason(
                    logError: lastLogError(), exitStatus: process.terminationStatus)
            }
        } else if !up && process.terminationStatus != 0 {
            // Exiting before ever answering on the port is a failed start.
            exitedEarly = true
        }
        wasReady = false
        self.process = nil
    }

    /// Something in the runner's log that needs a person: Xcode waits indefinitely for
    /// a locked device instead of failing.
    private func blockingReason() -> String? {
        // runner.sh passes only VOFocus lines through to our log; xcodebuild's own
        // messages, such as the locked-device one, are in its full log.
        // Ignore a log left over from an earlier run.
        guard let tail = fullLogText()?.suffix(6000) else { return nil }
        if tail.contains("device is locked") {
            let device = configuration.device ?? "the device"
            return "Unlock \(device) to continue: Xcode can't start the runner while it's locked."
        }
        return nil
    }

    /// The last error xcodebuild reported in this start's full log, with what to do
    /// about it when it's a known one; while starting, it's often the only clue.
    public func lastLogError() -> String? {
        fullLogText().flatMap(Self.lastError(inLog:))
    }

    static func lastError(inLog text: String) -> String? {
        let lines = text.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
        var found: String?
        for (index, line) in lines.enumerated() {
            if line == "Testing failed:", index + 1 < lines.count {
                found = lines[index + 1]
            } else if line.contains("error:") && !line.contains("exit code 0 but produced no further output") {
                found = line
            }
        }
        guard let found else { return nil }
        let message = String(found.prefix(400))
        guard let hint = hints.first(where: { found.localizedCaseInsensitiveContains($0.key) })?.value else {
            return message
        }
        return "\(message) \(hint)"
    }

    /// What to do about errors that starting on a device commonly hits.
    static let hints: KeyValuePairs<String, String> = [
        "enabling automation mode": """
            The device didn't allow UI automation in time. Usually nobody entered the passcode \
            it asks for (on the first start after it was locked or restarted): start again and \
            watch the device. Otherwise \
            check that Settings > Developer > Enable UI Automation is on and the device stays \
            unlocked. If it keeps happening, restart the device.
            """,
        "maximum number of installed apps using a free developer profile": """
            A free Apple account's team can have only 3 apps on a device, and VOFocus needs 2 \
            (the runner and the demo app or yours). Delete other apps signed by a free team from \
            the device, then start again.
            """,
        "Developer App Certificate is not trusted": """
            Trust the developer on the device: Settings > General > VPN & Device Management, \
            choose your developer certificate and tap Trust.
            """,
        "not been explicitly trusted": """
            Trust the developer on the device: Settings > General > VPN & Device Management, \
            choose your developer certificate and tap Trust.
            """,
        "Untrusted Developer": """
            Trust the developer on the device: Settings > General > VPN & Device Management, \
            choose your developer certificate and tap Trust.
            """,
        "Unable to find a destination matching": """
            Xcode doesn't see the device yet. After the device restarts, its developer \
            services can take a while to come up, over Wi-Fi especially: run \
            xcrun devicectl device info ddiServices --device <UDID> (or connect the cable), \
            then start again.
            """,
        "isn't registered in your developer account": """
            Register the device with your team once: build any app to it from Xcode with \
            that team, or add it on the Apple Developer website (Devices), then start again.
            """,
        "doesn't include the currently selected device": """
            Register the device with your team once: build any app to it from Xcode with \
            that team, or add it on the Apple Developer website (Devices), then start again.
            """,
        "provisioning profile": "Signing needs a team: run vofocus setup.",
        "No Account for Team": "Sign in to that team's account in Xcode > Settings > Accounts, or run vofocus setup.",
        "device is locked": "Unlock the device and keep it unlocked while the runner starts.",
    ]

    private func logTail(lines: Int = 25) -> String {
        guard let text = try? String(contentsOf: configuration.logURL, encoding: .utf8) else { return "" }
        return text.split(separator: "\n", omittingEmptySubsequences: false).suffix(lines).joined(separator: "\n")
    }

    /// Installs an .app on the runner's Simulator or device (a build for that platform).
    public func install(appAt path: String) async throws -> Shell.Output {
        if let mismatch = Self.platformMismatch(appAt: path, forDevice: configuration.device != nil) {
            return Shell.Output(status: 1, text: mismatch)
        }
        if let device = configuration.device {
            return try await Shell.run(["xcrun", "devicectl", "device", "install", "app", "--device", device, path])
        }
        guard let udid = try await Shell.simulatorUDID(named: configuration.simulator) else {
            return Shell.Output(status: 1, text: "No iOS 27 Simulator named \"\(configuration.simulator)\".")
        }
        return try await Shell.run(["xcrun", "simctl", "install", udid, path])
    }

    /// Whether an app with this bundle ID is on the runner's Simulator or device, or nil
    /// if that can't be found out. Check before launching: the runner can't tell, and
    /// XCUI spends minutes failing to launch a missing app.
    public func isInstalled(bundleId: String) async -> Bool? {
        do {
            if let device = configuration.device {
                let json = FileManager.default.temporaryDirectory
                    .appending(path: "vofocus-apps-\(UUID().uuidString).json")
                defer { try? FileManager.default.removeItem(at: json) }
                let output = try await Shell.run(["xcrun", "devicectl", "device", "info", "apps", "--device", device,
                                                  "--bundle-id", bundleId, "--include-all-apps", "-q", "-j", json.path])
                guard output.status == 0 else { return nil }
                struct Listing: Decodable {
                    struct Result: Decodable { struct App: Decodable {}; let apps: [App] }
                    let result: Result
                }
                return try JSONDecoder().decode(Listing.self, from: Data(contentsOf: json)).result.apps.isEmpty == false
            }
            guard let udid = try await Shell.simulatorUDID(named: configuration.simulator) else { return nil }
            // Exit 0: installed; 2: not installed; anything else (such as a shut-down
            // Simulator) says nothing either way.
            let output = try await Shell.run(["xcrun", "simctl", "get_app_container", udid, bundleId])
            switch output.status {
            case 0: return true
            case 2: return false
            default: return nil
            }
        } catch {
            return nil
        }
    }

    /// The error to show when `bundleId` isn't installed.
    public nonisolated func notInstalledMessage(_ bundleId: String) -> String {
        "\(bundleId) isn't installed on \(configuration.targetDescription). Install it first (app_install, or `install:` in a scenario), or check the bundle ID."
    }

    /// Explains why an .app built for the other platform can't be installed, instead of
    /// devicectl's code-signature error or simctl's architecture error. Nil when the app
    /// matches, or its Info.plist can't be read (the install then reports its own error).
    static func platformMismatch(appAt path: String, forDevice: Bool) -> String? {
        let plist = URL(filePath: path).appending(path: "Info.plist")
        guard let data = try? Data(contentsOf: plist),
              let info = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              let platforms = info["CFBundleSupportedPlatforms"] as? [String] else { return nil }
        let builtForSimulator = platforms.contains("iPhoneSimulator")
        if forDevice && builtForSimulator {
            return """
            \(path) is a Simulator build, so it can't be installed on a device. Build it for \
            the device (a Debug-iphoneos folder) and point `install` at that, or leave \
            `install` out to use the copy already on the device.
            """
        }
        if !forDevice && platforms.contains("iPhoneOS") && !builtForSimulator {
            return """
            \(path) is a device build, so it can't be installed on a Simulator. Build it for \
            the Simulator (a Debug-iphonesimulator folder) and point `install` at that.
            """
        }
        return nil
    }

    // MARK: - Navigation Style

    /// Sets VoiceOver's Navigation Style and remembers the original, which stop() and
    /// shutdownIfOwned() put back.
    public func setNavigationStyle(_ style: String) async throws -> RunnerClient.NavigationStyle {
        let result = try await client().navigationStyle(set: style)
        if originalNavigationStyle == nil {
            if result.previous != result.style { originalNavigationStyle = result.previous }
        } else if originalNavigationStyle == result.style {
            originalNavigationStyle = nil  // Set back already.
        }
        return result
    }

    /// Puts back the Navigation Style this manager changed. Returns what happened, or
    /// nil if it changed nothing.
    public func restoreNavigationStyle() async -> String? {
        guard let original = originalNavigationStyle else { return nil }
        // Cleared first: a second caller while this one waits (Ctrl-C during the run's
        // own cleanup) has nothing to do.
        originalNavigationStyle = nil
        do {
            _ = try await client().navigationStyle(set: original)
            return "Put VoiceOver's Navigation Style back to \(original)."
        } catch {
            originalNavigationStyle = original
            return """
                Couldn't put VoiceOver's Navigation Style back to \(original) (\(error)): change it in \
                Settings > Accessibility > VoiceOver > Navigation Style.
                """
        }
    }

    // MARK: - Posture

    /// The orientation to put back for one read before a change. A freshly booted
    /// Simulator reports "unknown" while showing portrait, so that's put back as portrait;
    /// a device lying flat ("faceUp", "faceDown") is put back lying flat.
    static func orientationToRestore(_ previous: String) -> String {
        previous == "unknown" ? "portrait" : previous
    }

    /// What the orientation and hinge were before this manager changed them (nil: not
    /// changed), so a scenario that doesn't ask for one runs with it as it was.
    public var orientationAsFound: String? { originalOrientation }
    public var hingeAsFound: String? { originalHinge }

    /// Changes the orientation and, on an iPhone Duo Simulator, the hinge, remembering
    /// what they were, which stop() and shutdownIfOwned() put back.
    public func setPosture(orientation: String?, hinge: String?) async throws -> RunnerClient.Posture {
        let result = try await client().posture(orientation: orientation, hinge: hinge)
        if orientation != nil, originalOrientation == nil, result.previousOrientation != result.orientation {
            originalOrientation = Self.orientationToRestore(result.previousOrientation)
        }
        if hinge != nil, originalHinge == nil, let previous = result.previousHinge, previous != result.hinge,
           previous != "partlyOpen" {
            originalHinge = previous
        }
        return result
    }

    /// Puts back the orientation and hinge this manager changed. Returns what happened,
    /// or nil if it changed nothing.
    public func restorePosture() async -> String? {
        let orientation = originalOrientation, hinge = originalHinge
        guard orientation != nil || hinge != nil else { return nil }
        originalOrientation = nil
        originalHinge = nil
        let what = [hinge.map { "the hinge (\($0))" }, orientation.map { "the orientation (\($0))" }]
            .compactMap { $0 }.joined(separator: " and ")
        do {
            // The hinge first: the orientation to put back is the one it had in that posture.
            if let hinge { _ = try await client().posture(hinge: hinge) }
            if let orientation {
                // Lying flat says nothing about the screen: setting faceUp after landscape
                // leaves the screen in landscape (seen on an iPad). Upright first.
                if orientation == "faceUp" || orientation == "faceDown" {
                    _ = try await client().posture(orientation: "portrait")
                }
                _ = try await client().posture(orientation: orientation)
            }
            return "Put back \(what)."
        } catch {
            return "Couldn't put back \(what) (\(error)): turn or fold the device back by hand."
        }
    }

    // MARK: - Caption Panel

    /// Turns VoiceOver's Caption Panel on, remembering whether it was off, which stop()
    /// and shutdownIfOwned() put back. Returns what happened.
    public func turnOnCaptionPanel() async throws -> String {
        captionPanelChecked = true
        // Before the attempt: a switch that flips late, after the check gave up, must
        // still be turned back off at stop. Turning off one that's off changes nothing.
        let unknown = originalCaptionPanel == nil
        if unknown { originalCaptionPanel = false }
        let result = try await client().captionPanel(set: true)
        if unknown, result.previous { originalCaptionPanel = nil }  // It was on already: leave it.
        return result.previous
            ? "VoiceOver's Caption Panel was already on."
            : "Turned on VoiceOver's Caption Panel, so screenshots and recordings show what VoiceOver says; it is turned off again when the runner stops."
    }

    // MARK: - Volume

    /// Lowers a device's volume to `level` (0 to 1) if it's louder, remembering where it
    /// was for stop() and shutdownIfOwned(). Returns what happened, or nil if nothing
    /// changed (a quieter device, or the Simulator).
    public func lowerVolume(to level: Double) async throws -> String? {
        volumeChecked = true
        let result = try await client().volume(set: level, onlyLower: true)
        if let reason = result.skipped {
            guard let previous = result.previous, let now = result.level, now < previous - 0.001 else {
                return "Left the device's volume as it is: \(reason)."
            }
            if originalVolume == nil { originalVolume = previous }
            return """
                Lowered the device's volume from \(Self.percent(previous)) to \(Self.percent(now)), then stopped: \
                \(reason). It's put back when VOFocus is done.
                """
        }
        guard let previous = result.previous, let now = result.level, now < previous - 0.001 else { return nil }
        if originalVolume == nil { originalVolume = previous }
        if result.waitsForVoiceOver == true {
            return """
                Lowering the device's volume from \(Self.percent(previous)) to \(Self.percent(now)) once VoiceOver is on \
                (VOFOCUS_VOLUME); it's put back when VOFocus is done.
                """
        }
        return """
            Lowered the device's volume from \(Self.percent(previous)) to \(Self.percent(now)) while testing \
            (VOFOCUS_VOLUME); it's put back when VOFocus is done.
            """
    }

    /// Puts the volume back if this manager lowered it. Returns what happened, or nil.
    public func restoreVolume() async -> String? {
        volumeChecked = false
        guard let original = originalVolume else { return nil }
        originalVolume = nil
        do {
            let result = try await client().volume(set: original)
            if let reason = result.skipped {
                let reached = result.level.map { " (it's at \(Self.percent($0)))" } ?? ""
                return "Couldn't put the device's volume back up to \(Self.percent(original))\(reached): \(reason). Turn it up by hand."
            }
            return "Put the device's volume back to \(Self.percent(result.level ?? original))."
        } catch {
            return "Couldn't put the device's volume back to \(Self.percent(original)) (\(error))."
        }
    }

    static func percent(_ level: Double) -> String { "\(Int((level * 100).rounded()))%" }

    /// Turns the Caption Panel back off if this manager turned it on. Returns what
    /// happened, or nil if it changed nothing.
    public func restoreCaptionPanel() async -> String? {
        captionPanelChecked = false
        guard originalCaptionPanel == false else { return nil }
        originalCaptionPanel = nil
        do {
            // After a failed attempt to turn it on, it's usually still off: say so.
            let result = try await client().captionPanel(set: false)
            return result.previous
                ? "Turned VoiceOver's Caption Panel back off."
                : "VoiceOver's Caption Panel is off, as it was."
        } catch {
            originalCaptionPanel = false
            return """
                Couldn't turn VoiceOver's Caption Panel back off (\(error)): turn it off in \
                Settings > Accessibility > VoiceOver > Caption Panel.
                """
        }
    }

    /// Call when the host process exits: puts back the Navigation Style, orientation,
    /// hinge, Caption Panel and volume if this manager changed them, stops the runner if this manager started it, and waits for
    /// a stopped runner's xcodebuild to finish with the device (up to 5 minutes), so
    /// it isn't left running. `progress` hears what it's waiting for.
    public func shutdownIfOwned(progress: (@Sendable (String) -> Void)? = nil) async {
        if let restored = await restoreNavigationStyle() { progress?(restored) }
        if let restored = await restorePosture() { progress?(restored) }
        if let restored = await restoreCaptionPanel() { progress?(restored) }
        if let restored = await restoreVolume() { progress?(restored) }
        if process != nil {
            let message = await stop(timeout: 30)
            if !message.hasPrefix("Runner stopped") { progress?(message) }
        }
        await finishing?.value
    }
}
