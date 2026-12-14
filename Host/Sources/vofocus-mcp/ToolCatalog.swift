import Foundation
import VOFocusKit

/// The MCP tools. Each one is a thin layer over a runner endpoint; descriptions carry
/// what an agent needs to know about how VoiceOver behaves under automation.
enum ToolCatalog {
    // MARK: - Schemas

    private static func object(_ properties: [String: Value], required: [String] = []) -> Value {
        .object([
            "type": "object",
            "properties": .object(properties),
            "required": .array(required.map { .string($0) }),
        ])
    }

    private static func prop(_ type: String, _ description: String) -> Value {
        .object(["type": .string(type), "description": .string(description)])
    }

    private static let element: Value = .object([
        "type": "object",
        "description": """
            Finds one element. Give an identifier (accessibilityIdentifier), a label or \
            labelContains, or a combination. \
            Use ui_tree to see what's there.
            """,
        "properties": .object([
            "identifier": prop("string", "accessibilityIdentifier"),
            "label": prop("string", "Exact accessibility label"),
            "labelContains": prop("string", """
                Part of the label (case-insensitive), for long labels. Fails listing the matches \
                and their types if several match (a row and the text in it); narrow with type or index
                """),
            "type": prop("string", "Element type, e.g. button, staticText, textField, cell"),
            "index": prop("integer", "Which match to use when several match (default 0)"),
            "timeout": prop("number", "Seconds to wait for it to exist (default 3)"),
        ]),
    ])

    /// The screenshot tool is opt-in: a picture of the screen holds whatever is on it.
    static let screenshotsEnabled = ProcessInfo.processInfo.environment["VOFOCUS_SCREENSHOTS"] == "1"

    /// VOFOCUS_APPS, when set: the apps an agent may launch, install and close.
    static let allowedApps = AppAllowlist(ProcessInfo.processInfo.environment["VOFOCUS_APPS"])

    /// VOFOCUS_VOLUME: how loud a device may be while testing (nil: leave it alone).
    static let volumeLevel = VolumeSetting.level(ProcessInfo.processInfo.environment["VOFOCUS_VOLUME"])

    static var tools: [Tool] {
        baseTools + (screenshotsEnabled ? [screenshotTool] : []) + (RecordingTools.enabled ? recordingTools : [])
    }

    static let recordingTools = [
        Tool(
            name: "record_start",
            description: """
                Start recording a video of the Simulator's or device's screen, with sound, for a \
                person to watch VoiceOver's focus move. VoiceOver's Caption Panel is on while \
                recording is enabled, and a captions file (WebVTT) gets what VoiceOver said after \
                each tool call. Start it after runner_start, use the other tools, then call \
                record_stop. On a device it works over the cable or Wi-Fi through VOFocus's \
                broadcast extension in the runner app; it records everything the device shows and \
                plays (never the microphone), so the reply asks you to tell the user to turn on Do \
                Not Disturb, and iOS shows its recording indicator. On the Simulator, macOS asks \
                once for permission to record system audio. You can't watch the video; the \
                captions are text.
                """,
            inputSchema: object([
                "maxMinutes": prop("number", "Stop recording after this many minutes if record_stop isn't called (default 10, at most 60)"),
            ])),
        Tool(
            name: "record_stop",
            description: """
                Stop recording and save the video and captions. Returns their paths, the length and \
                the size; give the user the video's path. It also reports what was actually heard \
                after each tool call (experimental): the transcribed speech, whether it was cut \
                off, "heard nothing" when reported speech was never audible, and VoiceOver's \
                sounds (a device's recording may not have all of them). runner_stop also stops a \
                recording.
                """,
            inputSchema: object([:])),
    ]

    static let screenshotTool = Tool(
        name: "screenshot",
        description: """
            A picture of the Simulator's or device's screen (JPEG, 600 points wide by default). \
            VoiceOver's Caption Panel is on while screenshots are enabled (runner_start turns it on \
            and runner_stop off), so the bar along the bottom shows what VoiceOver is saying \
            around now. It scrolls like a marquee, current words in the middle and older ones \
            moving off to the left, so it can show part of an utterance: don't read it as the \
            whole of what was said (the tools' speech, or audio, are that). The picture holds \
            whatever is on screen, so don't describe personal information in it. Use it to \
            check what a sighted user sees next to what VoiceOver says, such as a visible \
            heading VoiceOver doesn't announce.
            """,
        inputSchema: object(["width": prop("integer", "Width in points (default 600)")]))

