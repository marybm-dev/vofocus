import XCTest
import UIKit
#if !targetEnvironment(simulator)
// Only on devices, for the volume: the Simulator has no volume to read.
import AVFoundation
// Only on devices, for screen recording through the broadcast extension.
import ReplayKit
import MediaPlayer
#endif

/// Turns HTTP requests into XCUI and VoiceOver calls. Runs on the main thread only.
///
/// What the spike taught (see SpikeUITests):
/// - With VoiceOver on, a single tap only moves VoiceOver focus; a double tap activates.
/// - VoiceOver needs a moment after it first speaks, or it pulls focus back.
/// - `currentSpeech()` is the last thing VoiceOver said, not a fresh description.
@MainActor
final class Runner {
    private(set) var shouldStop = false
    private var app: XCUIApplication?
    private var bundleId: String?
    private var vo: XCUIVoiceOverService { XCUIDevice.shared.voiceOverService }
    /// Whether VoiceOver was on before this runner started: someone who uses it keeps it
    /// on when the runner stops. A runner started again after one stopped unexpectedly
    /// is told (VOFOCUS_VOICEOVER_AT_START), since it would find VoiceOver on.
    private let voiceOverAtStart = Runner.voiceOverWasOn(
        given: ProcessInfo.processInfo.environment["VOFOCUS_VOICEOVER_AT_START"],
        current: XCUIDevice.shared.voiceOverService.isEnabled)

    nonisolated static func voiceOverWasOn(given: String?, current: Bool) -> Bool {
        switch given {
        case "1": true
        case "0": false
        default: current
        }
    }

    func handle(_ request: HTTPRequest) -> HTTPResponse {
        do {
            var response: HTTPResponse?
            let issues = try IssueCollector.shared.collect { response = try route(request) }
            // XCUI recorded a failure and carried on, so the result can't be trusted.
            if !issues.isEmpty { throw RunnerError.xcuiFailure(issues) }
            // A volume change waiting for VoiceOver happens once this request turned it on.
            if pendingVolume != nil { _ = try? IssueCollector.shared.collect { applyPendingVolume() } }
            return response!
        } catch let error as RunnerError {
            return error.response
        } catch let error as XCUIVoiceOverService.Error {
            return .error(error.codeName, error.localizedDescription, status: 409)
        } catch let error as NSError where error.domain == "AXVoiceOverAutomationErrorDomain" {
            // moveIn()/moveOut() in Flat navigation, for example. Apple's message names
            // the setting, so pass it on with a code a client can act on.
            let navigationStyle = error.localizedDescription.contains("Navigation Style")
            return .error(navigationStyle ? "navigationStyle" : "voiceOverError",
                          navigationStyle
                              ? "\(error.localizedDescription) Set it in Settings > Accessibility > VoiceOver > Navigation Style > Grouped, with vo_navigation_style grouped (MCP), or with --navigation-style grouped (vofocus run)."
                              : error.localizedDescription,
                          status: 409)
        } catch let error as DecodingError {
            return .error("badRequest", "invalid JSON body: \(error)", status: 400)
        } catch {
            return .error("internal", String(describing: error), status: 500)
        }
    }

    func tearDown() {
        restoreRotor()
        if voiceOverAtStart {
            print("VOFOCUS VoiceOver was on before the runner started; leaving it on")
            if !vo.isEnabled { try? enableVoiceOver() }
        } else {
            try? disableVoiceOver()
        }
    }

    /// The rotor setting before this runner first turned it, as VoiceOver said it. The
    /// rotor keeps its setting after the runner stops, so stopping turns it back.
    private var originalRotor: String?
    /// What VoiceOver said for the rotor's last setting, and where focus was then: the
    /// announcement replaces the element's speech, so the next vo_rotor can't read it.
    private var lastRotorSetting: (said: String, focus: String?)?
    /// Where focus stayed when a rotor swipe was answered "… not found": what VoiceOver
    /// said before that swipe. "Heading not found" is then the last speech while focus
    /// is still on the last heading, so the next vo_rotor reports this as focus instead.
    private var lastRotorStop: String?

    /// Whether two rotor announcements are the same setting. "Actions" comes with the
    /// focused element's first action ("Actions Activate"), which changes.
    static func sameRotorSetting(_ a: String, _ b: String) -> Bool {
        if a.caseInsensitiveCompare(b) == .orderedSame { return true }
        let first = { (s: String) in s.split(separator: " ").first.map { $0.lowercased() } }
        return first(a) == "actions" && first(b) == "actions"
    }

    /// One rotor turn by keyboard (VO-Command-Right or Left Arrow); what VoiceOver said,
    /// or nil if it didn't answer.
    private func turnRotorOnce(right: Bool, in app: XCUIApplication) -> String? {
        let before = try? vo.currentSpeech().utterance
        let key = right ? XCUIKeyboardKey.rightArrow : XCUIKeyboardKey.leftArrow
        app.typeKey(key.rawValue, modifierFlags: [.control, .option, .command])
        guard let said = try? waitForNewSpeech(after: before, timeout: 2), said != before else { return nil }
        return said
    }

    /// Turns the rotor back to the setting it had before this runner turned it.
    /// Matched by name, since VoiceOver can move the rotor itself when it restarts.
    private func restoreRotor() {
        guard let original = originalRotor, vo.isEnabled, let app else { return }
        print("VOFOCUS rotor: turning back to \(original)")
        for _ in 0..<24 {
            guard let said = turnRotorOnce(right: false, in: app) else { continue }
            if Self.sameRotorSetting(said, original) {
                print("VOFOCUS rotor: back to \(said)")
                break
            }
        }
        originalRotor = nil
    }

