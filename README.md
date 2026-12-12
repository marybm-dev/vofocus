# VOFocus

<p align="center"><img src="docs/brand/banner-1280x640.png" alt="VOFocus: real VoiceOver focus order, verified by agents and CI" width="720"></p>

Automated verification of **real VoiceOver focus order** on iOS, built for agents and CI.

Checking VoiceOver focus has meant a person swiping through screens on a device. VOFocus
drives VoiceOver itself through `XCUIVoiceOverService`, so an agent or CI job can launch a
screen, trigger an action and verify where VoiceOver goes, including focus the app moves
itself with `.screenChanged`, `.layoutChanged` or `@AccessibilityFocusState`. It can also
change adjustable controls the way a VoiceOver user does, take screenshots and videos
that show what VoiceOver says, and (experimental) record what VoiceOver actually says
and plays.

A test runner on the iPhone or Simulator drives real VoiceOver, and the CLI or MCP server
on your Mac sends it commands ([diagram](docs/ARCHITECTURE.md)). **Status: early.**

### Why not the Accessibility Inspector or the accessibility tree?

Both walk the accessibility tree. Neither follows programmatic focus, so they can't show
where VoiceOver lands when a sheet, error or banner appears, which is what most often
breaks. VOFocus asks VoiceOver itself.

