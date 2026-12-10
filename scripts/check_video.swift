// Checks a video from `vofocus run --video`: it has a picture and the expected sound
// track (none unless EXPECT_SOUND=1), its captions have cues, and a frame shows
// VoiceOver's Caption Panel with words from the captions (read with Vision). Saves that
// frame as a PNG to look at.
//
//   swift scripts/check_video.swift <video> <captions.vtt> <frame.png>
import AppKit
import AVFoundation
import Vision

func fail(_ message: String) -> Never {
    print("FAIL  \(message)")
    exit(1)
}

func pass(_ message: String) { print("PASS  \(message)") }

let arguments = CommandLine.arguments
guard arguments.count == 4 else { fail("usage: check_video.swift <video> <captions.vtt> <frame.png>") }
let video = URL(fileURLWithPath: arguments[1])
let captions = URL(fileURLWithPath: arguments[2])
let framePath = URL(fileURLWithPath: arguments[3])
let expectSound = ProcessInfo.processInfo.environment["EXPECT_SOUND"] == "1"

let asset = AVURLAsset(url: video)
let seconds = try await asset.load(.duration).seconds
guard seconds > 5 else { fail("the video is \(seconds) s long") }
pass("the video is \(Int(seconds)) s long")
guard try await !asset.loadTracks(withMediaType: .video).isEmpty else { fail("the video has no picture") }
let hasSound = try await !asset.loadTracks(withMediaType: .audio).isEmpty
guard hasSound == expectSound else { fail(expectSound ? "the video has no sound track" : "the video has a sound track") }
pass(expectSound ? "it has a sound track" : "it has no sound track")

// Cues: "00:00:20.087 --> 00:00:24.002" then the text.
let vtt = try String(contentsOf: captions, encoding: .utf8)
var cues: [(start: Double, end: Double, text: String)] = []
let lines = vtt.components(separatedBy: "\n")
func seconds(_ stamp: String) -> Double {
    let parts = stamp.split(separator: ":").compactMap { Double($0) }
    return parts.count == 3 ? parts[0] * 3600 + parts[1] * 60 + parts[2] : 0
}
for (index, line) in lines.enumerated() where line.contains(" --> ") && index + 1 < lines.count {
    let times = line.components(separatedBy: " --> ")
    cues.append((seconds(times[0]), seconds(times[1]), lines[index + 1]))
}
guard !cues.isEmpty else { fail("the captions have no cues") }
pass("the captions have \(cues.count) cues: \(cues.map(\.text).joined(separator: " | "))")

// Words VoiceOver said, to look for in the Caption Panel.
let said = Set(cues.flatMap { $0.text.lowercased().split(whereSeparator: { !$0.isLetter }).map(String.init) }
    .filter { $0.count >= 3 })

let generator = AVAssetImageGenerator(asset: asset)
generator.appliesPreferredTrackTransform = true
generator.requestedTimeToleranceBefore = .zero
generator.requestedTimeToleranceAfter = .zero
var found: (time: Double, words: [String], image: CGImage)?
var lastFrame: CGImage?
// A moment into each cue, while the panel shows that speech.
for cue in cues {
    let time = min(cue.start + 0.8, seconds - 0.1)
    guard let (image, _) = try? await generator.image(at: CMTime(seconds: time, preferredTimescale: 600)) else { continue }
    lastFrame = image
    // The panel is a strip along the bottom of the screen.
    let strip = image.cropping(to: CGRect(x: 0, y: Int(Double(image.height) * 0.9), width: image.width,
                                          height: image.height - Int(Double(image.height) * 0.9)))!
    let request = VNRecognizeTextRequest()
    request.recognitionLevel = .accurate
    try VNImageRequestHandler(cgImage: strip).perform([request])
    let read = (request.results ?? []).compactMap { $0.topCandidates(1).first?.string.lowercased() }.joined(separator: " ")
    let words = read.split(whereSeparator: { !$0.isLetter }).map(String.init).filter { said.contains($0) }
    if !words.isEmpty {
        found = (time, words, image)
        break
    }
}
guard let image = found?.image ?? lastFrame else { fail("couldn't read a frame from the video") }
let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])!
try png.write(to: framePath)
guard let found else { fail("no frame showed the Caption Panel with words from the captions (last frame saved to \(framePath.path))") }
pass("the frame at \(String(format: "%.1f", found.time)) s shows the Caption Panel saying \"\(found.words.joined(separator: " "))\" (saved to \(framePath.path))")
