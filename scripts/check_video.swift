// Checks a video from `vofocus run --video`: it has a picture and the expected sound
// track (none unless EXPECT_SOUND=1), its captions have cues, and a frame shows
// VoiceOver's Caption Panel with words from the captions (read with Vision). Saves that
// frame as a PNG to look at.
//
//   swift scripts/check_video.swift <video> <captions.vtt> <frame.png>
import AppKit
import AVFoundation
import Vision

// Line by line, so a crash doesn't hide what passed.
setvbuf(stdout, nil, _IOLBF, 0)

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

guard FileManager.default.fileExists(atPath: video.path) else { fail("no video at \(video.path) (the run's output says why)") }
guard FileManager.default.fileExists(atPath: captions.path) else { fail("no captions at \(captions.path)") }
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

/// The words Vision reads in an image, or nil if Vision can't run (as on some
/// virtual machines).
func readText(_ image: CGImage) -> String? {
    let request = VNRecognizeTextRequest()
    request.recognitionLevel = .accurate
    if let cpu = MLComputeDevice.allComputeDevices.first(where: { if case .cpu = $0 { true } else { false } }) {
        request.setComputeDevice(cpu, for: .main)
    }
    do {
        try VNImageRequestHandler(cgImage: image).perform([request])
    } catch {
        return nil
    }
    return (request.results ?? []).compactMap { $0.topCandidates(1).first?.string.lowercased() }.joined(separator: " ")
}

/// Without Vision: the Caption Panel is a flat gray strip the full width of the bottom
/// of the screen (darker in dark mode), set off from the screen just above it. Checked at
/// both edges, where an app's own bottom bars are usually rounded, colored or absent.
func looksLikePanel(_ image: CGImage) -> Bool {
    let rep = NSBitmapImageRep(cgImage: image)
    func color(_ column: Double, _ row: Double) -> NSColor? {
        rep.colorAt(x: Int(Double(rep.pixelsWide) * column), y: Int(Double(rep.pixelsHigh) * row))?.usingColorSpace(.deviceRGB)
    }
    for column in [0.02, 0.98] {
        guard let above = color(column, 0.95) else { return false }
        for row in stride(from: 0.975, through: 0.99, by: 0.005) {
            guard let panel = color(column, row), panel.saturationComponent < 0.1,
                  (0.08...0.5).contains(panel.brightnessComponent),
                  abs(panel.brightnessComponent - above.brightnessComponent) > 0.08 else { return false }
        }
    }
    return true
}

// Words VoiceOver said, to look for in the Caption Panel.
let said = Set(cues.flatMap { $0.text.lowercased().split(whereSeparator: { !$0.isLetter }).map(String.init) }
    .filter { $0.count >= 3 })

let generator = AVAssetImageGenerator(asset: asset)
generator.appliesPreferredTrackTransform = true
generator.requestedTimeToleranceBefore = .zero
generator.requestedTimeToleranceAfter = .zero
var found: (time: Double, words: [String], image: CGImage)?
var lastFrame: CGImage?
var visionMissing = false
var panelOnly: (time: Double, image: CGImage)?
// A moment into each cue, while the panel shows that speech.
for cue in cues {
    let time = min(cue.start + 0.8, seconds - 0.1)
    guard let (image, _) = try? await generator.image(at: CMTime(seconds: time, preferredTimescale: 600)) else { continue }
    lastFrame = image
    // The panel is a strip along the bottom of the screen.
    let strip = image.cropping(to: CGRect(x: 0, y: Int(Double(image.height) * 0.9), width: image.width,
                                          height: image.height - Int(Double(image.height) * 0.9)))!
    guard let read = readText(strip) else {
        visionMissing = true
        if looksLikePanel(image) { panelOnly = (time, image) }
        continue
    }
    let words = read.split(whereSeparator: { !$0.isLetter }).map(String.init).filter { said.contains($0) }
    if !words.isEmpty {
        found = (time, words, image)
        break
    }
}
guard let image = found?.image ?? panelOnly?.image ?? lastFrame else { fail("couldn't read a frame from the video") }
let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])!
try png.write(to: framePath)
if found == nil, visionMissing, let panelOnly {
    pass("""
        Vision can't read text on this machine; the frame at \(String(format: "%.1f", panelOnly.time)) s has a \
        strip along the bottom like the Caption Panel (saved to \(framePath.path); look at it to be sure)
        """)
    exit(0)
}
guard let found else { fail("no frame showed the Caption Panel with words from the captions (last frame saved to \(framePath.path))") }
pass("the frame at \(String(format: "%.1f", found.time)) s shows the Caption Panel saying \"\(found.words.joined(separator: " "))\" (saved to \(framePath.path))")
