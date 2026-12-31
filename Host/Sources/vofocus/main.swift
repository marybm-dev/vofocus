import Foundation
import VOFocusAudio
import VOFocusKit
import VOFocusScenarios

let usage = """
    vofocus: check real VoiceOver focus order with YAML scenarios.

    USAGE
      vofocus run <scenario files or folders>... [options]
          Run scenarios and report pass or fail. Exits 1 if any scenario fails.
      vofocus demo [<demo scenario names>...] [options]
          Build VOFocus's demo app and run its scenarios (or the ones named, such as
          static-order), to try VOFocus or check a setup. Takes run's options. The
          build goes where the runner's does (~/Library/Caches/vofocus when installed).
      vofocus record <scenario file> [--write] [options]
          Run a scenario and fill in its expectations with what VoiceOver actually said.
          Prints the YAML, or overwrites the file with --write. Review the result before
          approving it: the recording is whatever VoiceOver did, bugs included. Comments
          in the file aren't kept.
      vofocus setup [--team <ID>] [--device <name or UDID>] [--bundle-prefix <prefix>]
          Set up a physical device (the Simulator needs none). In a terminal, it walks
          you through choosing the device and the team that signs the runner, checks
          the device and prints the commands to use. With --team it saves that team;
          with --device it checks that device. Otherwise it shows the current settings.
          The bundle prefix defaults to dev.vofocus.<team ID>.
      vofocus --version

    OPTIONS
      --device <name or UDID>  Run on a connected device instead of a Simulator
                               (or set VOFOCUS_DEVICE). A device louder than 25% is
                               turned down for the run and back up afterwards; set
                               VOFOCUS_VOLUME to another percent, or to keep
      --simulator <name>       Simulator name, on the newest iOS 27 runtime
                               (default "iPhone 18 Pro")
      --port <number>          Runner port (default 8740)
      --keep-runner            Leave the runner running afterwards, to save start-up
                               time on the next run
      --retries <number>       run: rerun a failed scenario up to this many times
                               (a scenario's own `retries` wins if higher)
      --junit <file>           run: write a JUnit XML report, for CI
      --video <folder>         run: record a video of each scenario, with captions
                               (WebVTT) of what VoiceOver said at each step, into the
                               folder. VoiceOver's Caption Panel is on for the run. No
                               sound, so it needs no macOS permission (as in CI)
      --video-sound            run: give the videos VoiceOver's speech and sounds, and
                               report what was actually heard at each step
                               (<scenario>.wav and a JSON timeline beside the video). On
                               the Simulator, macOS asks once for permission to record
                               system audio. On a device, videos come from VOFocus's
                               broadcast extension, over the cable or Wi-Fi, and iOS
                               shows its recording indicator
      --navigation-style <flat|grouped>
                               Set VoiceOver's Navigation Style in the device's Settings
                               for the run, and put it back afterwards. Scenarios with
                               `navigationStyle: grouped` run only with grouped; the
                               rest only without it (or with flat)
      --orientation <portrait|portraitUpsideDown|landscapeLeft|landscapeRight>
                               Turn the device (or Simulator) for the run, and put it
                               back afterwards. A scenario's own `orientation:` wins
      --posture <folded|open>  iPhone Duo: fold or open it for the run (the Simulator;
                               a physical Duo must already be so), and put it back
                               afterwards. A scenario's own `posture:` wins
      --write                  record: overwrite the scenario file
      --team <ID>              setup: your 10-character Apple developer team ID
      --bundle-prefix <prefix> setup: bundle ID prefix for the runner
      -h, --help               Show this help

    Exit status: 0 all passed, 1 a scenario failed, 2 usage or setup error.
    """

struct UsageError: Error, CustomStringConvertible {
    let description: String
    init(_ description: String) { self.description = description }
}

struct RuntimeError: Error, CustomStringConvertible {
    let description: String
    init(_ description: String) { self.description = description }
}

/// Parsed command-line options.
struct Options {
    var paths: [String] = []
    var device: String?
    var simulator = "iPhone 18 Pro"
    var port = 8740
    var keepRunner = false
    var retries = 0
    var junit: String?
    var video: String?
    var videoSound = false
    var write = false
    var team: String?
    var bundlePrefix: String?
    var navigationStyle: String?
    var orientation: String?
    var posture: String?

    static let valueOptions: Set = ["--device", "--simulator", "--port", "--retries", "--junit", "--video", "--team",
                                    "--bundle-prefix", "--navigation-style", "--orientation", "--posture"]
    static let flags: Set = ["--keep-runner", "--write", "--video-sound"]

