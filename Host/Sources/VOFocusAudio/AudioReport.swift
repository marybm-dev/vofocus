@preconcurrency import AVFoundation
import Foundation

/// Something that happened while listening (a scenario step, or an MCP tool call),
/// for lining the audio up with.
public struct AudioEvent: Sendable {
    public let label: String
    public let started: Date
    /// What the runner reported VoiceOver saying, if anything.
    public let reportedSpeech: String?
    /// It only waited for speech something else caused (a `speech` step, vo_speech).
    public let listensOnly: Bool

    public init(label: String, started: Date, reportedSpeech: String?, listensOnly: Bool = false) {
        self.label = label
        self.started = started
        self.reportedSpeech = reportedSpeech
        self.listensOnly = listensOnly
    }
}

/// What was heard while listening, step by step. Saved as JSON beside the recordings.
public struct AudioReport: Sendable, Codable {
    public let title: String
    public let started: Date
    public let folder: String
    public let speechFile: String?
    public let soundsFile: String?
    public let steps: [StepAudio]
    public let words: [HeardWord]
    public let sounds: [HeardSound]
    public let notes: [String]

    /// One line per step that heard something, reported speech or played a sound,
    /// then any notes.
    public var lines: [String] {
        var lines: [String] = []
        for step in steps where !step.heard.isEmpty || !step.sounds.isEmpty || step.expected != nil {
            var parts: [String] = []
            if step.heard.isEmpty {
                parts.append(step.untranscribedSpeech
                    ? "heard speech that wasn't transcribed (listen to the recording)" : "heard nothing")
            } else {
                let text = step.heard.count > 160 ? step.heard.prefix(160) + "…" : Substring(step.heard)
                var speech = "heard \"\(text)\""
                if step.cutOff {
                    if let heard = step.wordsHeard, let expected = step.wordsExpected, heard < expected {
                        speech += ", cut off (\(heard) of \(expected) words)"
                    } else {
                        speech += ", cut off"
                    }
                }
                parts.append(speech)
            }
            if !step.sounds.isEmpty {
                parts.append("sounds: " + Self.collapse(step.sounds.map(\.label)).joined(separator: ", "))
            }
            lines.append("\(step.label): \(parts.joined(separator: "; "))")
        }
        return lines + notes.map { "note: \($0)" }
    }

    /// The recordings, as "speech.wav, sounds.wav" or "nothing recorded".
    public var filesDescription: String {
        var files: [String] = []
        for file in [speechFile, soundsFile].compactMap({ $0 }) where !files.contains(file) { files.append(file) }
        return files.isEmpty ? "nothing recorded" : files.joined(separator: ", ")
    }

    public func write(to url: URL) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .iso8601
        try encoder.encode(self).write(to: url)
    }

    /// Runs of the same label as one, with a count: "focus moved ×28".
    static func collapse(_ labels: [String]) -> [String] {
        var result: [(label: String, count: Int)] = []
        for label in labels {
            if result.last?.label == label { result[result.count - 1].count += 1 } else { result.append((label, 1)) }
        }
        return result.map { $0.count > 1 ? "\($0.label) ×\($0.count)" : $0.label }
    }
}

@available(macOS 26, *)
public enum AudioAnalysis {
    static let silentSimulator = """
        The recording is silent. If VoiceOver spoke, macOS didn't allow recording system \
        audio: allow it in System Settings > Privacy & Security > Screen & System Audio \
        Recording for the app running VOFocus. A CI machine with nobody to answer the \
        prompt records silence; see docs/AUDIO.md.
        """

    static let silentDevice = """
        The recording is silent. If VoiceOver spoke, check that the app running VOFocus has \
        Camera access (System Settings > Privacy & Security > Camera; recording a device \
        over USB counts as a camera) and that the device isn't playing to Bluetooth \
        headphones or a car. If the runner also stopped right after audio_start, restart \
        the device and plug it back in; see docs/AUDIO.md.
        """

