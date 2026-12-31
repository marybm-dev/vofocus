import Foundation

/// Finds one element in the app, as the runner's element queries do.
public struct ElementQuery: Codable, Sendable, Equatable, CustomStringConvertible {
    public var identifier: String?
    public var label: String?
    public var type: String?
    public var index: Int?
    public var timeout: Double?

    public init(identifier: String? = nil, label: String? = nil, type: String? = nil,
                index: Int? = nil, timeout: Double? = nil) {
        self.identifier = identifier
        self.label = label
        self.type = type
        self.index = index
        self.timeout = timeout
    }

    public var description: String {
        [identifier.map { "#\($0)" }, label.map { "\"\($0)\"" }, type, index.map { "[\($0)]" }]
            .compactMap { $0 }.joined(separator: " ")
    }
}

/// An error the runner returned, such as elementNotFound or speechTimeout.
public struct RunnerFailure: Error, CustomStringConvertible, Sendable {
    public let status: Int
    public let code: String
    public let message: String

    public var description: String { "\(code): \(message)" }

    /// An XCUI failure's message as XCTest writes it can go on to describe the element,
    /// its path and every query step's output: often thousands of characters, with every
    /// label on screen. This keeps what went wrong, for agents.
    public static func brief(_ message: String) -> String {
        let sections = ["Element debug description:", "Element subtree:", "Path to element:", "Query chain:"]
        let cut = sections.compactMap { message.range(of: "\n" + $0)?.lowerBound }.min()
        guard let cut else { return message }
        return message[..<cut].trimmingCharacters(in: .whitespacesAndNewlines)
            + " (XCTest's description of the screen was left out; ui_tree shows what's there.)"
    }

    /// A runner error response (`{"error": {"code", "message"}}`) with an XCUI failure's
    /// message shortened by `brief`. Anything else comes back unchanged.
    public static func briefResponse(_ body: Data) -> Data? {
        guard var root = try? JSONSerialization.jsonObject(with: body) as? [String: Any],
              var error = root["error"] as? [String: Any],
              error["code"] as? String == "xcuiFailure",
              let message = error["message"] as? String else { return nil }
        error["message"] = brief(message)
        root["error"] = error
        return try? JSONSerialization.data(withJSONObject: root, options: [.prettyPrinted, .sortedKeys])
    }
}

/// Typed calls to the runner's HTTP API.
extension RunnerClient {
    public struct Session: Decodable, Sendable {
        public let readyAfter: Double?
        /// Where VoiceOver landed, including the app name; nil when not reported.
        public let utterance: String?
        public let appName: String?
        /// Set when the launch worked but something is worth knowing, such as an
        /// unknown landing.
        public let note: String?

        /// The landing without the app name VoiceOver says first.
        public var landing: String? {
            guard let utterance else { return nil }
            if let appName, utterance.hasPrefix(appName + " ") {
                return String(utterance.dropFirst(appName.count + 1))
            }
            return utterance
        }
    }

    public struct Speech: Decodable, Sendable {
        public let utterance: String
    }

    public struct Walk: Decodable, Sendable {
        public let stops: [String]
        public let reachedEnd: Bool
        /// Set when focus loops: moving on from the last stop returns to stops[loopsBackTo].
        public let loopsBackTo: Int?
    }

    public func launch(bundleId: String, arguments: [String] = [], environment: [String: String] = [:]) async throws -> Session {
        struct Body: Encodable { let bundleId: String; let arguments: [String]; let environment: [String: String] }
        return try await call("POST", "/session", body: Body(bundleId: bundleId, arguments: arguments, environment: environment),
                              timeout: Self.launchTimeout)
    }

    /// The whole focus order, from the first element.
    public func walk(max: Int = 50) async throws -> Walk {
        struct Body: Encodable { let from = "start"; let max: Int }
        return try await call("POST", "/vo/walk", body: Body(max: max))
    }

    /// One VoiceOver move: "next", "previous", "in" or "out".
    public func move(_ direction: String) async throws -> Speech {
        try await call("POST", "/vo/\(direction)", body: Optional<Int>.none)
    }

    /// What VoiceOver last said.
    public func currentSpeech() async throws -> Speech {
        try await call("GET", "/vo/current", body: Optional<Int>.none)
    }