    /// Parses options in any order; `--name=value` and `--name value` both work.
    static func parse(_ arguments: ArraySlice<String>, allowed: Set<String>) throws -> Options {
        var options = Options()
        var rest = arguments[...]
        while let argument = rest.popFirst() {
            guard argument.hasPrefix("--") else {
                options.paths.append(argument)
                continue
            }
            var name = argument
            var inlineValue: String?
            if let equals = argument.firstIndex(of: "=") {
                name = String(argument[..<equals])
                inlineValue = String(argument[argument.index(after: equals)...])
            }
            if name == "--audio" {
                throw UsageError("--audio was removed in 1.0: use --video <folder> --video-sound, which reports what was heard")
            }
            guard allowed.contains(name) else { throw UsageError("unknown option \(name)") }
            if flags.contains(name) {
                if name == "--keep-runner" { options.keepRunner = true }
                if name == "--write" { options.write = true }
                if name == "--video-sound" { options.videoSound = true }
                continue
            }
            guard let value = inlineValue ?? rest.popFirst() else { throw UsageError("\(name) needs a value") }
            switch name {
            case "--device": options.device = value
            case "--simulator": options.simulator = value
            case "--port":
                guard let port = Int(value) else { throw UsageError("--port needs a number") }
                options.port = port
            case "--retries":
                guard let retries = Int(value), retries >= 0 else { throw UsageError("--retries needs a number") }
                options.retries = retries
            case "--junit": options.junit = value
            case "--video": options.video = value
            case "--team": options.team = value
            case "--bundle-prefix": options.bundlePrefix = value
            case "--navigation-style":
                guard ["flat", "grouped"].contains(value) else { throw UsageError("--navigation-style is flat or grouped") }
                options.navigationStyle = value
            case "--orientation":
                guard let match = Scenario.orientations.first(where: { $0.lowercased() == value.lowercased() }) else {
                    throw UsageError("--orientation is \(Scenario.orientations.joined(separator: ", "))")
                }
                options.orientation = match
            case "--posture":
                guard Scenario.postures.contains(value.lowercased()) else { throw UsageError("--posture is folded or open") }
                options.posture = value.lowercased()
            default: break
            }
        }
        return options
    }

    /// --device, else $VOFOCUS_DEVICE; nil for the Simulator.
    var resolvedDevice: String? {
        device ?? ProcessInfo.processInfo.environment["VOFOCUS_DEVICE"].flatMap { $0.isEmpty ? nil : $0 }
    }

    func makeManager() throws -> RunnerManager {
        guard let installation = Installation.locate() else {
            throw RuntimeError(Installation.notFoundMessage)
        }
        let device = resolvedDevice
        // On a device, videos come from VOFocus's broadcast extension in the runner app.
        return RunnerManager(configuration: .init(installation: installation, port: port, simulator: simulator, device: device,
                                                  broadcast: video != nil && device != nil))
    }
}

func note(_ message: String) {
    FileHandle.standardError.write(Data((message + "\n").utf8))
}

/// Starts the runner (or attaches to one) and waits until it's ready.
func readyRunner(_ manager: RunnerManager) async throws -> RunnerClient {
    note("Starting the runner on \(manager.configuration.targetDescription)…")
    if let startNote = manager.configuration.startNote { note(startNote) }
    let started = Date()
    var lastNote: String?
    while true {
        switch try await manager.start(wait: 30) {
        case .waitingForUser(let reason):
            if reason != lastNote { note(reason) }
            lastNote = reason
            guard Date().timeIntervalSince(started) < 900 else {
                throw RuntimeError("The runner didn't start within 15 minutes: \(reason)")
            }
        case .ready:
            note("Runner ready (\(Int(Date().timeIntervalSince(started))) s).")
            return try await manager.client()
        case .failed(let logTail):
            throw RuntimeError("The runner failed to start. End of its log:\n\(logTail)")
        case .stoppedUnexpectedly:
            // start() starts it again; this only shows while that's under way.
            continue
        case .finishing:
            note("  the last runner is still finishing with the device; waiting for it…")
        case .starting, .stopped:
            guard Date().timeIntervalSince(started) < 900 else {
                throw RuntimeError("The runner didn't start within 15 minutes; see \(manager.configuration.logURL.path).")
            }
            var line = "  still starting (\(Int(Date().timeIntervalSince(started))) s)…"
            if let error = await manager.lastLogError(), error != lastNote {
                line += "\n  last error in xcodebuild's log: \(error)"
                lastNote = error
            }
            note(line)
        }
    }
}

