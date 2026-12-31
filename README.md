# VOFocus

<p align="center"><img src="docs/brand/banner-1280x640.png" alt="VOFocus: real VoiceOver focus order, verified by agents and CI" width="720"></p>

VOFocus lets an agent or a CI job check what real VoiceOver does in an iOS app, on a
Simulator or a device.

A test runner on the device or Simulator drives VoiceOver through Apple's
`XCUIVoiceOverService`. The `vofocus` CLI and the `vofocus-mcp` server on your Mac send
it commands ([how it works](docs/ARCHITECTURE.md)). Your app needs no test code. You can
check:

- **Focus order:** where each swipe goes and what VoiceOver says at each stop.
- **Focus the app moves:** where VoiceOver lands after `.screenChanged`,
  `.layoutChanged` or `@AccessibilityFocusState`, such as when an error appears.
- **Announcements**, and **adjustable controls** changed with VoiceOver's swipe up and down.
- **The rotor:** VoiceOver's dial for what swiping up or down moves by, such as headings.
- **Orientation and iPhone Duo:** these checks with the device turned sideways or upside
  down, and on the iPhone Duo Simulator folded or open; open, an iOS bug limits checks
  that go to an element ([how](scenarios/README.md#orientation-and-iphone-duo)).

It also takes screenshots and records videos of the screen, with captions of what
VoiceOver said, and with sound, what VoiceOver actually said and played.

For the story behind VOFocus and a walkthrough, read the
[1.0 announcement](https://x.com/MaryLBMC/status/2134807562243727713).

**New in 1.1:** checks can turn the device and fold or open the iPhone Duo Simulator,
with `--orientation` and `--posture`, scenario keys, or the `device_posture` tool, and
VOFocus puts it back afterwards. See the
[release notes](https://github.com/marybm-dev/vofocus/releases/tag/v1.1.0).

### Why not the Accessibility Inspector or the accessibility tree?

Both walk the accessibility tree, and neither follows focus the app moves. So they can't
show where VoiceOver lands when a sheet, error or banner appears, which is what most often
breaks. For static checks (contrast, missing descriptions, hit areas, clipped text), use
[`performAccessibilityAudit`](https://developer.apple.com/documentation/xcuiautomation/xcuiapplication/performaccessibilityaudit(for:_:))
alongside VOFocus.

## Requirements

- macOS with Xcode 27 or later. CI needs macOS runners.
- iOS 27 or later, on a Simulator or device: `XCUIVoiceOverService` doesn't exist
  earlier. Use 27.2 or later, since 27.0 has
  [bugs](docs/VOICEOVER-AUTOMATION.md#ios-270-bugs).
- **Use the Simulator for order and speech checks; confirm focus and announcement
  checks on a device** ([why](docs/VOICEOVER-AUTOMATION.md#simulator-vs-device)).
- On a device, turn on **Settings → Developer → Enable UI Automation**, and keep the
  device unlocked while the runner starts.
- [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`) to build
  from a checkout, including the demo. An installed VOFocus doesn't need it.

## Install

```sh
brew install marybm-dev/tap/vofocus
```

It's in its own tap, so `brew search vofocus` doesn't find it. On an Apple Silicon Mac
with macOS 27 or later, Homebrew downloads a prebuilt bottle and installs in seconds;
elsewhere it builds VOFocus with Swift first, which takes a few minutes. Or from source:

```sh
git clone https://github.com/marybm-dev/vofocus.git && cd vofocus
scripts/install.sh ~/.local      # vofocus and vofocus-mcp in ~/.local/bin
```

The first time it starts, an installed VOFocus builds the runner into
`~/Library/Caches/vofocus`, which takes a few minutes. A checkout uses
`Host/.build/release/` and `build/` instead.

The Simulator needs no setup. For an iPhone or iPad, run `vofocus setup`. It checks the
device (connected, trusts this Mac, Developer Mode on, unlocked), saves the team that
signs the runner, and prints the commands to run checks and add a device server for your
agent. Without a terminal, `vofocus setup --team <ID> --device <name or UDID>` takes the
choices as flags.

A free Apple account works too: its personal team signs the runner, the demo app and
device recordings. Sign the account in to Xcode (Settings > Accounts) first, so Xcode
can make the team's profiles. Then:

- The first run fails until you trust the developer on the device: Settings > General >
  VPN & Device Management, choose your developer certificate and tap Trust.
- A free team can have only 3 apps on a device. VOFocus uses 2 (the runner and the
  demo app), which leaves one for the app you test if a free team signs it too. Delete
  other apps signed by a free team to make room.
- Apple's free-team profiles expire after 7 days. VOFocus builds the runner at each
  start, which lets Xcode make new ones (not yet tried past an expiry).

## Quick start: run the demo checks

1. Install VOFocus (above).
2. Run the demo scenarios on the Simulator. `vofocus demo` builds the
   [demo app](#the-demo-app) from the installed sources into `~/Library/Caches/vofocus`,
   then runs its scenarios as `vofocus run` would, starting and stopping the runner:

   ```sh
   vofocus demo                     # all 21 demo scenarios
   vofocus demo static-order        # or only the ones named
   ```

   It takes `vofocus run`'s options, such as `--device <UDID>` or `--junit <file>`. The
   first run also builds the runner, so it takes a few minutes.

3. Read the result. Each scenario prints PASS or FAIL, then its steps:

   ```
   PASS  A book's contents read the title, then Chapter One, Two and Three (static-order.yml, 27 s)
       ✓ landing: The Lighthouse Keeper Heading
       ✓ walk: The Lighthouse Keeper Heading → Chapter One Button → Chapter Two Button → Chapter Three Button
   ```

   A failing step shows what VoiceOver said instead:

   ```
   FAIL  A book's contents read the title, then Chapter One, Two and Three (static-order.yml, 28 s)
       ✓ landing: The Lighthouse Keeper Heading
       ✗ walk
           focus order differs (expected 4 stops, VoiceOver made 4):
               1. expected "The Lighthouse Keeper Heading", heard "The Lighthouse Keeper Heading"
               2. expected "Chapter One Button", heard "Chapter One Button"
             ✗ 3. expected "Chapter Three Button", heard "Chapter Two Button"
             ✗ 4. expected "Chapter Two Button", heard "Chapter Three Button"
   ```

   The run ends with a count: `20 passed, 0 failed, 2 skipped` on the Simulator. Two
   demo scenarios only run on a device or with grouped navigation, so they're skipped
   here.

In a checkout, `vofocus demo` uses the checkout's demo app and scenarios and builds into
`build/`; `scripts/demo.sh` does the same for any command, such as
`scripts/demo.sh record scenarios/demo/static-order.yml`.

## Run checks unattended (CLI)

Write a check as a YAML scenario ([format](scenarios/README.md)), then run it:

```sh
vofocus run scenarios/ --junit report.xml              # Simulator
vofocus run scenarios/ --device <UDID>                 # a device
vofocus record scenarios/new-check.yml --write         # fill in expectations
```

`vofocus run` starts the runner and stops it at the end (`--keep-runner` leaves it up).
It exits 1 if any scenario fails. `--junit` writes JUnit XML, `--retries <n>` reruns a
failed scenario, and `--video <folder>` records each one
([below](#screenshots-and-screen-recordings)). `--orientation` turns the device for the
run and `--posture folded|open` folds or opens an iPhone Duo Simulator; run the same
scenarios once per combination to check them all
([scenarios](scenarios/README.md#orientation-and-iphone-duo)).

Before the first scenario on a runner it started, `vofocus run` launches the app until
VoiceOver speaks after two launches in a row, for up to 6 minutes. A slow CI Simulator
can take minutes; elsewhere this takes a few seconds.

**In CI:** `.github/workflows/voiceover-checks.yml` runs the demo scenarios on a
GitHub-hosted macOS runner's Simulator and uploads the JUnit report. It runs when started
by hand; uncomment `pull_request` to run it on every pull request. macOS minutes cost
more than Linux on private repositories. Any macOS CI with Xcode 27 works the same way:
install XcodeGen, build your app, and run `vofocus run`. `video-check.yml` records one
scenario with `--video` and checks the video with `scripts/check_video.swift`.

## Use it from an agent (MCP)

`vofocus-mcp` is an MCP server (stdio) that starts the runner and offers it as tools.

```sh
claude mcp add vofocus -- "$(brew --prefix)/bin/vofocus-mcp"       # Homebrew
claude mcp add vofocus -- ~/.local/bin/vofocus-mcp                 # install.sh
claude mcp add vofocus --env VOFOCUS_ROOT="$PWD" -- "$PWD/Host/.build/release/vofocus-mcp"   # from a checkout
```

Put the server's name before `--env`/`-e`, which would swallow it. Restart the agent
session after adding or changing a server, and after `brew upgrade vofocus` or a
rebuild; the server says so in its tool results when it's out of date.

A short session that checks a screen's focus order (JSON shortened):

```
runner_start  → ready on Simulator iPhone 18 Pro
app_launch    {"bundleId": "com.example.App", "arguments": ["-VOScenario", "static"]}
vo_walk       → {"reachedEnd": true, "stops": ["The Lighthouse Keeper Heading",
                 "Chapter One Button", "Chapter Two Button", "Chapter Three Button"]}
runner_stop   → Runner stopped (exit status 0).
```

| Tool | What it does |
|---|---|
| `devices` | Lists the iPhones and iPads this Mac knows, and whether each is ready |
| `runner_start` | Starts the runner, or attaches to one already running |
| `runner_status` | Whether the runner is starting (and what it's waiting on), ready, stopped or failed |
| `runner_stop` | Turns VoiceOver off and stops the runner |
| `app_install` | Installs a built `.app` |
| `app_launch` | Launches an app with VoiceOver on |
| `app_terminate` | Closes an app |
| `vo_move` | Moves VoiceOver one step and returns what it said |
| `vo_walk` | The focus order: what VoiceOver says at each stop |
| `vo_focus` | Moves VoiceOver to an element |
| `vo_activate` | Activates an element, as a VoiceOver double tap does |
| `vo_swipe` | VoiceOver's swipe up or down: adjusts a control, reads the next custom action, or moves by the rotor's setting |
| `vo_rotor` | Turns the rotor to a setting, such as Headings, or lists what it moves between |
| `vo_navigation_style` | Reads or sets VoiceOver's Navigation Style (flat or grouped) |
| `device_posture` | Reads or sets the orientation, and folds or opens an iPhone Duo Simulator |
| `vo_speech` | What VoiceOver last said, or waits until it says some text |
| `ui_tree` | The app's UI as a compact outline, off-screen elements included |
| `ui_tap`, `ui_type` | Plain XCUI tap and typing |
| `screenshot` | Opt-in: a picture of the screen ([below](#screenshots-and-screen-recordings)) |
| `record_start`, `record_stop` | Opt-in: a video of the screen ([below](#screenshots-and-screen-recordings)) |

[docs/MCP-TOOLS.md](docs/MCP-TOOLS.md) lists each tool's parameters and result fields.
Elements are found by an identifier, a
label, `labelContains` (part of the label) or a type; any one is enough. `app_launch`
returns `wasRunning`, and `relaunch: false` brings a running app to the front as it is.
`vo_walk` takes `max`, and `until` to stop at some text. `ui_tree` narrows with
`within`, `contains`, `type` or `depth`.

The server tells agents to work two ways. To **get somewhere**, find the element with
`ui_tree` and `vo_activate` it, instead of swiping through everything. To **check what a
VoiceOver user experiences**, move as a user would (`vo_walk`, `vo_move`, the rotor),
since `vo_activate` jumps straight to an element and `ui_tree` is the XCUI tree.

**Cleaning up:** agents are told to call `runner_stop` when done. The server also stops
a runner it started when the session ends, and leaves alone one it didn't start. Stopping
turns VoiceOver off (unless it was on before, as on a VoiceOver user's own phone) and
puts the rotor and Navigation Style back.

### Settings

Set these in the server's environment:

| Variable | What it does |
|---|---|
| `VOFOCUS_ROOT` | A checkout to use; not needed when installed |
| `VOFOCUS_BUILD_DIR` | Where the runner is built and its logs and tokens go |
| `VOFOCUS_PORT` | The runner's port (8740) |
| `VOFOCUS_SIMULATOR` | The Simulator to use ("iPhone 18 Pro") |
| `VOFOCUS_DEVICE` | Start on this device instead of the Simulator ([below](#on-a-device)) |
| `VOFOCUS_DEVICES` | The only devices an agent may choose ([below](#limit-which-apps-and-devices-an-agent-can-use)) |
| `VOFOCUS_APPS` | The only apps an agent may launch, install or close ([below](#limit-which-apps-and-devices-an-agent-can-use)) |
| `VOFOCUS_VOLUME` | The volume on a device while the runner runs; `vofocus run` reads it too ([below](#device-volume)) |
| `VOFOCUS_SCREENSHOTS=1` | Adds the `screenshot` tool ([below](#screenshots-and-screen-recordings)) |
| `VOFOCUS_RECORDING=1` | Adds `record_start` and `record_stop` ([below](#screenshots-and-screen-recordings)) |
| `VOFOCUS_VERBOSE_LOG=1` | Also log XCUI failure details, which can include on-screen text; the CLI reads it too |
| `DEVELOPER_DIR` | The Xcode to use |

### On a device

One server covers the Simulator and your devices. The agent lists them with `devices`,
asks you which to use, and passes it to `runner_start` as `device` (`"simulator"`
switches back). Each session starts on the Simulator, or on `VOFOCUS_DEVICE` if set.

Run `vofocus setup` once first. The server reaches the runner over the CoreDevice
tunnel (the encrypted link to a paired device, over the cable or Wi-Fi). The device may
ask for its passcode to allow UI automation, usually after it was locked or restarted,
so keep an eye on it. Right after a restart, Xcode may not see the device yet ("Unable
to find a destination"), over Wi-Fi especially: `xcrun devicectl device info ddiServices
--device <UDID>` brings up its developer services. Turn on Do Not Disturb, or VoiceOver reads a notification banner
instead of the app.

### Limit which apps and devices an agent can use

By default an agent can use any connected device and any app. `VOFOCUS_DEVICES` takes
device names or UDIDs, and `VOFOCUS_APPS` bundle IDs, comma-separated. An app entry
ending in `.*` allows a prefix, such as `com.example.*`. `app_launch`, `app_install`
(checked against the `.app`'s Info.plist) and `app_terminate` refuse anything else. See
[using it at a company](docs/SECURITY-MODEL.md#using-it-at-a-company).

### Device volume

On a device, `runner_start` and `vofocus run` turn the volume down to 25% with the
volume buttons, and back up when they stop. Set `VOFOCUS_VOLUME` to another percent, or
to `keep`; see [SECURITY-MODEL.md](docs/SECURITY-MODEL.md) and
[the details](docs/VOICEOVER-AUTOMATION.md#device-volume).

<a id="screenshots-and-videos"></a>

## Screenshots and screen recordings

Both show what VoiceOver says through its **Caption Panel**, a bar along the bottom of
the screen that shows its speech as text. VOFocus turns it on for the session and puts
it back afterwards. It scrolls, so one frame shows only part of an utterance. A picture
holds whatever is on screen, so each of these is off unless you turn it on.

- **Screenshots (MCP):** `VOFOCUS_SCREENSHOTS=1` adds `screenshot`, a JPEG 600 points wide.
- **Screen recordings (MCP):** `VOFOCUS_RECORDING=1` adds `record_start` and
  `record_stop`. They save a video with sound and WebVTT captions of what VoiceOver said
  after each call to `<build>/recordings/<date-time>/`. The agent gets the paths. A
  recording stops at `record_stop`, `runner_stop`, server exit, or `maxMinutes` (10).
- **Scenario videos (CLI):** `vofocus run --video <folder>` saves `<scenario>.mp4` and
  `<scenario>.vtt`, with no sound, so it needs no macOS permission. `--video-sound` adds
  VoiceOver's speech and sounds; on the Simulator that needs the permission to record
  system audio. If that stalls, as on GitHub-hosted runners, the run goes on without sound.

On a device, recordings come from VOFocus's broadcast extension (a ReplayKit extension
that records the screen and the sound apps play), over the cable or Wi-Fi, and iOS shows
its recording indicator. See [how recording works](docs/ARCHITECTURE.md#recording-video-and-what-was-heard).

## Hear what VoiceOver says

The runner reports what VoiceOver *meant* to say. A screen recording with sound
(`--video <folder> --video-sound`, or `record_start` and `record_stop`) also reports
what was heard: speech cut off or never audible, and VoiceOver's sounds. See
[docs/AUDIO.md](docs/AUDIO.md). 1.0 removed the audio-only recording (`--audio`,
`audio_start` and `audio_report`), deprecated in 0.13.0.

## Limits

- **Custom actions can be listed but not run:** Apple's API can't trigger them.
- **On a device, speech can stop at 64 characters.** The MCP server marks it
  (`speechCutOff`), and `ui_tree` has the full label.
- **Focus the app moves is flaky on the Simulator.** Confirm it on a device.
- **Elements read the same way** are told apart by looking at VoiceOver's cursor on
  screen, which can't settle every case
  ([details](docs/VOICEOVER-AUTOMATION.md#which-element-voiceover-is-on)).
- **macOS only.** The runner needs Xcode.
- **Only what VoiceOver perceives:** contrast, target size, clipped text and the like
  need other checks ([what VoiceOver can't tell apart](#what-voiceover-cant-tell-apart)).

More in [how VoiceOver behaves under automation](docs/VOICEOVER-AUTOMATION.md).

<a id="the-runner"></a>
To call the runner yourself with `curl`, see [the runner's HTTP API](docs/RUNNER-API.md).

## The demo app

`DemoApp/` has one screen per behavior worth checking, and `scenarios/demo/` checks them
(`vofocus demo` builds the app and runs them; see [the demo scenarios](scenarios/README.md#the-demo-scenarios)).
Launch it with `-VOScenario <name>` to open one screen directly, which keeps the focus
order deterministic. Every focus change is logged to `os.log` (subsystem
`dev.vofocus.DemoApp`, category `focus`).

| Screen | What it checks |
|---|---|
| `static` | A book's title and three chapter buttons, a known baseline order |
| `counter` | Whether an XCUI `tap()` activates a control while VoiceOver is on |
| `uikit-banner` | Save shows a banner and notifies VoiceOver with the API from `-VOFocusAPI` |
| `swiftui-error` | Continue on an empty sign-up form moves focus to an error with `@AccessibilityFocusState` |
| `traits` | A toggle, a hint, long labels and a custom action: what speech capture includes |
| `long-list` | An off-screen row whose combined label has commas, which VoiceOver speaks with extra spaces |
| `adjustable` | A custom adjustable control and a slider, changed with VoiceOver's swipe up and down |
| `containers` | A SwiftUI card and a UIKit card that VoiceOver treats as containers: walked flat, skipped with the rotor, and entered with grouped navigation |
| `forecast` | Day rows VoiceOver reads by another label than XCUI's; `-VOTip YES` covers one with a tip |
| `sections` | Two headings read alike, a long way to the top, and a row with three custom actions |
| `nested` | Containers at different depths: sibling cards, a strip, and a section holding two lists; `-VOHeadings YES` puts a heading in each, for checking the Headings rotor |
| `look-alike` | Five star buttons VoiceOver reads the same way ("Star, Button"), which a walk must keep apart and activate must tell apart |
| `alike` | Neighbors whose speech starts the same way (a "Departure city" label above a "Departure city" field, two "Timetable" headings), which a walk must keep apart |
| `patterns-labels` | Good and bad: an icon-only button with an accessibility label ("Log Watering Button") and without one ("Button") |
| `patterns-traits` | Good and bad: a heading and a button with their traits, and the same look as plain text with no traits, which the Headings rotor skips |
| `patterns-decorative` | Good and bad: a decorative image hidden with `Image(decorative:)`, and exposed, an extra stop read by its asset name |
| `patterns-grouping` | Good and bad: a card combined into one element ("Bike 12, Dock 4, Battery full"), and left as three fragments |
| `patterns-sort` | Good and bad: a row read in logical order with `accessibilitySortPriority` (task, then time), and in visual order (time first) |
| `patterns-value` | Good and bad: a custom checkbox that says it's on with `accessibilityValue`, and one that only shows it |
| `patterns-hint` | Good and bad: a button whose result isn't obvious ("End Ride"), with a hint that says what it does and without one |
| `patterns-alert` | Good and bad: a custom dialog that's modal and moves VoiceOver to its title ("Delete Fern?"), and the same dialog that isn't, so VoiceOver stays on the button behind it and a walk goes on to the screen behind |

### What VoiceOver can't tell apart

The `patterns-` screens pair a good version of a pattern with a bad one. VOFocus tells
every pair apart on the Simulator, and on an iPhone and an iPad for the pairs run there
so far. Some problems don't change
what VoiceOver says or where it goes, so no VoiceOver check can find them. The
paired good and bad versions would pass the same:

- **Color contrast.** VoiceOver reads the text, not its color.
- **Color as the only signal,** such as a red border on a field with an error. VoiceOver
  hears it only if the label or value says so.
- **Touch target size.** VoiceOver activates an element wherever it is, however small.
  `ui_tree` gives each element's frame in points, so an agent can compare it with
  Apple's 44 × 44 point minimum, but VoiceOver itself doesn't care.
- **Text cut off on screen,** and text that doesn't grow with Dynamic Type. VoiceOver
  reads the whole label even when the screen shows "Delete wat…".
- **A visible name that differs from the label,** such as a button that shows "Go" but
  is labeled "Submit order". VoiceOver reads the label, but someone using Voice
  Control says what they see. `screenshot` shows the visible text beside `ui_tree`'s
  labels.
- **Motion,** and whether the app respects Reduce Motion.
- **Text inside images,** unless the image has a label.

For these, use Apple's
[`performAccessibilityAudit`](https://developer.apple.com/documentation/xcuiautomation/xcuiapplication/performaccessibilityaudit(for:_:))
or check by eye.

## Checking a new iOS version

`scripts/spike.sh` checks `XCUIVoiceOverService` on its own, on a Simulator (`SIM_NAME`)
or with `--device <UDID>`. It prints each utterance with a `VOSPIKE` prefix and logs to
`build/spike.log`. Scripts use the Xcode `xcode-select` points to, or `DEVELOPER_DIR`.

## Dependencies

Nothing from VOFocus goes into the app under test. The runner is a separate UI-test
bundle that uses only Apple frameworks (XCTest, UIKit, Network and Synchronization, plus
AVFoundation, ReplayKit and MediaPlayer on a device), as does the broadcast extension (ReplayKit and
AVFoundation). The Mac tools in `Host/` use one dependency,
[Yams](https://github.com/jpsim/Yams) (MIT), for parsing scenarios.

## Versions and support

VOFocus follows [semantic versioning](https://semver.org). These are its interfaces:

- the MCP tools: their names, parameters and result fields ([MCP-TOOLS.md](docs/MCP-TOOLS.md)
  says which parts are stable);
- the `vofocus` commands and flags, and its exit codes;
- the scenario format (scenario files can name their [format version](scenarios/README.md));
- the runner's [HTTP API](docs/RUNNER-API.md);
- the `VOFOCUS_*` settings.

A minor or patch release only adds to them: a change or removal is announced as
deprecated in a minor release first and happens in the next major release. The wording of messages
and notes, log output, the build folder's layout and the demo app aren't interfaces and
can change in any release.

Each release is tested on the Simulator and at least one device, with the iOS and Xcode
versions in [Requirements](#requirements). On iPhone Duo, VOFocus works folded, on the
outer display; open, on the inner display, an iOS bug keeps taps from moving VoiceOver's
focus, so checks that go to an element fail
([details](docs/VOICEOVER-AUTOMATION.md#iphone-duo)). Support for a new major iOS or
Xcode version comes in a minor release; dropping an old one is announced in the release
notes of the release before.

## Contributing

Contributions are welcome. [CONTRIBUTING.md](CONTRIBUTING.md) says how to build and
test, the rules for changes, and how to sign off commits (DCO).

## License

Apache License 2.0. See [LICENSE](LICENSE) and [NOTICE](NOTICE).
