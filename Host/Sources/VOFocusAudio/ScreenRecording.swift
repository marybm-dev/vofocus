@preconcurrency import AVFoundation
import Foundation
import VOFocusKit

/// A finished screen recording: the video (with sound) and its captions.
public struct ScreenRecording: Sendable {
    public let video: URL?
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
/// - **Device:** the phone's screen and everything it plays over USB, the way
///   QuickTime's iPhone recording does (camera permission, as for audio). The phone's
///   speaker is silent while recording.
public actor ScreenRecorder {
    public enum Source: Sendable {
        case simulator(udid: String)
        case device(String)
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
    private var session: AVCaptureSession?
    private var movie: AVCaptureMovieFileOutput?
    private var delegate: MovieDelegate?

    private let name: String
    private let sound: Bool

    /// The files go in `folder`: `<name>.mp4` (Simulator) or `<name>.mov` (device), and
    /// `<name>.vtt`. Without `sound` the video has no sound track, and the Simulator
    /// needs no macOS permission.
    public init(source: Source, folder: URL, name: String = "screen", sound: Bool = true) {
        self.source = source
        self.folder = folder
        self.name = name
        self.sound = sound
    }

    /// What to tell someone before recording a device.
    public static let deviceNotice = """
        Recording the iPhone's screen and everything it plays over USB: turn on Do Not \
        Disturb on the phone so notifications aren't recorded. The phone's speaker is \
        silent while recording.
        """

    public func start() async throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        // A retry records again under the same name.
        for ext in ["mp4", "mov", "vtt"] { try? FileManager.default.removeItem(at: folder.appending(path: "\(name).\(ext)")) }
        switch source {
        case .simulator(let udid): try await startSimulator(udid)
        case .device(let device): try await startDevice(device)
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
        case .device: video = await stopDevice()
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
        return ScreenRecording(video: video, captions: captionsFile, seconds: seconds, bytes: bytes, notes: notes)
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
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/xcrun")
        process.arguments = ["simctl", "io", udid, "recordVideo", "--codec=h264", "--force", rawVideo.path]
        let output = Pipe()
        process.standardOutput = output
        process.standardError = output
        let started = StartedFlag()
        output.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            if String(decoding: data, as: UTF8.self).contains("Recording started") { started.set() }
        }
        try process.run()
        simctl = process
        simctlOutput = output
        // Usually a second or two; on a slow CI machine it has taken over 10.
        let deadline = Date().addingTimeInterval(60)
        while !started.isSet && process.isRunning && Date() < deadline {
            try? await Task.sleep(for: .milliseconds(50))
        }
        guard started.isSet else {
            if process.isRunning { process.interrupt() }
            _ = await audio?.stop()
            audio = nil
            throw ScreenRecordingError("The Simulator didn't start recording its screen (simctl io recordVideo).")
        }
        videoStarted = Date()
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

    private func startDevice(_ device: String) async throws {
        try await DeviceAudioRecorder.requestAccess()
        let capture = try await DeviceAudioRecorder.captureDevice(matching: device)
        let session = AVCaptureSession()
        let input = try AVCaptureDeviceInput(device: capture)
        guard session.canAddInput(input) else { throw ScreenRecordingError("Can't record \(capture.localizedName).") }
        session.addInput(input)
        let movie = AVCaptureMovieFileOutput()
        guard session.canAddOutput(movie) else { throw ScreenRecordingError("Can't record \(capture.localizedName)'s screen.") }
        session.addOutput(movie)
        session.startRunning()
        // HEVC keeps a phone's full-resolution screen to a manageable size.
        // (The default, H.264 at a high bitrate, is about 3 MB a second.)
        if let connection = movie.connection(with: .video) {
            movie.setOutputSettings([
                AVVideoCodecKey: AVVideoCodecType.hevc,
                AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: 3_000_000],
            ], for: connection)
        }
        let delegate = MovieDelegate()
        movie.startRecording(to: folder.appending(path: "\(name).mov"), recordingDelegate: delegate)
        self.session = session
        self.movie = movie
        self.delegate = delegate
        let deadline = Date().addingTimeInterval(10)
        while delegate.startedAt == nil && delegate.finished == nil && Date() < deadline {
            try? await Task.sleep(for: .milliseconds(50))
        }
        guard let startedAt = delegate.startedAt else {
            movie.stopRecording()
            session.stopRunning()
            self.session = nil
            throw ScreenRecordingError("\(capture.localizedName) didn't start sending its screen. Is it unlocked?")
        }
        videoStarted = startedAt
    }

    private func stopDevice() async -> URL? {
        guard let movie, let delegate, let session else { return nil }
        movie.stopRecording()
        let deadline = Date().addingTimeInterval(30)
        while delegate.finished == nil && Date() < deadline { try? await Task.sleep(for: .milliseconds(100)) }
        session.stopRunning()
        self.session = nil
        self.movie = nil
        self.delegate = nil
        guard case .some(.success(let url)) = delegate.finished else {
            if case .some(.failure(let error)) = delegate.finished { notes.append("Recording failed: \(error.localizedDescription)") }
            let file = folder.appending(path: "\(name).mov")
            return FileManager.default.fileExists(atPath: file.path) ? file : nil
        }
        if !sound {
            do {
                try await Self.removeSound(from: url)
            } catch {
                notes.append("Couldn't take the sound out of the video (\(error)).")
            }
        }
        return url
    }

    /// Rewrites a video without its sound track. The phone's capture always includes
    /// one, even with the audio connection off. A copy, without re-encoding.
    static func removeSound(from url: URL) async throws {
        let asset = AVURLAsset(url: url)
        let composition = AVMutableComposition()
        let duration = try await asset.load(.duration)
        for track in try await asset.loadTracks(withMediaType: .video) {
            guard let copy = composition.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid)
            else { continue }
            try copy.insertTimeRange(CMTimeRange(start: .zero, duration: duration), of: track, at: .zero)
            copy.preferredTransform = try await track.load(.preferredTransform)
        }
        guard let export = AVAssetExportSession(asset: composition, presetName: AVAssetExportPresetPassthrough) else {
            throw ScreenRecordingError("can't copy the video")
        }
        let silent = url.deletingPathExtension().appendingPathExtension("picture.mov")
        try? FileManager.default.removeItem(at: silent)
        try await export.export(to: silent, as: .mov)
        _ = try FileManager.default.replaceItemAt(url, withItemAt: silent)
    }
}