/// Collects scenario files from files and folders (*.yml, *.yaml), sorted by path.
func scenarioFiles(_ paths: [String]) throws -> [URL] {
    var files: [URL] = []
    for path in paths {
        let url = URL(filePath: path).standardizedFileURL
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory) else {
            throw UsageError("no such file or folder: \(path)")
        }
        if isDirectory.boolValue {
            let contents = try FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: nil)
            files += contents.filter { ["yml", "yaml"].contains($0.pathExtension) }
        } else {
            files.append(url)
        }
    }
    return files.sorted { $0.path < $1.path }
}

/// Installs a scenario's app, if it names one.
func installIfNeeded(_ scenario: Scenario, manager: RunnerManager) async throws {
    guard let install = scenario.install else { return }
    let base = scenario.file?.deletingLastPathComponent() ?? URL(filePath: FileManager.default.currentDirectoryPath)
    let path = install.hasPrefix("/") ? install : base.appending(path: install).standardizedFileURL.path
    let output = try await manager.install(appAt: path)
    guard output.status == 0 else { throw RuntimeError("Installing \(path) failed:\n\(output.text)") }
}

/// A failed result if the scenario's app isn't installed, without trying to launch it
/// (XCUI spends minutes on that). Nil if it's installed or that can't be told.
func missingApp(_ scenario: Scenario, _ manager: RunnerManager) async -> ScenarioResult? {
    guard await manager.isInstalled(bundleId: scenario.bundleId) == false else { return nil }
    return .launchFailed(scenario, manager.notInstalledMessage(scenario.bundleId))
}

// MARK: - Navigation Style

/// With --navigation-style, sets VoiceOver's Navigation Style in the device's Settings
/// for the run. The manager remembers the original and puts it back
/// (restoreNavigationStyle, or when the runner stops, also after Ctrl-C).
func applyNavigationStyle(_ options: Options, _ manager: RunnerManager) async throws {
    guard let wanted = options.navigationStyle else { return }
    let result = try await manager.setNavigationStyle(wanted)
    guard result.previous != result.style else {
        note("VoiceOver's Navigation Style is already \(wanted).")
        return
    }
    note("Set VoiceOver's Navigation Style to \(wanted) (was \(result.previous)); it's put back after the run.")
}

func restoreNavigationStyle(_ manager: RunnerManager) async {
    if let message = await manager.restoreNavigationStyle() { note(message) }
}

/// With --video, turns on VoiceOver's Caption Panel so the videos show what VoiceOver
/// says. Like the Navigation Style, it's put back after the run.
func turnOnCaptionPanel(_ manager: RunnerManager) async {
    do {
        note(try await manager.turnOnCaptionPanel())
    } catch {
        note("Couldn't turn on VoiceOver's Caption Panel (\(error)); the videos won't show what VoiceOver says.")
    }
}

/// On a device, turns the volume down to VOFOCUS_VOLUME (25% by default) if it's
/// louder, since VoiceOver is loud at full volume. It's put back after the run.
func lowerVolume(_ manager: RunnerManager) async {
    guard manager.configuration.device != nil,
          let level = VolumeSetting.level(ProcessInfo.processInfo.environment["VOFOCUS_VOLUME"]) else { return }
    do {
        if let message = try await manager.lowerVolume(to: level) { note(message) }
    } catch {
        note("Couldn't lower the device's volume (\(error)).")
    }
}

/// Turns or folds the device as `scenario` asks, or as the run's --orientation and
/// --posture ask. Each is decided on its own: one neither asks for goes back to how it
/// was before the run, if an earlier scenario changed it. Returns why the scenario
/// can't run this way (a physical iPhone Duo can't be folded or opened by a test), or nil.
func applyPosture(_ scenario: Scenario?, _ options: Options, _ manager: RunnerManager) async -> String? {
    let orientation = scenario?.orientation ?? options.orientation
    let posture = scenario?.posture ?? options.posture
    guard orientation != nil || posture != nil else {
        if let message = await manager.restorePosture() { note(message) }
        return nil
    }
    // What neither asks for goes back to how it was.
    let asFound = (orientation: await manager.orientationAsFound, hinge: await manager.hingeAsFound)
    // Lying flat is put back upright first (see restorePosture): faceUp alone doesn't turn the screen.
    let flat = ["faceUp", "faceDown"]
    let restoring = (orientation == nil ? asFound.orientation.map { flat.contains($0) ? "portrait" : $0 } : nil,
                     posture == nil ? asFound.hinge : nil)
    if restoring.0 != nil || restoring.1 != nil {
        _ = try? await manager.setPosture(orientation: restoring.0, hinge: restoring.1)
    }
    do {
        let result = try await manager.setPosture(orientation: orientation, hinge: posture)
        var changed: [String] = []
        if posture != nil, result.previousHinge != result.hinge { changed.append("\(result.hinge ?? "-")") }
        if orientation != nil, result.previousOrientation != result.orientation { changed.append(result.orientation) }
        if !changed.isEmpty { note("Set the device to \(changed.joined(separator: ", ")); it's put back after the run.") }
        return nil
    } catch {
        let reason = (error as? RunnerFailure)?.message ?? "\(error)"
        return "needs \([posture, orientation].compactMap { $0 }.joined(separator: ", ")): \(reason)"
    }
}

