# The runner's HTTP API

The CLI and the MCP server drive the runner for you. This page is for calling it
directly, with `scripts/runner.sh` and `curl`. The [README](../README.md) covers normal
use, and [ARCHITECTURE.md](ARCHITECTURE.md) shows how the parts fit.

## Start the runner

The runner is a single long-running UI test. It serves HTTP on port 8740 and drives any
installed app by bundle ID, so apps need no test code.

```sh
scripts/runner.sh                    # restarts the Simulator, builds, serves until POST /shutdown
scripts/runner.sh --device <UDID>    # on a connected device; prints the address to use
```

On a Simulator it's at `localhost:8740`. On a device, it's at the CoreDevice tunnel
address (the encrypted link to a paired device, over the cable or Wi-Fi):
`http://[<tunnelIPAddress>]:8740`, from `xcrun devicectl device info details --device <UDID>`.

`POST /shutdown` ends the test, turning VoiceOver off unless it was on before the runner
started. `VOFOCUS_VOICEOVER_AT_START=0` or `1` tells the runner whether VoiceOver was on
before, instead of checking: VOFocus sets it when it starts a runner again after one
stopped unexpectedly, since VoiceOver may still be on from the runner that stopped.

### When the runner stops unexpectedly

Something other than `/shutdown` can end the test. On the Simulator, the system
sometimes stops its test daemon (`testmanagerd`), which ends the runner (seen twice, an
hour apart, on one Mac). Requests then fail to connect, and VoiceOver
may still be on. VOFocus notices a runner it started that exits without saying it
stopped:

- the MCP tools and `runner_status` say "stopped unexpectedly", with the last error in
  xcodebuild's log; `runner_start` starts it again, and the app needs launching again;
- `vofocus run` starts it again once per run and runs the interrupted scenario again
  from the start.

After each build, `scripts/brand-runner.sh` names the runner app "VOFocus Runner", gives
it an icon and re-signs it; set `VOFOCUS_BRAND=0` to skip this. On a device,
`scripts/embed-broadcast.sh` puts the broadcast extension (a ReplayKit extension that
records the screen) in the runner app when recording is on (`VOFOCUS_BROADCAST=1`), and
takes it out otherwise.

The runner's bundle IDs start with `VOFOCUS_BUNDLE_PREFIX` (`dev.vofocus` in
`Config/Project.xcconfig`). Bundle IDs are unique across Apple's developer teams, so
for a device `vofocus setup` saves `dev.vofocus.<team ID>` with the team it picks
(`--bundle-prefix` chooses another). In a checkout, `Config/Local.xcconfig` (ignored by
git; see `Config/Local.xcconfig.example`) can set it too.

## Tokens

The runner listens only on `127.0.0.1` (Simulator) or the CoreDevice tunnel (device),
and only answers requests that carry its token. `runner.sh` makes a new token on every
start and saves it as `runner-<port>.token` (`runner-<port>-<device>.token` for a device)
in the build folder, readable only by you. If another runner already answers on the
port, the CLI and the MCP server say so instead of starting a second one. See
[SECURITY-MODEL.md](SECURITY-MODEL.md).

The CLI and the MCP server read the token for you. With `curl`:

```sh
AUTH="Authorization: Bearer $(cat build/runner-8740.token)"
curl -H "$AUTH" -X POST localhost:8740/session -d '{"bundleId":"com.example.App","arguments":["-VOScenario","uikit-banner"]}'
curl -H "$AUTH" -X POST localhost:8740/vo/focus -d '{"element":{"identifier":"save"}}'
curl -H "$AUTH" -X POST localhost:8740/vo/activate
curl -H "$AUTH" 'localhost:8740/vo/current?contains=Saved%20successfully&timeout=3'
```

## Endpoints

