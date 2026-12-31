# Security model

What VOFocus runs, what it can reach, what it records, and the permissions it needs.
It's written for a security review before using VOFocus in a company. To report a
vulnerability, see [SECURITY.md](../SECURITY.md).

## In short

- Everything runs on the developer's Mac and their own Simulator or device. VOFocus
  sends nothing anywhere else: no telemetry, no analytics, no update checks, no
  cloud services. The network traffic it causes is Apple's and the build's own:
  - **Xcode signing:** building for a device lets Xcode reach Apple's developer
    services (`-allowProvisioningUpdates`) to create or refresh signing profiles.
  - **Swift Package Manager:** the first build fetches Yams from GitHub.
  - **Speech model:** the first transcription downloads Apple's speech model.
- The only network listener is the runner, on port 8740. On the Simulator it listens
  on the Mac's loopback address only. On a device it listens only on the CoreDevice
  tunnel address, the encrypted link Xcode keeps with a paired device. Every request
  also needs a random per-run token.
- Building needs one third-party library, [Yams](https://github.com/jpsim/Yams) (YAML
  parsing), pinned to one commit.
- Screenshots are opt-in for the MCP server (`VOFOCUS_SCREENSHOTS=1`). VOFocus doesn't
  save them; they go to the agent, like the rest of a tool's response. Separately, the
  runner looks at the screen to find VoiceOver's cursor when several elements read the
  same way; that picture never leaves the runner's memory.
- Reporting what VoiceOver actually said out loud, transcribed from its audio, is
  opt-in. The audio comes from a screen recording's sound track (`--video-sound`, or
  `record_stop` with `VOFOCUS_RECORDING=1`). Recordings stay on the Mac and are
  transcribed on the Mac. 1.0 removed the audio-only recording (`--audio`,
  `audio_start`, `audio_report`) and, with it, the camera permission and recording a
  device's audio over USB.
- Screen recording is opt-in: `VOFOCUS_RECORDING=1` for the MCP server, `--video` for
  `vofocus run`. Screen recordings stay on the Mac until you delete them (or a CI job
  uploads them); the agent gets their paths. `--video` records no sound unless
  `--video-sound`.
- On a device, screen recording goes through VOFocus's broadcast extension, which is in
  the runner app only while recording is on. To start it, the runner presses **Start
  Sharing** on iOS's screen sharing sheet, and iOS shows its recording indicator until
  it stops. The video goes to the Mac only through `devicectl` and is then deleted on
  the device.

## Parts

| Part | Runs on | What it is |
| --- | --- | --- |
| Runner (`Runner/`) | The Simulator or device | An XCUITest app that serves HTTP and turns requests into XCUI and VoiceOver calls |
| Broadcast extension (`Broadcast/`) | A device, inside the runner app, only while recording is on | A ReplayKit broadcast upload extension that writes the screen and the sound apps play to a video in its own storage. It has no network code |
| `vofocus` CLI (`Host/`) | The Mac | Runs YAML scenarios against the runner |
| `vofocus-mcp` (`Host/`) | The Mac | An MCP server for coding agents, over standard input and output only (it opens no port) |
| Scripts (`scripts/`) | The Mac | Build and start the runner with `xcodebuild`; build the demo app for `vofocus demo` |
| Demo app (`DemoApp/`, `scenarios/demo/`) | The Simulator or device, only with `vofocus demo` | A sample app with one screen per behavior, and the scenarios that check it. It has no network code |

There's a diagram in [ARCHITECTURE.md](ARCHITECTURE.md).

## The runner's HTTP server

The runner is the one part that accepts connections, so it carries most of the
security design.

- **Who can connect.**
  - **On the Simulator:** it binds to `127.0.0.1`. The Simulator shares the Mac's
    network, so without this the runner would be reachable from the local network.
  - **On a device:** it binds to the device's CoreDevice tunnel address
    (`devicectl device info details` → `tunnelIPAddress`), which `scripts/runner.sh`
    passes to it. Other devices on the same Wi-Fi can't connect.
  - **Started by hand on a device:** if someone runs `xcodebuild test` on the runner
    directly, without `scripts/runner.sh`, and doesn't set `VOFOCUS_LISTEN_ADDRESS`, it
    listens on every network interface. It prints a warning
    (`no VOFOCUS_LISTEN_ADDRESS set; listening on every network interface`), and only
    the token protects it. On the Simulator it always binds to `127.0.0.1`.