func restoreSettings(_ manager: RunnerManager) async {
    await restoreNavigationStyle(manager)
    if let message = await manager.restorePosture() { note(message) }
    if let message = await manager.restoreCaptionPanel() { note(message) }
    if let message = await manager.restoreVolume() { note(message) }
}

/// Why a scenario can't run with this run's Navigation Style, or nil if it can.
/// Without --navigation-style, the device is assumed to be on the default, flat.
func navigationStyleMismatch(_ scenario: Scenario, _ options: Options) -> String? {
    let needed = scenario.navigationStyle ?? "flat"
    guard needed != (options.navigationStyle ?? "flat") else { return nil }
    return "needs Navigation Style \(needed) (--navigation-style \(needed))"
}

/// Runs `body`, then stops the runner if this process started it (unless
/// --keep-runner), also when `body` throws: a failed install or a runner that never
/// came up would otherwise leave it running, with VoiceOver on.
func stoppingRunner<T>(_ manager: RunnerManager, _ options: Options, _ body: () async throws -> T) async throws -> T {
    let interrupts = handleInterrupts(manager, options)
    defer {
        interrupts.cancel()
        signal(SIGINT, SIG_DFL)
    }
    do {
        let value = try await body()
        await stopIfInterrupted()
        if !options.keepRunner { await manager.shutdownIfOwned(progress: note) }
        return value
    } catch {
        await stopIfInterrupted()
        if !options.keepRunner { await manager.shutdownIfOwned(progress: note) }
        throw error
    }
}

/// Set on the first Ctrl-C. Only the signal handler's serial queue sets it.
final class Flag: @unchecked Sendable { var isSet = false }
let interrupted = Flag()

/// After Ctrl-C, the run's own results are beside the point: wait for the handler,
/// which cleans up and exits with 130.
func stopIfInterrupted() async {
    while interrupted.isSet { try? await Task.sleep(for: .seconds(60)) }
}

/// Ctrl-C during a run puts back what the run changed and stops the runner (so
/// VoiceOver turns off) before quitting; runner.sh leaves Ctrl-C to us. A second
/// Ctrl-C quits at once.
func handleInterrupts(_ manager: RunnerManager, _ options: Options) -> any DispatchSourceSignal {
    signal(SIGINT, SIG_IGN)
    let stopping = interrupted
    let source = DispatchSource.makeSignalSource(signal: SIGINT, queue: DispatchQueue(label: "vofocus.interrupts"))
    source.setEventHandler {
        if stopping.isSet {
            note("Quitting now. VoiceOver may still be on: turn it off in Settings > Accessibility > VoiceOver.")
            exit(130)
        }
        stopping.isSet = true
        note(options.keepRunner
             ? "Stopping: putting settings back (Ctrl-C again to quit now)…"
             : "Stopping: putting settings back and turning VoiceOver off (Ctrl-C again to quit now)…")
        Task {
            if options.keepRunner {
                await restoreNavigationStyle(manager)
            } else {
                await manager.shutdownIfOwned(progress: note)
            }
            exit(130)
        }
    }
    source.resume()
    return source
}

// MARK: - Commands

/// Returns the exit status: 0 if every scenario passed or was skipped, 1 otherwise.
func runCommand(_ options: Options) async throws -> Int32 {
    let files = try scenarioFiles(options.paths)
    guard !files.isEmpty else { throw UsageError("no scenario files given or found") }
    let scenarios = try files.map { try Scenario.load(from: $0) }

    let manager = try options.makeManager()
    let results = try await stoppingRunner(manager, options) { try await runScenarios(scenarios, options, manager) }
    Report.printSummary(results)
    if let junit = options.junit {
        try Report.junit(results, target: manager.configuration.targetDescription)
            .write(toFile: junit, atomically: true, encoding: .utf8)
        note("JUnit report: \(junit)")
    }
    return results.contains { $0.skipped == nil && !$0.passed } ? 1 : 0
}

