import Foundation
import XCTest

// MARK: - Requests

struct SessionRequest: Decodable {
    let bundleId: String
    var arguments: [String]?
    var environment: [String: String]?
    /// Turn VoiceOver on for this session (default true).
    var voiceOver: Bool?
    /// false: if the app is running, bring it to the front as it is instead of
    /// relaunching it.
    var relaunch: Bool?
}

struct QueryRequest: Decodable {
    let element: ElementQuery
}

struct OptionalQueryRequest: Decodable {
    var element: ElementQuery?
}

struct RotorRequest: Decodable {
    /// A rotor setting as VoiceOver says it, such as "Containers" or "Headings".
    let item: String
    /// Also list every element the setting moves between (every heading, say), in
    /// order, by swiping up to the first and down to the last.
    var list: Bool?
}

struct RotorResult: Encodable {
    let utterance: String
    /// How many times the rotor turned to get there.
    let turns: Int
    /// What VoiceOver last said before the rotor turned: normally the element it's on,
    /// which the rotor doesn't move, and where a vo_swipe moves on from.
    var focus: String?
    /// With list: what VoiceOver said for each element the setting moves between.
    var items: [String]?
    var note: String?
}

struct Screenshot: Encodable {
    /// Base64 JPEG.
    let jpeg: String
    let width: Int
    let height: Int
}

struct CaptionPanelRequest: Decodable {
    let on: Bool
}

struct VolumeRequest: Decodable {
    /// 0 to 1.
    let level: Double
    /// Only turn it down: a quieter device is left as it is.
    var onlyLower: Bool?
}

struct VolumeResult: Encodable {
    /// Nil where the runner can't read or press the volume (the Simulator).
    let previous: Double?
    let level: Double?
    /// Why the volume was left as it is, when the buttons might not do what they say.
    var skipped: String? = nil
    /// VoiceOver is off, so `level` is set once it's on: with it off, the buttons would
    /// change the ringer instead.
    var waitsForVoiceOver: Bool? = nil
}

struct CaptionPanelResult: Encodable {
    let on: Bool
    let previous: Bool
}

struct NavigationStyleRequest: Decodable {
    /// "flat" or "grouped".
    let style: String
}

struct NavigationStyleResult: Encodable {
    let style: String
    let previous: String
}

struct PostureRequest: Decodable {
    /// "portrait", "portraitUpsideDown", "landscapeLeft" or "landscapeRight".
    let orientation: String?
    /// iPhone Duo: "folded" or "open".
    let hinge: String?
}

struct PostureResult: Encodable {
    /// As above, or "faceUp", "faceDown" or "unknown" when read.
    let orientation: String
    let previousOrientation: String
    /// "folded", "open" or "partlyOpen"; nil on a device without a hinge.
    let hinge: String?
    let previousHinge: String?
}

struct SwipeRequest: Decodable {
    /// "up" or "down".
    let direction: String
    var element: ElementQuery?
}

struct SwipeResult: Encodable {
    /// What VoiceOver said after the swipe.
    let utterance: String?
    /// The element's accessibility value after the swipe.
    let value: String?
    var note: String?
}

struct TypeRequest: Decodable {
    let text: String
    var element: ElementQuery?
}

struct WalkRequest: Decodable {
    /// "next" (default) or "previous".
    var direction: String?
    /// Maximum moves before giving up (default 50).
    var max: Int?
    /// "start" (default): rewind to the first element, then walk the whole screen.
    /// "current": walk on from wherever focus is; the first stop is VoiceOver's last
    /// speech, which can be stale right after a relaunch.
    var from: String?
    /// Stop at the first stop whose speech contains this (case-insensitive); with it,
    /// max defaults to 150.
    var until: String?
}

/// Finds one element in the app. Every field is optional, but give at least one of
/// identifier or label. `type` is an XCUIElement.ElementType name such as "button".
struct ElementQuery: Decodable, CustomStringConvertible {
    var identifier: String?
    var label: String?
    /// Part of the label; it must pick out one element (or give index).
    var labelContains: String?
    var type: String?
    var index: Int?
    /// Seconds to wait for the element to exist (default 3).
    var timeout: Double?

    var description: String {
        [identifier.map { "identifier=\($0)" }, label.map { "label=\($0)" },
         labelContains.map { "labelContains=\($0)" },
         type.map { "type=\($0)" }, index.map { "index=\($0)" }]
            .compactMap { $0 }.joined(separator: " ")
    }
}

// MARK: - Responses

struct Speech: Encodable {
    let utterance: String
    var note: String?
}

struct SessionInfo: Encodable {
    let bundleId: String
    let voiceOver: Bool
    /// Seconds VoiceOver took to start speaking in the app.
    let readyAfter: Double?
    /// The first thing VoiceOver said, usually the app name and the first element.
    let utterance: String?
    /// The app's name as VoiceOver says it, so callers can drop it from `utterance`.
    var appName: String?
    /// Something worth knowing that isn't an error, such as an unknown landing.
    var note: String?
    /// Whether the app was open (in front or in the background) before this launch.
    var wasRunning: Bool?
}

struct TerminateRequest: Decodable {
    let bundleId: String
}

struct TerminateResult: Encodable {
    let bundleId: String
    /// False when it wasn't running, so there was nothing to close.
    let wasRunning: Bool
}

struct Status: Encodable {
    let ready = true
    let bundleId: String?
    let voiceOver: Bool
    /// VoiceOver was on before the runner started, so stopping leaves it on.
    let voiceOverAtStart: Bool
}