    static let baseTools: [Tool] = [
        Tool(
            name: "runner_start",
            description: """
                Start the VOFocus runner, or attach to one already running. It runs on the iOS 27 \
                Simulator unless `device` names a connected iPhone or iPad (see the devices tool; \
                confirm with the user which one) or the server was registered with VOFOCUS_DEVICE. \
                Naming another target checks it, then stops the runner on the current one. A device \
                must be unlocked, trust this Mac, and have Developer Mode and Settings > Developer > \
                Enable UI Automation on; a device that isn't ready gets a list of what to fix. A \
                device may ask for its passcode to allow UI automation (usually on the first start \
                after it was locked or restarted): tell the user to watch for it. A first \
                start builds the runner, which can take a few minutes; if it isn't ready within \
                `wait` seconds this returns "starting" and you should call runner_status until \
                it's "ready". Required before any other tool. Focus and announcement checks are \
                only reliable on a device; the Simulator is flaky for them.
                """,
            inputSchema: object([
                "device": prop("string",
                    "A connected device's name or UDID (from the devices tool), or \"simulator\". Omit for the server's default."),
                "wait": prop("integer", "Seconds to wait for the runner (default 45)"),
                "freshSimulator": prop("boolean",
                    "Simulator only: restart it first (default true). VoiceOver can get stuck in a state only a restart clears."),
            ])),
        Tool(
            name: "devices",
            description: """
                List the iPhones and iPads this Mac knows, with whether each is ready for the \
                runner (trusts this Mac, Developer Mode on, unlocked) or what to fix, plus the \
                Simulator and which target the tools use now. Use the device the user named (by \
                name or model); if they didn't name one, ask. Pass it to runner_start as `device`.
                """,
            inputSchema: object([:])),
        Tool(
            name: "runner_status",
            description: "Whether the runner is starting, ready, stopped or failed (with the end of its log).",
            inputSchema: object([:])),
        Tool(
            name: "runner_stop",
            description: "Turn VoiceOver off (unless it was on before the runner started) and stop the runner app, then wait for it to exit. Call this when you're finished.",
            inputSchema: object([:])),
        Tool(
            name: "app_install",
            description: "Install a built .app on the runner's target: a Simulator build for the Simulator, a signed device build for a device.",
            inputSchema: object(["path": prop("string", "Path to the .app bundle")], required: ["path"])),
        Tool(
            name: "app_launch",
            description: """
                Launch or relaunch an app with VoiceOver on. Use launch arguments or environment to \
                open the screen under test directly. Returns `utterance`, where VoiceOver landed. \
                On iOS 27.0 that's only for the first launch of a runner; after that it's left out \
                because VoiceOver doesn't speak on a relaunch, though focus still starts on the \
                first element. `wasRunning` \
                says whether the app was already open; if it wasn't, app_terminate it when you're \
                done to leave the device as you found it. Launching restarts the app; with \
                relaunch: false a running app comes to the front as it is instead, on the screen \
                the user left it on (arguments and environment then don't apply). Use that when \
                checking an app the user already has open, so it's left where they were.
                """,
            inputSchema: object([
                "bundleId": prop("string", "The app's bundle identifier"),
                "arguments": .object(["type": "array", "items": .object(["type": "string"]),
                                      "description": "Launch arguments, e.g. [\"-Screen\", \"settings\"]"]),
                "environment": .object(["type": "object", "additionalProperties": .object(["type": "string"]),
                                        "description": "Launch environment variables"]),
                "voiceOver": prop("boolean", "Run with VoiceOver on (default true)"),
                "relaunch": prop("boolean", "false: bring a running app to the front as it is (default true)"),
            ], required: ["bundleId"])),
        Tool(
            name: "app_terminate",
            description: """
                Close an app, as swiping it away in the app switcher does; the device then shows \
                the Home Screen. Use it at the end for an app you launched that wasn't running \
                before (app_launch's wasRunning: false). Closing the app under test ends the \
                session: call app_launch to go on.
                """,
            inputSchema: object(["bundleId": prop("string", "The app's bundle identifier")], required: ["bundleId"])),
        Tool(
            name: "vo_move",
            description: """
                Move VoiceOver one step, like a swipe, and return what it said. At the first or last \
                element VoiceOver stays put and repeats that element. in/out enter and leave a \
                container, and work only with VoiceOver's Navigation Style set to grouped (see \
                vo_navigation_style); in the default, flat, next goes into containers by itself.
                """,
            inputSchema: object([
                "direction": .object(["type": "string", "enum": ["next", "previous", "in", "out"],
                                      "description": "next/previous = swipe right/left; in/out = into/out of a container (grouped navigation only)"]),
            ], required: ["direction"])),
        Tool(
            name: "vo_walk",
            description: """
                Return VoiceOver's focus order as a list of what it says at each stop. By default it \
                rewinds to the first element and walks the whole screen; from=current walks on from \
                the focused element instead (its first stop can be stale right after a launch). If \
                focus loops (swiping on never reaches an end), the result has `loopsBackTo`: the index \
                of the stop that moving on from the last stop returns to. A loop is an accessibility bug. \
                On a device, a stop cut off at 64 characters gets the element's full label in \
                fullLabels; labelWhole: true there means the stop already has the whole label and \
                only the trait or hint after it was cut (the hint can't be read back on a device; \
                audio hears it). If max runs out first, note says so. To go \
                on from where a walk stopped, pass from=current: the default starts over from the \
                top, repeating what you've already seen.
                """,
            inputSchema: object([
                "from": .object(["type": "string", "enum": ["start", "current"]]),
                "direction": .object(["type": "string", "enum": ["next", "previous"]]),
                "max": prop("integer", "Maximum moves (default 50, or 150 with until). stops also has the element the walk started on, so up to max + 1"),
                "until": prop("string", """
                    Stop at the first stop whose speech contains this text (case-insensitive), such \
                    as a heading you're heading for; found says whether it did
                    """),
            ])),
        Tool(
            name: "vo_speech",
            description: """
                What VoiceOver last said. With `contains`, waits until VoiceOver says that text, \
                which is how to check where focus went after an action that moves focus \
                programmatically (.screenChanged, .layoutChanged, @AccessibilityFocusState). \
                Errors with speechTimeout and the last thing heard if it never does.
                """,
            inputSchema: object([
                "contains": prop("string", "Text to wait for"),
                "timeout": prop("number", "Seconds to wait (default 3)"),
            ])),
        Tool(
            name: "vo_focus",
            description: """
                Move VoiceOver focus to an element (a single tap with VoiceOver on) and return what it \
                said. This only moves focus, so VoiceOver reads the element again; to press or open it, \
                use vo_activate. Focus jumps straight there, like touching the screen, not swiping. \
                A list or scroll view isn't one element to VoiceOver: focusing one lands on what's at \
                its center (note says so), and vo_activate refuses it.
                """,
            inputSchema: object(["element": element], required: ["element"])),
        Tool(
            name: "vo_activate",
            description: """
                Activate an element the way a VoiceOver user would: with `element`, VoiceOver focus \
                moves to it first; without it, the element VoiceOver is on is used (found by matching \
                its speech to labels). XCUI can't send a real VoiceOver double tap, so the element is \
                then activated directly, which differs from VoiceOver only for elements that override \
                accessibilityActivate(). Returns `heard`: what VoiceOver said meanwhile, in order, \
                which catches an announcement that the next speech ("selected", "on") replaces \
                before vo_speech could see it. Follow with vo_speech (contains) to see where focus \
                went. Also returns `screenChanged`, and a `note` when something covers the element \
                where XCUI taps (such as a tip or banner: close it and try again) or nothing changed. \
                Name the element by the label VoiceOver speaks or by the one in ui_tree: an element \
                inside a row VoiceOver reads as one (ui_tree's "Sat, 46°, 59°" in a row VoiceOver \
                calls "Saturday, Mostly Clear, …") is found either way. With `element`, focus jumps \
                straight there, so this doesn't show that a VoiceOver user could swipe to it; use \
                vo_move or vo_walk for that. Known gap: SwiftUI toggles don't change this way.
                """,
            inputSchema: object(["element": element])),
        Tool(
            name: "vo_swipe",
            description: """
                A one-finger swipe up or down, which VoiceOver interprets as its own gesture \
                (XCUIVoiceOverService has no increment, decrement or actions). On an adjustable \
                element (slider, stepper-like control, accessibilityAdjustableAction) up \
                increments and down decrements; on an element with custom actions it reads the \
                next action. Actions can be listed this way but not run: a synthesized double tap \
                doesn't reach VoiceOver. With `element`, VoiceOver focus moves there first. \
                Returns what VoiceOver said (the new value or action) and the element's value.
                """,
            inputSchema: object([
                "direction": .object(["type": "string", "enum": ["up", "down"]]),
                "element": element,
            ], required: ["direction"])),
        Tool(
            name: "vo_rotor",
            description: """
                Turn VoiceOver's rotor to a setting, as VO-Command-Arrow does on a keyboard, such as \
                Containers, Headings or Links. Then vo_swipe down/up (without element) moves to the \
                next/previous container, heading and so on: Containers skips a whole container. \
                Containers moves among the containers at the level focus is at: from outside a \
                container, the containers nested in it are skipped, and from inside one, VoiceOver \
                goes to its siblings, then out past its parent. To reach a nested one, move focus \
                into its parent first (vo_move next). Headings isn't limited that way: it moves \
                through every heading in screen order, at any depth. The rotor keeps its setting \
                until turned again; runner_stop turns it back to where it was. Returns `focus`, \
                the element VoiceOver was on when the rotor turned, where vo_swipe moves from (with \
                list: true, focus ends on the last item instead). Fails, listing the rotor's settings, if \
                the item isn't in the rotor. With list: true it also returns `items`, what \
                VoiceOver says for every heading (link, container…) on the screen in order, as a \
                user flicking through them hears it: the way to check heading coverage, since \
                ui_tree can't show headings. It moves back to the screen's first element, then \
                swipes down through them (about a second each, so 10–30 s), and leaves focus on \
                the last one; for Containers that lists only the top level. A vo_swipe answered \
                "… not found", or with VoiceOver saying nothing new (its `note` says so), means \
                nothing further in that direction, not that the rotor didn't turn.
                """,
            inputSchema: object([
                "item": .object(["type": "string", "description": "The setting as VoiceOver says it, such as Containers"]),
                "list": .object(["type": "boolean", "description": "Also list every element the setting moves between"]),
            ], required: ["item"])),
        Tool(
            name: "vo_navigation_style",
            description: """
                Read VoiceOver's Navigation Style, or set it to flat or grouped. This changes a \
                setting in the Simulator's or device's Settings app, so only set it when asked to \
                check grouped navigation. runner_stop (and the server, when the session ends) puts \
                the original back. \
                Flat (the default): swiping goes through every element of a container. Grouped: each \
                container is one stop, entered and left with vo_move in/out. Ends the current app \
                session (call app_launch again). English Settings only.
                """,
            inputSchema: object([
                "style": .object(["type": "string", "enum": ["flat", "grouped"],
                                  "description": "Omit to read the current style"]),
            ], required: [])),
        Tool(
            name: "ui_tree",
            description: """
                The app's UI as an indented outline: type, "label", #identifier, = value, [x,y,w,h]. \
                Unlabeled containers and the on-screen keyboard are left out. This is the XCUI \
                tree, not VoiceOver's order; use vo_walk for that. Off-screen elements are \
                included, so it shows what's further down a list without scrolling (their frames lie \
                outside the screen, such as a negative x in a carousel scrolled sideways or a negative \
                y above a scrolled list; VoiceOver still reaches them, scrolling as it goes). It can't \
                show traits such as heading: vo_rotor Headings with list: true lists those. A busy screen \
                can be long: narrow it with within (one section), contains or type. Elements \
                around a match stay for context. In the whole-screen outline, a run of over 30 \
                elements of one type shows its first 10; a filtered outline shows them all. The \
                text inside a labeled button, cell or link is left out unless you search \
                (contains or type): VoiceOver reads it as one element, by its label. depth 2 or 3 \
                gives a cheap table of contents (section names for within, or a quick look at \
                what's on screen now). It's for finding things, not evidence of what a VoiceOver \
                user meets: an element here may be unreachable by swiping.
                """,
            inputSchema: object([
                "within": prop("string",
                    "Only the part under the first element with this label or identifier, such as a section (\"Daily Forecast\")"),
                "contains": prop("string", "Only elements whose label, identifier or value contains this (ignoring case)"),
                "type": prop("string", "Only elements of this type, such as button, cell, textField or staticText"),
                "keyboard": prop("boolean", "Include the on-screen keyboard's keys (default false)"),
                "depth": prop("integer", "Only this many levels, each cut-off element saying how many more are inside (default: all)"),
            ], required: [])),
        Tool(
            name: "ui_tap",
            description: """
                Tap or double-tap an element with plain XCUI. With VoiceOver on, a single tap only \
                moves focus and a double tap activates; prefer vo_focus and vo_activate.
                """,
            inputSchema: object([
                "element": element,
                "double": prop("boolean", "Double tap (default false)"),
            ], required: ["element"])),
        Tool(
            name: "audio_start",
            description: """
                Deprecated, and removed in 1.0: use record_start and record_stop instead (with \
                recording on), which hear VoiceOver's speech on the Simulator and on any device, \
                over a cable or Wi-Fi. Experimental: start listening to what VoiceOver actually \
                says and plays, without a video, on the Simulator or a connected device (never a microphone; on a device it records everything \
                the device plays, so the reply asks you to tell the user to turn on Do Not Disturb). The other tools report the text VoiceOver meant to \
                say; listening also shows speech that was cut off or never heard, and VoiceOver's \
                sounds (the boundary bonk, focus moves, screen changes). Opt-in because audio_report \
                waits for VoiceOver to finish and transcribes, which takes a few seconds. Start it \
                after runner_start, use the other tools, then call audio_report. macOS asks once for \
                permission to record system audio (Simulator), or for camera access, which it \
                requires to record a device over USB (the Mac's camera isn't used).
                """,
            inputSchema: object([
                "maxMinutes": prop("number", "Stop listening after this many minutes if audio_report isn't called (default 10)"),
            ])),
        Tool(
            name: "audio_report",
            description: """
                Deprecated, and removed in 1.0, with audio_start. Stop listening and report what \
                was heard after each tool call since audio_start: \
                the transcribed speech, whether it was cut off (with how many of the reported words \
                were heard), "heard nothing" when reported speech was never audible, and the sounds. \
                Transcription can mishear clipped words. Recordings and a JSON timeline are saved; \
                the reply says where.
                """,
            inputSchema: object([
                "wait": prop("number", "Seconds to wait at most for VoiceOver to finish speaking first (default 10)"),
            ])),
        Tool(
            name: "ui_type",
            description: """
                Type text into an element, or into whatever has keyboard focus (vo_activate a \
                text field first). Returns what VoiceOver said and the field's value afterwards. \
                On a device the text goes in as from a hardware keyboard, so iOS may hide the \
                on-screen keyboard (VoiceOver says "Keyboard hidden"); the text is still typed.
                """,
            inputSchema: object([
                "text": prop("string", "Text to type"),
                "element": element,
            ], required: ["text"])),
    ]