func runScenarios(_ scenarios: [Scenario], _ options: Options, _ manager: RunnerManager) async throws -> [ScenarioResult] {
    let onDevice = manager.configuration.device != nil
    let client = try await readyRunner(manager)
    let runner = ScenarioRunner(client: client)
    do {
        await lowerVolume(manager)
        try await applyNavigationStyle(options, manager)
        if options.video != nil { await turnOnCaptionPanel(manager) }
        let results = try await runScenarios(scenarios, options, manager, runner, onDevice: onDevice)
        await restoreSettings(manager)
        return results
    } catch {
        await restoreSettings(manager)
        throw error
    }
}

func runScenarios(_ scenarios: [Scenario], _ options: Options, _ manager: RunnerManager, _ runner: ScenarioRunner,
                  onDevice: Bool) async throws -> [ScenarioResult] {
    var runner = runner
    var restarted = false
    var results: [ScenarioResult] = []
    var video: VideoCapture?
    if let folder = options.video {
        video = try await VideoCapture.prepare(folder: folder, sound: options.videoSound, simulatorName: options.simulator,
                                               device: manager.configuration.device, runner: try await manager.client())
    }

    var warmedUp = false
    for scenario in scenarios {
        if interrupted.isSet { break }
        if scenario.deviceOnly && !onDevice {
            let skipped = ScenarioResult(scenario: scenario, steps: [], seconds: 0, skipped: "device only", attempts: 0)
            Report.print(skipped)
            results.append(skipped)
            continue
        }
        if let reason = navigationStyleMismatch(scenario, options) {
            let skipped = ScenarioResult(scenario: scenario, steps: [], seconds: 0, skipped: reason, attempts: 0)
            Report.print(skipped)
            results.append(skipped)
            continue
        }
        if let reason = await applyPosture(scenario, options, manager) {
            let skipped = ScenarioResult(scenario: scenario, steps: [], seconds: 0, skipped: reason, attempts: 0)
            Report.print(skipped)
            results.append(skipped)
            continue
        }
        try await installIfNeeded(scenario, manager: manager)
        if let missing = await missingApp(scenario, manager) {
            Report.print(missing)
            results.append(missing)
            continue
        }
        if !warmedUp {
            warmedUp = true
            if await manager.launchedRunner { await warmUp(scenario, runner: try await manager.client()) }
        }
        var attempts = 0
        var result: ScenarioResult
        var heard: (any Sendable)?
        var recorded: ScreenRecording?
        repeat {
            attempts += 1
            let run: () async -> ScenarioResult = { await runner.run(scenario) }
            if let video {
                (result, recorded) = await video.record(scenario, run)
            } else {
                result = await run()
            }
            // The runner stopped mid-scenario, not because of the app: start it again
            // (once per run) and run the scenario again from the start.
            if !result.passed, !restarted, !interrupted.isSet,
               case .stoppedUnexpectedly(let reason) = await manager.state() {
                restarted = true
                note(reason + " Starting it again and running this scenario again (once per run).")
                runner = ScenarioRunner(client: try await readyRunner(manager))
                await lowerVolume(manager)
                try await applyNavigationStyle(options, manager)
                _ = await applyPosture(scenario, options, manager)
                if options.video != nil { await turnOnCaptionPanel(manager) }
                attempts -= 1
                continue
            }
        } while !result.passed && attempts <= max(options.retries, scenario.retries) && !interrupted.isSet
        result = ScenarioResult(scenario: result.scenario, steps: result.steps, seconds: result.seconds,
                                skipped: nil, attempts: attempts, started: result.started)
        if interrupted.isSet { break }
        if let video, let recorded { heard = await video.heard(scenario, result, recorded) }
        Report.print(result)
        if let report = heard as? AudioReport { report.print(for: result) }
        recorded?.print()
        results.append(result)
    }
    return results
}

/// On a runner this run just started, VoiceOver can take minutes to work on a slow CI
/// Simulator: launches take most of a minute and its first moves say nothing (seen on
/// GitHub-hosted runners for about 5 minutes). Before the first scenario, this launches
/// its app and moves VoiceOver until it speaks after two launches in a row (one isn't
/// enough there: the next launches still failed), for up to 6 minutes, so the
/// scenario's retries aren't spent waiting. Elsewhere that costs a few seconds.
func warmUp(_ scenario: Scenario, runner: RunnerClient) async {
    let clock = ContinuousClock()
    let start = clock.now
    var tries = 0
    var inARow = 0
    while clock.now - start < .seconds(360), !interrupted.isSet {
        tries += 1
        if (try? await runner.launch(bundleId: scenario.bundleId, arguments: scenario.arguments,
                                     environment: scenario.environment)) != nil,
           let moved = try? await runner.move("next"), !moved.utterance.isEmpty {
            inARow += 1
            if inARow == 2 {
                if tries > 2 { note("VoiceOver is ready (\(Int((clock.now - start).components.seconds)) s, \(tries) tries).") }
                return
            }
            continue
        }
        inARow = 0
        if tries == 1 { note("Waiting for VoiceOver to start speaking…") }
        try? await Task.sleep(for: .seconds(5))
    }
    note("VoiceOver still wasn't speaking after 6 minutes; running the scenarios anyway.")
}