struct WalkResult: Encodable {
    /// Every stop in order, starting with where focus was.
    let stops: [String]
    /// True if VoiceOver stopped moving (the last element repeated); false if `max` ran
    /// out or focus loops.
    let reachedEnd: Bool
    /// Set when focus loops: moving on from the last stop returns to stops[loopsBackTo].
    var loopsBackTo: Int?
    /// For stops a device cut off at 64 characters, the full label of the element the
    /// stop starts like.
    var fullLabels: [FullLabel]?
    var note: String?
    /// With until: whether a stop said it (the last stop, if so).
    var found: Bool?

    struct FullLabel: Encodable {
        let stop: Int
        let label: String
        /// The stop already has the whole label; only the trait or hint after it was cut.
        let labelWhole: Bool?
    }
}

struct Activated: Encodable {
    /// Each new thing VoiceOver said while activating (or double tapping, or
    /// typing), in order: what the app announced, then usually the new state.
    let heard: [String]
    /// Whether anything on screen (elements, labels, values, frames) changed within
    /// about 1.5 s; nil when there was no snapshot to compare.
    var screenChanged: Bool? = nil
    /// What might have gone wrong, such as something covering the element.
    var note: String? = nil
}

/// What typing heard, and the text field's value afterwards.
struct Typed: Encodable {
    let heard: [String]
    /// The field's value after typing, so the caller can tell the text went in.
    var value: String? = nil
    var note: String? = nil
}

struct OK: Encodable {
    let ok = true
}

/// Success, with a hint for the caller.
struct Noted: Encodable {
    let ok = true
    let note: String
}

struct ErrorBody: Encodable {
    struct Detail: Encodable {
        let code: String
        let message: String
    }
    let error: Detail
}

// MARK: - Errors

enum RunnerError: Error {
    case badRequest(String)
    case notFound(String)
    case noSession
    case elementNotFound(ElementQuery, near: [String] = [])
    case ambiguous(ElementQuery, matches: [String])
    case speechTimeout(expected: String, last: String?)
    case focusUnresolved(String)
    case notHittable(ElementQuery, frame: CGRect)
    case notReachable(ElementQuery, readAs: [String])
    case appNotRunning(String)
    case launchFailed(String, issues: [String])
    case rotor(String)
    case settings(String)
    case xcuiFailure([String])
    case noKeyboardFocus

    var response: HTTPResponse {
        switch self {
        case .badRequest(let message):
            .error("badRequest", message, status: 400)
        case .notFound(let route):
            .error("notFound", "no route for \(route)", status: 404)
        case .noSession:
            .error("noSession", "start a session first: POST /session", status: 409)
        case .elementNotFound(let query, let near):
            .error("elementNotFound", near.isEmpty ? "no element matching \(query)" : """
                no element matching \(query). Elements on screen with labels like it (copy a label \
                exactly, with that type or no type, or use ui_tree): \(near.joined(separator: ", "))
                """, status: 409)
        case .ambiguous(let query, let matches):
            .error("ambiguous", """
                several elements match \(query): \(matches.joined(separator: ", ")). Use more of the \
                label, add a type, or give index (0 is the first).
                """, status: 409)
        case .speechTimeout(let expected, let last):
            .error("speechTimeout", "VoiceOver never said \"\(expected)\"; last heard \"\(last ?? "nothing")\"",
                   status: 409)
        case .notHittable(let query, let frame):
            .error("notHittable",
                   "\(query) can't be tapped: its frame \(NSCoder.string(for: frame)) is off screen or covered",
                   status: 409)
        case .notReachable(let query, let readAs):
            .error("notReachable", """
                VoiceOver never reached \(query) by swiping through the screen\
                \(readAs.isEmpty ? "" : " (also listening for \(readAs.map { "\"\($0)\"" }.joined(separator: " or ")))"). \
                VoiceOver may read it by another label: vo_walk lists what it says at each stop.
                """, status: 409)
        case .appNotRunning(let bundleId):
            .error("appNotRunning", "\(bundleId) isn't running in the foreground after launch; it may have crashed or been killed", status: 409)
        case .launchFailed(let bundleId, let issues):
            .error("launchFailed", "couldn't launch \(bundleId): \(issues.joined(separator: "; "))", status: 409)
        case .rotor(let message):
            .error("rotor", message, status: 409)
        case .settings(let message):
            .error("settings", message, status: 409)
        case .xcuiFailure(let issues):
            .error("xcuiFailure", issues.joined(separator: "; "), status: 500)
        case .noKeyboardFocus:
            .error("noKeyboardFocus", """
                nothing has keyboard focus to type into. Activate the text field first \
                (vo_activate, which brings up the keyboard), or pass {"element": …}.
                """, status: 409)
        case .focusUnresolved(let speech):
            .error("focusUnresolved",
                   """
                   couldn't match VoiceOver's last speech "\(speech)" to an element: it may be a system \
                   announcement or read differently from the element's label. Pass {"element": …} \
                   (ui_tree shows the labels).
                   """,
                   status: 409)
        }
    }
}

extension HTTPResponse {
    static func error(_ code: String, _ message: String, status: Int) -> HTTPResponse {
        .json(ErrorBody(error: .init(code: code, message: message)), status: status)
    }
}

extension XCUIVoiceOverService.Error {
    var codeName: String {
        switch code {
        case .failedToStart: "voiceOverFailedToStart"
        case .notRunning: "voiceOverNotRunning"
        case .noSpeech: "noSpeech"
        case .failedToStop: "voiceOverFailedToStop"
        @unknown default: "voiceOverError"
        }
    }
}
