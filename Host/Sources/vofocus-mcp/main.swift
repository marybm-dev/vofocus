import Foundation
import VOFocusKit

// vofocus-mcp: an MCP server (stdio) that lets agents drive real VoiceOver through
// the VOFocus runner. It speaks MCP's JSON-RPC directly (one JSON message per line)
// and needs no MCP library: it implements initialize, ping, tools/list and tools/call.
//
// Environment:
//   VOFOCUS_ROOT       a VOFocus checkout to use (found automatically inside one, and
//                      not needed when installed)
//   VOFOCUS_BUILD_DIR  where to build the runner and keep its logs and tokens
//                      (default: <checkout>/build, or ~/Library/Caches/vofocus when installed)
//   VOFOCUS_PORT       runner port (default 8740)
//   VOFOCUS_SIMULATOR  iOS 27 Simulator name (default "iPhone 18 Pro", newest iOS 27 runtime)
//   VOFOCUS_DEVICE     run on this connected device (name or UDID) instead of a Simulator
//   VOFOCUS_DEVICES    devices an agent may choose with runner_start, by name or UDID,
//                      comma-separated (default: any ready device; "simulator": none)
//   VOFOCUS_VOLUME     how loud a device may be while testing, in percent (default 25;
//                      "keep" leaves it alone); runner_stop puts it back
//   VOFOCUS_RECORDING  1: offer record_start and record_stop (screen video with sound,
//                      and captions; saved under the build folder)
//   VOFOCUS_SCREENSHOTS  1: offer screenshot (a picture of the screen, with VoiceOver's
//                      Caption Panel on)
//   VOFOCUS_APPS       apps an agent may launch, install and close, by bundle ID,
//                      comma-separated; "com.example.*" allows a prefix (default: any)
//   VOFOCUS_VERBOSE_LOG  1: the runner log also gets XCUI failure details, which can
//                      include on-screen text (default: only that a call failed)
//   DEVELOPER_DIR      Xcode to use (default: xcode-select)
//
// stdout carries the protocol, so anything else goes to stderr.

func log(_ message: String) {
    FileHandle.standardError.write(Data("vofocus-mcp: \(message)\n".utf8))
}

guard let installation = Installation.locate() else {
    log(Installation.notFoundMessage)
    exit(1)
}

let environment = ProcessInfo.processInfo.environment
let target = Target(.init(
    installation: installation,
    port: environment["VOFOCUS_PORT"].flatMap(Int.init) ?? 8740,
    simulator: environment["VOFOCUS_SIMULATOR"] ?? "iPhone 18 Pro",
    device: environment["VOFOCUS_DEVICE"].flatMap { $0.isEmpty ? nil : $0 },
    // On a device, recordings come from VOFocus's broadcast extension in the runner app.
    broadcast: RecordingTools.enabled),
    allowedDevices: DeviceCheck.allowlist(environment["VOFOCUS_DEVICES"]))

/// Protocol versions this server accepts, newest first. It only uses tools, which
/// work the same way in all of them.
let supportedVersions = ["2025-11-25", "2025-06-18", "2025-03-26", "2024-11-05"]

/// Sent to the client on initialize; clients show it to the agent.
let instructions = """
    VOFocus drives real VoiceOver on an iOS Simulator or device. Start with runner_start. \
    When you're finished, call runner_stop: it turns VoiceOver off (or leaves it on, if it \
    was on before the runner started) and stops the runner app, leaving the Simulator or \
    device as you found it. Don't leave VoiceOver on for \
    someone to find on their phone. If this server started the runner, it also stops it \
    when the session ends, but stop it yourself as soon as you're done. If app_launch \
    said the app wasn't running before (wasRunning: false), app_terminate it first.

    Two kinds of work, done differently:

    Getting somewhere (to read a value, fill in a form, reach a screen): each VoiceOver \
    move takes about half a second, so don't walk a whole screen to find something. Call \
    ui_tree to find the element (depth 2 lists a screen's sections; within, contains or \
    type narrow it), then vo_activate it by label or identifier; VOFocus moves VoiceOver \
    there first. To open or press something use vo_activate: vo_focus and ui_tap only \
    move focus, so VoiceOver just reads the element again. If vo_activate's note says \
    something covers the element, close that first. On an adjustable element (a slider, \
    a date or day picker, a page control) vo_swipe up/down changes the value, such as the \
    next day, without going back to a list. To get past a long container, such as a list, \
    collection or carousel, don't swipe through every item: vo_rotor Containers, then \
    vo_swipe down, jumps to the next container; vo_rotor Headings does the same from \
    heading to heading.

    Checking what a VoiceOver user experiences (is it reachable, in a sensible order, \
    labeled well, announced; does focus land somewhere sensible after an action): the \
    path is what you're testing, so move the way a user would. vo_walk (with until to stop \
    at what you're looking for, or max to keep it short; from=current to go on) or vo_move \
    gives the swipe order and what VoiceOver says at each stop; \
    vo_rotor Headings or Containers, then vo_swipe, checks that those work; after \
    vo_activate, vo_speech shows where focus went. Base findings on what VoiceOver said \
    and where it went. vo_activate and vo_focus jump straight to an element, so they don't \
    show it can be reached, and ui_tree is the XCUI tree, not what VoiceOver offers. \
    Comparing the two is useful: something in ui_tree that the walk never reaches, \
    reaches out of order, or reads differently is a finding.

    On a device, the speech VOFocus gets from VoiceOver (from any vo_ tool, app_launch and \
    ui_type) can stop at 64 characters; responses mark speech that's probably cut off \
    (speechCutOff), and ui_tree has the element's full label. A hint (the "Double tap \
    to…" after a label) isn't in ui_tree or anywhere else XCUI can read: on a device only \
    audio hears it whole.

    To hear what VoiceOver actually says and plays (experimental, a few seconds slower), wrap \
    the calls you care about in record_start and record_stop when recording is on: \
    record_stop reports what was heard after each call, with a video. Otherwise, or for \
    VoiceOver's sounds on a device (which a device's recording doesn't have), use \
    audio_start and audio_report (on a device they need a cable). Both record everything \
    the device plays, so the reply asks you to have the user turn on Do Not Disturb.
    """

