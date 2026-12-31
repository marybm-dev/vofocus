@preconcurrency import AVFoundation
import Foundation
import ImageIO
import VOFocusKit

/// A finished screen recording: the video (with sound) and its captions.
public struct ScreenRecording: Sendable {
    public let video: URL?
    /// The moment the video's time zero shows; captions count from here.
    public let started: Date?
    /// WebVTT subtitles of what VoiceOver said, from the tools' responses. Nil when
    /// nothing was said.
    public let captions: URL?
    public let seconds: Double
    public let bytes: Int
    public let notes: [String]
}

/// Records the Simulator's or a connected device's screen, with or without sound, to a video
/// file, and writes captions of what VoiceOver said alongside it.
///
/// - **Simulator:** `simctl io recordVideo` for the picture, and VOFocus's VoiceOver
///   recorder for the sound (VoiceOver's speech and sounds only, never the
///   microphone), put together into one MP4 when it stops. macOS asks once for
///   permission to record system audio; without it the video has no sound.
/// - **Device:** a broadcast to VOFocus's extension in the runner app (ReplayKit), over
///   the cable or Wi-Fi: the screen and the sound apps play, VoiceOver included, never
///   the microphone. The runner starts and stops it; the Mac copies the video with
///   devicectl, deletes it on the device, and trims off the start (the runner and iOS's
///   sheet) and the end (iOS's "stopped" alert).
public actor ScreenRecorder {
    public enum Source: Sendable {
        case simulator(udid: String)
        /// A device whose runner has the broadcast extension (`broadcast` in
        /// RunnerManager.Configuration), by the name or UDID devicectl knows it by.
        case device(String, runner: RunnerClient)
    }

    private let source: Source
    private let folder: URL
    private var notes: [String] = []
    private var captions = CaptionTrack()
    /// When the first frame was recorded; captions count from here.
    public private(set) var videoStarted: Date?

    // Simulator
    private var simctl: Process?
    private var simctlOutput: Pipe?
    private var audio: (any VoiceOverAudioRecorder)?
    // Device
    private var broadcast: RunnerClient.Broadcast?

    private let name: String
    private let sound: Bool

    /// The files go in `folder`: `<name>.mp4` and `<name>.vtt`. Without `sound` the video has no sound track, and the Simulator
    /// needs no macOS permission.
    public init(source: Source, folder: URL, name: String = "screen", sound: Bool = true) {
        self.source = source
        self.folder = folder
        self.name = name
        self.sound = sound
    }

    /// What to tell someone before recording a device.
    public static let deviceNotice = """
        Recording the device's screen and everything it plays: turn on Do Not Disturb on \
        it so notifications aren't recorded. iOS shows its recording indicator meanwhile.
        """

    public func start() async throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        // A retry records again under the same name.
        for ext in ["mp4", "vtt"] { try? FileManager.default.removeItem(at: folder.appending(path: "\(name).\(ext)")) }
        switch source {
        case .simulator(let udid): try await startSimulator(udid)
        case .device(_, let runner): try await startDevice(runner)
        }
    }

    /// Adds a caption: what VoiceOver said, at `time`.
    public func caption(_ text: String, at time: Date) {
        captions.add(text, at: time)
    }

    public func stop() async -> ScreenRecording {
        let stopped = Date()
        var video: URL?
        switch source {
        case .simulator: video = await stopSimulator()
        case .device(let device, let runner): video = await stopDevice(device, runner: runner, stopped: stopped)
        }
        var seconds = 0.0
        var bytes = 0
        if let file = video {
            seconds = (try? await AVURLAsset(url: file).load(.duration).seconds) ?? 0
            bytes = (try? FileManager.default.attributesOfItem(atPath: file.path)[.size] as? Int) ?? 0
            if seconds == 0 { video = nil; notes.append("The video came out empty.") }
        }
        var captionsFile: URL?
        if let start = videoStarted, let vtt = captions.webVTT(start: start, end: stopped) {
            let file = folder.appending(path: "\(name).vtt")
            if (try? vtt.write(to: file, atomically: true, encoding: .utf8)) != nil { captionsFile = file }
        }
        return ScreenRecording(video: video, started: videoStarted, captions: captionsFile, seconds: seconds, bytes: bytes,
                               notes: notes)
    }

    // MARK: - Simulator

    private var rawVideo: URL { folder.appending(path: "\(name)-picture.mp4") }

    private func startSimulator(_ udid: String) async throws {
        if !sound {
            // No sound track.
        } else if #available(macOS 14.2, *) {
            let recorder = SimulatorAudioRecorder(simulator: udid, directory: folder, name: name)
            do {
                try await recorder.start()
                audio = recorder
            } catch {
                notes.append("No sound: couldn't record VoiceOver's audio (\(error)).")
            }
        } else {
            notes.append("No sound: recording the Simulator's audio needs macOS 14.2 or later.")
        }
        var started = try await startRecordVideo(udid, display: nil)
        // A Simulator with more than one screen (iPhone Duo) needs one named; simctl
        // can't tell which is in use, so record the one that isn't dark.
        if !started.started, started.output.contains("Cannot choose between"),
           let display = await Self.litDisplay(udid, among: Self.displayChoices(in: started.output)) {
            started = try await startRecordVideo(udid, display: display)
        }
        guard started.started else {
            let process = started.process
            if process.isRunning { process.interrupt() }
            _ = await audio?.stop()
            audio = nil
            throw ScreenRecordingError("The Simulator didn't start recording its screen (simctl io recordVideo).")
        }
        videoStarted = Date()
    }

    /// Starts `simctl io recordVideo` and waits until it reports the first frame, or
    /// exits. Returns whether it started and what it printed.
    private func startRecordVideo(_ udid: String, display: String?)
        async throws -> (started: Bool, output: String, process: Process) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/xcrun")
        process.arguments = ["simctl", "io", udid, "recordVideo", "--codec=h264", "--force"]
            + (display.map { ["--display=\($0)"] } ?? []) + [rawVideo.path]
        let output = Pipe()
        process.standardOutput = output
        process.standardError = output
        let started = StartedFlag()
        let printed = OutputText()
        output.fileHandleForReading.readabilityHandler = { handle in
            let text = String(decoding: handle.availableData, as: UTF8.self)
            printed.append(text)
            if text.contains("Recording started") { started.set() }
        }
        try process.run()
        simctl = process
        simctlOutput = output
        // Usually a second or two; on a slow CI machine it has taken over 10.
        let deadline = Date().addingTimeInterval(60)
        while !started.isSet && process.isRunning && Date() < deadline {
            try? await Task.sleep(for: .milliseconds(50))
        }
        if !started.isSet, !process.isRunning {
            try? await Task.sleep(for: .milliseconds(100))  // The rest of its output.
        }
        return (started.isSet, printed.text, process)
    }

    /// The displays simctl offers when it can't choose one, such as
    /// "    --display=3  LCD-1 (primary-1) 2007x2853".
    static func displayChoices(in output: String) -> [String] {
        output.split(separator: "\n").compactMap { line in
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard trimmed.hasPrefix("--display=") else { return nil }
            return trimmed.dropFirst("--display=".count).split(separator: " ").first.map(String.init)
        }
    }

    /// Of `displays`, the one showing something: a folded iPhone Duo's inner screen,
    /// or its outer one when open, is black. Each is screenshotted to a temporary file,
    /// deleted at once.
    static func litDisplay(_ udid: String, among displays: [String]) async -> String? {
        var best: (display: String, brightness: Double)?
        for display in displays {
            let file = FileManager.default.temporaryDirectory.appending(path: "vofocus-display-\(UUID().uuidString).png")
            defer { try? FileManager.default.removeItem(at: file) }
            guard (try? await Shell.run(["xcrun", "simctl", "io", udid, "screenshot", "--display=\(display)", file.path]))?.status == 0,
                  let brightness = meanBrightness(of: file) else { continue }
            if brightness > (best?.brightness ?? -1) { best = (display, brightness) }
        }
        return best?.display
    }

    /// The average brightness of an image, 0 to 1, from a small copy of it.
    static func meanBrightness(of file: URL) -> Double? {
        guard let source = CGImageSourceCreateWithURL(file as CFURL, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                  kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: 64,
              ] as CFDictionary)
        else { return nil }
        let width = image.width, height = image.height
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        let drawn = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8,
                                          bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            else { return false }
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard drawn, !pixels.isEmpty else { return nil }
        var total = 0
        for index in stride(from: 0, to: pixels.count, by: 4) {
            total += Int(pixels[index]) + Int(pixels[index + 1]) + Int(pixels[index + 2])
        }
        return Double(total) / Double(pixels.count / 4 * 3 * 255)
    }

    private func stopSimulator() async -> URL? {
        guard let process = simctl else { return nil }
        simctl = nil
        if process.isRunning { process.interrupt() }
        let deadline = Date().addingTimeInterval(30)
        while process.isRunning && Date() < deadline { try? await Task.sleep(for: .milliseconds(100)) }
        simctlOutput?.fileHandleForReading.readabilityHandler = nil
        simctlOutput = nil
        let sound = await audio?.stop()
        audio = nil
        guard FileManager.default.fileExists(atPath: rawVideo.path) else {
            notes.append("The Simulator didn't save a video.")
            return nil
        }
        let final = folder.appending(path: "\(name).mp4")
        let tracks = [sound?.speech, sound?.sounds].compactMap { $0 }
        defer { for file in tracks { try? FileManager.default.removeItem(at: file) } }
        guard let sound, !tracks.isEmpty, let start = videoStarted else {
            try? FileManager.default.moveItem(at: rawVideo, to: final)
            return final
        }
        do {
            try await Self.combine(picture: rawVideo, sound: tracks, soundOffset: start.timeIntervalSince(sound.started), into: final)
            try? FileManager.default.removeItem(at: rawVideo)
        } catch {
            notes.append("No sound: couldn't add VoiceOver's audio to the video (\(error)).")
            try? FileManager.default.moveItem(at: rawVideo, to: final)
        }
        return final
    }

    /// Puts the Simulator's picture and VoiceOver's audio files into one MP4, the audio
    /// starting `soundOffset` seconds into its files (they start before the picture).
    /// Speech and sounds are mixed into one track, since players often play only the first.
    static func combine(picture: URL, sound: [URL], soundOffset: Double, into output: URL) async throws {
        let pictureAsset = AVURLAsset(url: picture)
        let duration = try await pictureAsset.load(.duration)
        let mixed = output.deletingPathExtension().appendingPathExtension("sound.wav")
        defer { try? FileManager.default.removeItem(at: mixed) }
        try await mix(sound, from: soundOffset, duration: duration, into: mixed)

        let composition = AVMutableComposition()
        guard let pictureTrack = try await pictureAsset.loadTracks(withMediaType: .video).first,
              let videoTrack = composition.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid)
        else { throw ScreenRecordingError("the Simulator's video has no picture") }
        try videoTrack.insertTimeRange(CMTimeRange(start: .zero, duration: duration), of: pictureTrack, at: .zero)
        videoTrack.preferredTransform = try await pictureTrack.load(.preferredTransform)
        let soundAsset = AVURLAsset(url: mixed)
        if let track = try await soundAsset.loadTracks(withMediaType: .audio).first,
           let audioTrack = composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) {
            let length = CMTimeMinimum(duration, try await soundAsset.load(.duration))
            try audioTrack.insertTimeRange(CMTimeRange(start: .zero, duration: length), of: track, at: .zero)
        }
        guard let export = AVAssetExportSession(asset: composition, presetName: AVAssetExportPresetHighestQuality) else {
            throw ScreenRecordingError("can't export the video")
        }
        try? FileManager.default.removeItem(at: output)
        try await export.export(to: output, as: .mp4)
    }

    /// Mixes audio files into one WAV, from `offset` seconds into them, `duration` long.
    static func mix(_ files: [URL], from offset: Double, duration: CMTime, into output: URL) async throws {
        let composition = AVMutableComposition()
        let start = CMTime(seconds: max(0, offset), preferredTimescale: 48_000)
        for file in files {
            let asset = AVURLAsset(url: file)
            guard let track = try await asset.loadTracks(withMediaType: .audio).first,
                  let audioTrack = composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid)
            else { continue }
            let length = CMTimeMinimum(duration, CMTimeSubtract(try await asset.load(.duration), start))
            guard length > .zero else { continue }
            try audioTrack.insertTimeRange(CMTimeRange(start: start, duration: length), of: track, at: .zero)
        }
        let tracks = composition.tracks(withMediaType: .audio)
        guard !tracks.isEmpty else { throw ScreenRecordingError("no audio in the recording's time") }
        let pcm: [String: Any] = [
            AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: 48_000, AVNumberOfChannelsKey: 2,
            AVLinearPCMBitDepthKey: 16, AVLinearPCMIsFloatKey: false, AVLinearPCMIsBigEndianKey: false,
            AVLinearPCMIsNonInterleaved: false,
        ]
        let reader = try AVAssetReader(asset: composition)
        let readOutput = AVAssetReaderAudioMixOutput(audioTracks: tracks, audioSettings: pcm)
        reader.add(readOutput)
        try? FileManager.default.removeItem(at: output)
        let writer = try AVAssetWriter(outputURL: output, fileType: .wav)
        let input = AVAssetWriterInput(mediaType: .audio, outputSettings: pcm)
        writer.add(input)
        guard reader.startReading(), writer.startWriting() else {
            throw ScreenRecordingError(reader.error?.localizedDescription ?? writer.error?.localizedDescription ?? "can't mix the audio")
        }
        writer.startSession(atSourceTime: .zero)
        while let buffer = readOutput.copyNextSampleBuffer() {
            while !input.isReadyForMoreMediaData { try await Task.sleep(for: .milliseconds(5)) }
            input.append(buffer)
        }
        input.markAsFinished()
        await writer.finishWriting()
        if writer.status != .completed { throw ScreenRecordingError(writer.error?.localizedDescription ?? "can't write the audio") }
    }

    // MARK: - Device

    private func startDevice(_ runner: RunnerClient) async throws {
        let result: RunnerClient.Broadcast
        do {
            result = try await runner.broadcast(start: true)
        } catch {
            await stopLateStart(runner)
            throw ScreenRecordingError("The device didn't start recording: \(error)")
        }
        guard result.recording else {
            await stopLateStart(runner)
            throw ScreenRecordingError("The device didn't start recording.")
        }
        broadcast = result
        // Captions count from when the app under test was back in front: the video is
        // trimmed to start there.
        videoStarted = result.handedBackAt.map { Date(timeIntervalSince1970: $0) } ?? Date()
    }

    /// After a start that failed or timed out here: the device may still have started
    /// (late, after this side gave up), and nothing else would stop it. The runner takes
    /// one request at a time, so this stop comes after the start has finished either way.
    /// The extension's file stays on the device until the next start clears it.
    private func stopLateStart(_ runner: RunnerClient) async {
        _ = try? await runner.broadcast(start: false)
    }

    /// What the extension wrote next to the video (counts only).
    struct BroadcastStatus: Decodable {
        let finished: Bool
        let firstFrameAt: Double?
        let problem: String?
    }

    private func stopDevice(_ device: String, runner: RunnerClient, stopped: Date) async -> URL? {
        guard let started = broadcast else { return nil }
        broadcast = nil
        do {
            let result = try await runner.broadcast(start: false)
            if result.recording { notes.append("iOS still showed its recording indicator after the recording stopped.") }
        } catch {
            notes.append("Couldn't stop the device's recording (\(error)); stop it from the indicator at the top of its screen.")
        }
        let copied = folder.appending(path: "\(name)-device", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: copied) }
        var status: BroadcastStatus?
        // The extension finishes the file when asked to stop; give it a moment if not yet.
        for attempt in 0..<4 {
            if attempt > 0 { try? await Task.sleep(for: .seconds(2)) }
            try? FileManager.default.removeItem(at: copied)
            do {
                try await Self.devicectl(["copy", "from", "--device", device, "--domain-type", "appDataContainer",
                                          "--domain-identifier", started.extensionID, "--source", "Documents/broadcast",
                                          "--destination", copied.path])
            } catch {
                notes.append("Couldn't copy the video from the device (\(error)).")
                return nil
            }
            status = try? JSONDecoder().decode(BroadcastStatus.self, from: Data(contentsOf: copied.appending(path: "status.json")))
            if status?.finished == true { break }
        }
        await deleteOnDevice(device, extensionID: started.extensionID)
        if let problem = status?.problem { notes.append("The device's recording: \(problem).") }
        let raw = copied.appending(path: "broadcast.mp4")
        guard FileManager.default.fileExists(atPath: raw.path) else {
            notes.append("The device recorded no video.")
            return nil
        }
        // The video's time zero is its first frame; keep from when the app under test was
        // back in front until the stop was asked for.
        let firstFrame = status?.firstFrameAt
        let from = max(0, (started.handedBackAt ?? firstFrame ?? 0) - (firstFrame ?? started.handedBackAt ?? 0))
        let to = firstFrame.map { stopped.timeIntervalSince1970 - $0 + 0.3 }
        let file = folder.appending(path: "\(name).mp4")
        do {
            try await Self.trim(raw, from: from, to: to, sound: sound, into: file)
        } catch {
            notes.append("Couldn't trim the video (\(error)); it's the whole recording.")
            try? FileManager.default.removeItem(at: file)
            try? FileManager.default.moveItem(at: raw, to: file)
        }
        return file
    }

    /// Deletes the recording from the extension's storage: copying an empty folder over
    /// it with --remove-existing-content leaves only the empty placeholder.
    private func deleteOnDevice(_ device: String, extensionID: String) async {
        let empty = folder.appending(path: "\(name)-empty", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: empty) }
        try? FileManager.default.createDirectory(at: empty, withIntermediateDirectories: true)
        FileManager.default.createFile(atPath: empty.appending(path: "deleted").path, contents: Data())
        do {
            try await Self.devicectl(["copy", "to", "--device", device, "--domain-type", "appDataContainer",
                                      "--domain-identifier", extensionID, "--source", empty.path + "/",
                                      "--destination", "Documents/broadcast", "--remove-existing-content", "true"])
        } catch {
            notes.append("""
                Couldn't delete the recording on the device (\(error)); the next recording replaces it, \
                and removing the runner app deletes it.
                """)
        }
    }

    static func devicectl(_ arguments: [String]) async throws {
        let output = try await Shell.run(["xcrun", "devicectl", "device"] + arguments)
        guard output.status == 0 else {
            let line = output.text.split(separator: "\n").last { $0.contains("ERROR") || $0.contains("rror:") }
            throw ScreenRecordingError(line.map(String.init) ?? "devicectl failed (\(output.status))")
        }
    }

    /// Copies the part of `url` from `from` to `to` seconds into `file`, without
    /// re-encoding, leaving out the sound track unless `sound`.
    static func trim(_ url: URL, from: Double, to: Double?, sound: Bool, into file: URL) async throws {
        let asset = AVURLAsset(url: url)
        let duration = try await asset.load(.duration).seconds
        let start = min(max(0, from), duration)
        let end = min(max(start, to ?? duration), duration)
        let range = CMTimeRange(start: CMTime(seconds: start, preferredTimescale: 600),
                                end: CMTime(seconds: end, preferredTimescale: 600))
        let composition = AVMutableComposition()
        for type in sound ? [AVMediaType.video, .audio] : [.video] {
            for track in try await asset.loadTracks(withMediaType: type) {
                guard let copy = composition.addMutableTrack(withMediaType: type, preferredTrackID: kCMPersistentTrackID_Invalid)
                else { continue }
                try copy.insertTimeRange(range, of: track, at: .zero)
                if type == .video { copy.preferredTransform = try await track.load(.preferredTransform) }
            }
        }
        guard let export = AVAssetExportSession(asset: composition, presetName: AVAssetExportPresetPassthrough) else {
            throw ScreenRecordingError("can't copy the video")
        }
        try? FileManager.default.removeItem(at: file)
        try await export.export(to: file, as: .mp4)
    }
}