    public func focus(_ element: ElementQuery) async throws -> Speech {
        struct Body: Encodable { let element: ElementQuery }
        return try await call("POST", "/vo/focus", body: Body(element: element))
    }

    /// Returns each new thing VoiceOver said while activating, in order (empty from
    /// a runner older than this, or with VoiceOver off).
    @discardableResult
    public func activate(_ element: ElementQuery?) async throws -> [String] {
        try await activation(element).heard ?? []
    }

    public struct Activation: Decodable, Sendable {
        /// Each new thing VoiceOver said while activating, in order.
        public let heard: [String]?
        /// Whether anything on screen changed (nil from older runners).
        public let screenChanged: Bool?
        /// What may have gone wrong, such as something covering the element.
        public let note: String?
    }

    /// Activates an element (or the one VoiceOver is on) and returns what happened.
    public func activation(_ element: ElementQuery?) async throws -> Activation {
        struct Body: Encodable { let element: ElementQuery? }
        return try await call("POST", "/vo/activate", body: Body(element: element))
    }

    public struct SwipeResult: Decodable, Sendable {
        /// What VoiceOver said after the swipe: an adjustable element's new value, or
        /// the next custom action.
        public let utterance: String?
        /// The element's accessibility value afterwards, when an element was given.
        public let value: String?
    }

    /// A one-finger swipe up or down, which VoiceOver interprets: increment or
    /// decrement an adjustable element, or read the next custom action.
    public struct Rotor: Decodable, Sendable {
        public let utterance: String
        public let turns: Int
    }

    /// Turns VoiceOver's rotor until it says `item`, such as "Containers".
    public func rotor(_ item: String) async throws -> Rotor {
        struct Body: Encodable { let item: String }
        return try await call("POST", "/vo/rotor", body: Body(item: item))
    }

    public struct NavigationStyle: Decodable, Sendable {
        /// "flat" or "grouped".
        public let style: String
        public let previous: String
    }

    /// Reads VoiceOver's Navigation Style in Settings, or sets it to "flat" or
    /// "grouped". Drives the Settings app, so it ends the current session.
    public func navigationStyle(set style: String? = nil) async throws -> NavigationStyle {
        struct Body: Encodable { let style: String }
        if let style {
            return try await call("POST", "/settings/navigationStyle", body: Body(style: style))
        }
        return try await call("GET", "/settings/navigationStyle", body: Optional<Int>.none)
    }

    public struct Posture: Decodable, Sendable {
        /// "portrait", "portraitUpsideDown", "landscapeLeft", "landscapeRight", or when
        /// read, "faceUp", "faceDown" or "unknown".
        public let orientation: String
        public let previousOrientation: String
        /// iPhone Duo: "folded", "open" or "partlyOpen"; nil without a hinge.
        public let hinge: String?
        public let previousHinge: String?
    }

    /// Reads the device's orientation and iPhone Duo hinge, or changes them. The hinge
    /// can only be changed on the Simulator.
    public func posture(orientation: String? = nil, hinge: String? = nil) async throws -> Posture {
        struct Body: Encodable { let orientation: String?; let hinge: String? }
        if orientation != nil || hinge != nil {
            return try await call("POST", "/settings/posture", body: Body(orientation: orientation, hinge: hinge))
        }
        return try await call("GET", "/settings/posture", body: Optional<Int>.none)
    }

    public struct Status: Decodable, Sendable {
        public let voiceOver: Bool
        /// VoiceOver was on before the runner started, so stopping leaves it on.
        public let voiceOverAtStart: Bool
    }

    public func status() async throws -> Status {
        try await call("GET", "/status", body: Optional<Int>.none, timeout: 5)
    }

    public struct Volume: Decodable, Sendable {
        /// Nil where the runner can't read or press the volume (the Simulator).
        public let previous: Double?
        public let level: Double?
        /// Why the volume wasn't set (VoiceOver off for a raise, since the buttons can
        /// change the ringer instead; the volume couldn't be read), or why it stopped
        /// part way (presses stopped changing it). `level` is where it ended.
        public let skipped: String?
        /// VoiceOver is off, so `level` is set once it's on: with it off, the volume
        /// buttons can change the ringer instead.
        public let waitsForVoiceOver: Bool?
    }