    private func route(_ request: HTTPRequest) throws -> HTTPResponse {
        switch (request.method, request.path) {
        case ("GET", "/status"):
            return .json(Status(bundleId: bundleId, voiceOver: vo.isEnabled, voiceOverAtStart: voiceOverAtStart))

        case ("POST", "/session"):
            return .json(try startSession(decode(SessionRequest.self, from: request)))

        case ("POST", "/app/terminate"):
            return .json(try terminate(decode(TerminateRequest.self, from: request)))

        case ("POST", "/vo/enable"):
            try enableVoiceOver()
            return .json(Speech(utterance: try waitForNewSpeech(after: nil, timeout: 20)))

        case ("POST", "/vo/disable"):
            try disableVoiceOver()
            return .json(OK())

        case ("GET", "/vo/current"):
            return .json(try currentSpeech(
                containing: request.query["contains"],
                timeout: request.query["timeout"].flatMap(Double.init) ?? 3))

        case ("POST", "/vo/next"):
            return .json(Speech(utterance: try vo.moveForward().utterance))

        case ("POST", "/vo/previous"):
            return .json(Speech(utterance: try vo.moveBackward().utterance))

        case ("POST", "/vo/in"):
            return .json(Speech(utterance: try vo.moveIn().utterance))

        case ("POST", "/vo/out"):
            return .json(Speech(utterance: try vo.moveOut().utterance))

        case ("POST", "/vo/rotor"):
            let body = try decode(RotorRequest.self, from: request)
            var result = try turnRotor(to: body.item)
            if body.list == true {
                result.items = try listRotorItems()
                let items = result.items!
                var note = items.isEmpty
                    ? "VoiceOver found no \(body.item.lowercased()) on this screen."
                    : "Focus is now on the last one; vo_swipe up and down move between them."
                if Set(items).count < items.count {
                    note += " An entry listed more than once is separate elements VoiceOver reads the same way."
                }
                result.note = note
            }
            return .json(result)

        case ("GET", "/screenshot"):
            return .json(screenshot(width: request.query["width"].flatMap(Double.init) ?? 600))

        case ("POST", "/broadcast/start"):
            return .json(try startBroadcast())

        case ("POST", "/broadcast/stop"):
            return .json(try stopBroadcast())

        case ("POST", "/settings/volume"):
            return .json(setVolume(try decode(VolumeRequest.self, from: request)))

        case ("GET", "/settings/captionPanel"):
            return .json(try captionPanel(set: nil))

        case ("POST", "/settings/captionPanel"):
            return .json(try captionPanel(set: decode(CaptionPanelRequest.self, from: request).on))

        case ("GET", "/settings/navigationStyle"):
            return .json(try navigationStyle(set: nil))

        case ("POST", "/settings/navigationStyle"):
            return .json(try navigationStyle(set: decode(NavigationStyleRequest.self, from: request).style))

        case ("GET", "/settings/posture"):
            return .json(try posture(set: nil))

        case ("POST", "/settings/posture"):
            return .json(try posture(set: decode(PostureRequest.self, from: request)))

        case ("POST", "/vo/walk"):
            return .json(try walk(decode(WalkRequest.self, from: request)))

        case ("POST", "/vo/focus"):
            // With VoiceOver on, a single tap on an element moves VoiceOver focus to it.
            let query = try decode(QueryRequest.self, from: request).element
            let element = try ElementLookup.resolve(query, in: requireApp())
            var speech = Speech(utterance: try moveFocus(to: element, query: query))
            if ElementLookup.isContainer(element) {
                speech.note = """
                    \(query) is a \(ElementLookup.namesByType[element.elementType] ?? "container"), which \
                    VoiceOver doesn't focus as one element: it focused what's at its center, which \
                    utterance names.
                    """
            }
            return .json(speech)

        case ("POST", "/vo/activate"):
            // XCUI can't send a real VoiceOver double tap: doubleTap() and
            // tap(withNumberOfTaps:) activate the element under the tap and ignore
            // VoiceOver focus. So activate the element VoiceOver is on, and when an
            // element is given, move VoiceOver focus to it first, as a user would.
            let app = try requireApp()
            let target: XCUIElement
            if let query = try decode(OptionalQueryRequest.self, from: request).element {
                target = try ElementLookup.resolve(query, in: app)
                // A list or scroll view isn't one element to VoiceOver: focusing it lands on
                // whatever is at its center, and activating would press that.
                if ElementLookup.isContainer(target) {
                    throw RunnerError.badRequest("""
                        \(query) is a \(ElementLookup.namesByType[target.elementType] ?? "container"), \
                        which VoiceOver doesn't focus or activate as one element; activating it would \
                        press whatever is at its center. Give an element inside it.
                        """)
                }
                if vo.isEnabled {
                    _ = try moveFocus(to: target, query: query)
                }
                try requireHittable(target, query)
            } else {
                let focused = try focusedElement(in: app)
                target = focused.element
                try requireHittable(target, ElementQuery(label: target.label))
                if let alike = focused.unresolvedLookAlikes {
                    var activated = doubleTap(target, in: app)
                    let warning = """
                        \(alike) elements read like this one, and VOFocus couldn't tell which VoiceOver \
                        is on, so it activated the first. Give the element (identifier) to be sure.
                        """
                    activated.note = activated.note.map { warning + " " + $0 } ?? warning
                    return .json(activated)
                }
            }
            return .json(doubleTap(target, in: app))

        case ("POST", "/tap"):
            let query = try decode(QueryRequest.self, from: request).element
            let element = try ElementLookup.resolve(query, in: requireApp())
            try requireHittable(element, query)
            element.tap()
            guard vo.isEnabled else { return .json(OK()) }
            return .json(Noted(note: "VoiceOver is on, so this tap only moved VoiceOver focus to the element; it didn't activate it. To activate it, use vo_activate (POST /vo/activate)."))

        case ("POST", "/doubleTap"):
            let query = try decode(QueryRequest.self, from: request).element
            let app = try requireApp()
            let element = try ElementLookup.resolve(query, in: app)
            try requireHittable(element, query)
            return .json(doubleTap(element, in: app))

        case ("POST", "/swipe"):
            // A one-finger swipe up or down. XCUIVoiceOverService has no increment,
            // decrement or actions, but VoiceOver interprets a synthesized swipe as its
            // own gesture: on an adjustable element it's increment or decrement; on an
            // element with custom actions it reads the next action (they can be listed
            // but not run: a synthesized double tap doesn't reach VoiceOver). With an
            // element, VoiceOver focus moves there first, as a user would.
            // The swipe is made across the screen, not on the element: VoiceOver gestures
            // act on the focused element wherever they're made, and a swipe within a
            // small element is too short for VoiceOver to read as one.
            let body = try decode(SwipeRequest.self, from: request)
            let app = try requireApp()
            var target: XCUIElement?
            if let query = body.element {
                let element = try ElementLookup.resolve(query, in: app)
                if vo.isEnabled { _ = try moveFocus(to: element, query: query) }
                target = element
            }
            guard ["up", "down"].contains(body.direction) else {
                throw RunnerError.badRequest("direction must be up or down (for left and right, use vo_move next and previous: POST /vo/next, /vo/previous)")
            }
            let before = vo.isEnabled ? (try? vo.currentSpeech())?.utterance : nil
            if body.direction == "up" { app.swipeUp() } else { app.swipeDown() }
            // Some rotor settings (Containers among them) answer a swipe with nothing
            // further by saying nothing, so the speech read back is the last thing said.
            // On an iPad, VoiceOver's speech reads as empty after such a silence instead
            // (#6): that's nothing said too, so the last thing said is kept.
            var speech: String?
            if vo.isEnabled {
                speech = (try? waitForNewSpeech(after: before, timeout: 1.5)) ?? before
                if speech?.isEmpty == true, let before { speech = before }
            }
            let saidNothing = speech != nil && speech == before
            if let speech, !saidNothing, Self.isRotorEnd(speech) { rememberRotorStop(before) }
            let note: String?
            if saidNothing {
                note = """
                    VoiceOver said nothing new, so focus most likely didn't move: utterance is \
                    the last thing it said. With the rotor set, there's nothing further that way \
                    (some settings, such as Containers, say nothing there); on an adjustable \
                    element, the value is at its end. Less often, focus moved to something read \
                    exactly the same; vo_speech shows where focus is.
                    """
            } else if speech.map(Self.isRotorEnd) == true {
                note = """
                    VoiceOver found nothing more for the rotor setting in that direction (focus \
                    didn't move). vo_rotor with list: true lists them all.
                    """
            } else {
                note = nil
            }
            return .json(SwipeResult(utterance: speech, value: target?.value as? String, note: note))

        case ("POST", "/type"):
            let body = try decode(TypeRequest.self, from: request)
            let app = try requireApp()
            let element = try body.element.map { query in
                let element = try ElementLookup.resolve(query, in: app)
                try requireHittable(element, query)
                return element
            }
            // Without an element, type into whatever has keyboard focus, waiting a moment
            // for a keyboard that's still coming up.
            let field = try element ?? Self.keyboardFocus(in: app, timeout: 2)
            let heard = collectingSpeech { field.typeText(body.text) }
            // On a device, XCUI types the way a hardware keyboard does, and iOS then
            // hides the on-screen keyboard.
            let note = heard.contains("Keyboard hidden") ? """
                The text was typed as from a hardware keyboard, so iOS hid the on-screen \
                keyboard and VoiceOver said "Keyboard hidden". value shows what the field holds.
                """ : nil
            let value = field.exists ? field.value as? String : nil
            return .json(Typed(heard: heard, value: value, note: note))

        case ("GET", "/tree"):
            return .json(try ElementLookup.tree(of: requireApp()))

        case ("POST", "/shutdown"):
            shouldStop = true
            return .json(OK())

        default:
            throw RunnerError.notFound("\(request.method) \(request.path)")
        }
    }

    // MARK: - Session

    /// Launches (or relaunches) the app.
    ///
    /// VoiceOver is turned on once per runner and then left on. Turning it off and on
    /// again within one runner breaks it: `isEnabled` stays true, but speech stops
    /// and every move fails with "Failed to send navigation command", whatever the
    /// gap between toggles. Only a Simulator restart recovers it.
    ///
    /// The cost: when the app relaunches with VoiceOver already on, VoiceOver says
    /// nothing on landing, so `utterance` is only reported for the first session.
    private func startSession(_ request: SessionRequest) throws -> SessionInfo {
        // Before launching, which ends any earlier run of the app: whether it was open,
        // so the caller can close it afterwards if it wasn't.
        let before = XCUIApplication(bundleIdentifier: request.bundleId).state
        let running = [.runningForeground, .runningBackground, .runningBackgroundSuspended].contains(before)
        var info = try request.relaunch == false && running ? resumeSession(request) : launchSession(request)
        info.wasRunning = before == .unknown ? nil : before != .notRunning
        return info
    }

    /// Closes an app, such as one launched only for a check, leaving the Home Screen
    /// (or whatever iOS shows next).
    private func terminate(_ request: TerminateRequest) throws -> TerminateResult {
        let target = XCUIApplication(bundleIdentifier: request.bundleId)
        let wasRunning = target.state != .notRunning
        if wasRunning {
            let issues = IssueCollector.shared.collect { target.terminate() }
            if !issues.isEmpty { throw RunnerError.xcuiFailure(issues) }
        }
        if bundleId == request.bundleId {
            app = nil
            bundleId = nil
        }
        return TerminateResult(bundleId: request.bundleId, wasRunning: wasRunning)
    }

    /// Brings a running app to the front as it is, on the screen it was showing,
    /// instead of relaunching it.
    private func resumeSession(_ request: SessionRequest) throws -> SessionInfo {
        let app = XCUIApplication(bundleIdentifier: request.bundleId)
        let before = try? vo.currentSpeech().utterance
        let issues = IssueCollector.shared.collect { app.activate() }
        if !issues.isEmpty { throw RunnerError.launchFailed(request.bundleId, issues: issues) }
        self.app = app
        bundleId = request.bundleId
        let wantsVoiceOver = request.voiceOver ?? true
        if wantsVoiceOver { try enableVoiceOver() } else { try disableVoiceOver() }
        let utterance = wantsVoiceOver ? try? waitForNewSpeech(after: before, timeout: 5) : nil
        var info = SessionInfo(bundleId: request.bundleId, voiceOver: wantsVoiceOver, readyAfter: nil,
                               utterance: utterance)
        info.appName = app.label.isEmpty ? nil : app.label
        info.note = "Brought to the front without relaunching, on the screen it was showing"
            + (request.arguments != nil || request.environment != nil
               ? "; arguments and environment apply only to a launch." : ".")
        return info
    }

    private func launchSession(_ request: SessionRequest) throws -> SessionInfo {
        let wantsVoiceOver = request.voiceOver ?? true
        // iOS 27.2 fixed the toggle bug, so there each session turns VoiceOver off and
        // on around the launch, and every session reports where VoiceOver landed.
        if !wantsVoiceOver || Self.toggleIsReliable {
            try disableVoiceOver()
        }

        // On iPad, turning VoiceOver on inside an app makes it say which side the
        // port is on ("Port on left"), queued after the app's name, so currentSpeech()
        // never shows where VoiceOver landed. Turned on at the Home Screen first, it
        // doesn't say that, and launching the app then announces it as usual.
        let voiceOverBeforeLaunch = wantsVoiceOver && Self.toggleIsReliable
            && UIDevice.current.userInterfaceIdiom == .pad
        var beforeLaunch: String?
        if voiceOverBeforeLaunch {
            // A failure here is fine: launching terminates the app again anyway.
            _ = IssueCollector.shared.collect { XCUIApplication(bundleIdentifier: request.bundleId).terminate() }
            try enableVoiceOver()
            settle(3)
            beforeLaunch = try? vo.currentSpeech().utterance
        }
        let app = XCUIApplication(bundleIdentifier: request.bundleId)
        app.launchArguments = request.arguments ?? []
        app.launchEnvironment = request.environment ?? [:]
        try launch(app, request.bundleId)
        self.app = app
        bundleId = request.bundleId

        guard wantsVoiceOver else {
            return SessionInfo(bundleId: request.bundleId, voiceOver: false, readyAfter: nil, utterance: nil)
        }

        let start = Date()
        var utterance: String?
        var note: String?
        if voiceOverBeforeLaunch {
            // The first new speech after the launch is the landing: "<app name>
            // <first element>". Skip what the Home Screen said and any port announcement.
            do {
                let landed = { (speech: String) in !speech.isEmpty && !Self.isPortAnnouncement(speech) }
                var heard = try waitForNewSpeech(after: beforeLaunch, timeout: 20, where: landed)
                // Sometimes the app's name comes on its own and the first element
                // follows; until it does, VoiceOver hasn't landed.
                if heard == app.label, let element = try? waitForNewSpeech(after: heard, timeout: 5, where: landed),
                   element != heard {
                    heard = "\(heard) \(element)"
                }
                utterance = heard
            } catch let error as XCUIVoiceOverService.Error where error.code == .noSpeech {
                note = Self.unknownLandingNote(app.label, lastSpeech: try? vo.currentSpeech().utterance)
            }
            settle(1.5)
        } else if vo.isEnabled {
            // Relaunch with VoiceOver on: VoiceOver lands on the first element but
            // doesn't speak it, and currentSpeech() still returns older speech (often
            // the status bar clock). So wait for the app, give VoiceOver time to land,
            // and report no utterance rather than a stale one.
            _ = app.wait(for: .runningForeground, timeout: 10)
            settle(2.0)
        } else {
            let stale = try? vo.currentSpeech().utterance
            try enableVoiceOver()
            let appName = app.label
            do {
                utterance = try waitForLanding(appName: appName, stale: stale)
            } catch let error as XCUIVoiceOverService.Error where error.code == .noSpeech {
                // The app can launch fine without VoiceOver announcing it, for example
                // right after the app was killed. That's no reason to fail the session.
                note = Self.unknownLandingNote(appName, lastSpeech: try? vo.currentSpeech().utterance)
            }
            // VoiceOver can still pull focus back to its first landing for a moment.
            settle(1.5)
        }
        guard app.state == .runningForeground else {
            throw RunnerError.appNotRunning(request.bundleId)
        }
        let readyAfter = Date().timeIntervalSince(start)
        return SessionInfo(bundleId: request.bundleId, voiceOver: true,
                           readyAfter: (readyAfter * 10).rounded() / 10, utterance: utterance,
                           appName: app.label.isEmpty ? nil : app.label, note: note)
    }