    // MARK: - Calls

    static func call(_ name: String, _ arguments: [String: Value], target: Target) async -> CallTool.Result {
        if name == "devices" { return await listDevices(target) }
        // One at a time: a switch that interleaved with another start could leave a
        // runner running that nothing stops.
        if name == "runner_start" || name == "runner_stop" {
            return await target.serialized { await callTool(name, arguments, target: target) }
        }
        return await callTool(name, arguments, target: target)
    }

    private static func callTool(_ name: String, _ arguments: [String: Value], target: Target) async -> CallTool.Result {
        // runner_start can name another device; switching stops the old runner first.
        var switched: String?
        if name == "runner_start" {
            switch await target.select(arguments["device"]?.stringValue) {
            case .unchanged: break
            case .switched(let note): switched = note
            case .refused(let reason): return failure(reason)
            }
        }
        let (manager, audio, recording) = await target.current
        let started = Date()
        var result = await perform(name, arguments, manager: manager, audio: audio, recording: recording)
        if let switched, case .text(let text)? = result.content.first {
            result = .init(content: [.text("\(switched) \(text)")], isError: result.isError)
        }
        // Started on the Simulator without asking for it while a device is ready: say so,
        // since the user may have meant their phone.
        if name == "runner_start", !result.isError, arguments["device"] == nil,
           manager.configuration.device == nil, let note = await readyDevicesNote(target),
           case .text(let text)? = result.content.first {
            let sentence = text.hasSuffix(".") ? text : text + "."
            result.content[0] = .text("\(sentence) \(note)")
        }
        // While listening, note each call that can make VoiceOver speak.
        if name.hasPrefix("vo_") || name.hasPrefix("ui_tap") || name.hasPrefix("ui_type") || name == "app_launch" {
            var response: String?
            if !result.isError, case .text(let text)? = result.content.first { response = text }
            await audio.log(label(name, arguments), started: started, response: response)
            await recording.caption(label(name, arguments), started: started, finished: Date(), response: response)
        }
        return result
    }