public struct ScreenRecordingError: Error, CustomStringConvertible {
    public let description: String
    init(_ description: String) { self.description = description }
}

/// Text a process prints, collected from its output handler's thread.
private final class OutputText: @unchecked Sendable {
    private let lock = NSLock()
    private var value = ""
    var text: String { lock.withLock { value } }
    func append(_ more: String) { lock.withLock { value += more } }
}

private final class StartedFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var value = false
    var isSet: Bool { lock.withLock { value } }
    func set() { lock.withLock { value = true } }
}

/// What VoiceOver said and when, written as WebVTT subtitles.
public struct CaptionTrack: Sendable {
    private var cues: [(time: Date, text: String)] = []
    /// A caption shows until the next one, for at most this long.
    static let longest = 6.0

    public init() {}

    public mutating func add(_ text: String, at time: Date) {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        cues.append((time, text))
    }

    /// Nil when there's nothing to show between `start` and `end`.
    public func webVTT(start: Date, end: Date) -> String? {
        let sorted = cues.sorted { $0.time < $1.time }.filter { $0.time < end }
        var lines = ["WEBVTT", ""]
        for (index, cue) in sorted.enumerated() {
            let from = max(0, cue.time.timeIntervalSince(start))
            let next = index + 1 < sorted.count ? sorted[index + 1].time.timeIntervalSince(start) : end.timeIntervalSince(start)
            let to = min(next, from + Self.longest, end.timeIntervalSince(start))
            guard to > from else { continue }
            lines.append("\(Self.timestamp(from)) --> \(Self.timestamp(to))")
            lines.append(Self.escape(cue.text))
            lines.append("")
        }
        return lines.count > 2 ? lines.joined(separator: "\n") : nil
    }

    static func timestamp(_ seconds: Double) -> String {
        let millis = Int((seconds * 1000).rounded())
        return String(format: "%02d:%02d:%02d.%03d", millis / 3_600_000, millis / 60_000 % 60, millis / 1000 % 60, millis % 1000)
    }

    /// Cue text can't contain "-->" or a blank line, and & and < start markup.
    static func escape(_ text: String) -> String {
        text.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: "-->", with: "--&gt;")
            .replacingOccurrences(of: "\n", with: " ")
    }
}
