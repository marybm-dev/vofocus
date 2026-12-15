import Foundation
import VOFocusAudio
import VOFocusKit

/// record_start and record_stop (opt-in, VOFOCUS_RECORDING=1): a video of the screen
/// with sound, and captions of what VoiceOver said, for a person to watch focus move.
///
/// Recording stops on record_stop, runner_stop, when the server exits, or after a time
/// limit, so nothing keeps recording unnoticed. The files stay until someone deletes
/// them. record_stop also reports what was actually heard after each tool call, from
/// the video's sound track.
actor RecordingTools {
    static let enabled = ProcessInfo.processInfo.environment["VOFOCUS_RECORDING"] == "1"

    private let manager: RunnerManager
    private let buildDirectory: URL
    private var recorder: ScreenRecorder?
    private var limit: Task<Void, Never>?
    /// Why the last recording stopped on its own, for record_stop to say, with what was
    /// heard.
    private var stoppedEarly: (ScreenRecording, String, [String])?
    /// The tool calls while recording, to line up what was heard with.
    private var events: [AudioEvent] = []
    /// Matches VoiceOver's sounds (a SoundDetector, which needs macOS 26).
    private var detector: (any Sendable)?

    init(manager: RunnerManager, buildDirectory: URL) {
        self.manager = manager
        self.buildDirectory = buildDirectory
    }

    var isRecording: Bool { recorder != nil }

    func start(maxMinutes: Double) async throws -> String {
        if recorder != nil { return "Already recording. Call record_stop to finish." }
        let folder = Self.newFolder(in: buildDirectory)
        let recorder: ScreenRecorder
        var notice = ""
        var sounds: URL?
        if let device = manager.configuration.device {
            recorder = ScreenRecorder(source: .device(device, runner: try await manager.client()), folder: folder)
            notice = " " + ScreenRecorder.deviceNotice + " Tell the user."
            sounds = try? await SimulatorAudioSource.soundsFolder(device: device)
        } else {
            guard let udid = try await Shell.simulatorUDID(named: manager.configuration.simulator) else {
                throw RecordingToolError("No iOS 27 Simulator named \"\(manager.configuration.simulator)\".")
            }
            recorder = ScreenRecorder(source: .simulator(udid: udid), folder: folder)
            sounds = try? await SimulatorAudioSource.soundsFolder(simulator: udid)
        }
        try await recorder.start()
        self.recorder = recorder
        events = [AudioEvent(label: "before the first tool call", started: Date(), reportedSpeech: nil)]
        if #available(macOS 26, *) { detector = sounds.flatMap { try? SoundDetector(soundsFolder: $0) } }
        stoppedEarly = nil
        limit = Task { [weak self] in
            try? await Task.sleep(for: .seconds(maxMinutes * 60))
            guard !Task.isCancelled else { return }
            await self?.stop(reason: "Recording stopped at the \(Int(maxMinutes))-minute limit.")
        }
        return """
            Recording the screen with sound, and captions of what VoiceOver says, for up to \
            \(Int(maxMinutes)) minutes.\(notice) Use the other tools, then call record_stop.
            """
    }

    /// Adds what a tool call heard VoiceOver say to the captions. VoiceOver speaks near
    /// the end of a call (after a launch or a move), so the caption starts a second
    /// before the call finished, or when it started if it was quicker.
    func caption(_ label: String, started: Date, finished: Date, response: String?) async {
        guard let recorder else { return }
        let speech = response.flatMap(Self.speech(fromResponse:))
        events.append(AudioEvent(label: label, started: started, reportedSpeech: speech,
                                 listensOnly: label.hasPrefix("vo_speech")))
        guard let speech else { return }
        await recorder.caption(speech, at: max(started, finished.addingTimeInterval(-1)))
    }

    func finish() async throws -> String {
        let (recording, reason, heard): (ScreenRecording, String?, [String])
        if let recorder {
            (recording, heard) = await stopRecorder(recorder)
            reason = nil
        } else if let early = stoppedEarly {
            (recording, reason, heard) = early
            stoppedEarly = nil
        } else {
            throw RecordingToolError("Not recording. Call record_start first.")
        }
        return Self.describe(recording, reason: reason, heard: heard)
    }

    /// Stops a recording without a record_stop call; record_stop then reports it.
    func stop(reason: String) async {
        guard let recorder else { return }
        let (recording, heard) = await stopRecorder(recorder)
        stoppedEarly = (recording, reason, heard)
    }

    /// Stops recording, then works out what was heard after each tool call.
    private func stopRecorder(_ recorder: ScreenRecorder) async -> (ScreenRecording, [String]) {
        limit?.cancel()
        limit = nil
        self.recorder = nil
        let recording = await recorder.stop()
        let events = self.events
        self.events = []
        guard #available(macOS 26, *) else { return (recording, []) }
        guard let report = await AudioAnalysis.analyze(
            recording, events: events, detector: detector as? SoundDetector, title: "MCP recording",
            fromDevice: manager.configuration.device != nil) else { return (recording, []) }
        if let folder = recording.video?.deletingLastPathComponent() {
            try? report.write(to: folder.appending(path: "report.json"))
        }
        var lines = ["Heard (transcription can mishear clipped words):"]
        lines += report.lines.isEmpty ? ["nothing"] : report.lines.map { "  \($0)" }
        return (recording, lines)
    }

    static func describe(_ recording: ScreenRecording, reason: String?, heard: [String] = []) -> String {
        var lines: [String] = []
        if let reason { lines.append(reason) }
        lines += heard
        if let video = recording.video {
            let megabytes = Double(recording.bytes) / 1_000_000
            lines.append("Video: \(video.path) (\(Int(recording.seconds.rounded())) s, \(String(format: "%.1f", megabytes)) MB)")
        } else {
            lines.append("No video was saved.")
        }
        lines.append(recording.captions.map { "Captions: \($0.path)" } ?? "No captions: VoiceOver said nothing the tools reported.")
        lines += recording.notes
        lines.append("The files stay until someone deletes them; give the user the path to watch it.")
        return lines.joined(separator: "\n")
    }

    private static func newFolder(in buildDirectory: URL) -> URL {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        return buildDirectory.appending(path: "recordings/\(formatter.string(from: Date()))")
    }

    /// The speech in a runner reply: `utterance`, or a walk's `stops`.
    static func speech(fromResponse text: String) -> String? {
        guard let object = try? JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any] else { return nil }
        if let utterance = object["utterance"] as? String { return utterance }
        if let stops = object["stops"] as? [String] { return stops.joined(separator: " ") }
        return nil
    }
}

struct RecordingToolError: Error, CustomStringConvertible {
    let description: String
    init(_ description: String) { self.description = description }
}
