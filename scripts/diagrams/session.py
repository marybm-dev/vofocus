"""A session from start to stop: what the Mac and the runner each do at every stage."""

NAME = "session"
TITLE = "A VOFocus session, start to stop"
DESC = (
    "Five stages, left to right, each split between the Mac (top) and the iPhone, iPad or "
    "Simulator (bottom). 1, Start: runner_start or vofocus run checks the device against "
    "VOFOCUS_DEVICES (MCP server), and scripts/runner.sh builds the runner, brands it, adds "
    "the broadcast extension only when recording is on, and writes a new token; xcodebuild test "
    "starts the runner, which listens on port 8740 at 127.0.0.1 on a Simulator or at the "
    "CoreDevice tunnel address on a device. 2, Settings: the Mac remembers each setting it "
    "changes; on a device the volume goes down to 25% once VoiceOver is on (on an iPad only "
    "when it's upright in portrait), the Caption Panel goes on with screenshots or recording, "
    "and the Navigation Style changes only when asked. 3, Warm-up, vofocus run only: on a "
    "runner it started, it launches the first scenario's app and moves VoiceOver until two "
    "tries in a row get speech, for up to 6 minutes. 4, Commands: each tool call or scenario "
    "step is one HTTP request with the token; launching an app turns VoiceOver on, and the "
    "runner replies with what VoiceOver said. 5, Stop: runner_stop, the end of a run or the "
    "end of the MCP session puts the settings back and sends POST /shutdown; the runner turns "
    "the rotor back, turns VoiceOver off unless it was on before, and exits."
)
W, H = 960, 590

COL_W, GAP, X0 = 168, 18, 24
MAC_Y, MAC_H = 92, 200
DEV_Y, DEV_H = 322, 210


def col(i):
    return X0 + i * (COL_W + GAP)


STAGES = [
    ("1", "Start"),
    ("2", "Settings"),
    ("3", "Warm-up"),
    ("4", "Commands"),
    ("5", "Stop"),
]

# (rows, class) per line; class None = t-sub.
MAC = [
    [("runner_start or", "t-mono"), ("vofocus run", "t-mono"), "",
     "checks the device is", "allowed:", ("VOFOCUS_DEVICES", "t-mono"), "(MCP server)", "",
     "runner.sh builds the", "runner and writes a", "new token"],
    ["remembers each setting", "it changes, to put it", "back at the end", "",
     "Navigation Style:", "only when asked", ("(--navigation-style,", "t-mono"),
     ("vo_navigation_style)", "t-mono")],
    [("vofocus run only,", "t-sub"), "on a runner it started", "",
     "waits until VoiceOver", "speaks after two tries", "in a row (up to 6 min),",
     "so the first scenario", "doesn't fail on a cold", "start"],
    ["each tool call or", "scenario step is one", "HTTP request with the", "token", "",
     ("POST /vo/next", "t-mono t-acc"), "", "", "repeats until stop"],
    [("runner_stop, the end of", "t-sub"), "a run, or the MCP", "session ending", "",
     "puts back Navigation", "Style, Caption Panel", "and volume, then sends", "",
     ("POST /shutdown", "t-mono t-acc")],
]

DEV = [
    ["xcodebuild test starts", "the runner on port 8740:", ("127.0.0.1 (Simulator)", "t-mono"),
     ("or tunnel (device)", "t-mono"), "",
     ("broadcast extension", "t-sub t-aud"), ("added only when", "t-sub t-aud"),
     ("recording is on", "t-sub t-aud")],
    ["volume to 25% (device),", "once VoiceOver is on;", "an iPad only upright", "in portrait", "",
     ("Caption Panel on, with", "t-sub t-aud"), ("screenshots or", "t-sub t-aud"),
     ("recording", "t-sub t-aud")],
    ["launches the first", "scenario's app, then", "moves VoiceOver once", "per try"],
    ["launching an app turns", "VoiceOver on; each", "command runs with", "XCUITest and replies",
     "with what VoiceOver", "said", "",
     ('"Save Button"', "t-mono t-dev")],
    ["turns the rotor back,", "turns VoiceOver off", "unless it was on", "before, and exits", "",
     "no answer in time:", "runner.sh is stopped", "with TERM"],
]


def draw(c):
    # Lanes
    c.rect(10, 70, W - 20, 234, "zone-mac", 16)
    c.rect(10, 314, W - 20, 262, "zone-dev", 16)
    c.text(24, 86, "YOUR MAC", "t-zone")
    c.text(24, 568, "IPHONE, IPAD OR SIMULATOR", "t-zone")

    # Stage headings with arrows between them
    for i, (n, name) in enumerate(STAGES):
        x = col(i)
        c.rect(x, 18, COL_W, 36, "chip", 8)
        c.text(x + 14, 41, n, "t-title t-acc")
        c.text(x + 32, 41, name, "t-title")
        if i < len(STAGES) - 1:
            c.line(f"M{x + COL_W + 2},36 L{x + COL_W + GAP - 2},36")

    for i in range(len(STAGES)):
        x = col(i)
        mac_cls = "box-mcp" if i in (0, 4) else "box"
        dev_cls = "box-run" if i in (0, 4) else "box"
        if i == 2:
            mac_cls = "box-kit"
        c.rect(x, MAC_Y + 10, COL_W, MAC_H, mac_cls)
        c.rect(x, DEV_Y + 10, COL_W, DEV_H, dev_cls)
        rows(c, x + 12, MAC_Y + 32, MAC[i])
        rows(c, x + 12, DEV_Y + 32, DEV[i])
        # Mac to device
        cx = x + COL_W / 2
        c.line(f"M{cx},{MAC_Y + MAC_H + 12} L{cx},{DEV_Y + 8}", "edge-acc", "ha")



def rows(c, x, y, items, step=16.5):
    for k, item in enumerate(items):
        if not item:
            continue
        s, cls = (item, "t-sub") if isinstance(item, str) else item
        c.text(x, y + k * step, s, cls)