    /// Presses the device's volume buttons until it's about `level` (0 to 1);
    /// `onlyLower` leaves a quieter device as it is.
    public func volume(set level: Double, onlyLower: Bool = false) async throws -> Volume {
        struct Body: Encodable { let level: Double; let onlyLower: Bool }
        return try await call("POST", "/settings/volume", body: Body(level: level, onlyLower: onlyLower))
    }

    public struct Broadcast: Decodable, Sendable {
        /// Whether iOS shows its recording indicator.
        public let recording: Bool
        /// After a start: when the app under test was back in front, in seconds since
        /// 1970 by the device's clock.
        public let handedBackAt: Double?
        /// The extension's bundle ID, which names its storage on the device.
        public let extensionID: String
    }

    /// Starts a broadcast to VOFocus's extension in the runner app (a device whose
    /// runner was started with VOFOCUS_BROADCAST=1), or stops it.
    public func broadcast(start: Bool) async throws -> Broadcast {
        // A start can try twice: each waits up to 10 s for iOS's sheet, presses Start
        // Sharing, counts down 4 s and waits 20 s for the extension. XCUI's own waits for
        // the screen to settle add more on a busy device.
        try await call("POST", start ? "/broadcast/start" : "/broadcast/stop", body: Optional<Int>.none,
                       timeout: start ? 180 : 60)
    }

    public struct CaptionPanel: Decodable, Sendable {
        public let on: Bool
        public let previous: Bool
    }

    /// Reads VoiceOver's Caption Panel switch, or turns it on or off. Drives the
    /// Settings app, so it ends the current session.
    public func captionPanel(set on: Bool? = nil) async throws -> CaptionPanel {
        struct Body: Encodable { let on: Bool }
        if let on {
            // Through the Settings app, which on a fresh CI Simulator can take minutes to
            // open VoiceOver's page.
            return try await call("POST", "/settings/captionPanel", body: Body(on: on), timeout: 600)
        }
        return try await call("GET", "/settings/captionPanel", body: Optional<Int>.none)
    }

    public func swipe(_ direction: String, element: ElementQuery?) async throws -> SwipeResult {
        struct Body: Encodable { let direction: String; let element: ElementQuery? }
        return try await call("POST", "/swipe", body: Body(direction: direction, element: element))
    }

    /// Returns what VoiceOver said during a double tap, as activate does.
    @discardableResult
    public func tap(_ element: ElementQuery, double: Bool = false) async throws -> [String] {
        struct Body: Encodable { let element: ElementQuery }
        let result: Heard = try await call("POST", double ? "/doubleTap" : "/tap", body: Body(element: element))
        return result.heard ?? []
    }

    /// Returns what VoiceOver said while typing, as activate does.
    @discardableResult
    public func type(_ text: String, into element: ElementQuery?) async throws -> [String] {
        struct Body: Encodable { let text: String; let element: ElementQuery? }
        let result: Heard = try await call("POST", "/type", body: Body(text: text, element: element))
        return result.heard ?? []
    }

    /// Speech the runner collected during a call (missing from older runners).
    private struct Heard: Decodable { let heard: [String]? }

    private struct ErrorBody: Decodable {
        struct Detail: Decodable { let code: String; let message: String }
        let error: Detail
    }

    /// A launch can take minutes on a slow CI Simulator: when XCUI fails to terminate
    /// the old copy of the app, the runner waits for it and then launches again.
    public static let launchTimeout: TimeInterval = 300

    private func call<Body: Encodable, Result: Decodable>(
        _ method: String, _ path: String, body: Body?, timeout: TimeInterval = 120
    ) async throws -> Result {
        let data = try body.map { try JSONEncoder().encode($0) }
        let response = try await send(method, path, body: data, timeout: timeout)
        guard response.ok else {
            let detail = try? JSONDecoder().decode(ErrorBody.self, from: response.body).error
            throw RunnerFailure(status: response.status, code: detail?.code ?? "http\(response.status)",
                                message: detail?.message ?? response.text)
        }
        return try JSONDecoder().decode(Result.self, from: response.body)
    }
}