func recordCommand(_ options: Options) async throws -> Int32 {
    guard options.paths.count == 1 else { throw UsageError("record takes exactly one scenario file") }
    let url = URL(filePath: options.paths[0]).standardizedFileURL
    // Run with ${NAME} placeholders replaced, but write back the version that keeps them.
    let scenario = try Scenario.load(from: url)
    let template = try Scenario.loadTemplate(from: url)

    let manager = try options.makeManager()
    // Start the runner first: it boots the Simulator, which installing needs.
    if let reason = navigationStyleMismatch(scenario, options) {
        throw UsageError("this scenario \(reason)")
    }
    let result = try await stoppingRunner(manager, options) {
        let client = try await readyRunner(manager)
        let runner = ScenarioRunner(client: client)
        do {
            try await applyNavigationStyle(options, manager)
            if let reason = await applyPosture(scenario, options, manager) {
                throw UsageError("this scenario \(reason)")
            }
            try await installIfNeeded(scenario, manager: manager)
            var result = await missingApp(scenario, manager)
            if result == nil { result = await runner.run(scenario) }
            await restoreNavigationStyle(manager)
            if let message = await manager.restorePosture() { note(message) }
            return result!
        } catch {
            await restoreNavigationStyle(manager)
            if let message = await manager.restorePosture() { note(message) }
            throw error
        }
    }
    Report.print(result)

    let yaml = ScenarioWriter.yaml(for: template, recordedFrom: result)
    if options.write {
        try yaml.write(to: url, atomically: true, encoding: .utf8)
        note("Wrote \(url.path). Review the changes (git diff) before committing.")
    } else {
        print(yaml, terminator: "")
    }
    if !result.passed {
        note("Note: a step failed, so later steps weren't recorded.")
        return 1
    }
    return 0
}

// MARK: - Demo

/// Builds the demo app from the installed (or checked-out) sources and runs the demo
/// scenarios against it, or the ones named.
func demoCommand(_ options: Options) async throws -> Int32 {
    guard let installation = Installation.locate() else { throw RuntimeError(Installation.notFoundMessage) }
    let folder = Demo.scenarios(in: installation)
    let paths: [String]
    do {
        paths = try Demo.scenarioPaths(options.paths, in: folder)
    } catch let error as Demo.UnknownScenarios {
        throw UsageError(error.description)
    }
    guard !Demo.scenarioNames(in: folder).isEmpty else {
        throw RuntimeError("No demo scenarios in \(folder.path). Reinstall VOFocus, or run from a checkout.")
    }

    let device = options.resolvedDevice
    note("Building the demo app for \(device.map { "device \($0)" } ?? "Simulator \(options.simulator)") "
        + "into \(installation.buildDirectory.path)…")
    let process = Process()
    process.executableURL = URL(filePath: "/bin/bash")
    process.arguments = [Demo.buildScript(in: installation).path] + (device.map { ["--device", $0] } ?? [])
    var environment = ProcessInfo.processInfo.environment
    environment["VOFOCUS_BUILD_DIR"] = installation.buildDirectory.path
    environment["SIM_NAME"] = options.simulator
    process.environment = environment
    let pipe = Pipe()
    process.standardOutput = pipe  // build progress and errors go to our stderr
    try process.run()
    let output = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
    process.waitUntilExit()
    guard process.terminationStatus == 0, let demo = Demo.buildResult(output) else {
        let hint = device.map {
            " If it says it can't find the device: after a restart, its developer services can take a while to come up; run xcrun devicectl device info ddiServices --device \($0), then try again."
        } ?? ""
        throw RuntimeError("Building the demo app failed (exit \(process.terminationStatus)); see the output above.\(hint)")
    }
    for (name, value) in demo { setenv(name, value, 1) }

    var options = options
    options.paths = paths
    return try await runCommand(options)
}

// MARK: - Setup