For static checks (contrast, missing descriptions, hit areas, clipped text), use
[`performAccessibilityAudit`](https://developer.apple.com/documentation/xcuiautomation/xcuiapplication/performaccessibilityaudit(for:_:))
alongside VOFocus.

## Requirements

- macOS with Xcode 27 or later. CI needs macOS runners.
- iOS 27 or later, on a Simulator or device: `XCUIVoiceOverService` doesn't exist
  earlier. Use 27.2 or later, since 27.0 has [bugs](#how-voiceover-behaves-under-automation).
  The Simulator covers most checks; confirm focus checks on a device
  ([why](#simulator-vs-device)). On a device, turn on **Settings → Developer → Enable UI
  Automation** and keep the device unlocked while the runner starts.
- [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`) to build
  from a checkout. An installed VOFocus doesn't need it.

## Install

```sh
brew install marybm-dev/tap/vofocus
```

It's in its own tap, so `brew search vofocus` doesn't find it; use the full name above.
Or from source:

```sh
git clone https://github.com/marybm-dev/vofocus.git && cd vofocus
scripts/install.sh ~/.local      # vofocus and vofocus-mcp in ~/.local/bin
```

The first time it starts, an installed VOFocus builds the runner (a few minutes) into
`~/Library/Caches/vofocus`. Everything below also works from the checkout, using
`Host/.build/release/` and `build/` instead.

The Simulator needs no setup. For an iPhone or iPad, run `vofocus setup` in a terminal.
It asks which device to use and checks it (connected, trusts this Mac, Developer Mode
on, unlocked), lists the teams signed in to Xcode with the one it recommends for
signing the runner, saves the team you confirm, and prints the commands to run checks
and to add a device server for your agent. Without a terminal (for an agent), it
prints the same choices, and `vofocus setup --team <ID> --device <name or UDID>` takes
them as flags.

## Run checks unattended (CLI)

Write a check as a YAML scenario ([format](scenarios/README.md)), then run it:

```sh
vofocus run scenarios/ --junit report.xml              # Simulator
vofocus run scenarios/ --device <UDID>                 # a device
vofocus record scenarios/new-check.yml --write         # fill in expectations
```

```
FAIL  Static screen reads heading, then One, Two, Three (static-order.yml, 28 s)
    ✓ landing: Static Order Heading
    ✗ walk
        focus order differs (expected 4 stops, VoiceOver made 4):
            1. expected "Static Order Heading", heard "Static Order Heading"
            2. expected "One Button", heard "One Button"
          ✗ 3. expected "Three Button", heard "Two Button"
          ✗ 4. expected "Two Button", heard "Three Button"
```

`vofocus run` starts and stops the runner itself (`--keep-runner` leaves it up), exits 1
if any scenario fails, and writes JUnit XML with `--junit`.

`--video <folder>` adds a video of each scenario, with captions of what VoiceOver said
([below](#videos-of-scenario-runs-cli)).

**In CI:** `.github/workflows/voiceover-checks.yml` runs the demo scenarios on a
GitHub-hosted macOS runner's Simulator and uploads the JUnit report. It runs only when
started by hand; uncomment `pull_request` to run it on every pull request. macOS runner
minutes cost more than Linux on private repositories. Any macOS CI with Xcode 27 works
the same way: install XcodeGen, build your app, and run `vofocus run`.

`.github/workflows/video-check.yml`, also started by hand, records one scenario with
`--video` and checks the video with `scripts/check_video.swift`: a picture, no sound
track, captions, and a frame that shows the Caption Panel.

## Use it from an agent (MCP)

`vofocus-mcp` is an MCP server (stdio) that starts the runner and exposes it as tools.

```sh
claude mcp add vofocus -- "$(brew --prefix)/bin/vofocus-mcp"       # Homebrew
claude mcp add vofocus -- ~/.local/bin/vofocus-mcp                 # install.sh
claude mcp add vofocus --env VOFOCUS_ROOT="$PWD" -- "$PWD/Host/.build/release/vofocus-mcp"   # from a checkout
```

Put the server's name before `--env`/`-e`, which takes several values and would swallow
the name. Restart the agent session after adding or changing a server, and after
`brew upgrade vofocus` or a rebuild: a running server keeps its old version until then.
It notices when that happens and says so in its tool results.

| Tool | What it does |
|---|---|
| `devices` | The iPhones and iPads this Mac knows, with each one's model and whether it's ready ([below](#on-a-device)) |
| `runner_start`, `runner_status`, `runner_stop` | Start (or attach to), check and stop the runner; stopping turns VoiceOver off. While starting, the status says what it's waiting on (building, the device allowing UI automation, VoiceOver) |
| `app_install`, `app_launch`, `app_terminate` | Install a built `.app` (a Simulator build, or a signed device build); launch an app with VoiceOver on (`wasRunning` says whether it was open; `relaunch: false` brings a running app to the front on the screen it was showing); close an app |
| `vo_move`, `vo_walk` | Move VoiceOver one step; get the whole focus order, or walk `until` VoiceOver says some text |
| `vo_focus`, `vo_activate` | Move VoiceOver to an element; activate (VoiceOver double tap) |
| `vo_swipe` | VoiceOver's swipe up or down: adjust a slider or other adjustable control, read the next custom action, or move by the rotor's setting |
| `vo_rotor` | Turn the rotor to a setting, such as Containers or Headings (stopping the runner turns it back); with `list: true`, list every heading (link, container…) on the screen as VoiceOver reads them |
| `vo_navigation_style` | Read VoiceOver's Navigation Style, or set it to flat or grouped (changes the device's Settings) |
| `vo_speech` | What VoiceOver said, or wait until it says something (programmatic focus) |
| `ui_tree`, `ui_tap`, `ui_type` | The UI as a compact outline, off-screen elements included (narrow it to one section, some text or a type, or a few levels; the keyboard and the text inside a labeled row are left out, and very long runs are shortened); plain XCUI actions |
| `audio_start`, `audio_report` | Experimental: what VoiceOver actually said and played after each call, without a video ([below](#hear-what-voiceover-says-experimental)) |
| `screenshot` | Opt-in (`VOFOCUS_SCREENSHOTS=1`): a picture of the screen, with VoiceOver's Caption Panel showing what it's saying ([below](#screenshots-and-videos)) |
| `record_start`, `record_stop` | Opt-in (`VOFOCUS_RECORDING=1`): a video of the screen with sound, captions of what VoiceOver said, and what was actually heard after each call ([below](#screenshots-and-videos)) |

A typical check: `runner_start` → `app_launch` (with launch arguments that open the
screen) → `vo_focus` on the trigger → `vo_activate` → `vo_speech` with `contains` →
`runner_stop`.

The server tells agents to work two ways. To **get somewhere** (read a value, reach a
screen), find the element with `ui_tree` (`depth: 2` lists a screen's sections) and
`vo_activate` it, instead of swiping through everything. To **check what a VoiceOver
user experiences**, the path is what's being tested, so they move as a user would
(`vo_walk`, `vo_move`, the rotor) and base findings on what VoiceOver said and where it
went: `vo_activate` jumps straight to an element, and `ui_tree` is the XCUI tree, so
neither shows that something can be reached.

**Cleaning up:** the server tells agents to call `runner_stop` when done, and stops a
runner it started when the session ends (the client disconnects, or SIGTERM, SIGINT or
SIGHUP). It leaves alone a runner it didn't start, such as one from `scripts/runner.sh`.
Stopping also turns VoiceOver off (or leaves it on, if it was on before the runner
started, as on a VoiceOver user's own phone) and turns the rotor back to the setting it
had before the runner first turned it.

### Settings

Set these in the server's environment:

| Variable | What it does |
|---|---|
| `VOFOCUS_ROOT` | A checkout to use; not needed when installed |
| `VOFOCUS_BUILD_DIR` | Where the runner is built and its logs and tokens go |
| `VOFOCUS_PORT` | The runner's port (8740) |
| `VOFOCUS_SIMULATOR` | The Simulator to use ("iPhone 18 Pro") |
| `VOFOCUS_DEVICE` | Start on this device instead of the Simulator ([below](#on-a-device)) |
| `VOFOCUS_DEVICES` | The only devices an agent may choose ([below](#on-a-device)) |
| `VOFOCUS_APPS` | The only apps an agent may launch, install or close ([below](#which-apps)) |
| `VOFOCUS_VOLUME` | The volume on a device while the runner runs; `vofocus run` reads it too ([below](#volume)) |
| `VOFOCUS_SCREENSHOTS=1` | Adds the `screenshot` tool ([below](#screenshots-and-videos)) |
| `VOFOCUS_RECORDING=1` | Adds `record_start` and `record_stop` ([below](#screenshots-and-videos)) |
| `VOFOCUS_VERBOSE_LOG=1` | Also log XCUI failure details, which can include on-screen text; the CLI reads it too |
| `DEVELOPER_DIR` | The Xcode to use |

### On a device

One server covers the Simulator and your devices. The `devices` tool lists the iPhones
and iPads this Mac knows, with each one's model and whether it's ready; the agent asks
you which to use and passes it to `runner_start` as `device` (`"simulator"` switches
back). Nothing is saved: each session starts on the Simulator, or on `VOFOCUS_DEVICE`
if you registered the server with one. The server reaches the runner over the
CoreDevice tunnel, with no port forwarding. Run `vofocus setup` once first, to choose
the team that signs the runner. The device may ask for its passcode to allow UI
automation, usually on the first start after it was locked or restarted, so keep an eye
on it. To limit which devices an agent can choose, set `VOFOCUS_DEVICES` to their names
or UDIDs, comma-separated
([security model](docs/SECURITY-MODEL.md#using-it-at-a-company)).

### Which apps

By default an agent can launch, install and close any app. To limit
that, set `VOFOCUS_APPS` to bundle IDs, comma-separated; an entry ending in `.*` allows
a prefix, so `com.example.*` allows every app under `com.example`. `app_launch`,
`app_install` (checked against the `.app`'s Info.plist) and `app_terminate` refuse
anything else.

### Volume

VoiceOver is loud on a phone at full volume, so on a device `runner_start` and
`vofocus run` turn the volume down to 25% if it's louder, by pressing the volume
buttons, and turn it back up at `runner_stop` or the end of the run. Set
`VOFOCUS_VOLUME` to another percent, or to `keep` to leave the volume alone. iOS
doesn't tell the runner the volume after it starts, so VOFocus reads it once and counts
the presses each way; if someone changes the volume during a run, it ends up that much
off. The buttons change the volume VoiceOver speaks at only while VoiceOver is on (with
it off they can change the ringer), so VOFocus lowers it once VoiceOver is on, and
VoiceOver's first words come at the old volume. An iPad swaps its volume buttons to
match how it's held, so VOFocus only presses them on an iPad standing upright in
portrait; held any other way, or lying flat, its volume is left as it is. On the Simulator, which plays through the Mac, it does nothing.

## Screenshots and videos

Both show what VoiceOver says, using VoiceOver's **Caption Panel** (Settings >
Accessibility > VoiceOver), which shows the speech along the bottom of the screen. The
panel is turned on through the Settings app, before any app is open, and turned off
again afterwards if it was off. It scrolls like a marquee, so a single frame shows the
part of an utterance passing at that moment, not all of it.

A picture holds whatever is on the screen, including anything personal, so each of
these is off unless you turn it on.

**Screenshots (MCP):** with `VOFOCUS_SCREENSHOTS=1`, the server adds the `screenshot`
tool and `runner_start` turns on the Caption Panel. Screenshots are JPEGs 600 points
wide.

**Screen recordings (MCP):** with `VOFOCUS_RECORDING=1`, the server adds
`record_start` and `record_stop`. They save a video of the screen with sound, and a
captions file (WebVTT) of what VoiceOver said after each tool call, to
`<build>/recordings/<date-time>/`, and they stay until you delete them. The agent gets
the paths, not the video. The Caption Panel is on while recording is enabled. A
recording stops at `record_stop`, at `runner_stop`, when the server exits, or after
`maxMinutes` (10 by default). `record_stop` also reports what was actually heard after
each call ([below](#hear-what-voiceover-says-experimental)).

### Videos of scenario runs (CLI)

`vofocus run --video <folder>` records each scenario as `<scenario>.mp4`, with captions
of what VoiceOver said at each step in `<scenario>.vtt`. The Caption Panel is on for the
run and put back afterwards. There's no sound track, so it needs no macOS permission and
works on a CI machine as is. Add `--video-sound` for VoiceOver's speech and sounds, and a
report of what was heard at each step ([below](#hear-what-voiceover-says-experimental)).
On the Simulator that needs the macOS permission to record system audio; if starting
with sound stalls there, as it does on GitHub-hosted runners, the rest of the run
continues without sound. On a device it needs no permission.

### Simulator and device

- **Simulator:** `simctl io recordVideo` for the picture, which needs no permission.
  With sound, VOFocus adds VoiceOver's speech and sounds (never the microphone) to the
  same MP4; macOS asks once for permission to record system audio, as for audio.
- **Device:** over the cable or Wi-Fi, through VOFocus's broadcast extension (ReplayKit),
  which is in the runner app only while recording is on. It holds everything the device
  shows and the sound every app plays, whatever the volume: VoiceOver's speech, though not
  its sounds; never the microphone. Turn on Do Not Disturb first. To start, the runner
  opens iOS's screen sharing sheet and presses Start Sharing, coming to the front for a
  moment, and iOS shows its recording indicator until the recording stops. The Mac then
  copies the video with `devicectl`, deletes it on the device, and trims off the start
  and the end. No macOS permission is needed. Screenshots also work over Wi-Fi.

`scripts/mcp_smoke.py` checks the whole flow end to end, on the Simulator or (with
`VOFOCUS_DEVICE`) a device; with `VOFOCUS_SCREENSHOTS=1` it checks screenshots too, and
with `VOFOCUS_RECORDING=1` screen recordings.

## Hear what VoiceOver says (experimental)

The runner reports what VoiceOver *meant* to say. A recording with sound also reports
what was actually heard at each step: speech that was cut off or never audible, and
VoiceOver's sounds (the boundary "bonk", focus moves, screen changes).

```sh
vofocus run scenarios/ --video videos/ --video-sound   # video, captions, and what was heard
```

`vofocus run` prints what was heard under each scenario and saves `<scenario>.wav` and a
JSON timeline beside the video. For agents, with `VOFOCUS_RECORDING=1`, `record_stop`
reports what was heard after each tool call. No microphone is recorded, and speech is
transcribed on the Mac. On the Simulator, macOS asks once for permission to record
system audio; on a device, the broadcast records the sound apps play
([Screenshots and videos](#screenshots-and-videos)). See [docs/AUDIO.md](docs/AUDIO.md)
for example output, details and limits.

`--audio <folder>`, and the `audio_start` and `audio_report` tools, report the same
without a video. On a device they need a cable and the macOS camera permission, and
they're the only way to hear VoiceOver's sounds there: a device's recording (ReplayKit)
has VoiceOver's speech but not its sounds.

## The runner

The runner is a single long-running UI test, in the style of WebDriverAgent. It serves
HTTP on port 8740 and drives any installed app by bundle ID, so apps need no test code.
On a Simulator it's at `localhost:8740`; on a device, at the CoreDevice tunnel address
(`http://[<tunnelIPAddress>]:8740`, from `xcrun devicectl device info details --device <UDID>`).

```sh
scripts/runner.sh                    # restarts the Simulator, builds, serves until POST /shutdown
scripts/runner.sh --device <UDID>    # on a connected device; prints the address to use
```

`POST /shutdown` ends the test, turning VoiceOver off unless it was on before the runner
started. After each build, `scripts/brand-runner.sh` names the runner app "VOFocus
Runner", gives it an icon and re-signs it; set `VOFOCUS_BRAND=0` to skip this. On a
device, `scripts/embed-broadcast.sh` puts the broadcast extension for screen recording
in the runner app when recording is on (`VOFOCUS_BROADCAST=1`), and takes it out
otherwise.

The runner listens only on `127.0.0.1` (Simulator) or the CoreDevice tunnel (device),
and only answers requests that carry its token. `runner.sh` makes a new token on every
start and saves it as `runner-<port>.token` (`runner-<port>-<device>.token` for a device)
in the build folder, readable only by you. If another runner already answers on the
port, the CLI and the MCP server say so instead of starting a second one. See
[docs/SECURITY-MODEL.md](docs/SECURITY-MODEL.md).

The CLI and the MCP server read the token for you. With `curl`:

```sh
AUTH="Authorization: Bearer $(cat build/runner-8740.token)"
curl -H "$AUTH" -X POST localhost:8740/session -d '{"bundleId":"com.example.App","arguments":["-VOScenario","uikit-banner"]}'
curl -H "$AUTH" -X POST localhost:8740/vo/focus -d '{"element":{"identifier":"save"}}'
curl -H "$AUTH" -X POST localhost:8740/vo/activate
curl -H "$AUTH" 'localhost:8740/vo/current?contains=Saved%20successfully&timeout=3'
```

| Endpoint | What it does |
|---|---|
| `GET /status` | Runner health, current app, whether VoiceOver is on |
| `POST /session` | Launch or relaunch an app: `bundleId`, `arguments`, `environment`, `voiceOver` (default true). If VoiceOver doesn't announce the app, the session still starts and `note` says the landing is unknown |
| `POST /app/terminate` | Close an app: `{"bundleId":…}`. `wasRunning` says whether it was open |
| `POST /vo/next`, `/vo/previous`, `/vo/in`, `/vo/out` | Move VoiceOver, like a swipe; returns the speech |
| `POST /vo/walk` | The whole focus order: `{"from":"start"\|"current","direction":"next"\|"previous","max":50}` |
| `GET /vo/current` | VoiceOver's last speech; `?contains=…&timeout=…` waits for it, e.g. after programmatic focus |
| `POST /vo/focus` | Move VoiceOver to an element (a single tap with VoiceOver on) |
| `POST /vo/activate` | Activate the focused element (VoiceOver double tap), or `{"element":…}` |
| `POST /vo/rotor` | `{"item":"Containers"}`: turns the rotor until VoiceOver says that setting |
| `GET`, `POST /settings/navigationStyle` | Reads VoiceOver's Navigation Style, or sets it: `{"style":"flat"\|"grouped"}`. Drives the Settings app with VoiceOver off, so it ends the session |
| `GET`, `POST /settings/captionPanel` | Reads whether VoiceOver's Caption Panel is on, or sets it: `{"on":true}`. Drives the Settings app with VoiceOver off, so it ends the session |
| `POST /broadcast/start`, `/broadcast/stop` | On a device whose runner has the broadcast extension: start recording the screen (presses Start Sharing on iOS's sheet; returns when the app under test was back in front, and the extension's bundle ID), or stop it |
| `POST /settings/volume` | On a device, sets the volume with the volume buttons: `{"level":0.25,"onlyLower":true}` (0 to 1; `onlyLower` leaves a quieter device alone) |
| `GET /screenshot` | The screen as a base64 JPEG; `?width=` in points (600) |
| `POST /swipe` | `{"direction":"up"\|"down","element":…}`: VoiceOver's swipe up or down, made across the screen. Returns what VoiceOver said and the element's value |
| `POST /tap`, `/doubleTap`, `/type` | Plain XCUI actions. With VoiceOver on, a tap only moves focus, and the response's `note` says so; use `/vo/activate` to activate |
| `GET /tree` | The app's UI tree as JSON: type, identifier, label, value, frame |
| `POST /vo/enable`, `/vo/disable` | Toggle VoiceOver |
| `POST /shutdown` | Stop the runner |

Elements are found with `{"identifier": …, "label": …, "type": "button", "index": 0, "timeout": 3}`.
Give at least an identifier or a label. Errors come back as `{"error": {"code", "message"}}`.

### How VoiceOver behaves under automation

- **`currentSpeech()` is the last thing VoiceOver said,** not a description of the
  focused element. Right after `enable()` it can be "VoiceOver on".
- **XCUI can't send a real VoiceOver double tap.** A single `tap()` goes through
  VoiceOver and only moves focus. `doubleTap()` activates the element under the tap and
  ignores VoiceOver focus. So `/vo/activate` moves VoiceOver focus to the element, then
  activates it directly. That matches VoiceOver except for elements that override
  `accessibilityActivate()` or `accessibilityActivationPoint`. Without an element, it
  activates the element VoiceOver is on, found by matching speech to labels.
- **Adjustable controls work through synthesized swipes.** VoiceOver reads an XCUI swipe
  up or down as its own gesture. `/swipe` focuses the element, then swipes across the
  screen, since a swipe within a small element is too short to register.
- **Custom actions can be listed but not run.** There's no API to trigger the Actions
  rotor or an element's own VoiceOver activation. VOFocus can check that VoiceOver says
  "Actions available" and read each action's name with a swipe down. See
  [scenarios/README.md](scenarios/README.md#custom-actions).
- **Moving into a container (`/vo/in`, `/vo/out`) needs Navigation Style Grouped.** In
  the default, Flat, they fail with `navigationStyle`, and swiping goes through every
  element of a container anyway. Skipping one in Flat takes the Containers rotor, which
  VOFocus turns with VoiceOver's keyboard command: a synthesized rotate gesture turns
  it on the Simulator but not on a device. See
  [scenarios/README.md](scenarios/README.md#containers).
- **The Containers rotor stays at focus's level; the Headings rotor doesn't.** From
  outside a container, Containers skips the containers nested in it, and from inside
  one it goes to its siblings, then out past its parent. Headings goes through every
  heading in screen order, at any depth. At either end VoiceOver says "Heading not
  found" (Containers says nothing).
- **VoiceOver occasionally swallows a move,** especially right after it lands in an app.
  `/vo/walk` retries a repeated element once before treating it as the end of the screen.
- **Captured speech is complete on the iOS 27.2 Simulator:** label, trait, value and
  hint, with no length limit. A value change captures just the new value ("on").
- **On a device, VoiceOver's speech can stop at 64 characters** (seen on iOS 27.2.1
  and 27.3), so "Character mode" can come back as "Character m". It's always so for
  `vo_speech`, `app_launch` and the speech heard while activating or typing, and also
  for some moves: `vo_move` and `vo_walk` usually get an element's speech whole, but
  not always. The MCP server marks speech of exactly 64 characters as probably cut off
  (`speechCutOff`); `ui_tree` has the full label and value.
- **iOS 27.0 has bugs, fixed in 27.2:** speech is capped at 64 characters on the
  Simulator too, and turning VoiceOver off and on within one test process breaks it
  until the Simulator restarts.
  So `runner.sh` restarts the Simulator first (`FRESH_SIM=0` skips this).

#### Simulator vs device

On a device, every focus API moved focus reliably. On the Simulator, programmatic focus
(`.layoutChanged`, `.screenChanged`, `@AccessibilityFocusState`) was intermittent, and
`AccessibilityNotification`'s focus notifications didn't move focus at all. The Simulator
also missed a real bug: an announcement posted while VoiceOver activates a button is cut
off on a device by VoiceOver's own speech for the button. **Use the Simulator for order
and speech checks; confirm focus and announcement checks on a device.**

On iPad, the runner turns VoiceOver on at the Home Screen, because inside an app
VoiceOver announces the port side and hides where it landed. Turn on Do Not Disturb on
test devices: a notification banner gets read instead of the app.

## The demo app

`DemoApp/` has one screen per behavior worth checking, and `scenarios/demo/` has the
scenarios that check them (`scripts/demo.sh run scenarios/demo` builds the app and runs
them). Launch it with `-VOScenario <name>` to open one screen directly, which keeps the
focus order deterministic.

| Screen | What it checks |
|---|---|
| `static` | Heading and three buttons, a known baseline order |
| `counter` | Whether an XCUI `tap()` activates a control while VoiceOver is on |
| `uikit-banner` | Save shows a banner and notifies VoiceOver with the API from `-VOFocusAPI` |
| `swiftui-error` | Submit moves focus to an error with `@AccessibilityFocusState` |
| `traits` | A toggle, a hint, long labels and a custom action: what speech capture includes |
| `long-list` | An off-screen row whose combined label has commas, which VoiceOver speaks with extra spaces |
| `adjustable` | A custom adjustable control and a slider, changed with VoiceOver's swipe up and down |
| `containers` | A SwiftUI card and a UIKit card that VoiceOver treats as containers: walked flat, skipped with the rotor, and entered with grouped navigation |
| `forecast` | Day rows VoiceOver reads by another label than XCUI's; `-VOTip YES` covers one with a tip |
| `sections` | Two headings read alike, a long way to the top, and a row with three custom actions |
| `nested` | Containers at different depths: sibling cards, a strip, and a section holding two lists; `-VOHeadings YES` puts a heading in each, for checking the Headings rotor |

Every focus change is logged to `os.log` (subsystem `dev.vofocus.DemoApp`, category `focus`).

## The spike

`scripts/spike.sh` is the first experiment, kept for checking `XCUIVoiceOverService` on
new iOS versions. It runs on a Simulator (`SIM_NAME` picks one) or with
`--device <UDID>`, prints each utterance with a `VOSPIKE` prefix and logs to
`build/spike.log`. Scripts use the Xcode that `xcode-select` points to unless
`DEVELOPER_DIR` is set.

## Dependencies

Nothing from VOFocus goes into the app under test: the runner is a separate UI-test
bundle that uses only Apple frameworks (XCTest, UIKit, Network and Synchronization, plus
AVFoundation and ReplayKit on a device, for the volume and screen recording). The
broadcast extension uses only ReplayKit and AVFoundation. The Mac tools in `Host/` use
one dependency, [Yams](https://github.com/jpsim/Yams) (MIT), for parsing scenarios.
Audio, screen recordings and videos use only Apple frameworks.

## License

Apache License 2.0. See [LICENSE](LICENSE) and [NOTICE](NOTICE).
