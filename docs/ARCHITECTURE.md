# How VOFocus works

An agent or CI job on your Mac asks for a VoiceOver gesture. A test runner on the device
or Simulator performs it with real VoiceOver and replies with what VoiceOver said.

Three diagrams cover it: the parts and how a command travels ([below](#the-parts)), a
session from start to stop ([Session](#a-session-from-start-to-stop)), and recording
video and what VoiceOver said ([Recording](#recording-video-and-what-was-heard)). In
each, blue is the Mac, green is the device or Simulator, and purple is recording and
sound.

## The parts

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="architecture-dark.svg">
  <img src="architecture-light.svg" width="960" alt="On your Mac, an AI agent talks to the vofocus-mcp server and you or CI use the vofocus CLI; both use VOFocusKit. Its RunnerManager starts the runner once through xcodebuild test, and its RunnerClient sends HTTP commands with a token, such as POST /vo/next, over loopback to a Simulator or over the CoreDevice tunnel to a device (USB or Wi-Fi). VOFocusRunner on the device or Simulator drives the real VoiceOver with XCUIVoiceOverService and synthesized swipes, and replies with what VoiceOver said, such as Save Button. VoiceOver reads your unchanged app. Optionally, VOFocusAudio records video with sound, never a microphone, through the VOFocusBroadcast extension inside the runner on a device, and transcribes what VoiceOver said, lined up with each step.">
</picture>

The heavy outline around Save is VoiceOver's focus. The dashed line happens once, when a
session starts. Every command after that is one HTTP request and its reply: to
`localhost:8740` on a Simulator, or over the CoreDevice tunnel (the encrypted link to a
paired device, over the cable or Wi-Fi) on a device. The runner listens on that address
only (`127.0.0.1` on a Simulator), and each request carries a token that
`scripts/runner.sh` makes when the runner starts. See
[SECURITY-MODEL.md](SECURITY-MODEL.md).

### Two servers, two jobs

Both parts listen for requests, but they serve different callers.

| | `vofocus-mcp` | `VOFocusRunner` |
|---|---|---|
| Runs on | your Mac | the device or Simulator |
| Listens to | the agent, over stdin/stdout (JSON-RPC) | HTTP on port 8740, with a per-session token |
| Started by | the MCP client, from its config | `scripts/runner.sh`, with `xcodebuild` (the first build takes a few minutes; later starts rebuild only what changed) |
| Job | turns tool calls into HTTP requests, and replies into text | runs each command with XCUITest and real VoiceOver |
| Touches VoiceOver | never | on every command |

What each MCP tool takes and returns is in [MCP-TOOLS.md](MCP-TOOLS.md).

The CLI takes the MCP server's place when there's no agent. It reads YAML scenarios,
sends the same commands through the same `VOFocusKit`, and compares what VoiceOver said
with what each scenario expects. Nobody needs to watch it, so it runs unattended in CI.

### Why a runner

XCUITest code, including `XCUIVoiceOverService`, only runs inside a UI-test process on
the device or Simulator, and Apple offers no way to call it from outside. Normally that
means writing and compiling a test for every check.

VOFocus has a single generic test instead: it starts, opens a small HTTP server and
loops, waiting for a command, running it and replying. Agents and scenarios then send
commands at runtime, with nothing to recompile, and the app under test needs no test
code or SDK. The runner finds it by bundle ID.

### One command, start to finish

An agent asks to swipe right once:

1. **Agent → vofocus-mcp:** the agent calls `vo_move` with `{"direction": "next"}`.
2. **vofocus-mcp → runner:** `RunnerClient` sends `POST /vo/next` to the runner.
3. **Runner → VoiceOver:** the runner calls `XCUIVoiceOverService.moveForward()`, the
   same as a one-finger swipe right, performed by the real VoiceOver.
4. **VoiceOver → your app:** VoiceOver moves to the next element in the app's
   accessibility tree and speaks it, as it would for a person.
5. **Runner:** the runner reads what VoiceOver said from `currentSpeech` and replies
   `{"utterance": "Save Button"}`.
6. **vofocus-mcp → agent:** the agent gets "Save Button" back and decides what to do
   next.

Because this is real VoiceOver, it follows focus the app moves itself (`.screenChanged`,
`.layoutChanged`, `@AccessibilityFocusState`) and speaks announcements. The Accessibility
Inspector only walks the accessibility tree, so it can't show either.

## A session from start to stop

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="session-dark.svg">
  <img src="session-light.svg" width="960" alt="Five stages, left to right, each split between the Mac (top) and the iPhone, iPad or Simulator (bottom). 1, Start: runner_start or vofocus run checks the device against VOFOCUS_DEVICES (MCP server), and scripts/runner.sh builds the runner, brands it, adds the broadcast extension only when recording is on, and writes a new token; xcodebuild test starts the runner, which listens on port 8740 at 127.0.0.1 on a Simulator or at the CoreDevice tunnel address on a device. 2, Settings: the Mac remembers each setting it changes; on a device the volume goes down to 25% once VoiceOver is on, checked after every press, the Caption Panel goes on with screenshots or recording, and the Navigation Style changes only when asked. 3, Warm-up, vofocus run only: on a runner it started, it launches the first scenario&#x27;s app and moves VoiceOver until two tries in a row get speech, for up to 6 minutes. 4, Commands: each tool call or scenario step is one HTTP request with the token; launching an app turns VoiceOver on, and the runner replies with what VoiceOver said. 5, Stop: runner_stop, the end of a run or the end of the MCP session puts the settings back and sends POST /shutdown; the runner turns the rotor back, turns VoiceOver off unless it was on before, and exits.">
</picture>

A session goes through five stages:

1. **Start:** `runner_start` (the MCP server) or `vofocus run` (the CLI) starts the
   runner. The MCP server first checks the device against `VOFOCUS_DEVICES`. Then
   `scripts/runner.sh` builds the runner, adds the broadcast extension only when
   recording is on, writes a new token and starts the runner with `xcodebuild test`.
2. **Settings:** the Mac changes a few settings and remembers each one, to put it back
   at the end. On a device it turns the volume down once VoiceOver is on, checking the
   level after every press. The Caption Panel goes on with screenshots or
   recording, and the Navigation Style changes only when asked.
3. **Warm-up:** before the first scenario, `vofocus run` waits until VoiceOver speaks
   on a runner it started, so a cold start doesn't fail the first scenario.
4. **Commands:** every tool call or scenario step is one HTTP request with the token.
   Launching an app turns VoiceOver on.
5. **Stop:** the Mac puts the settings back and sends `POST /shutdown`. The runner turns
   the rotor back, turns VoiceOver off unless it was on before, and exits.

`VOFOCUS_APPS` and `VOFOCUS_DEVICES` limit what an agent can reach; the CLI runs only
the scenarios you give it, so it checks neither.

## Recording video and what was heard

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="recording-dark.svg">
  <img src="recording-light.svg" width="960" alt="Four things ask for a recording on the Mac: the MCP tools record_start and record_stop (with VOFOCUS_RECORDING=1), vofocus run --video (sound with --video-sound), the screenshot tool (with VOFOCUS_SCREENSHOTS=1, a JPEG of the screen from the runner), and the separate audio tools audio_start and audio_report (or run --audio), which record sound only. On a Simulator, the Mac records: simctl io recordVideo takes the picture and VOFocus&#x27;s VoiceOver recorder, a process tap, takes VoiceOver&#x27;s speech and sounds, never the microphone; they&#x27;re put together into one MP4 when the recording stops. On a device, the runner records: POST /broadcast/start presses Start Sharing on iOS&#x27;s sheet, and the VOFocusBroadcast extension inside the runner app writes the screen and the sound apps play to an MP4 in its own storage, never the microphone. POST /broadcast/stop posts a Darwin notification that ends it. The Mac copies the video with devicectl over the cable or Wi-Fi, deletes it on the device, and trims it to the steps. Both paths give one MP4 with WebVTT captions of what VoiceOver said at each step; the Caption Panel shows the same text in the picture. With sound, the Mac transcribes the sound track with SpeechAnalyzer and matches it against VoiceOver&#x27;s sound files, lined up with each step, in report.json (MCP) or &lt;scenario&gt;.json (run). Nothing is sent anywhere. A device broadcast carries VoiceOver&#x27;s speech but not its sound effects; the audio tools record those, from a device&#x27;s USB audio or the Simulator&#x27;s process tap.">
</picture>

This section is the reference for how a recording travels; other docs link here.
There are two ways to capture the screen:

- **On a Simulator, the Mac records.** `simctl io recordVideo` takes the picture and a
  process tap takes VoiceOver's speech and sounds, never the microphone. VOFocus puts
  them together into one MP4 when the recording stops.
- **On a device, the runner records.** `scripts/embed-broadcast.sh` puts the
  `VOFocusBroadcast` extension in the runner app only while recording is on.
  `POST /broadcast/start` presses Start Sharing on iOS's screen sharing sheet, and iOS
  shows its recording indicator until the recording stops. The extension writes the
  screen and the sound apps play (never the microphone) to an MP4 in its own storage.
  `POST /broadcast/stop` posts a Darwin notification that ends it. The Mac copies the
  video with `devicectl`, over the cable or Wi-Fi, deletes it on the device and trims
  it to the steps.

Both end in one MP4 with WebVTT captions of what VoiceOver said at each step; the
Caption Panel shows the same text in the picture. With sound, the Mac transcribes the
sound track and matches VoiceOver's sound files, lined up with each step, in
`report.json` (MCP) or `<scenario>.json` (CLI). Nothing is sent anywhere. A device's
screen recording has VoiceOver's speech but may not have all its sound effects. An
audio recording (`audio_start` and `audio_report`, or `run --audio`) records sound
only, from the device's audio over USB or from the Simulator; it's deprecated and goes
away in 1.0 ([AUDIO.md](AUDIO.md)).

Recording is off unless you turn it on, since a picture holds whatever is on the
screen. See [Screenshots and screen recordings](../README.md#screenshots-and-screen-recordings) in the README,
[AUDIO.md](AUDIO.md) for how the sound is analyzed, and
[SECURITY-MODEL.md](SECURITY-MODEL.md) for what's stored where.

## Where the code lives

| Path | What it is |
|---|---|
| `Runner/` | `VOFocusRunner`: the UI test, its HTTP server and the command handlers |
| `Broadcast/` | `VOFocusBroadcast`: the screen recording extension, put inside the runner app only while recording is on |
| `Host/Sources/VOFocusKit/` | `RunnerManager` and `RunnerClient`, shared by the CLI and the MCP server, plus device checks, the app allow list and the volume setting |
| `Host/Sources/VOFocusScenarios/` | YAML scenario parsing, running and recording |
| `Host/Sources/VOFocusAudio/` | screen recordings, and recording, transcribing and lining up VoiceOver's sound |
| `Host/Sources/vofocus/` | the CLI |
| `Host/Sources/vofocus-mcp/` | the MCP server (hand-written JSON-RPC over stdio) |
| `scripts/runner.sh` | builds and starts the runner on a Simulator or device |
| `scripts/embed-broadcast.sh` | puts the broadcast extension into the runner app, or takes it out, and re-signs it |
| `scripts/build-demo.sh` | builds the demo app (`DemoApp/`) for `vofocus demo` and `scripts/demo.sh` |
| `scripts/install.sh` | installs the CLI, the MCP server, the runner's sources, and the demo app's sources and scenarios (Homebrew runs it) |
| `scripts/mcp_smoke.py` | checks the whole flow end to end through the MCP server |
| `scripts/architecture-diagram.py` | draws the diagrams on this page, from `scripts/diagrams/` |

## Limits

- **Custom actions** from the Actions rotor, and an element's own VoiceOver activation
  (`accessibilityActivate()`), can't be triggered: Apple's API has no way to, and a
  synthesized double tap doesn't reach VoiceOver. VOFocus can check that VoiceOver
  says "Actions available" and list the actions with VoiceOver's swipe down.
- **Speech as text.** The runner reads VoiceOver's speech as text, and only the last
  thing VoiceOver queued; on a device it can stop at 64 characters. Recording with sound
  hears everything VoiceOver said. VoiceOver's sounds, such as the boundary "bonk", are
  in Simulator recordings and the audio tools, but not in a device's screen recording.
- **macOS only.** The runner needs Xcode, so CI needs macOS runners.

## Terms

- **Runner:** `VOFocusRunner`, a single long-running UI test on the Simulator or device
  that serves HTTP and performs each command with real VoiceOver.
- **CoreDevice tunnel:** the encrypted network link Xcode keeps between the Mac and a
  paired device, over the cable or Wi-Fi; the runner listens only on its address.
- **Caption Panel:** a VoiceOver setting (Settings > Accessibility > VoiceOver) that
  shows what VoiceOver says along the bottom of the screen.
- **Rotor:** VoiceOver's dial for choosing what a swipe up or down moves by, such as
  headings or containers.
- **Broadcast extension:** `VOFocusBroadcast`, a ReplayKit extension inside the runner
  app that records a device's screen and sound while recording is on.
- **Process tap:** a Core Audio feature that receives only the audio specific Mac
  processes play; VOFocus uses it for VoiceOver's audio on the Simulator.
- **Scenario:** a YAML file that names an app and lists steps (VoiceOver moves and
  gestures, each with the speech it expects) for `vofocus run` to run and check.

For the details of how VoiceOver behaves under automation, see
[VOICEOVER-AUTOMATION.md](VOICEOVER-AUTOMATION.md).
