import Foundation
import VOFocusAudio
import VOFocusKit
import VOFocusScenarios

/// `run --video <folder>`: a video of each scenario's run, with captions of what
/// VoiceOver said at each step, and the Caption Panel on so the picture shows it too.
/// No sound unless --video-sound, so a CI Mac needs no permission.
struct VideoCapture {
    let folder: URL
    let source: ScreenRecorder.Source
    let sound: Bool
    /// With sound: matches VoiceOver's sounds in the videos (a SoundDetector, which
    /// needs macOS 26), for the report of what was heard.
    var detector: (any Sendable)?
    /// Set when starting with sound was slow, which usually means macOS is waiting on a
    /// permission prompt nobody answers (as on CI): the rest of the run has no sound.
    private let soundOff = Flag()

    private final class Flag: @unchecked Sendable {
        var isSet = false
    }

    /// Starting with sound longer than this turns sound off for the rest of the run.
    static let slowStart: TimeInterval = 20

    static func prepare(folder path: String, sound: Bool, simulatorName: String, device: String?,
                        runner: RunnerClient) async throws -> VideoCapture {
        let folder = URL(fileURLWithPath: path).standardizedFileURL
        if let device {
            note(ScreenRecorder.deviceNotice)
            var capture = VideoCapture(folder: folder, source: .device(device, runner: runner), sound: sound)
            if sound, #available(macOS 26, *),
               let sounds = try? await SimulatorAudioSource.soundsFolder(device: device) {
                capture.detector = try? SoundDetector(soundsFolder: sounds)
            }
            return capture
        }
        guard let udid = try await Shell.simulatorUDID(named: simulatorName) else {
            throw RuntimeError("--video: no iOS 27 Simulator named \"\(simulatorName)\".")
        }
        var capture = VideoCapture(folder: folder, source: .simulator(udid: udid), sound: sound)
        if sound, #available(macOS 26, *), let sounds = try? await SimulatorAudioSource.soundsFolder(simulator: udid) {
            capture.detector = try? SoundDetector(soundsFolder: sounds)
        }
        return capture
    }

    /// With sound, what was actually heard at each step: the video's sound track,
    /// transcribed and lined up with the steps. Saved as
    /// `<scenario>.json` (and the sound as `<scenario>.wav`) beside the video.
    func heard(_ scenario: Scenario, _ result: ScenarioResult, _ recording: ScreenRecording) async -> (any Sendable)? {
        guard #available(macOS 26, *), sound else { return nil }
        let fromDevice = if case .device = source { true } else { false }
        guard let report = await AudioAnalysis.analyze(
            recording, events: Self.events(result), detector: detector as? SoundDetector, title: scenario.name,
            fromDevice: fromDevice) else { return nil }
        let name = scenario.file?.deletingPathExtension().lastPathComponent ?? "scenario"
        let json = folder.appending(path: "\(name).json")
        do { try report.write(to: json) } catch { note("Couldn't write \(json.path): \(error)") }
        return report
    }

    /// The launch, then each step. Launching speaks where VoiceOver lands, which the
    /// landing step reports.
    static func events(_ result: ScenarioResult) -> [AudioEvent] {
        var steps = result.steps
        let landing = steps.first.flatMap { if case .landing = $0.step { return $0 } else { return nil } }
        if landing != nil { steps.removeFirst() }
        var events = [AudioEvent(label: landing == nil ? "launch" : "landing", started: result.started ?? Date(),
                                 reportedSpeech: landing?.observed?.first)]
        for step in steps {
            guard let started = step.started else { continue }
            let listensOnly = switch step.step { case .speech, .current: true; default: false }
            events.append(AudioEvent(label: step.step.summary, started: started, reportedSpeech: step.reportedSpeech,
                                     listensOnly: listensOnly))
        }
        return events
    }

    /// Runs `body` while recording, then saves the video and captions.
    func record(_ scenario: Scenario, _ body: () async -> ScenarioResult) async -> (ScenarioResult, ScreenRecording?) {
        let name = scenario.file?.deletingPathExtension().lastPathComponent ?? "scenario"
        let withSound = sound && !soundOff.isSet
        let recorder = ScreenRecorder(source: source, folder: folder, name: name, sound: withSound)
        let starting = Date()
        do {
            try await recorder.start()
        } catch {
            note("Couldn't record the screen: \(error)")
            return (await body(), nil)
        }
        if withSound, Date().timeIntervalSince(starting) > Self.slowStart {
            soundOff.isSet = true
            note("""
                Starting the video with sound took \(Int(Date().timeIntervalSince(starting))) s, which usually \
                means macOS is waiting for permission to record system audio. The rest of this run's \
                videos have no sound.
                """)
        }
        let result = await body()
        // Let the last step's speech show.
        try? await Task.sleep(for: .seconds(1.5))
        let stopped = Date()
        for (time, text) in Self.captions(result, end: stopped) { await recorder.caption(text, at: time) }
        return (result, await recorder.stop())
    }

    /// What VoiceOver said at each step, timed a second before the next step started (or
    /// when the step started, if it was quicker): it speaks at the end of a launch or move.
    /// A walk's stops are spread across the walk, one caption each.
    static func captions(_ result: ScenarioResult, end: Date) -> [(Date, String)] {
        var timed: [(start: Date, speech: [String])] = []
        for step in result.steps {
            let speech: [String]
            let started: Date?
            switch step.step {
            case .landing:
                speech = step.observed.flatMap(\.first).map { [$0] } ?? []
                started = result.started ?? step.started
            case .walk:
                speech = step.observed ?? []
                started = step.started
            default:
                speech = step.reportedSpeech.map { [$0] } ?? []
                started = step.started
            }
            if let started { timed.append((started, speech)) }
        }
        var captions: [(Date, String)] = []
        for (index, item) in timed.enumerated() where !item.speech.isEmpty {
            let next = index + 1 < timed.count ? timed[index + 1].start : end
            if item.speech.count == 1 {
                captions.append((max(item.start, next.addingTimeInterval(-1)), item.speech[0]))
            } else {
                let each = next.timeIntervalSince(item.start) / Double(item.speech.count)
                for (stop, text) in item.speech.enumerated() {
                    captions.append((item.start.addingTimeInterval(each * Double(stop)), text))
                }
            }
        }
        return captions
    }
}

extension ScreenRecording {
    func print() {
        if let video {
            Swift.print("    video: \(video.path) (\(Int(seconds.rounded())) s)")
        } else {
            Swift.print("    no video was saved")
        }
        if let captions { Swift.print("    captions: \(captions.path)") }
        for line in notes { Swift.print("    \(line)") }
    }
}

extension StepResult {
    /// What the runner reported VoiceOver saying during the step, if anything.
    var reportedSpeech: String? {
        switch step {
        case .next, .previous, .current, .focus, .speech, .swipe: observed?.first
        case .walk: observed?.joined(separator: " ")
        default: nil
        }
    }
}