/// Writes (or, without --team, shows) the signing settings runner.sh uses for devices.
func setupCommand(_ options: Options) async throws -> Int32 {
    guard options.paths.isEmpty else { throw UsageError("setup takes no file arguments") }
    if options.team == nil, options.bundlePrefix != nil { throw UsageError("--bundle-prefix needs --team") }
    if options.team == nil, options.device == nil {
        // A person at a terminal gets the guided setup; anything else (an agent, a
        // script, brew test) gets the current settings and what to choose from.
        if isatty(0) == 1 && isatty(1) == 1 { return try await guidedSetup(options) }
        await printSetupStatus()
        return 0
    }
    // Flags are the confirmation: save what was given and check the device.
    if let team = options.team { try saveSigning(team: team, bundlePrefix: options.bundlePrefix) }
    if let device = options.device {
        let devices = (try? await DeviceCheck.physicalDevices()) ?? []
        let found = devices.first { $0.udid == device || $0.name == device }
        let ready = await printChecks(for: found?.name ?? device, udid: found?.udid ?? device)
        printNextSteps(udid: found?.udid ?? device)
        return ready ? 0 : 1
    }
    return 0
}

/// The interactive setup: device, checks, team, then the commands to use. Nothing is
/// chosen without the person confirming it.
func guidedSetup(_ options: Options) async throws -> Int32 {
    print("VOFocus setup, for running checks on an iPhone or iPad. The Simulator needs none of it.\n")

    // 1. The device.
    let devices = (try? await DeviceCheck.physicalDevices()) ?? []
    guard !devices.isEmpty else {
        print("""
            No iPhone or iPad is known to this Mac. Connect one with USB, unlock it and tap Trust, \
            then run vofocus setup again.
            """)
        return 1
    }
    print("1. Device")
    for (index, device) in devices.enumerated() {
        print("   \(index + 1)) \(device.nameAndModel)\(device.osVersion.map { ", iOS \($0)" } ?? "") (\(device.udid))")
    }
    guard let device = choose(from: devices, prompt: "   Which device?"),
          confirm("   Use \(device.name) (\(device.udid))?") else {
        print("Nothing saved.")
        return 1
    }

    // 2. What the runner needs on it.
    print("\n2. Checking \(device.name)…")
    let ready = await printChecks(for: device.name, udid: device.udid)

    // 3. The team that signs the runner.
    print("\n3. Signing team")
    let teams = await DeviceCheck.xcodeTeams()
    if let saved = try? String(contentsOf: Installation.signingConfigURL(), encoding: .utf8),
       let line = saved.split(separator: "\n").first(where: { $0.hasPrefix("DEVELOPMENT_TEAM") }) {
        print("   Saved now: \(line)")
    }
    if teams.isEmpty {
        print("""
               Xcode has no signed-in accounts. Add your Apple Account in Xcode > Settings > Accounts \
               (a free one works), then run vofocus setup again.
            """)
        return 1
    }
    print("   The runner is a UI test app signed with one of your teams. Teams in Xcode:")
    for (index, team) in teams.enumerated() {
        let recommended = index == 0 && team.isPersonal ? ", recommended" : ""
        print("   \(index + 1)) \(team.name) (\(team.id)): \(team.note)\(recommended)")
    }
    guard let team = choose(from: teams, prompt: "   Which team?") else {
        print("Nothing saved.")
        return 1
    }
    if !team.isPersonal {
        print("   Note: \(team.name) is an organization's team. Use it only if you're allowed to register apps in it.")
    }
    guard confirm("   Sign the VOFocus runner with \(team.name) (\(team.id))?") else {
        print("Signing not changed.")
        return 1
    }
    try saveSigning(team: team.id, bundlePrefix: options.bundlePrefix)

    // 4. How to use it.
    print("\n4. Using it")
    printNextSteps(udid: device.udid)
    if !ready { print("\nFix the problems under 2 first, then run vofocus setup again to check.") }
    return ready ? 0 : 1
}

/// Prints each check for the device and returns whether it's ready.
func printChecks(for name: String, udid: String) async -> Bool {
    let problems = await DeviceCheck.problems(for: udid)
    if problems.isEmpty {
        print("   ✓ connected and trusts this Mac   ✓ Developer Mode on   ✓ unlocked")
    } else {
        for problem in problems { print("   ✗ \(problem)") }
    }
    print("   Also turn on Settings > Developer > Enable UI Automation on \(name); VOFocus can't check it.")
    return problems.isEmpty
}

func printNextSteps(udid: String) {
    let mcp = Installation.sibling("vofocus-mcp") ?? "vofocus-mcp"
    print("""
           Run checks on it from a terminal or CI:
             vofocus run <scenarios> --device \(udid)
           Let an agent use it: add the server once (skip this if you have), then restart the agent
           session. Ask it to use this device; it finds it with the devices tool.
             claude mcp add vofocus -- "\(mcp)"
        """)
}