    /// Launches `app`, which first terminates a running copy. XCUI sometimes fails to
    /// terminate it, seen on a slow CI Simulator; the launch is then tried once more.
    /// Other launch failures, such as an app that isn't installed, aren't retried:
    /// XCUI already spends minutes on each one.
    private func launch(_ app: XCUIApplication, _ bundleId: String) throws {
        var issues = IssueCollector.shared.collect { app.launch() }
        if issues.contains(where: { $0.contains("Failed to terminate") }) {
            // The issue text can name elements, so it's logged only when asked for.
            print(verboseLog ? "VOFOCUS launch: \(issues.joined(separator: "; ")); trying once more"
                             : "VOFOCUS launch: failed to terminate the running copy; trying once more")
            settle(2)
            issues = IssueCollector.shared.collect { app.launch() }
        }
        if !issues.isEmpty { throw RunnerError.launchFailed(bundleId, issues: issues) }
    }

    /// Turning VoiceOver off and on again within one test process breaks it on iOS 27.0
    /// but works on iOS 27.2 (tested on the 27.2 Simulator: four cycles, all clean).
    static let toggleIsReliable = ProcessInfo.processInfo.isOperatingSystemAtLeast(
        OperatingSystemVersion(majorVersion: 27, minorVersion: 2, patchVersion: 0))

    /// When VoiceOver was last turned off; enabling again too soon breaks it.
    private var disabledAt: Date?
    private static let toggleCooldown: TimeInterval = 3

    private func enableVoiceOver() throws {
        guard !vo.isEnabled else { return }
        if let disabledAt {
            let wait = Self.toggleCooldown - Date().timeIntervalSince(disabledAt)
            if wait > 0 { settle(wait) }
        }
        try vo.enable()
    }

    private func disableVoiceOver() throws {
        guard vo.isEnabled else { return }
        try vo.disable()
        disabledAt = Date()
    }

    /// iPad's "Port on left" (or right, top, bottom), which VoiceOver says when it turns
    /// on inside an app.
    /// Why a session's landing is unknown. Turned sideways or upside down, VoiceOver often
    /// says the orientation when it turns on instead of announcing the app (iOS 27.3,
    /// Simulator).
    static func unknownLandingNote(_ appName: String, lastSpeech: String?) -> String {
        let app = appName.isEmpty ? "the app" : appName
        if let said = lastSpeech, isOrientationAnnouncement(said) {
            return "VoiceOver said \"\(said)\" instead of announcing \(app), as it does when the device isn't upright, so where it landed is unknown. vo_speech or vo_walk (GET /vo/current, POST /vo/walk) shows it."
        }
        return "VoiceOver didn't announce \(app) within 20 s, so where it landed is unknown. vo_speech or vo_walk (GET /vo/current, POST /vo/walk) shows it."
    }

    /// What VoiceOver says when the device turns ("Portrait", "Portrait flipped",
    /// "Landscape left"): not where it landed, and not the app speaking.
    static func isOrientationAnnouncement(_ speech: String) -> Bool {
        speech.range(of: #"^(portrait( flipped)?|landscape (left|right))$"#,
                     options: [.regularExpression, .caseInsensitive]) != nil
    }

