import AVFoundation
import ReplayKit

/// VOFocus's broadcast upload extension, inside the VOFocus Runner app on a device.
///
/// While the runner's broadcast runs, it writes the screen and the sound apps play
/// (VoiceOver included; never the microphone) to `Documents/broadcast/broadcast.mp4` in
/// its own storage, compressing as it goes. The Mac copies the file with devicectl and
/// then deletes it. The extension has no network code.
///
/// The runner ends the broadcast by posting the Darwin notification
/// `dev.vofocus.broadcast.stop`. Any app can post it, so all it does is stop.
final class SampleHandler: RPBroadcastSampleHandler, @unchecked Sendable {
    static let stopNotification = "dev.vofocus.broadcast.stop"
    /// Posted once the broadcast has started, so the runner knows without looking for
    /// iOS's recording indicator, which isn't the same on every device.
    static let startedNotification = "dev.vofocus.broadcast.started"

    private let queue = DispatchQueue(label: "dev.vofocus.broadcast.writer")
    private var writer: AVAssetWriter?
    private var video: AVAssetWriterInput?
    private var audio: AVAssetWriterInput?
    private var started = false
    private var finished = false
    private var videoFrames = 0
    private var droppedFrames = 0
    private var audioBuffers = 0
    private var problem: String?
    /// When the first frame arrived (seconds since 1970): the video's time zero.
    private var firstFrameAt: Double?

    private var folder: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("broadcast", isDirectory: true)
    }

    override func broadcastStarted(withSetupInfo setupInfo: [String: NSObject]?) {
        let fm = FileManager.default
        // Only one recording is ever kept: an earlier one the Mac didn't collect goes now.
        try? fm.removeItem(at: folder)
        try? fm.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [
            // Unreadable while the device is locked; a file being written stays open.
            .protectionKey: FileProtectionType.completeUnlessOpen,
        ])
        var folderURL = folder
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? folderURL.setResourceValues(values)

        CFNotificationCenterAddObserver(
            CFNotificationCenterGetDarwinNotifyCenter(), Unmanaged.passUnretained(self).toOpaque(),
            { _, observer, _, _, _ in
                guard let observer else { return }
                Unmanaged<SampleHandler>.fromOpaque(observer).takeUnretainedValue().stopFromRunner()
            },
            Self.stopNotification as CFString, nil, .deliverImmediately)

        do {
            writer = try AVAssetWriter(outputURL: folder.appendingPathComponent("broadcast.mp4"), fileType: .mp4)
        } catch {
            problem = "couldn't create the video file: \(error)"
        }
        writeStatus()
        CFNotificationCenterPostNotification(
            CFNotificationCenterGetDarwinNotifyCenter(), CFNotificationName(Self.startedNotification as CFString),
            nil, nil, true)
    }

    override func processSampleBuffer(_ sampleBuffer: CMSampleBuffer, with sampleBufferType: RPSampleBufferType) {
        queue.sync {
            guard let writer, !finished else { return }
            switch sampleBufferType {
            case .video:
                if !started { start(writer, with: sampleBuffer) }
                guard started, let video else { return }
                if video.isReadyForMoreMediaData, video.append(sampleBuffer) {
                    videoFrames += 1
                } else {
                    droppedFrames += 1
                }
            case .audioApp:
                guard started, let audio, audio.isReadyForMoreMediaData else { return }
                if audio.append(sampleBuffer) { audioBuffers += 1 }
            default:
                // .audioMic: the microphone is never offered, so nothing arrives here.
                break
            }
        }
    }

    /// The first frame gives the size; the file's timeline starts there.
    private func start(_ writer: AVAssetWriter, with sampleBuffer: CMSampleBuffer) {
        guard let image = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        let picture = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.hevc,
            AVVideoWidthKey: CVPixelBufferGetWidth(image),
            AVVideoHeightKey: CVPixelBufferGetHeight(image),
            AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: 3_000_000],
        ])
        picture.expectsMediaDataInRealTime = true
        let sound = AVAssetWriterInput(mediaType: .audio, outputSettings: [
            AVFormatIDKey: kAudioFormatMPEG4AAC,
            AVSampleRateKey: 44_100,
            AVNumberOfChannelsKey: 2,
            AVEncoderBitRateKey: 128_000,
        ])
        sound.expectsMediaDataInRealTime = true
        guard writer.canAdd(picture), writer.canAdd(sound) else {
            problem = "couldn't add the video and sound tracks"
            return
        }
        writer.add(picture)
        writer.add(sound)
        guard writer.startWriting() else {
            problem = "couldn't start writing: \(writer.error.map { "\($0)" } ?? "unknown")"
            return
        }
        writer.startSession(atSourceTime: CMSampleBufferGetPresentationTimeStamp(sampleBuffer))
        firstFrameAt = Date().timeIntervalSince1970
        video = picture
        audio = sound
        started = true
    }

    private func stopFromRunner() {
        finishWriting()
        finishBroadcastWithError(NSError(domain: "dev.vofocus.broadcast", code: 0, userInfo: [
            NSLocalizedDescriptionKey: "VOFocus finished recording.",
        ]))
    }

    override func broadcastFinished() {
        finishWriting()
    }

    private func finishWriting() {
        CFNotificationCenterRemoveEveryObserver(
            CFNotificationCenterGetDarwinNotifyCenter(), Unmanaged.passUnretained(self).toOpaque())
        let done = DispatchSemaphore(value: 0)
        var already = false
        queue.sync {
            already = finished
            finished = true
            guard !already, let writer, started else { done.signal(); return }
            video?.markAsFinished()
            audio?.markAsFinished()
            writer.finishWriting { done.signal() }
        }
        done.wait()
        if !already {
            if let writer, writer.status == .failed { problem = "writing failed: \(writer.error.map { "\($0)" } ?? "unknown")" }
            writeStatus(done: true)
        }
    }

    /// `status.json` next to the video: counts only, never what was on the screen.
    private func writeStatus(done: Bool = false) {
        var status: [String: Any] = [
            "finished": done, "videoFrames": videoFrames, "droppedFrames": droppedFrames,
            "audioBuffers": audioBuffers,
        ]
        if let problem { status["problem"] = problem }
        if let firstFrameAt { status["firstFrameAt"] = firstFrameAt }
        if let data = try? JSONSerialization.data(withJSONObject: status) {
            try? data.write(to: folder.appendingPathComponent("status.json"))
        }
    }
}
