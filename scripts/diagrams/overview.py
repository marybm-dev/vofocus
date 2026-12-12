"""The overview: who asks, the two servers, the runner, VoiceOver and your app."""

NAME = "architecture"
TITLE = "VOFocus architecture"
W, H = 960, 640

DESC = (
    "On the Mac: an AI agent talks to the vofocus-mcp server, and you or CI use the vofocus CLI. "
    "Both use VOFocusKit, whose RunnerManager starts the runner once through xcodebuild and whose "
    "RunnerClient sends HTTP commands such as POST /vo/next, with a token, over loopback to a "
    "Simulator or over the CoreDevice tunnel to a device (USB or Wi-Fi). On the device or "
    "Simulator, the VOFocusRunner UI test runs each command with XCUIVoiceOverService and "
    "synthesized swipes, driving the real VoiceOver, which reads your unchanged app and speaks; "
    "the runner replies with what it said, such as Save Button. Optionally, VOFocusAudio records "
    "video with sound (on a device through the VOFocusBroadcast extension inside "
    "the runner app), never a microphone, and transcribes what VoiceOver said on the Mac, lined "
    "up with each step."
)


def draw(c):
    text, box, line = c.text, c.box, c.line

    # Zones
    c.rect(10, 10, 440, H - 20, "zone-mac", 16)
    c.rect(590, 10, 360, H - 20, "zone-dev", 16)
    text(30, 40, "YOUR MAC", "t-zone")
    text(610, 40, "DEVICE OR SIMULATOR", "t-zone")

    # Who asks
    box(30, 60, 195, 58)
    text(46, 85, "AI agent", "t-title")
    text(46, 104, "Claude Code, any MCP client", "t-sub")
    box(240, 60, 195, 58)
    text(256, 85, "You or CI", "t-title")
    text(256, 104, "a terminal, GitHub Actions", "t-sub")
    line("M127,118 L127,162")
    text(135, 145, "tool calls", "t-edge")
    line("M337,118 L337,162")
    text(345, 145, "vofocus run", "t-edge")

    # Servers
    box(30, 165, 195, 78, "box-mcp")
    text(46, 190, "vofocus-mcp", "t-title t-acc")
    c.lines(46, 209, ["MCP server with tools like", "vo_walk and record_start"], step=16)
    box(240, 165, 195, 78)
    text(256, 190, "vofocus CLI", "t-title")
    c.lines(256, 209, ["runs and records YAML", "scenarios, writes JUnit"], step=16)
    line("M127,243 L127,282")
    line("M337,243 L337,282")

    # VOFocusKit
    c.rect(30, 285, 405, 135, "box-kit", 12)
    text(46, 308, "VOFocusKit (shared Swift library)", "t-mono t-acc")
    box(46, 322, 180, 82)
    text(62, 348, "RunnerManager", "t-title")
    c.lines(62, 368, ["starts and stops the", "runner, sets the volume"])
    box(240, 322, 180, 82)
    text(256, 348, "RunnerClient", "t-title")
    c.lines(256, 368, ["sends commands with", "the token, reads replies"])

    # xcodebuild
    line("M136,404 L136,452")
    box(46, 455, 180, 44)
    text(62, 482, "xcodebuild test", "t-mono")

    # VOFocusAudio
    c.rect(30, 520, 405, 96, "box-aud", 12)
    text(46, 545, "VOFocusAudio · opt-in", "t-mono t-aud")
    c.lines(46, 568, [
        "records video with sound, never a mic, and",
        "transcribes what VoiceOver said, lined up with",
        "each step (record_start, run --video, audio_start)",
    ])

    # Right side: app, VoiceOver, runner
    box(615, 60, 310, 112)
    text(633, 86, "Your app", "t-title")
    text(633, 105, "unchanged: nothing added to it", "t-sub")
    for x, label in [(633, "Profile"), (721, "Save"), (809, "Cancel")]:
        c.chip(x, 120, 82, 34, label, 7)
    c.rect(717, 116, 90, 42, "ring", 9)

    line("M700,214 L700,175")
    text(708, 192, "reads the accessibility tree", "t-edge")

    box(615, 217, 310, 72)
    text(633, 243, "VoiceOver", "t-title")
    c.lines(633, 262, ["the real one, built into iOS:", "it speaks and plays its sounds"], step=16)

    line("M700,340 L700,292", "edge-dev", "hd")
    c.lines(708, 312, ["move, swipe, tap,", "read speech"], "t-edge", 15)
    line("M860,292 L860,340")
    text(868, 320, "speech", "t-edge")

    box(615, 343, 310, 122, "box-run")
    text(633, 369, "VOFocusRunner", "t-title t-dev")
    c.lines(633, 389, ["a UI test that waits for commands on", "port 8740 and runs each with XCUITest"])
    c.rect(633, 413, 200, 22, "chip", 5)
    text(642, 429, "XCUIVoiceOverService", "t-mono")
    c.rect(633, 439, 274, 22, "chip", 5)
    text(642, 455, "VOFocusBroadcast (when recording)", "t-mono t-aud")

    # HTTP between RunnerClient and the runner
    c.lines(462, 282, ["HTTP + token over", "CoreDevice tunnel", "(USB or Wi-Fi),", "or loopback (Sim)"],
            "t-edge", 16)
    line("M420,372 L612,372", "edge-acc", "ha")
    text(462, 365, "POST /vo/next", "t-edge t-acc")
    line("M612,398 L423,398", "edge-dev", "hd")
    text(462, 416, '"Save Button"', "t-edge t-dev")

    # xcodebuild starts the runner once
    line("M226,477 L770,477 L770,468", dashed=True)
    text(462, 470, "starts it, once", "t-edge")

    # Video and sound back to the Mac
    line("M925,253 L940,253 L940,590 L438,590", "edge-aud", "hu")
    c.lines(615, 520, ["video and sound: simctl and an", "audio tap on the Simulator; the",
                       "broadcast extension on a device"], "t-edge t-aud", 16)