    /// Finds the sounds, transcribes the speech and lines both up with `events`.
    public static func analyze(
        _ recording: AudioRecording, events: [AudioEvent], detector: SoundDetector?, title: String
    ) async -> AudioReport {
        var notes = recording.notes
        var sounds: [HeardSound] = []
        var words: [HeardWord] = []
        if let file = recording.sounds, let detector {
            do { sounds = try detector.detect(in: file) } catch { notes.append("Sound matching failed: \(error)") }
        }
        var audible: [ClosedRange<Double>] = []
        if let file = recording.speech {
            do { words = try await Transcription.words(in: file) } catch { notes.append("Transcription failed: \(error)") }
            if let loud = try? SoundDetector.loudStretches(in: file) {
                words = AudioTimeline.trimmedToSound(words, loud: loud)
            }
            audible = (try? SoundDetector.audibleStretches(in: file, excluding: sounds)) ?? []
        }
        if recording.speech != nil, words.isEmpty, sounds.isEmpty, audible.isEmpty, events.count > 1 {
            notes.append(recording.silentHint ?? (recording.fromDevice ? AudioAnalysis.silentDevice : AudioAnalysis.silentSimulator))
        }
        let windows = events.map {
            StepWindow(label: $0.label, start: $0.started.timeIntervalSince(recording.started),
                       expected: $0.reportedSpeech, listensOnly: $0.listensOnly)
        }
        let end = recording.stopped.timeIntervalSince(recording.started)
        return AudioReport(
            title: title, started: recording.started, folder: recording.folder.path,
            speechFile: recording.speech?.lastPathComponent, soundsFile: recording.sounds?.lastPathComponent,
            steps: AudioTimeline.steps(windows, words: words, sounds: sounds, audible: audible, end: end),
            words: words, sounds: sounds, notes: notes)
    }
}

@available(macOS 26, *)
extension AudioAnalysis {
    static let silentBroadcast = """
        The recording is silent. If VoiceOver spoke, check that the device isn't playing to \
        Bluetooth headphones or a car, and that its Ring/Silent switch or Silent Mode isn't \
        muting VoiceOver.
        """

    /// What was heard in a screen recording with sound, lined up with `events`: the
    /// video's sound track is copied to `<name>.wav` beside it, then transcribed and
    /// matched like any audio recording. Nil when the video has no sound track.
    public static func analyze(
        _ screen: ScreenRecording, events: [AudioEvent], detector: SoundDetector?, title: String, fromDevice: Bool
    ) async -> AudioReport? {
        guard let video = screen.video, let started = screen.started else { return nil }
        let asset = AVURLAsset(url: video)
        guard let duration = try? await asset.load(.duration),
              let tracks = try? await asset.loadTracks(withMediaType: .audio), !tracks.isEmpty else { return nil }
        let wav = video.deletingPathExtension().appendingPathExtension("wav")
        var notes: [String] = []
        var speech: URL? = wav
        do {
            try await ScreenRecorder.mix([video], from: 0, duration: duration, into: wav)
        } catch {
            notes.append("Couldn't copy the video's sound to analyze it (\(error)).")
            speech = nil
        }
        // The sound track mixes VoiceOver's speech and sounds, as a device's audio does.
        let recording = AudioRecording(
            started: started, stopped: started.addingTimeInterval(duration.seconds), folder: video.deletingLastPathComponent(),
            speech: speech, sounds: speech, notes: notes, fromDevice: fromDevice,
            silentHint: fromDevice ? silentBroadcast : nil)
        return await analyze(recording, events: events, detector: detector, title: title)
    }
}

extension AudioReport {
    /// Whether the recording has `text`'s words, in order, between the start of the
    /// step before `step` and the end of `step` (indexes into `steps`). For a `speech`
    /// step the runner failed: VoiceOver may have said it anyway, in a way the
    /// runner can't see (see Runner.collectingSpeech).
    public func heard(_ text: String, aroundStep step: Int) -> Bool {
        guard steps.indices.contains(step) else { return false }
        let from = steps[max(step - 1, 0)].start
        let to = steps[step].end
        let expected = AudioTimeline.normalizedWords(Self.droppingZeroCents(text))
        guard !expected.isEmpty else { return false }
        let heard = words.filter { $0.start >= from && $0.start < to }
            .flatMap { AudioTimeline.normalizedWords(Self.droppingZeroCents($0.text)) }
        return AudioTimeline.commonSubsequenceLength(expected, heard) == expected.count
    }

    /// "$35.00" → "$35": VoiceOver says whole amounts without cents, and speech
    /// recognition writes them that way.
    static func droppingZeroCents(_ text: String) -> String {
        text.replacingOccurrences(of: #"(\d)\.00\b"#, with: "$1", options: .regularExpression)
    }
}