func printSetupStatus() async {
    let url = Installation.signingConfigURL()
    if let saved = try? String(contentsOf: url, encoding: .utf8) {
        print("Device signing (\(url.path)):")
        for line in saved.split(separator: "\n") where !line.hasPrefix("//") { print("  \(line)") }
    } else {
        print("No device signing set up; the Simulator needs none. For a device, run vofocus setup in a terminal,")
        print("or: vofocus setup --team <team ID> --device <name or UDID>")
    }
    let teams = await DeviceCheck.xcodeTeams()
    if !teams.isEmpty {
        print("Teams in Xcode (recommended first; confirm the choice with the user):")
        for team in teams { print("  \(team.id)  \(team.name): \(team.note)") }
    }
    let devices = (try? await DeviceCheck.physicalDevices()) ?? []
    if !devices.isEmpty {
        print("Devices (confirm which one with the user):")
        for device in devices { print("  \(device.udid)  \(device.nameAndModel)\(device.osVersion.map { ", iOS \($0)" } ?? "")") }
    }
    if let installation = Installation.locate() {
        print("Runner files: \(installation.root.path)")
        print("Builds, logs and tokens: \(installation.buildDirectory.path)")
    }
}

func saveSigning(team: String, bundlePrefix: String?) throws {
    guard team.range(of: #"^[A-Z0-9]{10}$"#, options: .regularExpression) != nil else {
        throw UsageError("--team needs a 10-character team ID such as ABCDE12345")
    }
    if let prefix = bundlePrefix,
       prefix.range(of: #"^[A-Za-z0-9-]+(\.[A-Za-z0-9-]+)+$"#, options: .regularExpression) == nil {
        throw UsageError("--bundle-prefix needs a reverse-DNS prefix such as com.example.vofocus")
    }
    let url = Installation.signingConfigURL()
    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Installation.signingConfig(team: team, bundlePrefix: bundlePrefix).write(to: url, atomically: true, encoding: .utf8)
    print("   Saved signing to \(url.path). The next runner start on a device uses it.")
}

/// Asks for a number from a list; Return picks the first.
func choose<T>(from items: [T], prompt: String) -> T? {
    print("\(prompt) [1-\(items.count), Return for 1] ", terminator: "")
    fflush(stdout)
    guard let answer = readLine()?.trimmingCharacters(in: .whitespaces) else { return nil }
    if answer.isEmpty { return items.first }
    guard let number = Int(answer), (1...items.count).contains(number) else { return nil }
    return items[number - 1]
}

/// Asks a yes/no question; only an explicit yes counts.
func confirm(_ question: String) -> Bool {
    print("\(question) [y/N] ", terminator: "")
    fflush(stdout)
    return ["y", "yes"].contains(readLine()?.trimmingCharacters(in: .whitespaces).lowercased() ?? "")
}

// MARK: - Main

// Line-buffer stdout so results and stderr notes stay in order when piped (as in CI).
setvbuf(stdout, nil, _IOLBF, 0)

let arguments = CommandLine.arguments.dropFirst()
do {
    if arguments.first == "--version" || arguments.first == "version" {
        print(Installation.version)
        exit(0)
    }
    guard let command = arguments.first, !["-h", "--help", "help"].contains(command) else {
        print(usage)
        exit(arguments.isEmpty ? 2 : 0)
    }
    let rest = arguments.dropFirst()
    if rest.contains(where: { $0 == "-h" || $0 == "--help" }) {
        print(usage)
        exit(0)
    }
    switch command {
    case "run", "demo":
        let allowed: Set = ["--device", "--simulator", "--port", "--keep-runner", "--retries", "--junit",
                            "--video", "--video-sound", "--navigation-style", "--orientation", "--posture"]
        let options = try Options.parse(rest, allowed: allowed)
        if options.videoSound && options.video == nil { throw UsageError("--video-sound goes with --video <folder>") }
        exit(try await command == "demo" ? demoCommand(options) : runCommand(options))
    case "record":
        let allowed: Set = ["--device", "--simulator", "--port", "--keep-runner", "--write", "--navigation-style",
                            "--orientation", "--posture"]
        exit(try await recordCommand(Options.parse(rest, allowed: allowed)))
    case "setup":
        exit(try await setupCommand(Options.parse(rest, allowed: ["--team", "--bundle-prefix", "--device"])))
    default:
        throw UsageError("unknown command \(command)")
    }
} catch let error as UsageError {
    note("vofocus: \(error)\n\n\(usage)")
    exit(2)
} catch {
    note("vofocus: \(error)")
    exit(2)
}