public struct ScreenRecordingError: Error, CustomStringConvertible {
    public let description: String
    init(_ description: String) { self.description = description }
}

private final class StartedFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var value = false
    var isSet: Bool { lock.withLock { value } }
    func set() { lock.withLock { value = true } }
}

private final class MovieDelegate: NSObject, AVCaptureFileOutputRecordingDelegate, @unchecked Sendable {
    private let lock = NSLock()
    private var _startedAt: Date?
    private var _finished: Result<URL, Error>?
    var startedAt: Date? { lock.withLock { _startedAt } }
    var finished: Result<URL, Error>? { lock.withLock { _finished } }

    func fileOutput(_ output: AVCaptureFileOutput, didStartRecordingTo fileURL: URL, from connections: [AVCaptureConnection]) {
        lock.withLock { _startedAt = Date() }
    }

    func fileOutput(_ output: AVCaptureFileOutput, didFinishRecordingTo outputFileURL: URL,
                    from connections: [AVCaptureConnection], error: Error?) {
        // A recording stopped on request can report an error yet be complete.
        let complete = (error as NSError?)?.userInfo[AVErrorRecordingSuccessfullyFinishedKey] as? Bool ?? (error == nil)
        lock.withLock { _finished = complete ? .success(outputFileURL) : .failure(error!) }
    }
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