    static func isPortAnnouncement(_ speech: String) -> Bool {
        speech.range(of: #"^Port on (left|right|top|bottom)$"#, options: .regularExpression) != nil
    }

    /// VoiceOver's own announcements, which never describe an element.
    private static let systemAnnouncements: Set<String> = ["VoiceOver on", "VoiceOver off"]

    /// Waits for VoiceOver to land in the app after it turns on. It usually says the
    /// app's name, then the element; waiting for that skips stray speech such as the
    /// status bar clock. Some screens don't start that way: on a device, an app that
    /// opens on a search field with the keyboard up was heard as just "Search field Is
    /// editing …", and waiting for the name took the whole timeout. So after `grace`,
    /// other new speech counts once it has stayed the same for a moment.
    private func waitForLanding(appName: String, stale: String?,
                                timeout: TimeInterval = 20, grace: TimeInterval = 4) throws -> String {
        let start = Date()
        var candidate: (speech: String, since: Date)?
        repeat {
            var heard: String?
            do { heard = try vo.currentSpeech().utterance }
            catch let error as XCUIVoiceOverService.Error where error.code == .noSpeech {}  // Not yet.
            // iPhone Duo's inner display says which side the port is on when VoiceOver
            // turns on inside an app, as an iPad does ("Port on left"); it isn't a landing.
            if let speech = heard, !speech.isEmpty, !Self.systemAnnouncements.contains(speech),
               !Self.isPortAnnouncement(speech), !Self.isOrientationAnnouncement(speech) {
                if appName.isEmpty || speech.hasPrefix(appName) { return speech }
                if speech != stale {
                    if candidate?.speech != speech { candidate = (speech, Date()) }
                    if let candidate, Date().timeIntervalSince(start) >= grace,
                       Date().timeIntervalSince(candidate.since) >= 1.5 {
                        return candidate.speech
                    }
                }
            }
            settle(0.25)
        } while Date().timeIntervalSince(start) < timeout
        if let candidate { return candidate.speech }
        throw XCUIVoiceOverService.Error(.noSpeech)
    }

    /// Waits until VoiceOver says something new: not a system announcement, not
    /// `previous`, and accepted by `isWanted`. If nothing new comes (for example a
    /// relaunch of the same screen says exactly what it said before), returns the
    /// last acceptable speech once the timeout passes.
    private func waitForNewSpeech(
        after previous: String?, timeout: TimeInterval,
        where isWanted: (String) -> Bool = { _ in true }
    ) throws -> String {
        let deadline = Date().addingTimeInterval(timeout)
        var last: String?
        repeat {
            do {
                let speech = try vo.currentSpeech().utterance
                if !Self.systemAnnouncements.contains(speech), !Self.isOrientationAnnouncement(speech),
                   isWanted(speech) {
                    if speech != previous { return speech }
                    last = speech
                }
            } catch let error as XCUIVoiceOverService.Error where error.code == .noSpeech {
                // Not speaking yet.
            }
            settle(0.25)
        } while Date() < deadline
        if let last { return last }
        throw XCUIVoiceOverService.Error(.noSpeech)
    }

    // MARK: - Speech

    /// Returns what VoiceOver last said. With `containing`, keeps polling until the
    /// speech contains that text, which is how to observe focus the app moves itself.
    private func currentSpeech(containing expected: String?, timeout: TimeInterval) throws -> Speech {
        guard let expected else {
            return Speech(utterance: try vo.currentSpeech().utterance)
        }
        let deadline = Date().addingTimeInterval(timeout)
        var last: String?
        repeat {
            do {
                let utterance = try vo.currentSpeech().utterance
                if Self.speech(utterance, contains: expected) {
                    return Speech(utterance: utterance)
                }
                last = utterance
            } catch let error as XCUIVoiceOverService.Error where error.code == .noSpeech {
                // Keep waiting.
            }
            settle(0.25)
        } while Date() < deadline
        throw RunnerError.speechTimeout(expected: expected, last: last)
    }

    /// Moves back to the first element at most this many times, before a walk or a list.
    static let rewindLimit = 300

    private func walk(_ request: WalkRequest) throws -> WalkResult {
        let backward: Bool
        switch request.direction ?? "next" {
        case "next": backward = false
        case "previous": backward = true
        case let other: throw RunnerError.badRequest("direction must be next or previous, not \(other)")
        }

        let limit = request.max ?? (request.until == nil ? 50 : 150)
        let wanted = request.until.map { Self.normalized($0).lowercased() }
        func says(_ stop: String) -> Bool {
            guard let wanted else { return false }
            return Self.normalized(stop).lowercased().contains(wanted)
        }
        let forward = { try (backward ? self.vo.moveBackward() : self.vo.moveForward()).utterance }
        let rewind = { try (backward ? self.vo.moveForward() : self.vo.moveBackward()).utterance }

        /// Moves once and returns the new stops. A repeat normally means the edge of the
        /// screen, but VoiceOver occasionally swallows a move (it did right after a
        /// session started on the iOS 27.2 Simulator), so a repeat gets one retry after a
        /// pause. Speech that only starts like the previous stop ("Departure city", then
        /// "Departure city Text field") is a different element when the retry moves on,
        /// so both are kept.
        ///
        /// When several elements read like the previous stop (a row of "Star, Button"),
        /// the same speech can be the next element: then a picture of the screen before
        /// the move shows whether VoiceOver's cursor moved.
        let app = self.app
        let lookAlikes = app.flatMap { try? Self.lookAlikeLabels(in: $0.snapshot()) } ?? []
        func cursorMoved(from before: ScreenPixels?, reading speech: String) -> Bool {
            guard let before, let app, let after = ScreenPixels.capture(),
                  let snapshot = try? app.snapshot(),
                  let element = Self.spokenElement(speech, in: snapshot, appLabel: app.label)
            else { return false }
            return Self.frames(of: element, in: snapshot).contains { after.changed(from: before, around: $0) > Self.cursorMoveShare }
        }
        func step(_ move: () throws -> String, from previous: String) throws -> ([String], atEdge: Bool) {
            let before = Self.readsLikeOneOf(lookAlikes, previous) ? ScreenPixels.capture() : nil
            let utterance = try move()
            guard Self.isSameElement(previous, utterance) else { return ([utterance], false) }
            if before != nil, Self.isSameStop(previous, utterance), cursorMoved(from: before, reading: utterance) {
                return ([utterance], false)
            }
            settle(0.5)
            let retry = try move()
            if Self.isSameElement(previous, retry) || Self.isSameElement(utterance, retry) {
                if before != nil, Self.isSameStop(previous, retry), cursorMoved(from: before, reading: retry) {
                    return ([retry], false)
                }
                return ([retry], true)
            }
            return (Self.isSameStop(previous, utterance) ? [retry] : [utterance, retry], false)
        }

        var stops: [String]
        switch request.from ?? "start" {
        case "start":
            // Rewind to the first (or last) element, so the result doesn't depend on
            // currentSpeech(), which can be stale.
            // If focus loops there's no first element; the forward walk reports the loop.
            // The rewind has its own cap: max limits the walk, and a small max with focus
            // far down the screen used to leave the walk starting part way.
            var rewound = [try rewind()]
            for _ in 0..<Self.rewindLimit {
                let (next, atEdge) = try step(rewind, from: rewound.last!)
                if atEdge { break }
                rewound += next
                if Self.loopStart(in: rewound) != nil { break }
            }
            stops = [rewound.last!]
        case "current":
            stops = [try vo.currentSpeech().utterance]
        case let other:
            throw RunnerError.badRequest("from must be start or current, not \(other)")
        }

        for _ in 0..<limit {
            // At the first or last element VoiceOver stays put and repeats it.
            let (new, atEdge) = try step(forward, from: stops.last ?? "")
            if atEdge {
                var result = WalkResult(stops: stops, reachedEnd: true)
                if let until = request.until {
                    result.found = false
                    result.note = "Reached the end without VoiceOver saying \"\(until)\"."
                }
                return completed(result)
            }
            stops += new
            if let found = new.firstIndex(where: says) {
                // Stop at the stop that says it, even when a second one came with it.
                var result = WalkResult(stops: Array(stops.dropLast(new.count - 1 - found)), reachedEnd: false)
                result.found = true
                return completed(result)
            }
            if let start = Self.loopStart(in: stops) {
                // Drop the repeated run: moving on from the last kept stop returns to stops[start].
                return completed(WalkResult(stops: Array(stops.dropLast(Self.loopWindow)), reachedEnd: false,
                                            loopsBackTo: start))
            }
        }
        var result = WalkResult(stops: stops, reachedEnd: false)
        if request.until != nil { result.found = false }
        result.note = """
            Stopped after max (\(limit)) moves, before the end\(request.until.map { " and before VoiceOver said \"\($0)\"" } ?? ""). \
            To go on, call vo_walk with from=current: its first stop is this walk's last one.
            """
        return completed(result)
    }

    /// Adds the full label for stops cut off at 64 characters, matched against the UI tree.
    private func completed(_ walk: WalkResult) -> WalkResult {
        let cut = walk.stops.enumerated().filter { $0.element.count == 64 }
        guard !cut.isEmpty, let app, let root = try? app.snapshot() else { return walk }
        var labels: [String] = []
        func visit(_ node: any XCUIElementSnapshot) {
            if !node.label.isEmpty, node.elementType != .application { labels.append(node.label) }
            node.children.forEach(visit)
        }
        visit(root)
        var result = walk
        var found: [WalkResult.FullLabel] = []
        for (index, stop) in cut {
            let spoken = Self.normalized(stop)
            // The shortest label that's longer than the stop and starts with it: the label
            // was cut. Otherwise the longest label the stop starts with: the stop has it
            // whole, and only what VoiceOver adds after it (trait, hint) was cut.
            let longer = labels.filter {
                let label = Self.normalized($0)
                return label.count > spoken.count && label.hasPrefix(spoken)
            }.min { $0.count < $1.count }
            if let longer {
                found.append(.init(stop: index, label: longer, labelWhole: nil))
            } else if let whole = labels.filter({
                let label = Self.normalized($0)
                return label.count >= 8 && spoken.hasPrefix(label)
            }).max(by: { $0.count < $1.count }) {
                found.append(.init(stop: index, label: whole, labelWhole: true))
            }
        }
        result.fullLabels = found.isEmpty ? nil : found
        return result
    }

    /// How many stops in a row must repeat before a walk counts as a loop. Four keeps
    /// legitimately repeated content (rows with identical buttons) from looking like a
    /// loop, while still catching short cycles such as A, B, A, B.
    static let loopWindow = 4

    /// If the last `loopWindow` stops repeat an earlier run of stops, returns where that
    /// earlier run starts.
    static func loopStart(in stops: [String]) -> Int? {
        let count = stops.count
        guard count > loopWindow else { return nil }
        let tail = stops[(count - loopWindow)...]
        // A run of look-alike neighbors (a row of "Star, Button") isn't a loop: a loop
        // that only ever says one thing would have stayed on one element.
        guard tail.contains(where: { !isSameStop($0, tail.first!) }) else { return nil }
        for start in 0..<(count - loopWindow) {
            let run = stops[start..<(start + loopWindow)]
            if zip(run, tail).allSatisfy({ isSameStop($0, $1) }) { return start }
        }
        return nil
    }

    /// Two stops say the same thing: equal apart from spacing, or one is the other cut
    /// off at 64 characters, where a device stops reporting speech. Stricter than
    /// isSameElement, which also takes "Departure city" and "Departure city Text field"
    /// as a repeat (at the edge, VoiceOver can say the element again with more or less
    /// after it).
    static func isSameStop(_ a: String, _ b: String) -> Bool {
        let a = normalized(a), b = normalized(b)
        if a == b { return true }
        let (short, long) = a.count < b.count ? (a, b) : (b, a)
        return short.count >= 63 && long.hasPrefix(short)
    }

    /// How much of the band around a look-alike element must change between pictures
    /// for VoiceOver's cursor to have moved there or away.
    static let cursorMoveShare = 0.1

    /// Labels that more than one element on screen has, normalized.
    static func lookAlikeLabels(in snapshot: any XCUIElementSnapshot) -> Set<String> {
        var counts: [String: Int] = [:]
        func visit(_ node: any XCUIElementSnapshot) {
            let label = normalized(node.label)
            if !label.isEmpty, node.elementType != .application { counts[label, default: 0] += 1 }
            node.children.forEach(visit)
        }
        visit(snapshot)
        return Set(counts.filter { $0.value > 1 }.keys)
    }

    /// Whether `speech` reads one of `labels`: it is the label, or starts with it and a
    /// space (the trait).
    static func readsLikeOneOf(_ labels: Set<String>, _ speech: String) -> Bool {
        guard !labels.isEmpty else { return false }
        let spoken = normalized(speech)
        return labels.contains { spoken == $0 || spoken.hasPrefix($0 + " ") }
    }

    static func isSameElement(_ a: String, _ b: String) -> Bool {
        let a = normalized(a), b = normalized(b)
        return a == b || a.hasPrefix(b + " ") || b.hasPrefix(a + " ")
    }

    /// VoiceOver's speech spaces punctuation differently from the label it reads
    /// ("Toppings , Fresh" for the label "Toppings, Fresh"), so comparisons drop
    /// spaces before punctuation and collapse runs of whitespace on both sides.
    static func normalized(_ text: String) -> String {
        text.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .replacingOccurrences(of: #" ([,.;:!?])"#, with: "$1", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
    }

    static func speech(_ speech: String, contains text: String) -> Bool {
        normalized(speech).contains(normalized(text))
    }

    // MARK: - Helpers

    /// Tapping an element XCUI can't hit (such as one laid out off screen) records an
    /// XCTest failure that ends the runner's test, and so does asking `isHittable`. So
    /// decide from the frame instead: tappable if its center is on screen.
    private func canTap(_ element: XCUIElement) -> Bool {
        let frame = element.frame
        guard !frame.isNull, !frame.isEmpty, let app else { return false }
        return app.frame.contains(CGPoint(x: frame.midX, y: frame.midY))
    }

    private func requireHittable(_ element: XCUIElement, _ query: ElementQuery) throws {
        guard canTap(element) else {
            throw RunnerError.notHittable(query, frame: element.frame)
        }
    }

    /// Moves VoiceOver focus to an element: with a tap when the element can be tapped
    /// (a single tap with VoiceOver on moves focus), otherwise by swiping through the
    /// screen as a VoiceOver user would, until VoiceOver says the element's label or
    /// that of the container it reads it as. It swipes toward the element first (back
    /// if it's above the middle of the screen), then the other way.
    private func moveFocus(to element: XCUIElement, query: ElementQuery) throws -> String {
        if canTap(element) {
            let before = try? vo.currentSpeech().utterance
            element.tap()
            return try waitForNewSpeech(after: before, timeout: 3)
        }
        let app = try requireApp()
        let labels = ElementSurroundings(of: element, in: app)?.labels
            ?? (element.label.isEmpty ? [] : [element.label])
        guard !labels.isEmpty else { throw RunnerError.notHittable(query, frame: element.frame) }
        func isIt(_ speech: String) -> Bool { labels.contains { Self.speech(speech, contains: $0) } }

        var last = (try? vo.currentSpeech().utterance) ?? ""
        if isIt(last) { return last }
        let above = element.frame.midY < app.frame.midY
        for backward in above ? [true, false] : [false, true] {
            for _ in 0..<150 {
                let speech = try (backward ? vo.moveBackward() : vo.moveForward()).utterance
                if isIt(speech) { return speech }
                if Self.isSameElement(last, speech) { break }  // At the edge: VoiceOver repeats.
                last = speech
            }
        }
        throw RunnerError.notReachable(query, readAs: Array(labels.dropFirst()))
    }

    /// Double taps an element (with VoiceOver on, its focus is already there) and
    /// reports what VoiceOver said and whether the screen changed. XCUI taps the
    /// element's center, so something drawn over it gets the tap instead, though
    /// VoiceOver's own double tap would reach the element. When nothing changed, the
    /// note names what covers that point. Only then: neither the tree's order (a search
    /// result list came before the saved cities it covered) nor isHittable (true under
    /// a tip) tells reliably what's on top, so after a change it would be noise.
    private func doubleTap(_ element: XCUIElement, in app: XCUIApplication) -> Activated {
        // Before the tap: afterwards the element may be gone.
        let covering = ElementSurroundings(of: element, in: app)?.coveredBy ?? []
        let before = Self.fingerprint(app)
        let heard = collectingSpeech { element.doubleTap() }
        var changed = Self.fingerprint(app) != before
        let deadline = Date().addingTimeInterval(1.5)
        while !changed, Date() < deadline {  // Sheets and pushed screens animate in.
            settle(0.3)
            changed = Self.fingerprint(app) != before
        }
        let silence = heard.isEmpty ? Self.silentActivation : nil
        guard !changed else { return Activated(heard: heard, screenChanged: true, note: silence) }
        var note = "Nothing on screen changed after the double tap."
        if !covering.isEmpty {
            note += """
                 Something covers it where VOFocus taps (its center): \(covering.joined(separator: ", ")). \
                The tap may have gone to that instead; VoiceOver's own double tap would still reach \
                the element. Close or move what covers it, then activate again.
                """
        }
        if let silence { note += " " + silence }
        return Activated(heard: heard, screenChanged: false, note: note)
    }

    /// Why `heard` can be empty: there's no real VoiceOver double tap.
    static let silentActivation = """
        VoiceOver said nothing new while activating. VOFocus activates the element without \
        VoiceOver's own double tap, so anything VoiceOver says because of a double tap itself \
        isn't spoken here: this isn't evidence that a user hears nothing. Announcements the \
        app posts are spoken, sometimes after this returns: vo_speech with contains waits for one.
        """

    /// The element with keyboard focus, polling until `timeout`.
    private static func keyboardFocus(in app: XCUIApplication, timeout: TimeInterval) throws -> XCUIElement {
        let focused = app.descendants(matching: .any).matching(NSPredicate(format: "hasKeyboardFocus == true")).firstMatch
        if focused.waitForExistence(timeout: timeout) { return focused }
        throw RunnerError.noKeyboardFocus
    }

    /// The app's elements (type, label, value), sorted, for telling whether the screen
    /// changed. Frames are left out: XCUI scrolls the element into view before tapping,
    /// which moves everything without anything opening. Nil without a snapshot, which
    /// counts as no change.
    private static func fingerprint(_ app: XCUIApplication) -> [String]? {
        guard let root = try? app.snapshot() else { return nil }
        var lines: [String] = []
        func visit(_ node: any XCUIElementSnapshot) {
            let value = node.value.map { "\($0)" } ?? ""
            lines.append("\(node.elementType.rawValue)|\(node.label)|\(value)")
            node.children.forEach(visit)
        }
        visit(root)
        return lines.sorted()
    }

    /// Finds the element VoiceOver is on by matching its last speech against labels
    /// in the UI tree. XCUI has no "VoiceOver-focused element" query, and only an
    /// element's own doubleTap() activates while VoiceOver is on (app- or
    /// coordinate-level double taps don't).
    /// The element VoiceOver is on, from what it said. `unresolvedLookAlikes` is how
    /// many elements read the same way when the screen didn't show which one it is.
    private func focusedElement(in app: XCUIApplication) throws -> (element: XCUIElement, unresolvedLookAlikes: Int?) {
        let speech = try vo.currentSpeech().utterance
        let snapshot = try app.snapshot()
        guard let best = Self.spokenElement(speech, in: snapshot, appLabel: app.label) else {
            throw RunnerError.focusUnresolved(speech)
        }
        let matches = app.descendants(matching: best.type).matching(NSPredicate(format: "label == %@", best.label))
        // Several elements read the same way: VoiceOver's cursor on screen says which.
        let frames = Self.frames(of: best, in: snapshot)
        guard frames.count > 1 else { return (matches.firstMatch, nil) }
        if let index = ScreenPixels.capture()?.cursorIndex(among: frames) {
            return (matches.element(boundBy: index), nil)
        }
        return (matches.firstMatch, frames.count)
    }

    /// Frames of the elements with `element`'s label and type, in the order XCUI
    /// lists them (the order of `descendants(matching:)`).
    static func frames(of element: (label: String, type: XCUIElement.ElementType),
                       in snapshot: any XCUIElementSnapshot) -> [CGRect] {
        var frames: [CGRect] = []
        func visit(_ node: any XCUIElementSnapshot) {
            if node.elementType == element.type, node.label == element.label { frames.append(node.frame) }
            node.children.forEach(visit)
        }
        visit(snapshot)
        return frames
    }

    /// The element whose label VoiceOver's `speech` reads, by label and type.
    static func spokenElement(_ speech: String, in snapshot: any XCUIElementSnapshot,
                              appLabel: String) -> (label: String, type: XCUIElement.ElementType)? {
        let appPrefix = appLabel + " "
        let spoken = Self.normalized(speech.hasPrefix(appPrefix) ? String(speech.dropFirst(appPrefix.count)) : speech)

        // The longest label that the speech starts with, followed by nothing or a
        // space (the trait, e.g. "One Button"). Failing that, the longest label the
        // speech contains as whole words: with Verbosity > Controls set to Speak
        // Before, VoiceOver says the trait first ("Switch button off Notifications").
        var best: (label: String, type: XCUIElement.ElementType)?
        var bestInside: (label: String, type: XCUIElement.ElementType)?
        let words = " \(spoken) "
        func visit(_ node: any XCUIElementSnapshot) {
            let label = Self.normalized(node.label)
            if !label.isEmpty, node.elementType != .application {
                // Keep the real label: the query below matches it exactly.
                if spoken == label || spoken.hasPrefix(label + " "),
                   label.count > (best.map { Self.normalized($0.label).count } ?? 0) {
                    best = (node.label, node.elementType)
                } else if words.contains(" \(label) "),
                          label.count > (bestInside.map { Self.normalized($0.label).count } ?? 0) {
                    bestInside = (node.label, node.elementType)
                }
            }
            node.children.forEach(visit)
        }
        visit(snapshot)
        return best ?? bestInside
    }

    // MARK: - Rotor

    /// Turns VoiceOver's rotor until it says `item`, as VO-Command-Right Arrow does on a
    /// hardware keyboard; then a swipe up or down moves by that item. The rotor keeps
    /// its setting, so the turns needed depend on where it was. A synthesized rotate
    /// gesture turns it on the Simulator but not on a device, so it's only the fallback.
    private func turnRotor(to item: String) throws -> RotorResult {
        let app = try requireApp()
        var seen: [String] = []
        // A turn can go unanswered, most often the first on the Simulator, so allow two
        // silent turns by keyboard, then two by gesture, before giving up.
        var silentTurns = 0
        var focus = try? vo.currentSpeech().utterance
        if let last = lastRotorSetting, focus == last.said { focus = last.focus }
        if let said = focus, Self.isRotorEnd(said), let stop = lastRotorStop { focus = stop }
        // Learn the setting to put back at stop: one turn right, then left, says it.
        if originalRotor == nil, turnRotorOnce(right: true, in: app) != nil {
            originalRotor = turnRotorOnce(right: false, in: app)
        }
        for turn in 1...24 {
            let useGesture = silentTurns >= 2
            let before = try? vo.currentSpeech().utterance
            if useGesture {
                app.rotate(0.8, withVelocity: 2)
            } else {
                app.typeKey(XCUIKeyboardKey.rightArrow.rawValue, modifierFlags: [.control, .option, .command])
            }
            guard let said = try? waitForNewSpeech(after: before, timeout: 2), said != before else {
                silentTurns += 1
                print("VOFOCUS rotor: no answer to a \(useGesture ? "rotate gesture" : "VO-Command-Right Arrow")")
                if silentTurns >= 4 {
                    throw RunnerError.rotor("VoiceOver didn't announce a rotor setting after turning the rotor")
                }
                continue
            }
            if said.caseInsensitiveCompare(item) == .orderedSame {
                settle(0.5)
                lastRotorSetting = (said, focus)
                return RotorResult(utterance: said, turns: turn, focus: focus)
            }
            if seen.contains(said) {
                throw RunnerError.rotor("""
                    the rotor has no "\(item)" (it has \(seen.joined(separator: ", "))). Add it in Settings > \
                    Accessibility > VoiceOver > Rotor
                    """)
            }
            seen.append(said)
        }
        throw RunnerError.rotor("the rotor never reached \"\(item)\" (heard \(seen.joined(separator: ", ")))")
    }

    /// A rotor swipe was answered "… not found", so focus stayed where VoiceOver was
    /// before it: `before`, or, right after turning the rotor, the element it was on then.
    private func rememberRotorStop(_ before: String?) {
        guard let before, !Self.isRotorEnd(before) else { return }
        if let last = lastRotorSetting, before == last.said {
            lastRotorStop = last.focus
        } else {
            lastRotorStop = before
        }
    }

    /// VoiceOver's answer to a rotor swipe with nothing further: "Heading not found".
    static func isRotorEnd(_ speech: String) -> Bool {
        speech.range(of: "not found", options: [.caseInsensitive, .anchored, .backwards]) != nil
    }

    enum RotorStep: Equatable {
        /// VoiceOver said something new.
        case moved(String)
        /// Nothing new: the same words again, as for two headings read alike.
        case same
        /// "… not found": nothing further that way.
        case end
    }

    /// One swipe with the rotor set, and what VoiceOver said within `timeout` seconds.
    private func rotorSwipe(up: Bool, in app: XCUIApplication, timeout: TimeInterval = 3) -> RotorStep {
        let before = try? vo.currentSpeech().utterance
        if up { app.swipeUp() } else { app.swipeDown() }
        let said = try? waitForNewSpeech(after: before, timeout: timeout)
        print("VOFOCUS rotor list: swipe \(up ? "up" : "down") from \(before ?? "-") heard \(said ?? "nothing new")")
        guard let said, said != before else { return .same }
        if Self.isRotorEnd(said) {
            rememberRotorStop(before)
            return .end
        }
        return .moved(said)
    }

    /// Every element the current rotor setting moves between, in order. Swiping up
    /// with the rotor isn't reliable: on the Simulator, up from a heading went to the
    /// element after the heading before it, and from the first to the one after itself.
    /// So focus moves back element by element to the first, as vo_walk does (a tap
    /// at the top didn't reliably land there), and only swipes down from there.
    /// VoiceOver ends with "… not found", so a swipe that brings nothing new is another
    /// one read the same way (two "Details" headings), not the end.
    private func listRotorItems(limit: Int = 60) throws -> [String] {
        let app = try requireApp()
        var start = try vo.moveBackward().utterance
        for _ in 0..<Self.rewindLimit {
            var previous = try vo.moveBackward().utterance
            if Self.isSameElement(start, previous) {
                // VoiceOver occasionally swallows a move, so a repeat gets one retry.
                settle(0.5)
                previous = try vo.moveBackward().utterance
                if Self.isSameElement(start, previous) { break }
            }
            start = previous
        }
        print("VOFOCUS rotor list: started on \(start)")
        // The first swipe gets longer to speak: on devices (iOS 27.3), VoiceOver once took
        // more than 3 seconds there, and the list came back with only the first element.
        // It only adds time when nothing new comes; swiping again could skip one.
        guard case .moved(let first) = rotorSwipe(up: false, in: app, timeout: 8) else {
            // Nothing after the first element; it may be the only one. From the element
            // after it, the rotor goes back to it if it is.
            _ = try vo.moveForward()
            return rotorSwipe(up: true, in: app) == .moved(start) ? [start] : []
        }
        var items: [String] = []
        // The top element is one of them if the rotor goes back to it from the next.
        var afterEnd = false
        switch rotorSwipe(up: true, in: app) {
        case .moved(let back):
            if back == start { items.append(start) }
            _ = rotorSwipe(up: false, in: app)
        case .end:
            // After a "not found", the next swipe can say the current one again.
            afterEnd = true
        case .same:
            break
        }
        items.append(first)
        var quiet = 0
        while items.count < limit {
            switch rotorSwipe(up: false, in: app) {
            case .end:
                return items
            case .moved(let next):
                quiet = 0
                if afterEnd, next == items.last { afterEnd = false; continue }
                afterEnd = false
                items.append(next)
            case .same:
                // Nothing new three times running: VoiceOver has gone quiet; stop.
                quiet += 1
                if quiet >= 3 { return Array(items.dropLast(quiet - 1)) }
                items.append(items.last!)
            }
        }
        return items
    }

    // MARK: - Screenshot

    // MARK: - Broadcast (screen recording on a device)

    private var springboard: XCUIApplication { XCUIApplication(bundleIdentifier: "com.apple.springboard") }

    /// Presses a button of iOS's own UI. With VoiceOver on, a double tap in SpringBoard
    /// presses whatever VoiceOver is on, so a tap moves VoiceOver to the button first; with
    /// VoiceOver off, a double tap would also tap whatever is under the button once the
    /// sheet is gone.
    private func pressSystemButton(_ button: XCUIElement) throws {
        let issues = IssueCollector.shared.collect {
            if vo.isEnabled {
                // The double tap presses whatever VoiceOver is on, so make sure the tap
                // moved it to the button first (it always had, in the runs logged so far).
                let label = button.label
                var onButton = false
                for tries in 1...3 where !onButton {
                    button.tap()
                    let deadline = Date().addingTimeInterval(2)
                    repeat {
                        settle(0.25)
                        let speech = (try? vo.currentSpeech().utterance) ?? ""
                        onButton = !label.isEmpty && speech.localizedCaseInsensitiveContains(label)
                    } while !onButton && Date() < deadline
                    print("VOFOCUS system button \"\(label)\": tap \(tries) \(onButton ? "moved VoiceOver to it" : "didn't move VoiceOver to it")")
                }
                button.doubleTap()
            } else {
                button.tap()
            }
        }
        if !issues.isEmpty { throw RunnerError.xcuiFailure(issues) }
    }

    /// After starting a broadcast: back to the app under test, or the Home Screen if no
    /// app is open yet (`vofocus run` starts recording before it launches one).
    private func handBack() {
        if let app { app.activate() } else { XCUIDevice.shared.press(.home) }
    }

    /// Polls `condition` every half second until it's true or `timeout` passes, timed
    /// with the monotonic clock.
    private func waitUntil(timeout: Duration, _ condition: () -> Bool) -> Bool {
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: timeout)
        repeat {
            if condition() { return true }
            Thread.sleep(forTimeInterval: 0.5)
        } while clock.now < deadline
        return condition()
    }

    /// Listens for the extension's "started" Darwin notification. Any app could post it,
    /// so it only ever makes the runner stop waiting; a missing video is then reported
    /// when the Mac fetches it.
    final class BroadcastStartWatcher: @unchecked Sendable {
        private let lock = NSLock()
        private var didFire = false
        var fired: Bool { lock.lock(); defer { lock.unlock() }; return didFire }

        init() {
            CFNotificationCenterAddObserver(
                CFNotificationCenterGetDarwinNotifyCenter(), Unmanaged.passUnretained(self).toOpaque(),
                { _, observer, _, _, _ in
                    guard let observer else { return }
                    let watcher = Unmanaged<BroadcastStartWatcher>.fromOpaque(observer).takeUnretainedValue()
                    watcher.lock.lock(); watcher.didFire = true; watcher.lock.unlock()
                },
                "dev.vofocus.broadcast.started" as CFString, nil, .deliverImmediately)
        }

        func stop() {
            CFNotificationCenterRemoveEveryObserver(
                CFNotificationCenterGetDarwinNotifyCenter(), Unmanaged.passUnretained(self).toOpaque())
        }
    }

    private func recordingIndicator() -> XCUIElement {
        springboard.descendants(matching: .any).matching(NSPredicate(format: "label == %@", "Screen Recording")).firstMatch
    }

    /// Starts a broadcast to VOFocus's extension (inside this runner app, see
    /// scripts/embed-broadcast.sh): opens the system broadcast sheet with the extension
    /// chosen and presses Start Sharing. Returns once the extension reports that it started.
    private func startBroadcast() throws -> BroadcastResult {
        #if targetEnvironment(simulator)
        throw RunnerError.badRequest("broadcasting needs a device; on the Simulator, the Mac records the screen")
        #else
        let extensionID = (Bundle.main.bundleIdentifier ?? "") + ".Broadcast"
        guard let plugins = Bundle.main.builtInPlugInsURL,
              FileManager.default.fileExists(atPath: plugins.appendingPathComponent("VOFocusBroadcast.appex").path) else {
            throw RunnerError.badRequest("the runner was started without its broadcast extension (VOFOCUS_BROADCAST=1)")
        }
        if recordingIndicator().exists {
            throw RunnerError.badRequest("the device is already recording its screen; stop that first")
        }
        // iOS rejects a broadcast its extension's app asks for from the background
        // ("invalid broadcast session"), so the runner comes to the front for the start,
        // then hands back to the app under test.
        let runnerApp = XCUIApplication(bundleIdentifier: Bundle.main.bundleIdentifier ?? "")
        let started = BroadcastStartWatcher()
        defer { started.stop() }
        var handedBackAt = 0.0
        // On devices (December 2026), some starts never reached the extension, though
        // the sheet showed and VoiceOver was on Start Sharing when it was pressed; a
        // second try usually starts it.
        for attempt in 1...2 {
            if attempt > 1 {
                // A slow first start that has since begun needs no second one.
                if started.fired || recordingIndicator().exists { break }
                print("VOFOCUS broadcast: the extension never reported starting; trying once more")
            }
            runnerApp.activate()
            var handedBack = false
            defer { if !handedBack { handBack() } }
            // The picker's button opens iOS's broadcast sheet; nobody needs to see the picker.
            let picker = RPSystemBroadcastPickerView(frame: CGRect(x: 0, y: 0, width: 44, height: 44))
            picker.preferredExtension = extensionID
            picker.showsMicrophoneButton = false
            guard let button = picker.subviews.compactMap({ $0 as? UIButton }).first else {
                throw RunnerError.badRequest("iOS's broadcast picker has no button to press")
            }
            button.sendActions(for: .touchUpInside)
            let start = springboard.buttons["Start Sharing"]
            guard start.waitForExistence(timeout: 10) else {
                throw RunnerError.badRequest("iOS didn't show its screen sharing sheet")
            }
            try pressSystemButton(start)
            // iOS counts down for 3 seconds before it starts, and shows no recording
            // indicator while the broadcasting app is in front.
            settle(4)
            handBack()
            handedBack = true
            handedBackAt = Date().timeIntervalSince1970
            // The extension says when it has started. iOS's recording indicator also shows
            // it on an iPhone; an iPad shows it differently, so it isn't relied on.
            if waitUntil(timeout: .seconds(20), { started.fired || self.recordingIndicator().exists }) { break }
        }
        guard started.fired || recordingIndicator().exists else {
            throw RunnerError.badRequest("the broadcast didn't start (the extension never reported starting, twice)")
        }
        print("VOFOCUS broadcast started")
        return BroadcastResult(recording: true, handedBackAt: handedBackAt, extensionID: extensionID)
        #endif
    }

    /// Asks the extension to finish its video and end the broadcast, then closes the
    /// alert iOS shows when an extension ends one.
    private func stopBroadcast() throws -> BroadcastResult {
        CFNotificationCenterPostNotification(
            CFNotificationCenterGetDarwinNotifyCenter(), CFNotificationName("dev.vofocus.broadcast.stop" as CFString),
            nil, nil, true)
        // "Live Broadcast to VOFocus has stopped due to: VOFocus finished recording."
        // It comes 5 to 6 seconds after the notification, once the extension has finished
        // the video.
        let clock = ContinuousClock()
        let began = clock.now
        let ok = springboard.buttons["OK"]
        if ok.waitForExistence(timeout: 20) {
            try pressSystemButton(ok)
        } else {
            print("VOFOCUS broadcast: iOS showed no \"stopped\" alert to close")
        }
        let stopped = waitUntil(timeout: .seconds(5), { !self.recordingIndicator().exists })
        print("VOFOCUS broadcast stopped: \(stopped) (\(clock.now - began))")
        return BroadcastResult(recording: !stopped, handedBackAt: nil,
                               extensionID: (Bundle.main.bundleIdentifier ?? "") + ".Broadcast")
    }

    // MARK: - Volume

    /// Holds an MPVolumeView, off screen, whose slider follows the system volume as it
    /// changes. The audio session's outputVolume doesn't: in this process it keeps the
    /// level it had when the session started.
    private var volumeWindow: UIWindow?

    /// The device's output volume now, 0 to 1; nil on the Simulator (which plays
    /// through the Mac, and has no volume buttons to press) or if it can't be read.
    private func currentVolume() -> Double? {
        #if targetEnvironment(simulator)
        return nil
        #else
        let first = volumeWindow == nil
        if first {
            let window = UIWindow(frame: CGRect(x: -1000, y: -1000, width: 200, height: 40))
            window.addSubview(MPVolumeView(frame: window.bounds))
            window.isHidden = false
            volumeWindow = window
        }
        // The slider takes the level from the system on the run loop.
        RunLoop.current.run(until: Date().addingTimeInterval(first ? 0.4 : 0.15))
        let slider = volumeWindow?.subviews.first?.subviews.compactMap { $0 as? UISlider }.first
        return slider.map { Double($0.value) }
        #endif
    }

    /// A level the runner was asked for while VoiceOver was off, set once it's on.
    private var pendingVolume: Double?

    /// Presses the volume buttons to bring the volume to about `level` (iOS moves it in
    /// steps of 1/16), reading it back after every press.
    ///
    /// The buttons change the volume VoiceOver speaks at only while VoiceOver is on: with
    /// it off (and nothing playing) they change the ringer instead, where "Change with
    /// Buttons" is on. So with VoiceOver off, lowering waits and happens as soon as a
    /// request turns VoiceOver on; any other change is left alone.
    private func setVolume(_ request: VolumeRequest) -> VolumeResult {
        #if targetEnvironment(simulator)
        return VolumeResult(previous: nil, level: nil)
        #else
        guard let previous = currentVolume() else {
            print("VOFOCUS volume: couldn't read it")
            return VolumeResult(previous: nil, level: nil, skipped: "the runner couldn't read the volume")
        }
        pendingVolume = nil
        let target = min(max(request.level, 0), 1)
        if abs(target - previous) < Self.volumeStep / 2 || (request.onlyLower == true && target > previous) {
            return VolumeResult(previous: previous, level: previous)
        }
        guard vo.isEnabled else {
            // Only lowering waits: a level to go back to that arrives with VoiceOver off
            // (at the end, say) is left for the person, rather than set later by surprise.
            guard request.onlyLower == true else {
                let reason = "VoiceOver is off, and without it the volume buttons can change the ringer instead"
                print("VOFOCUS volume: left as it is (\(reason))")
                return VolumeResult(previous: previous, level: previous, skipped: reason)
            }
            pendingVolume = target
            print("VOFOCUS volume: \(previous) -> \(target) once VoiceOver is on")
            return VolumeResult(previous: previous, level: target, waitsForVoiceOver: true)
        }
        let (level, problem) = moveVolume(to: target, from: previous)
        return VolumeResult(previous: previous, level: level, skipped: problem)
        #endif
    }

    /// Sets the level that waited for VoiceOver, now that it's on.
    private func applyPendingVolume() {
        #if !targetEnvironment(simulator)
        guard let target = pendingVolume, vo.isEnabled, let level = currentVolume() else { return }
        pendingVolume = nil
        _ = moveVolume(to: target, from: level)
        #endif
    }

    static let volumeStep = 1.0 / 16


    #if !targetEnvironment(simulator)
    /// Orientations (raw values) in which the volume buttons turned out to be swapped.
    private var swappedOrientations: Set<Int> = []

    /// iOS's ringer indicator, shown when a volume button changed the ringer.
    private func ringerIndicator() -> XCUIElement {
        springboard.descendants(matching: .any).matching(NSPredicate(format: "label == %@", "Ringer")).firstMatch
    }

    /// Presses one button at a time and reads the volume back, until it's within half a
    /// step of `target`. A press iOS swallows (the first one often is) is pressed again;
    /// a press that moves the wrong way means the buttons are swapped (an iPad held
    /// upside down), so the other button is used from then on. A press that changed the
    /// ringer (iOS does that while nothing plays) is undone with the other button, then
    /// VoiceOver is made to speak, by moving focus forward and back, and the press is
    /// tried again. If that doesn't help, or presses keep changing nothing, it stops and
    /// says why.
    /// Returns the level it ended at.
    private func moveVolume(to target: Double, from start: Double) -> (Double, String?) {
        var level = start
        var nudges = 0
        // Learned once per orientation, so later calls don't press the wrong way first.
        let orientation = XCUIDevice.shared.orientation.rawValue
        var swapped = swappedOrientations.contains(orientation) {
            didSet { if swapped { swappedOrientations.insert(orientation) } else { swappedOrientations.remove(orientation) } }
        }
        var misses = 0
        var presses = 0
        var problem: String?
        while abs(target - level) >= Self.volumeStep / 2 {
            guard presses < 32 else { problem = "the volume didn't reach the level in 32 presses"; break }
            let up = target > level
            XCUIDevice.shared.press(up != swapped ? .volumeUp : .volumeDown)
            presses += 1
            settle(0.25)
            guard let now = currentVolume() else { problem = "the runner couldn't read the volume"; break }
            if abs(now - level) < 0.001 {
                // With nothing playing, iOS can send the buttons to the ringer, even with
                // VoiceOver on. Undo that step (the other button reaches the ringer too)
                // and leave the volume alone.
                if ringerIndicator().exists {
                    // Undo the step on the ringer with the other button. If that reached
                    // the volume instead and made it louder, take that step back too.
                    XCUIDevice.shared.press(up != swapped ? .volumeDown : .volumeUp)
                    settle(0.25)
                    if let after = currentVolume(), after > level + 0.001 {
                        XCUIDevice.shared.press(swapped ? .volumeUp : .volumeDown)
                        settle(0.25)
                    }
                    // iOS sends the buttons to the volume while VoiceOver speaks, and moving
                    // focus makes it speak: forward and back, so focus ends where it was.
                    if vo.isEnabled, nudges < 3 {
                        nudges += 1
                        _ = try? vo.moveForward()
                        _ = try? vo.moveBackward()
                        level = currentVolume() ?? level
                        misses = 0
                        continue
                    }
                    problem = "the volume buttons changed the ringer instead (iOS sends them to the volume only while sound plays), so the runner put the ringer back"
                    break
                }
                misses += 1
                if misses >= 3 { problem = "pressing the volume buttons didn't change the volume"; break }
                continue
            }
            misses = 0
            if (now > level) != up { swapped.toggle() }
            level = now
        }
        print("VOFOCUS volume: \(start) -> \(level) (\(presses) presses\(swapped ? ", buttons swapped" : ""))\(problem.map { ": \($0)" } ?? "")")
        return (level, problem)
    }
    #endif

    /// The screen as a JPEG, scaled to `width` points wide so it stays small enough for
    /// an agent to look at.
    private func screenshot(width: Double) -> Screenshot {
        let image = ScreenPixels.screenInUse().screenshot().image
        let scale = min(1, width / image.size.width)
        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let scaled = UIGraphicsImageRenderer(size: size, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
        let data = scaled.jpegData(compressionQuality: 0.7) ?? Data()
        return Screenshot(jpeg: data.base64EncodedString(), width: Int(size.width), height: Int(size.height))
    }

    // MARK: - Settings

    /// Reads VoiceOver's Caption Panel switch in Settings and, with `wanted`, turns it on
    /// or off. The panel shows what VoiceOver says along the bottom of the screen, so a
    /// screenshot shows it. Drives the Settings app with VoiceOver off, so it ends the
    /// current session. English Settings only.
    private func captionPanel(set wanted: Bool?) throws -> CaptionPanelResult {
        try disableVoiceOver()
        app = nil
        bundleId = nil
        let settings = XCUIApplication(bundleIdentifier: "com.apple.Preferences")
        try launch(settings, "com.apple.Preferences")
        defer { _ = IssueCollector.shared.collect { settings.terminate() } }

        try reveal(settings.buttons["Accessibility"], in: settings).tap()
        let voiceOverRow = {
            settings.cells.matching(NSPredicate(format: "label BEGINSWITH 'VoiceOver,'")).firstMatch
        }
        try reveal(voiceOverRow(), in: settings).tap()
        let toggle = { settings.switches["CaptionPanel"] }
        let isOn = { (element: XCUIElement) in (element.value as? String) == "1" }
        // The switch reports an empty frame, so reveal and tap its row, at the right
        // end where the switch is drawn.
        let row = try reveal(settings.cells["CaptionPanel"], in: settings)
        settle(0.8)  // Let the scroll that revealed it come to rest before tapping.
        let previous = isOn(toggle())
        print("VOFOCUS caption panel: \(previous ? "on" : "off"), wanted \(wanted.map { $0 ? "on" : "off" } ?? "-")")
        if let wanted, wanted != previous {
            var target = row
            var now = previous
            // Settings sometimes drops the tap (seen once in six Simulator runs): the
            // switch is still unchanged on a fresh screen. Then tap it once more.
            for attempt in 1...2 where now != wanted {
                if attempt > 1 { settle(0.8) }
                target.coordinate(withNormalizedOffset: CGVector(dx: 0.88, dy: 0.5)).tap()
                now = isOn(toggle())
                let deadline = Date().addingTimeInterval(2)
                while now != wanted, Date() < deadline {
                    settle(0.3)
                    now = isOn(toggle())
                }
                if now != wanted {
                    // On a device the switch keeps reporting its old value while this screen
                    // is open, though it did change: read it again from a fresh screen.
                    settings.navigationBars.buttons.element(boundBy: 0).tap()
                    try reveal(voiceOverRow(), in: settings).tap()
                    target = try reveal(settings.cells["CaptionPanel"], in: settings)
                    now = isOn(toggle())
                    print("VOFOCUS caption panel: read again from a fresh screen (tap \(attempt)): \(now ? "on" : "off")")
                }
            }
            guard now == wanted else {
                throw RunnerError.settings("Caption Panel is still \(now ? "on" : "off") after switching it")
            }
        }
        return CaptionPanelResult(on: wanted ?? previous, previous: previous)
    }

    /// Reads VoiceOver's Navigation Style in Settings and, with `wanted` ("flat" or
    /// "grouped"), changes it. Flat (the default) reads every element of a container;
    /// Grouped makes each container one stop that /vo/in and /vo/out enter and leave.
    /// Drives the Settings app with VoiceOver off, so it ends the current session.
    /// English Settings only.
    private func navigationStyle(set wanted: String?) throws -> NavigationStyleResult {
        if let wanted, !["flat", "grouped"].contains(wanted) {
            throw RunnerError.badRequest("style is flat or grouped")
        }
        try disableVoiceOver()
        app = nil
        bundleId = nil
        let settings = XCUIApplication(bundleIdentifier: "com.apple.Preferences")
        try launch(settings, "com.apple.Preferences")
        // Closing Settings can't undo the change, so a failure to close it isn't the request's.
        defer { _ = IssueCollector.shared.collect { settings.terminate() } }

        try reveal(settings.buttons["Accessibility"], in: settings).tap()
        try reveal(settings.cells.matching(NSPredicate(format: "label BEGINSWITH 'VoiceOver,'")).firstMatch,
                   in: settings).tap()
        let row = { settings.cells.matching(NSPredicate(format: "label BEGINSWITH 'Navigation Style,'")).firstMatch }
        let style = { (cell: XCUIElement) in
            cell.label.split(separator: ",").last.map { $0.trimmingCharacters(in: .whitespaces).lowercased() } ?? ""
        }
        let previous = style(try reveal(row(), in: settings))
        guard let wanted, wanted != previous else {
            return NavigationStyleResult(style: previous, previous: previous)
        }
        row().tap()
        let option = settings.cells[wanted == "grouped" ? "Grouped" : "Flat"]
        guard option.waitForExistence(timeout: 5) else {
            throw RunnerError.settings("Settings shows no \(wanted) Navigation Style")
        }
        option.tap()
        settings.navigationBars.buttons.element(boundBy: 0).tap()
        let now = style(try reveal(row(), in: settings))
        guard now == wanted else {
            throw RunnerError.settings("Navigation Style is still \(now) after choosing \(wanted)")
        }
        return NavigationStyleResult(style: now, previous: previous)
    }

    // MARK: - Posture

    static let orientations: [(name: String, value: UIDeviceOrientation)] = [
        ("portrait", .portrait), ("portraitUpsideDown", .portraitUpsideDown),
        ("landscapeLeft", .landscapeLeft), ("landscapeRight", .landscapeRight),
        ("faceUp", .faceUp), ("faceDown", .faceDown),
    ]

    static func orientationName(_ orientation: UIDeviceOrientation) -> String {
        orientations.first { $0.value == orientation }?.name ?? "unknown"
    }

    /// An iPhone Duo hinge angle in radians as a posture: folded near 0, open near π.
    static func hingeName(_ angle: CGFloat) -> String {
        angle < 0.2 ? "folded" : angle > .pi - 0.2 ? "open" : "partlyOpen"
    }

    /// Reads the device's orientation and, on iPhone Duo, its hinge, and with a request
    /// changes them (XCUIDevice.orientation; XCUIDevice.hinge, on the Simulator only).
    /// The app's UI adapts as it would for a person turning or opening the device.
    private func posture(set request: PostureRequest?) throws -> PostureResult {
        let device = XCUIDevice.shared
        let previousOrientation = Self.orientationName(device.orientation)
        let previousHinge = device.hinge.map { Self.hingeName($0.angle) }
        if let wanted = request?.hinge {
            guard let hinge = device.hinge else {
                throw RunnerError.badRequest("this device has no hinge: hinge is for iPhone Duo")
            }
            let angles: [String: CGFloat] = ["folded": 0, "open": .pi]
            guard let angle = angles[wanted] else { throw RunnerError.badRequest("hinge is folded or open") }
            #if targetEnvironment(simulator)
            if Self.hingeName(hinge.angle) != wanted {
                hinge.angle = angle
                settle(2)  // The other screen takes over.
            }
            #else
            // XCUIHinge's documentation: opening a closed device from a test fails the
            // test. Folding one wouldn't fold the phone either.
            if Self.hingeName(hinge.angle) != wanted {
                throw RunnerError.badRequest("a test can't fold or open a physical iPhone Duo: do it by hand")
            }
            #endif
        }
        if let wanted = request?.orientation {
            // faceUp and faceDown too, so the host can put back a device found lying flat.
            guard let value = Self.orientations.first(where: { $0.name == wanted })?.value else {
                throw RunnerError.badRequest("orientation is portrait, portraitUpsideDown, landscapeLeft or landscapeRight")
            }
            if device.orientation != value {
                device.orientation = value
                settle(1)  // The rotation animates.
            }
        }
        return PostureResult(orientation: Self.orientationName(device.orientation),
                             previousOrientation: previousOrientation,
                             hinge: device.hinge.map { Self.hingeName($0.angle) },
                             previousHinge: previousHinge)
    }

    /// Scrolls `element` into view in Settings, or explains which row it couldn't find.
    /// Settings creates rows as they scroll in, so a row may not exist until then.
    private func reveal(_ element: XCUIElement, in settings: XCUIApplication) throws -> XCUIElement {
        _ = element.waitForExistence(timeout: 3)
        for _ in 0..<10 {
            if element.exists && element.isHittable { return element }
            settings.swipeUp()
        }
        throw RunnerError.settings("couldn't find \(element.description) in Settings (VOFocus reads English Settings only)")
    }

    private func requireApp() throws -> XCUIApplication {
        guard let app else { throw RunnerError.noSession }
        return app
    }

    private func decode<T: Decodable>(_ type: T.Type, from request: HTTPRequest) throws -> T {
        let body = request.body.isEmpty ? Data("{}".utf8) : request.body
        return try JSONDecoder().decode(type, from: body)
    }

    /// Runs `body` while a background thread polls VoiceOver's speech, and returns each
    /// new utterance in order. XCUI calls such as doubleTap() block until the app is
    /// idle, often for seconds, and an announcement the app makes meanwhile is
    /// usually replaced by VoiceOver's next speech ("selected", "on") before the
    /// call returns, so currentSpeech() afterwards misses it.
    ///
    /// Not everything is caught: currentSpeech() is the last utterance VoiceOver
    /// queued, not the one it's speaking. When an announcement and VoiceOver's own
    /// speech are queued together (a switch's "on" right after the app announces),
    /// VoiceOver speaks both but only the second ever shows up. A recording with sound
    /// (`--video-sound`, `record_start`) hears both.
    private func collectingSpeech(_ body: () -> Void) -> [String] {
        guard vo.isEnabled else { body(); return [] }
        let log = SpeechLog(service: vo, before: try? vo.currentSpeech().utterance)
        let thread = Thread { log.poll() }
        // The main thread waits for it in finish(): the same priority avoids an inversion.
        thread.qualityOfService = .userInteractive
        thread.start()
        body()
        // Catch speech that starts as the call returns.
        settle(0.3)
        return log.finish()
    }

    private func settle(_ seconds: TimeInterval) {
        RunLoop.current.run(until: Date(timeIntervalSinceNow: seconds))
    }
}

/// Polls VoiceOver's current speech off the main thread (see collectingSpeech).
private final class SpeechLog: @unchecked Sendable {
    private let lock = NSLock()
    private var heard: [String] = []
    private var last: String?
    private var running = true
    private let done = DispatchSemaphore(value: 0)

    nonisolated(unsafe) private let service: XCUIVoiceOverService

    /// How often to read. The iOS 27.3 Simulator sometimes drops double taps for a while
    /// (see VOICEOVER-AUTOMATION.md). In such a stretch, a sample with no VOFocus code
    /// lost 18 of 20 presses when read every 0.1 s (from 0.5 s in) and none when read
    /// every 0.5 s, back to back; every 0.25 s, 30 of 30 arrived. The iOS 27.2 Simulator
    /// minded neither.
    static let interval: TimeInterval = 0.25

    init(service: XCUIVoiceOverService, before: String?) {
        self.service = service
        last = before
    }

    func poll() {
        while lock.withLock({ running }) {
            if let speech = currentUtterance() {
                lock.withLock {
                    if speech != last { heard.append(speech); last = speech }
                }
            }
            Thread.sleep(forTimeInterval: Self.interval)
        }
        done.signal()
    }

    /// currentSpeech() is main-actor only in the SDK, and the main thread is blocked in
    /// the XCUI call, so ask through the Objective-C method underneath it.
    private func currentUtterance() -> String? {
        let selector = NSSelectorFromString("currentSpeechAndReturnError:")
        guard service.responds(to: selector),
              let output = service.perform(selector, with: nil)?.takeUnretainedValue() as? NSObject
        else { return nil }
        return output.value(forKey: "utterance") as? String
    }

    func finish() -> [String] {
        lock.withLock { running = false }
        done.wait()
        return lock.withLock { heard }
    }
}


struct BroadcastResult: Encodable {
    /// Whether iOS still shows its recording indicator.
    let recording: Bool
    /// When the app under test was back in front after starting (seconds since 1970, by
    /// the device's clock): the video before that shows the runner and iOS's sheet. Wall
    /// clock, not ContinuousClock, since the Mac compares it with the extension's first
    /// frame, from another process.
    let handedBackAt: Double?
    /// The extension's bundle ID: its storage, where the video is, goes by it.
    let extensionID: String
}