| Endpoint | What it does |
|---|---|
| `GET /status` | Runner health, current app, whether VoiceOver is on |
| `POST /session` | Launch or relaunch an app: `bundleId`, `arguments`, `environment`, `voiceOver` (default true). If VoiceOver doesn't announce the app, the session still starts and `note` says the landing is unknown |
| `POST /app/terminate` | Close an app: `{"bundleId":…}`. `wasRunning` says whether it was open |
| `POST /vo/next`, `/vo/previous`, `/vo/in`, `/vo/out` | Move VoiceOver, like a swipe; returns the speech |
| `POST /vo/walk` | The whole focus order: `{"from":"start"\|"current","direction":"next"\|"previous","max":50,"until":…}`; `until` stops at the first stop whose speech contains it, and raises the default `max` to 150 |
| `GET /vo/current` | VoiceOver's last speech; `?contains=…&timeout=…` waits for it, e.g. after programmatic focus |
| `POST /vo/focus` | Move VoiceOver to an element (a single tap with VoiceOver on) |
| `POST /vo/activate` | Activate the focused element (VoiceOver double tap), or `{"element":…}` |
| `POST /vo/rotor` | `{"item":"Containers"}`: turns the rotor until VoiceOver says that setting. With `"list":true` it also returns `items`, every element the setting moves between, in order |
| `GET`, `POST /settings/posture` | Reads the orientation and iPhone Duo hinge, or changes them: `{"orientation":"portrait"\|"portraitUpsideDown"\|"landscapeLeft"\|"landscapeRight","hinge":"folded"\|"open"}`, either or both. Returns `orientation`, `hinge` (`folded`, `open` or `partlyOpen`; absent without a hinge) and their `previous…` values. The hinge changes only on the Simulator; on a device, a different hinge fails with `badRequest` |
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

## Elements

Elements are found with
`{"identifier": …, "label": …, "labelContains": …, "type": "button", "index": 0, "timeout": 3}`.
An identifier, a label, `labelContains` or a type is enough; give more to narrow the
match. `label` is the exact label, and `labelContains` is part of it, ignoring case. If
`labelContains` matches several elements and there's no `index`, the request fails and
lists them. `index` picks among several matches (default 0), and `timeout` is how many
seconds to wait for the element to exist (default 3).

## Errors

Errors come back as `{"error": {"code", "message"}}`, with an HTTP status of 400
(`badRequest`), 401 (`unauthorized`), 404 (`notFound`), 500 (`xcuiFailure`, `internal`, `encodingFailed`)
or 409 (the rest). The MCP tools pass them on ([MCP-TOOLS.md](MCP-TOOLS.md#errors)). The
`code` is stable; the message isn't.

| Code | Meaning |
|---|---|
| `badRequest` | The request is malformed, or asks for something that can't work, such as activating a list |
| `unauthorized` | The token is missing or wrong |
| `notFound` | No such endpoint |
| `noSession` | No app is launched: `POST /session` first |
| `elementNotFound` | No element matches; the message lists elements with labels like it |
| `ambiguous` | `labelContains` matches several elements; the message lists them |
| `notHittable` | The element is off screen or covered, so it can't be tapped |
| `notReachable` | VoiceOver never reached the element by swiping |
| `focusUnresolved` | VoiceOver's last speech doesn't match an element, so there's no element to activate |
| `noKeyboardFocus` | Nothing has keyboard focus to type into |
| `speechTimeout` | VoiceOver never said the text `contains` waited for |
| `rotor` | The rotor has no such setting, or didn't answer |
| `settings` | The Settings app didn't show or take a setting |
| `navigationStyle` | The move needs the grouped Navigation Style (`/vo/in`, `/vo/out`) |
| `appNotRunning` | The app wasn't in front after launching; it may have crashed |
| `launchFailed` | XCUI couldn't launch the app |
| `xcuiFailure` | XCUI recorded a failure during the request, so its result can't be trusted |
| `voiceOverFailedToStart`, `voiceOverFailedToStop`, `voiceOverNotRunning`, `noSpeech`, `voiceOverError` | VoiceOver itself failed, as `XCUIVoiceOverService` reported |
| `internal`, `encodingFailed` | Anything else |

For how VoiceOver behaves when driven this way, see
[VOICEOVER-AUTOMATION.md](VOICEOVER-AUTOMATION.md).