/// Writes one message per line; an actor so concurrent replies don't interleave.
actor Output {
    private let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .withoutEscapingSlashes
        return encoder
    }()

    func send(_ message: Value) {
        guard var data = try? encoder.encode(message) else { return }
        data.append(0x0A)
        FileHandle.standardOutput.write(data)
    }
}

let output = Output()

func reply(_ id: Value, result: Value) -> Value {
    ["jsonrpc": "2.0", "id": id, "result": result]
}

func reply(_ id: Value, errorCode: Int, _ message: String) -> Value {
    ["jsonrpc": "2.0", "id": id, "error": ["code": .int(errorCode), "message": .string(message)]]
}

/// Notices `brew upgrade` or a rebuild replacing this server on disk: this process keeps
/// running the old version until the agent reconnects.
let updateWatch = Installation.sibling("vofocus-mcp").map { UpdateWatch(URL(filePath: $0)) }

func updateNote() -> String {
    """
    Note: VOFocus has been updated on disk since this server started (this one is \
    \(Installation.version)). Ask the user to restart the agent, or reconnect the vofocus \
    MCP server (in Claude Code: /mcp), to use the new version.
    """
}

/// Handles one request and returns its reply.
func handle(_ method: String, _ params: [String: Value], id: Value) async -> Value {
    switch method {
    case "initialize":
        let requested = params["protocolVersion"]?.stringValue ?? ""
        let version = supportedVersions.contains(requested) ? requested : supportedVersions[0]
        return reply(id, result: [
            "protocolVersion": .string(version),
            "capabilities": ["tools": ["listChanged": false]],
            "serverInfo": ["name": "vofocus", "version": .string(Installation.version)],
            "instructions": .string(instructions),
        ])
    case "ping":
        return reply(id, result: [:])
    case "tools/list":
        return reply(id, result: ["tools": .array(ToolCatalog.tools.map(\.json))])
    case "tools/call":
        guard let name = params["name"]?.stringValue else {
            return reply(id, errorCode: -32602, "tools/call needs a tool name")
        }
        var result = await ToolCatalog.call(name, params["arguments"]?.objectValue ?? [:], target: target)
        // Said once, and again on every runner_start and runner_status.
        if let updateWatch, await updateWatch.shouldTell(always: ["runner_start", "runner_status"].contains(name)) {
            result.content.append(.text(updateNote()))
        }
        return reply(id, result: result.json)
    default:
        return reply(id, errorCode: -32601, "Method not found: \(method)")
    }
}

// Clean up however the session ends. A client that quits closes stdin (handled after
// the loop below) or sends a signal; either way stop the runner this server started,
// which turns VoiceOver off. A runner started elsewhere is left alone.
var signalSources: [any DispatchSourceSignal] = []
for signalNumber in [SIGTERM, SIGINT, SIGHUP] {
    signal(signalNumber, SIG_IGN)
    let source = DispatchSource.makeSignalSource(signal: signalNumber, queue: .main)
    source.setEventHandler {
        log("got signal \(signalNumber); stopping the runner if this server started it")
        Task {
            await target.shutdown(progress: log)
            exit(0)
        }
    }
    source.resume()
    signalSources.append(source)
}

log("serving (runner files: \(installation.root.path), builds: \(installation.buildDirectory.path), target: \(await target.manager.configuration.targetDescription))")

// Requests run concurrently, so a long tool call (such as runner_start) doesn't hold
// up pings or other calls.
var inFlight: [Task<Void, Never>] = []
do {
    for try await line in FileHandle.standardInput.bytes.lines where !line.isEmpty {
        guard let message = try? JSONDecoder().decode([String: Value].self, from: Data(line.utf8)) else {
            await output.send(reply(.null, errorCode: -32700, "Parse error"))
            continue
        }
        // Responses and notifications (no method, or no id) need no reply.
        guard let method = message["method"]?.stringValue, let id = message["id"] else { continue }
        let params = message["params"]?.objectValue ?? [:]
        inFlight.append(Task {
            await output.send(await handle(method, params, id: id))
        })
    }
} catch {
    log("stdin failed: \(error)")
}
for task in inFlight {
    await task.value
}
await target.shutdown(progress: log)
