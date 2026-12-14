"""Recording: screenshots, video with sound, and what was heard."""

NAME = "recording"
TITLE = "How VOFocus records the screen and what VoiceOver said"
W, H = 960, 790

DESC = (
    "Four things ask for a recording on the Mac: the MCP tools record_start and record_stop "
    "(with VOFOCUS_RECORDING=1), vofocus run --video (sound with --video-sound), the screenshot "
    "tool (with VOFOCUS_SCREENSHOTS=1, a JPEG of the screen from the runner), and the separate "
    "audio tools audio_start and audio_report (or run --audio), which record sound only and are "
    "deprecated, going away in 1.0. "
    "On a Simulator, the Mac records: simctl io recordVideo takes the picture and VOFocus's "
    "VoiceOver recorder, a process tap, takes VoiceOver's speech and sounds, never the "
    "microphone; they're put together into one MP4 when the recording stops. "
    "On a device, the runner records: POST /broadcast/start presses Start Sharing on iOS's "
    "sheet, and the VOFocusBroadcast extension inside the runner app writes the screen and the "
    "sound apps play to an MP4 in its own storage, never the microphone. POST /broadcast/stop "
    "posts a Darwin notification that ends it. The Mac copies the video with devicectl over the "
    "cable or Wi-Fi, deletes it on the device, and trims it to the steps. "
    "Both paths give one MP4 with WebVTT captions of what VoiceOver said at each step; the "
    "Caption Panel shows the same text in the picture. With sound, the Mac transcribes the "
    "sound track with SpeechAnalyzer and matches it against VoiceOver's sound files, lined up "
    "with each step, in report.json (MCP) or <scenario>.json (run). Nothing is sent anywhere. "
    "A device broadcast carries VoiceOver's speech but may not carry all its sound effects; the "
    "audio tools record those, from a device's USB audio or the Simulator's process tap."
)


def draw(c):
    # Who asks
    c.rect(10, 10, W - 20, 132, "zone-mac", 16)
    c.text(30, 38, "ASKING FOR IT, ON YOUR MAC", "t-zone")
    entries = [
        ("box-mcp", "record_start/_stop", "t-mono t-acc", ["MCP, with", "VOFOCUS_RECORDING=1"]),
        ("box", "vofocus run --video", "t-mono", ["a video per scenario;", "sound with --video-sound"]),
        ("box", "screenshot", "t-mono", ["MCP: a JPEG from the runner,", "with VOFOCUS_SCREENSHOTS=1"]),
        ("box-aud", "audio_start/_report", "t-mono t-aud", ["and run --audio: sound only;", "deprecated, gone in 1.0"]),
    ]
    for i, (cls, name, tcls, sub) in enumerate(entries):
        x = 30 + i * 228
        c.rect(x, 54, 216, 72, cls)
        c.text(x + 14, 77, name, tcls)
        c.lines(x + 14, 96, sub)

    # Simulator: the Mac records
    c.rect(10, 158, 460, 236, "zone-mac", 16)
    c.text(30, 186, "SIMULATOR: THE MAC RECORDS", "t-zone")
    c.rect(30, 202, 420, 60)
    c.text(46, 226, "simctl io recordVideo", "t-mono")
    c.text(46, 246, "the picture", "t-sub")
    c.rect(30, 276, 420, 76, "box-aud")
    c.text(46, 300, "VoiceOver recorder", "t-title t-aud")
    c.lines(46, 320, ["a process tap on the Simulator's VoiceOver:",
                      "its speech and sounds, never the microphone"])
    c.text(46, 376, "put together into one MP4 when it stops", "t-edge")

    # Device: the runner records
    c.rect(490, 158, 460, 236, "zone-dev", 16)
    c.text(510, 186, "DEVICE: THE RUNNER RECORDS", "t-zone")
    c.rect(510, 202, 420, 76, "box-run")
    c.text(526, 226, "VOFocusRunner", "t-title t-dev")
    c.lines(526, 246, ["POST /broadcast/start presses Start Sharing",
                       "/broadcast/stop posts a Darwin notification"])
    c.line("M720,278 L720,300", "edge-dev", "hd")
    c.rect(510, 302, 420, 78, "box-aud")
    c.text(526, 326, "VOFocusBroadcast, inside the runner app", "t-title t-aud")
    c.lines(526, 346, ["writes the screen and app sound to an MP4 in",
                       "its own storage; never the microphone"])

    # On the Mac, with both recordings coming down into it
    c.rect(10, 410, W - 20, 370, "zone-mac", 16)
    c.line("M240,394 L240,500", "edge-aud", "hu")
    c.line("M720,380 L720,500", "edge-aud", "hu")
    c.text(30, 438, "ON YOUR MAC", "t-zone")
    for i, s in enumerate(["devicectl copies it (cable or Wi-Fi),",
                           "deletes it on the device, and trims",
                           "it to the steps"]):
        c.text(708, 456 + i * 15, s, "t-edge t-aud", "end")

    c.rect(30, 503, 900, 74)
    c.text(46, 528, "One MP4 with captions", "t-title")
    c.lines(46, 548, ["WebVTT captions of what VoiceOver said at each step; VoiceOver's Caption Panel",
                      "shows the same text in the picture"])

    c.line("M480,577 L480,611", "edge-aud", "hu")
    c.text(490, 598, "with sound", "t-edge t-aud")

    c.rect(30, 614, 900, 96, "box-aud")
    c.text(46, 638, "What was heard", "t-title t-aud")
    c.lines(46, 658, ["the sound track, transcribed on the Mac (SpeechAnalyzer) and matched against",
                      "VoiceOver's sound files, lined up with each step: report.json (MCP) or",
                      "<scenario>.json (run). Nothing is sent anywhere."])

    c.lines(30, 738, ["A device broadcast carries VoiceOver's speech but not its sound effects: the audio tools",
                      "record those, from a device's USB audio or the Simulator's process tap."])