- **Authentication.**
  - **The token:** every request needs `Authorization: Bearer <token>`. Requests
    without it get `401` and never reach XCUI.
  - **Each run makes a new token:** `scripts/runner.sh` makes it with
    `openssl rand -hex 32` (256 bits) and saves it in `runner-<port>.token`
    (`runner-<port>-<device>.token` for a device) in the build folder with mode
    `0600`. Setting `VOFOCUS_TOKEN` chooses one instead.
  - **Delivery to the runner:** the token goes in through the test process
    environment.
  - **Never logged:** a token from `runner.sh` isn't printed or written to any log.
  - **Started by hand without a token:** a runner started without `VOFOCUS_TOKEN`
    makes its own from two random UUIDs and prints it in its output, so anyone who can
    read that output, or a log of it, has the token.
  - **Comparison:** it's compared in constant time.
- **Transport.**
  - **Plain HTTP:** the server speaks it, but only inside the loopback interface or
    the CoreDevice tunnel.
  - **Encryption:** the tunnel is encrypted by Apple's CoreDevice, whether it runs over
    the cable or Wi-Fi. VOFocus only ever connects to the tunnel address.
- **Limits.**
  - **Request size:** at most 1 MB per request.
  - **Order:** requests are handled one at a time on the main thread.
- **What a client can do:** with the token, it can do what a UI test can.
  - Install apps from the Mac, launch installed apps by bundle ID, and close them
    (`VOFOCUS_APPS` limits which, for the MCP server).
  - Tap, type, swipe and read the accessibility tree of the app under test.
  - Turn VoiceOver on and off. When the runner stops it turns VoiceOver off, unless
    VoiceOver was on before the runner started (someone who uses it keeps it). If the
    runner stops unexpectedly (the system ends the test), nothing turns VoiceOver off:
    VOFocus says so, and the runner it starts next is told whether VoiceOver was on
    before the first one, so stopping that runner turns it off
    ([RUNNER-API.md](RUNNER-API.md#when-the-runner-stops-unexpectedly)).
  - Look at the screen to find VoiceOver's cursor, when several elements read the same
    way: during a walk, and when activating without an element. The picture stays in
    the runner's memory and is never saved, logged or sent
    ([VOICEOVER-AUTOMATION.md](VOICEOVER-AUTOMATION.md#which-element-voiceover-is-on)).
  - Take a screenshot of the Simulator or device screen (`GET /screenshot`), as any UI
    test can. The runner answers this for any client with the token; the MCP server
    only offers its `screenshot` tool with `VOFOCUS_SCREENSHOTS=1`.
  - Turn VoiceOver's **Caption Panel** on or off by driving the Settings app. The MCP
    server does this only with screenshots or screen recording on, and `vofocus run`
    only with `--video`, so a picture shows what VoiceOver is saying. Each turns the
    panel on only if it was off (the MCP server at `runner_start`, `vofocus run` before
    the first scenario), and turns it back off after the run, when the runner stops or
    when the MCP session ends.
  - On a device whose runner has the broadcast extension, start and stop recording the
    screen (`POST /broadcast/start`, `/broadcast/stop`). Starting opens iOS's screen
    sharing sheet with the extension chosen and presses **Start Sharing** for you, which
    is the consent step iOS asks for; the runner comes to the front for a moment, as iOS
    requires. If the extension doesn't report starting within 20 seconds, the runner
    opens the sheet and presses Start Sharing once more. If a start fails or times out
    on the Mac, the Mac asks the runner to stop anyway, so a broadcast iOS started late
    doesn't keep recording. iOS shows its recording indicator for as long as the
    broadcast runs.
    Stopping posts the Darwin notification `dev.vofocus.broadcast.stop`, which the
    extension listens for. Any app on the device can post this notification. Posting it
    can only end a recording early; it can't start, redirect or delete one. The runner
    then closes iOS's "stopped" alert. When a broadcast starts, the extension posts
    `dev.vofocus.broadcast.started`, which the runner waits for; it carries nothing,
    and a fake one only makes the runner stop waiting (a missing video is then
    reported when the Mac fetches it).
  - Read what VoiceOver says, and turn its rotor.
  - Read a device's **output volume** and press its volume buttons
    (`POST /settings/volume`). This is the full description of that behavior:
    - **Reading:** the runner reads the level from the system volume slider
      (`MPVolumeView`, off screen in its own process), before and after every press.
      It records nothing.
    - **Pressing:** one button at a time, until the level is within half a step (1/16)
      of the target. A press iOS ignores is pressed again; a press that moves the
      wrong way (an iPad held upside down swaps its buttons) switches to
      the other button.
    - **When:** the MCP server turns a device down to 25% at `runner_start` if it's
      louder, and back up when the runner stops or the MCP session ends.
      `vofocus run --device` does the same for the run. `VOFOCUS_VOLUME` sets another
      percentage, and `VOFOCUS_VOLUME=keep` turns this off.
    - **The ringer:** while nothing plays, iOS can send the buttons to the ringer. So a
      lowering asked for while VoiceOver is off waits until a request turns it on, and
      VoiceOver's first words come at the old volume; putting the volume back while
      VoiceOver is off is skipped, with a note to turn it up by hand. When a press
      reaches the ringer anyway (iOS shows its "Ringer" indicator), the runner undoes
      it with the other button, makes VoiceOver speak by moving focus forward and back
      (so focus ends where it was), and tries again; if that doesn't help, it stops
      and says why. If an undo reaches the volume and makes it louder, it takes that
      step back.
    - **Logged:** the levels go in the runner log and, as percentages, to the agent or
      the terminal.
    - **Simulator:** it does nothing.
  - Turn the device's **orientation**, and fold or open an **iPhone Duo Simulator**'s
    hinge, through XCUIDevice, when a scenario, `--orientation`/`--posture` or the
    `device_posture` tool asks. Nothing is stored; the CLI and MCP server remember the
    original and put it back when the runner stops, when the MCP session ends, and on
    Ctrl-C. A physical Duo's hinge isn't changed.
  - Change VoiceOver's **Navigation Style** (flat or grouped) by driving the Settings
    app. The setting persists, so the CLI and MCP server remember the original and
    put it back when the runner stops, when the MCP session ends, and on Ctrl-C.
  - **Errors:** a failed XCUI call comes back in the response with XCUITest's
    description, which can include element labels.
  - **Scope:** this is XCUITest's normal reach on a device in developer mode with
    UI Automation enabled. It isn't more than that.
- **Lifetime:** the runner stops on `POST /shutdown`, when the CLI finishes (unless
  `--keep-runner`), when the MCP server exits, or when the test process is stopped.
  - **Finishing:** on some devices `xcodebuild` takes minutes to close its test
    session after the runner has stopped and turned VoiceOver off. VOFocus lets it
    finish, for up to 5 minutes, then stops it. A CLI or MCP server that exits
    meanwhile waits for it first. If it's killed instead, the next VOFocus to start
    on that device finds the leftover `runner.sh` through its pid file
    (`runner-<port>[-<device>].pid`, checked to be `runner.sh`) and waits for it, or
    stops it once the limit has passed.
  - **A failed start:** when `xcodebuild` reports the test failed but doesn't exit,
    VOFocus stops it instead of waiting on it.

## Commands VOFocus runs on the Mac

- **Fixed tools:** the CLI and MCP server run only:
  - `xcrun simctl` and `xcrun devicectl` (Simulators, devices, installs, readiness
    checks),
  - `scripts/runner.sh` (with `bash`),
  - `scripts/build-demo.sh` (with `bash`; `vofocus demo` only, to build the demo app),
  - `defaults export com.apple.dt.Xcode` (`vofocus setup` only, to list the
    development teams Xcode knows),
  - `ps` (to confirm a pid file belongs to `runner.sh`).
  - For a device recording: `xcrun devicectl device copy from` to copy the video from
    the broadcast extension's storage, and `xcrun devicectl device copy to …
    --remove-existing-content` to delete it there. Both go over Apple's encrypted
    connection to a paired device, by cable or Wi-Fi.
- **In the scripts:** `xcodebuild`, `xcodegen` and `plutil` (building), `openssl rand`
  (the token), `curl` (`POST /shutdown` to the runner, on loopback or the tunnel),
  and `codesign` and `PlistBuddy` (`brand-runner.sh` and `embed-broadcast.sh`).
- **No shell:** arguments are passed as an argument list, never through a shell.
- **Scenario values:** a scenario's values (an app path to install, launch arguments,
  `${VARIABLE}` from the environment) become arguments or request fields. They're
  never run as commands.
- **No downloads:** no code is downloaded or run at run time. Network traffic at run
  time is limited to what [In short](#in-short) lists: Xcode's signing traffic when it
  builds the runner for a device, Swift Package Manager fetching Yams on the first
  build, and the first transcription downloading Apple's on-device speech model through
  Apple's own `AssetInventory` API.
- **No `sudo`:** none of the scripts use it.
- **`runner.sh`:**
  - **Token delivery:** it passes the token to the runner in the test process's
    environment (`TEST_RUNNER_VOFOCUS_TOKEN`). Processes running as the same user
    can read it there, as they can read the token file.
  - **Simulator restart:** it restarts the Simulator before each start, which
    `FRESH_SIM=0` skips.
- **`brand-runner.sh`:**
  - **What it does:** it gives the runner app its icon and name, then re-signs it with
    the certificate Xcode just signed it with.
  - **Entitlements:** it keeps the app's entitlements and adds none.
  - **If it fails:** the app stays as Xcode built it.
  - **Skipping it:** set `VOFOCUS_BRAND=0` and the app Xcode built isn't touched (it
    shows a blank icon).
- **`build-demo.sh`:** run only by `vofocus demo` (and `scripts/demo.sh` in a checkout).
  It builds the demo app with `xcodebuild` into the build folder, signed with the saved
  team on a device. `vofocus demo` then installs it on the Simulator or device (as a
  scenario's `install` does) and runs the demo scenarios. Remove the app from the
  Simulator or device like any other app; nothing else runs it.
- **`embed-broadcast.sh`:** on a device, it copies the broadcast extension into the
  runner app when recording is on (`VOFOCUS_BROADCAST=1`, set by the MCP server with
  `VOFOCUS_RECORDING=1` and by `vofocus run --video`), or takes it out otherwise, then
  re-signs the app like `brand-runner.sh`. The extension keeps Xcode's own signature and
  has no entitlements beyond the defaults.

## Data

| Data | Where | Kept |
| --- | --- | --- |
| Runner token | `build/runner-<port>[-<device>].token` (checkout) or `~/Library/Caches/vofocus` (installed), mode `0600` | Replaced each run |
| Runner log (requests: method, path, status, time; that an XCUI call failed, without its text unless `VOFOCUS_VERBOSE_LOG=1`; a device's volume when VOFocus changes it) | Same build folder | Previous run kept |
| `xcodebuild` log (build and test output, including signing errors, which can name the team) | Same build folder | Previous run kept |
| Runner pid file | Same build folder | While `runner.sh` runs |
| Xcode's builds of the runner and, with `vofocus demo`, the demo app (`DerivedData`, `DerivedData-device`) | Same build folder | Until you delete them |
| Scenario results, JUnit | Printed, or the file you name | Until you delete it |
| Recordings (WAV) and timelines (JSON) of what was heard: a screen recording's sound track as `<scenario>.wav` or `screen.wav` beside the video (`--video-sound`, `record_stop`) | Beside the video | Until you delete them |
| Screenshots (JPEG), only with `VOFOCUS_SCREENSHOTS=1` | Not saved: returned to the agent in the tool response | As long as the agent's conversation keeps them |
| Screen recordings (video with sound, `screen.mp4`) and captions of what VoiceOver said (`screen.vtt`), only with `VOFOCUS_RECORDING=1` | `<build>/recordings/<date-time>/`; the agent gets the paths | Until you delete them |
| Scenario screen recordings (`<scenario>.mp4`, without sound unless `--video-sound`) and captions (`<scenario>.vtt`), only with `vofocus run --video` | The folder you name (in CI, usually uploaded as artifacts) | Until you delete them |
| A device recording while it's made, and a status file with counts (frames, sound buffers; never what's on the screen) | The broadcast extension's own storage on the device: excluded from backups, unreadable while the device is locked | Deleted once copied to the Mac, and at the start of every recording. If the Mac disconnects during a recording, it stays until the next one or until the runner app is removed |

What is and isn't logged:

- **Runner log:** request bodies (text typed into the app, element labels) aren't
  logged, nor are XCUI failure descriptions. Those descriptions go back to the client
  in the response.
- **Scenario output and JUnit:** a scenario run prints a failed step's description and
  puts it in the JUnit report, as `xcodebuild test` does for any UI test. Scenario
  results also include what VoiceOver said, which is the app's on-screen text.
- **MCP server:** it gives agents only the first part of a failure description,
  without XCTest's description of the screen.
- **`VOFOCUS_VERBOSE_LOG=1`:** for debugging, it writes failure descriptions to the
  runner log too. They can include element labels, which on a device signed in to
  real accounts can be personal data (names, message previews).
- **In CI:** leave `VOFOCUS_VERBOSE_LOG` off wherever logs are kept or uploaded.

What the MCP server returns goes wherever the agent sends its conversation, usually
the model provider. That includes VoiceOver's speech and `ui_tree` labels (the app's
on-screen text) and, with screenshots on, pictures of the whole screen, status bar and
notifications included. On a device signed in to real accounts these can hold personal
or company data. Leave screenshots off for such devices unless that's acceptable.
Screen recordings aren't sent to the agent: it gets their paths, and the captions file
holds the same speech the tools already returned. An agent that can read files on the
Mac could open them.

## Permissions

| Permission | Needed for | Granted to |
| --- | --- | --- |
| Settings > Developer > **Enable UI Automation** (device) | Running the XCUITest runner on a device | The device |
| A development team that can sign apps (device) | Installing the runner on a device | `vofocus setup` reads the teams' IDs, names and types from Xcode's preferences, and saves the chosen team ID to `~/.config/vofocus/signing.xcconfig` |
| **System audio recording** (macOS) | A screen recording's sound (`record_start`, or `--video-sound`) on the Simulator: recording VoiceOver's two Simulator processes, never the microphone | The app that runs VOFocus (such as Terminal) |
| **Screen sharing** (iOS) | Screen recording on a device: iOS's sheet asks before a broadcast starts, and the runner presses Start Sharing | Each recording, on the device |

The runner app's Info.plist comes from Xcode's XCTRunner template, which every UI test
runner uses. It lists about 50 privacy usage descriptions ("Access is necessary for
automated testing.") and `NSAllowsArbitraryLoads`. They let any UI test reach those
features if a test asks; VOFocus's runner doesn't ask for any of them.

- **Microphone:** not needed and not requested, on the Mac or the device.
- **macOS permissions:** without a screen recording's sound, VOFocus needs no macOS
  permission. Recording the Simulator's screen uses `simctl io recordVideo`
  and needs no macOS permission; macOS's Screen Recording permission isn't used. On a
  Simulator with two screens (iPhone Duo), VOFocus first takes a screenshot of each
  with `simctl io screenshot`, into a temporary file deleted at once, to record the
  one in use.
- **What a screen recording holds:** like a screenshot, everything on the screen,
  notifications included, not only the app under test. On a device it also holds the
  sound every app plays, VoiceOver included, whatever the device's volume. It never
  holds the microphone: the extension has no microphone usage description, so iOS
  can't let it record from one.
- **Do Not Disturb:** before a recording on a device, VOFocus asks you to
  turn it on. The CLI prints the request; the MCP server puts it in the tool's reply
  and tells the agent to pass it on to you.

See [AUDIO.md](AUDIO.md#privacy) for audio, and
[ARCHITECTURE.md](ARCHITECTURE.md#recording-video-and-what-was-heard) for how a device
screen recording travels from the device to the Mac.

## Supply chain

- **Dependencies:** Yams 6.2.2, pinned by commit in `Host/Package.resolved`. There
  are no other third-party packages; the JSON-RPC (MCP) layer and the option parsing
  are written in this repository.
- **Build tools:** Xcode 27 and XcodeGen, which generates the Xcode project.
- **Install:** on Apple Silicon Macs with macOS 27 or later, the Homebrew formula
  installs a bottle: `vofocus`, `vofocus-mcp` and the runner's sources, prebuilt from
  the tagged source by this repository's Bottle workflow on a GitHub-hosted runner and
  downloaded from the release on GitHub. Homebrew checks the download against the
  SHA-256 in the formula. The binaries have only the ad-hoc signature every Apple
  Silicon build gets, no Developer ID signature or notarization. The runner is still
  built from source with Xcode on the Mac, on first use. Elsewhere, or with
  `brew install --build-from-source`, the formula builds from the tagged source
  archive, also checked by SHA-256. See
  [RELEASING.md](RELEASING.md#bottles).
- **CI:** the workflows' actions are pinned to commit SHAs and checkout doesn't keep
  the token. The token can only read the repository, except in the Bottle workflow,
  which runs when a release is published and can write to the repository's contents
  because uploading a file to a release needs that; only `gh release upload` gets it.
  Dependabot proposes updates. Every
  push and pull request runs `scripts/check-private-ids.sh`, which fails on a real
  device UDID in the repository (on a Mac it also checks the names and UDIDs of the
  devices that Mac knows).

## Using it at a company

The smallest setup to start with:

- **Simulator only:** no device signing, no device permissions, and the runner on
  loopback only.
- **Sound off:** it's opt-in (`--video-sound`, or a recording through the MCP server).
  Only a Simulator recording's sound needs a macOS privacy permission (system audio
  recording); without it, VOFocus needs none.
- **Screen recording off:** leave `VOFOCUS_RECORDING` unset, and the MCP server offers
  no recording tools and puts no broadcast extension on a device. A device management
  profile that forbids screen recording also stops device recordings: VOFocus then
  reports that the recording didn't start.
- **Screenshots off:** leave `VOFOCUS_SCREENSHOTS` unset, and the MCP server offers no
  screenshot tool and doesn't change the Caption Panel.
- **Your apps only:** set `VOFOCUS_APPS` to the bundle IDs of the apps under test.
- **Volume left alone (optional):** `VOFOCUS_VOLUME=keep` stops VOFocus from pressing a
  device's volume buttons. By default it only turns a device down while testing.
- **CLI or MCP server, built from source:** a reviewed commit, or installed with
  Homebrew from a tagged release with `brew install --build-from-source`, which builds
  on your Mac instead of using the prebuilt bottle.

Things to know:

- **Agent control:** an agent with the MCP server can drive the Simulator or device
  like a UI test can. Give agents the same trust you'd give a UI test suite.
- **Which device:** with `runner_start`'s `device`, an agent can choose any iPhone or
  iPad this Mac knows that is paired, in Developer Mode and unlocked, including
  someone's own device if it was ever set up for development, and the runner is signed
  with the saved team to install there. To limit that, register the server with
  `VOFOCUS_DEVICES` (names or UDIDs, comma-separated). `VOFOCUS_DEVICES=simulator`
  allows no device. A device set with `VOFOCUS_DEVICE` is always allowed. An agent
  with a shell can still run `vofocus run --device`, so this is for setups that limit
  agents through MCP tools.
- **Which apps:** an agent can launch, install and close any app by default, including
  Mail, Messages or Settings on a real device. To limit that, register the server with
  `VOFOCUS_APPS` (bundle IDs, comma-separated; `com.example.*` allows a prefix).
  `app_launch`, `app_install` (checked against the app's Info.plist) and
  `app_terminate` then refuse other apps. It limits what the agent starts, not what the
  app under test opens itself (a link that opens Safari, for example). VOFocus's own
  trips to Settings, to change the Navigation Style or Caption Panel, aren't affected.
  Like `VOFOCUS_DEVICES`, it applies to the MCP server; an agent with a shell can still
  run the CLI.
- **What the agent sees:** device names and UDIDs (the `devices` tool), errors from
  `xcodebuild`'s log while the runner starts, and, if it runs `vofocus setup` itself
  (not in a terminal), the IDs and names of the development teams in Xcode, which can
  include an employer's.
- **CI output and artifacts:** they can include VoiceOver's speech (the app's
  on-screen text), failed steps' XCUI descriptions (which can list the screen's
  labels) and, with screen recording on, recordings. Treat them like
  screenshots of the app.