    /// Names the devices ready for the runner, or nil when there are none.
    static func readyDevicesNote(_ target: Target) async -> String? {
        guard let devices = try? await DeviceCheck.physicalDevices() else { return nil }
        var candidates: [DeviceCheck.Device] = []
        for device in devices where device.paired && device.developerMode {
            if await target.allows(device) { candidates.append(device) }
        }
        let ready = await withTaskGroup(of: (Int, Bool).self) { group in
            for (index, device) in candidates.enumerated() {
                group.addTask { (index, await DeviceCheck.problems(for: device.udid).isEmpty) }
            }
            var ready: [Int] = []
            for await (index, ok) in group where ok { ready.append(index) }
            return ready.sorted().map { candidates[$0] }
        }
        guard !ready.isEmpty else { return nil }
        let list = ready.map { "\($0.nameAndModel) (\($0.udid))" }.joined(separator: ", ")
        return """
            This is the Simulator, the default. Also connected and ready: \(list). If the user \
            meant a device, call runner_start again with device.
            """
    }

    /// The devices tool: each physical device with its readiness, checked in parallel.
    static func listDevices(_ target: Target) async -> CallTool.Result {
        let devices: [DeviceCheck.Device]
        do {
            devices = try await DeviceCheck.physicalDevices()
        } catch {
            return failure("couldn't list devices: \(error)")
        }
        let problems = await withTaskGroup(of: (String, [String]).self) { group in
            for device in devices { group.addTask { (device.udid, await DeviceCheck.problems(for: device.udid)) } }
            var byDevice: [String: [String]] = [:]
            for await (udid, found) in group { byDevice[udid] = found }
            return byDevice
        }
        let manager = await target.manager
        var allowed: [String: Bool] = [:]
        for device in devices { allowed[device.udid] = await target.allows(device) }
        var lines = ["Now using: \(manager.configuration.targetDescription)."]
        lines.append("- simulator: Simulator \(manager.configuration.simulator), always available")
        for device in devices {
            let version = device.osVersion.map { ", iOS \($0)" } ?? ""
            var state = problems[device.udid].map { $0.isEmpty ? "ready" : "not ready: " + $0.joined(separator: " ") } ?? "unknown"
            if allowed[device.udid] == false { state = "not allowed by this server's VOFOCUS_DEVICES" }
            lines.append("- \(device.udid): \(device.nameAndModel)\(version), \(state)")
        }
        if devices.isEmpty { lines.append("No iPhone or iPad is known to this Mac; connect one with USB and unlock it.") }
        lines.append("""
            Ready also needs Settings > Developer > Enable UI Automation on, which can't be checked. \
            A device may ask for its passcode on the first start after it was locked or restarted, \
            so tell the user to watch for it.
            """)
        return text(lines.joined(separator: "\n"))
    }

