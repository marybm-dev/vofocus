import UIKit
import XCTest

/// The screen's pixels, to find VoiceOver's cursor: the box VoiceOver draws around the
/// element it's on. XCUI reports nothing about where VoiceOver is beyond what it says,
/// so when several elements read the same way (a row of buttons all read "Star,
/// Button"), the screen is how the runner tells which one VoiceOver is on, or whether
/// a move went anywhere. Only taken in that case; kept in memory and never sent.
struct ScreenPixels {
    let width: Int
    let height: Int
    /// Pixels per point.
    let scale: CGFloat
    private let bytes: [UInt8]

    @MainActor static func capture() -> ScreenPixels? {
        let image = screenInUse().screenshot().image
        guard let cgImage = image.cgImage, image.size.width > 0 else { return nil }
        return ScreenPixels(cgImage, scale: CGFloat(cgImage.width) / image.size.width)
    }

    /// The screen the app is on. iPhone Duo lists both of its screens as active, and
    /// XCUIScreen.main can be the one not in use, which is black: then pick the screen
    /// that shows something. Remembered for a few seconds, since a walk asks often.
    @MainActor static func screenInUse() -> XCUIScreen {
        let screens = XCUIScreen.screens
        guard screens.count > 1 else { return .main }
        if let cached = chosenScreen, Date().timeIntervalSince(cached.at) < 5, cached.index < screens.count {
            return screens[cached.index]
        }
        // A folded iPhone Duo still lists its inner screen, and screenshotting it fails
        // ("Cannot screenshot inactive display"): that screen isn't the one in use.
        let brightness = screens.map { screen -> Double in
            var image: CGImage?
            let issues = IssueCollector.shared.collect { image = screen.screenshot().image.cgImage }
            guard issues.isEmpty, let image else { return -1 }
            return ScreenPixels(image, scale: 1)?.meanBrightness() ?? 0
        }
        let index = brightness.indices.max(by: { brightness[$0] < brightness[$1] }) ?? 0
        chosenScreen = (index, Date())
        return screens[index]
    }

    @MainActor private static var chosenScreen: (index: Int, at: Date)?

    /// The average brightness of the picture, 0 to 1, from every 16th pixel each way.
    func meanBrightness() -> Double {
        var total = 0, count = 0
        for y in stride(from: 0, to: height, by: 16) {
            for x in stride(from: 0, to: width, by: 16) {
                let offset = (y * width + x) * 4
                total += Int(bytes[offset]) + Int(bytes[offset + 1]) + Int(bytes[offset + 2])
                count += 1
            }
        }
        return count == 0 ? 0 : Double(total) / Double(count * 3 * 255)
    }

    init?(_ image: CGImage, scale: CGFloat) {
        let width = image.width, height = image.height
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        let drawn = bytes.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(
                data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8,
                bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            else { return false }
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard drawn else { return nil }
        self.width = width
        self.height = height
        self.scale = scale
        self.bytes = bytes
    }

    /// Byte offsets of pixels on the band where VoiceOver draws its cursor: from a few
    /// points outside `frame` to just inside it, all the way round. Every other pixel,
    /// which is plenty for a line several pixels wide.
    func band(around frame: CGRect) -> [Int] {
        guard !frame.isNull, !frame.isEmpty else { return [] }
        let outer = frame.insetBy(dx: -Self.outside, dy: -Self.outside)
        let inner = frame.insetBy(dx: Self.inside, dy: Self.inside)
        let x0 = max(0, Int(outer.minX * scale)), x1 = min(width, Int(outer.maxX * scale))
        let y0 = max(0, Int(outer.minY * scale)), y1 = min(height, Int(outer.maxY * scale))
        guard x0 < x1, y0 < y1 else { return [] }
        var offsets: [Int] = []
        for y in stride(from: y0, to: y1, by: 2) {
            for x in stride(from: x0, to: x1, by: 2) {
                let point = CGPoint(x: CGFloat(x) / scale, y: CGFloat(y) / scale)
                if !inner.isEmpty, inner.contains(point) { continue }
                offsets.append((y * width + x) * 4)
            }
        }
        return offsets
    }

    /// How far outside and inside an element's frame VoiceOver's cursor can be, in points.
    static let outside: CGFloat = 6
    static let inside: CGFloat = 2

    /// The share of the band around `frame` that looks different in `other`: high when
    /// VoiceOver's cursor arrived there or left between the two pictures.
    func changed(from other: ScreenPixels, around frame: CGRect) -> Double {
        guard other.width == width, other.height == height else { return 1 }
        let offsets = band(around: frame)
        guard !offsets.isEmpty else { return 0 }
        let differing = offsets.count { offset in
            let difference = (0..<3).reduce(0) { $0 + abs(Int(bytes[offset + $1]) - Int(other.bytes[offset + $1])) }
            return difference > 90
        }
        return Double(differing) / Double(offsets.count)
    }

    /// The share of the band around `a` that looks different around `b`, pixel for
    /// pixel at the same place relative to each frame. Look-alike elements look the
    /// same but for VoiceOver's cursor, whatever the colors (it's light on a dark
    /// screen).
    func difference(around a: CGRect, and b: CGRect) -> Double {
        let shift = (x: Int(((b.minX - a.minX) * scale).rounded()), y: Int(((b.minY - a.minY) * scale).rounded()))
        let offsets = band(around: a)
        guard !offsets.isEmpty else { return 0 }
        var compared = 0, differing = 0
        for offset in offsets {
            let pixel = offset / 4
            let x = pixel % width + shift.x, y = pixel / width + shift.y
            guard x >= 0, x < width, y >= 0, y < height else { continue }
            let other = (y * width + x) * 4
            compared += 1
            let difference = (0..<3).reduce(0) { $0 + abs(Int(bytes[offset + $1]) - Int(bytes[other + $1])) }
            if difference > 90 { differing += 1 }
        }
        return compared == 0 ? 0 : Double(differing) / Double(compared)
    }

    /// Which of several look-alike elements VoiceOver's cursor is around: the one that
    /// differs from every other, while the others match each other. Nil when none
    /// clearly does, and for two: each differs from the other alone.
    func cursorIndex(among frames: [CGRect]) -> Int? {
        guard frames.count > 2 else { return nil }
        // Each element's smallest difference from any other: the cursor's element
        // differs from all of them; any other has a twin.
        let scores = frames.indices.map { i in
            frames.indices.filter { $0 != i }.map { difference(around: frames[i], and: frames[$0]) }.min() ?? 0
        }
        let sorted = scores.sorted(by: >)
        guard sorted[0] > Self.cursorShare, sorted[1] < sorted[0] / 2 else { return nil }
        return scores.firstIndex(of: sorted[0])
    }

    /// How much of the band around the cursor's element must differ from the others.
    static let cursorShare = 0.05
}