    /// A short description of a call, for the audio report: "vo_move next".
    static func label(_ name: String, _ arguments: [String: Value]) -> String {
        var label = name
        if let direction = arguments["direction"]?.stringValue { label += " \(direction)" }
        if let element = arguments["element"]?.objectValue {
            if let identifier = element["identifier"]?.stringValue { label += " #\(identifier)" }
            else if let text = element["label"]?.stringValue { label += " \"\(text)\"" }
        }
        if let contains = arguments["contains"]?.stringValue { label += " \"\(contains)\"" }
        return label
    }

    private static func perform(
        _ name: String, _ arguments: [String: Value], manager: RunnerManager, audio: AudioTools,
        recording: RecordingTools
    ) async -> CallTool.Result {
        do {
            switch name {
            case "runner_start":
                let state = try await manager.start(
                    wait: TimeInterval(arguments["wait"]?.intValue ?? 45),
                    freshSimulator: arguments["freshSimulator"]?.boolValue ?? true)
                return await withCaptionPanel(await describe(state, manager: manager), state: state, manager: manager)
            case "runner_status":
                let state = await manager.state()
                return await withCaptionPanel(await describe(state, manager: manager), state: state, manager: manager)
            case "screenshot":
                guard screenshotsEnabled else { return failure("Screenshots are off (VOFOCUS_SCREENSHOTS=1 turns them on).") }
                let width = arguments["width"]?.intValue ?? 600
                let response = try await manager.client().send("GET", "/screenshot", query: ["width": String(width)])
                guard response.ok else { return failure(response.text) }
                struct Shot: Decodable { let jpeg: String; let width: Int; let height: Int }
                let shot = try JSONDecoder().decode(Shot.self, from: response.body)
                return .init(content: [
                    .image(shot.jpeg, mimeType: "image/jpeg"),
                    .text("Screenshot, \(shot.width)×\(shot.height) points."),
                ], isError: false)
            case "runner_stop":
                await audio.stop(reason: "Stopped listening because the runner stopped.")
                let video = await recording.isRecording ? try? await recording.finish() : nil
                return text(await manager.stop() + (video.map { "\n\nThe recording stopped with the runner.\n" + $0 } ?? ""))
            case "record_start":
                guard RecordingTools.enabled else { return failure("Recording is off (VOFOCUS_RECORDING=1 turns it on).") }
                let minutes = arguments["maxMinutes"].flatMap { $0.doubleValue ?? $0.intValue.map(Double.init) } ?? 10
                return text(try await recording.start(maxMinutes: min(60, max(0.5, minutes))))
            case "record_stop":
                guard RecordingTools.enabled else { return failure("Recording is off (VOFOCUS_RECORDING=1 turns it on).") }
                return text(try await recording.finish())
            case "audio_start":
                let minutes = arguments["maxMinutes"].flatMap { $0.doubleValue ?? $0.intValue.map(Double.init) } ?? 10
                return text(try await audio.start(maxMinutes: max(0.5, minutes)))
            case "audio_report":
                let wait = arguments["wait"].flatMap { $0.doubleValue ?? $0.intValue.map(Double.init) } ?? 10
                return text(try await audio.report(wait: max(0, wait)))
            case "app_install":
                guard let path = arguments["path"]?.stringValue else { return failure("path is required") }
                if let allowedApps {
                    guard let bundleId = AppAllowlist.bundleId(ofAppAt: path) else {
                        return failure("""
                            Couldn't read a bundle ID from \(path)/Info.plist, which this server needs to \
                            check against VOFOCUS_APPS.
                            """)
                    }
                    guard allowedApps.allows(bundleId) else { return failure(allowedApps.refusal(bundleId)) }
                }
                let output = try await manager.install(appAt: path)
                return output.status == 0 ? text("Installed \(path)") : failure(output.text)
            case "app_launch":
                if let allowedApps, let bundleId = arguments["bundleId"]?.stringValue, !allowedApps.allows(bundleId) {
                    return failure(allowedApps.refusal(bundleId))
                }
                // The runner can't tell a missing app from one that won't launch, and
                // XCUI spends minutes on it, so check first.
                if let bundleId = arguments["bundleId"]?.stringValue,
                   await manager.isInstalled(bundleId: bundleId) == false {
                    return failure(manager.notInstalledMessage(bundleId))
                }
                return try await forward(manager, "POST", "/session", body: arguments,
                                         timeout: RunnerClient.launchTimeout)
            case "app_terminate":
                guard let bundleId = arguments["bundleId"]?.stringValue else { return failure("bundleId is required") }
                if let allowedApps, !allowedApps.allows(bundleId) { return failure(allowedApps.refusal(bundleId)) }
                return try await forward(manager, "POST", "/app/terminate", body: arguments)
            case "vo_move":
                let direction = arguments["direction"]?.stringValue ?? ""
                guard ["next", "previous", "in", "out"].contains(direction) else {
                    return failure("direction must be next, previous, in or out")
                }
                return try await forward(manager, "POST", "/vo/\(direction)")
            case "vo_walk":
                return try await forward(manager, "POST", "/vo/walk", body: arguments)
            case "vo_speech":
                var query: [String: String] = [:]
                if let contains = arguments["contains"]?.stringValue { query["contains"] = contains }
                if let timeout = arguments["timeout"].flatMap({ $0.doubleValue ?? $0.intValue.map(Double.init) }) {
                    query["timeout"] = String(timeout)
                }
                return try await forward(manager, "GET", "/vo/current", query: query)
            case "vo_focus":
                return try await forward(manager, "POST", "/vo/focus", body: arguments)
            case "vo_swipe":
                guard ["up", "down"].contains(arguments["direction"]?.stringValue ?? "") else {
                    return failure("direction must be up or down (use vo_move to move)")
                }
                return try await forward(manager, "POST", "/swipe", body: arguments)
            case "vo_rotor":
                let listing = arguments["list"]?.boolValue == true
                return try await forward(manager, "POST", "/vo/rotor", body: arguments, timeout: listing ? 300 : 120)
            case "vo_navigation_style":
                guard let style = arguments["style"]?.stringValue else {
                    return try await forward(manager, "GET", "/settings/navigationStyle")
                }
                guard ["flat", "grouped"].contains(style) else { return failure("style must be flat or grouped") }
                // Through the manager, which puts the original back when the runner stops.
                let result = try await manager.setNavigationStyle(style)
                return text(#"{"style":"\#(result.style)","previous":"\#(result.previous)"}"#)
            case "vo_activate":
                return try await forward(manager, "POST", "/vo/activate", body: arguments)
            case "ui_tree":
                let response = try await manager.client().send("GET", "/tree")
                guard response.ok else { return failure(response.text) }
                let filter = TreeFormatter.Filter(
                    within: arguments["within"]?.stringValue, contains: arguments["contains"]?.stringValue,
                    type: arguments["type"]?.stringValue, keyboard: arguments["keyboard"]?.boolValue ?? false,
                    depth: arguments["depth"]?.intValue)
                return text(try TreeFormatter.outline(fromJSON: response.body, filter: filter))
            case "ui_tap":
                let path = arguments["double"]?.boolValue == true ? "/doubleTap" : "/tap"
                var body = arguments
                body["double"] = nil
                return try await forward(manager, "POST", path, body: body)
            case "ui_type":
                return try await forward(manager, "POST", "/type", body: arguments)
            default:
                return failure("Unknown tool \(name)")
            }
        } catch let error as URLError where error.code == .cannotConnectToHost {
            if case .stoppedUnexpectedly(let reason) = await manager.state() {
                return failure(reason + " Call runner_start to start it again, then launch the app again.")
            }
            return failure("The runner isn't running. Call runner_start first.")
        } catch let error as RunnerManager.Failure {
            return failure(error.description)
        } catch let error as AudioToolError {
            return failure(error.description)
        } catch let error as RunnerFailure {
            return failure("\(error.code): \(error.code == "xcuiFailure" ? RunnerFailure.brief(error.message) : error.message)")
        } catch {
            return failure(String(describing: error))
        }
    }

    /// Sends a request to the runner and returns its JSON as the tool's text.
    private static func forward(
        _ manager: RunnerManager, _ method: String, _ path: String,
        query: [String: String] = [:], body: [String: Value]? = nil, timeout: TimeInterval = 120
    ) async throws -> CallTool.Result {
        let data = try body.map { try JSONEncoder().encode(Value.object($0)) }
        let response = try await manager.client().send(method, path, query: query, body: data, timeout: timeout)
        guard response.ok else {
            let brief = RunnerFailure.briefResponse(response.body).flatMap { String(data: $0, encoding: .utf8) }
            return failure(brief ?? response.text)
        }
        // On a device, speech stops at 64 characters; say so where it probably did.
        if manager.configuration.device != nil, let marked = DeviceSpeech.marking(response.body),
           let markedText = String(data: marked, encoding: .utf8) {
            return text(markedText)
        }
        return text(response.text)
    }

    /// The first time the runner is ready, before any app is open: notes if VoiceOver was
    /// already on, lowers a device's volume (VOFOCUS_VOLUME), and with screenshots or
    /// recording on turns the Caption Panel on, so the Settings trip doesn't interrupt a check.
    private static func withCaptionPanel(
        _ result: CallTool.Result, state: RunnerManager.State, manager: RunnerManager
    ) async -> CallTool.Result {
        guard case .ready = state else { return result }
        var result = result
        if let note = await manager.voiceOverAtStartNote() { result.content.append(.text(note)) }
        if let volumeLevel, await !manager.volumeChecked {
            do {
                if let note = try await manager.lowerVolume(to: volumeLevel) { result.content.append(.text(note)) }
            } catch {
                result.content.append(.text("Couldn't lower the device's volume (\(error))."))
            }
        }
        guard screenshotsEnabled || RecordingTools.enabled, await !manager.captionPanelChecked else { return result }
        do {
            result.content.append(.text(try await manager.turnOnCaptionPanel()))
        } catch {
            result.content.append(.text("""
                Couldn't turn on VoiceOver's Caption Panel (\(error)); screenshots and recordings \
                won't show what VoiceOver says.
                """))
        }
        return result
    }

    private static func describe(_ state: RunnerManager.State, manager: RunnerManager) async -> CallTool.Result {
        if state == .starting, let error = await manager.lastLogError() {
            return text("starting: the runner is still coming up. Last error in xcodebuild's log: \(error) "
                        + "Call runner_status again shortly; if it doesn't move on, that error is why.")
        }
        switch state {
        case .ready(let owned):
            let target = manager.configuration.targetDescription
            return text(owned ? "ready on \(target)" : "ready on \(target) (attached to a runner started elsewhere)")
        case .starting:
            let note = manager.configuration.startNote.map { " " + $0 + " Tell the user." } ?? ""
            let stage = await manager.startingStage()
            return text("""
                starting (not ready yet): \(stage)\(note) It keeps coming up in the background; call \
                runner_status again shortly.
                """)
        case .finishing:
            return text("""
                finishing: the runner stopped and VoiceOver is off, but xcodebuild is still wrapping up \
                with the device (up to 5 minutes). runner_start waits for it.
                """)
        case .waitingForUser(let reason):
            return text("waiting: \(reason) Ask the user to do this, then call runner_status again.")
        case .stopped:
            return text("stopped")
        case .failed(let logTail):
            return failure("failed: the runner exited before it was ready. End of its log:\n\(logTail)")
        case .stoppedUnexpectedly(let reason):
            return failure("stopped unexpectedly: \(reason) Call runner_start to start it again.")
        }
    }

    private static func text(_ string: String) -> CallTool.Result {
        .init(content: [.text(string)], isError: false)
    }

    private static func failure(_ string: String) -> CallTool.Result {
        .init(content: [.text(string)], isError: true)
    }
}
