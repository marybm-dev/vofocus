# The MCP tools

What each tool of the `vofocus-mcp` server takes and returns. The
[README](../README.md#use-it-from-an-agent-mcp) covers setup and when to use which tool;
each tool's description, which the agent reads, covers how VoiceOver behaves around it.
Most tools pass a request to the runner, so a result's fields are the runner's reply.
[RUNNER-API.md](RUNNER-API.md) covers the runner itself, and
[VOICEOVER-AUTOMATION.md](VOICEOVER-AUTOMATION.md) why VoiceOver answers the way it does.

## How results come back

An MCP tool result is a list of content items and an `isError` flag. VOFocus puts the
result in the first item, as text (`screenshot` puts an image first). Later items, when
there are any, are notes: for example, that VOFocus was updated on disk since the server
started, which any tool's result can carry once.

A result is one of two kinds:

- **JSON:** the tools that pass a request to the runner (`app_launch`, `app_terminate`,
  the `vo_` tools and `ui_tap`, `ui_type`) return the runner's reply as a JSON object.
  The tables below list its fields. A field marked *optional* is left out when it
  doesn't apply; it is never `null`.
- **Text:** the other tools return sentences for the agent to read. Only the parts
  marked *stable* below are meant to be relied on.

A **speech** field holds what VoiceOver said, as `XCUIVoiceOverService` reports it: the
words VoiceOver meant to say, which can differ from what it actually played. The
[recording tools](#screenshots-and-recording) report what was heard.

### Speech cut off on a device

On a device, the speech VoiceOver reports can stop at 64 characters. When a JSON result's
`utterance`, `heard`, `stops` or `items` has a string exactly that long, the server adds
a field:

| Field | Type | Meaning |
|---|---|---|
| `speechCutOff` | object, optional | Device only. `speech`: the strings that are probably cut off (array of strings). `note`: why, and that `ui_tree` has the full label |

`vo_walk` also adds `fullLabels` for such stops ([below](#vo_walk)). Other fields,
such as `vo_rotor`'s `focus`, aren't checked.

### Errors

A failed call has `isError: true` and its text says why. When the runner refused the
request, the text is the runner's error, `{"error": {"code": …, "message": …}}`
([codes](RUNNER-API.md#errors)); `vo_navigation_style`, when setting a style, gives the
same as `code: message`. Other failures are sentences, such as "The runner isn't running.
Call runner_start first.", or, when the runner stopped unexpectedly, the reason and "Call
runner_start to start it again". An XCUI failure's message is shortened: the description of
the whole screen that XCTest adds is left out.

### Elements

Tools that take `element` find it the way the runner does: by `identifier`, `label`,
`labelContains`, `type`, `index` and `timeout`. See
[RUNNER-API.md, Elements](RUNNER-API.md#elements).

### What's stable

The README's [Versions and support](../README.md#versions-and-support) says the MCP
tools' names, parameters and result fields are an interface. On this page that means:

- **Stable:** tool names; parameter names, types and defaults; JSON result field names,
  their types, and when optional ones appear; error `code`s; the first word of
  `runner_start` and `runner_status` (the runner's state); the line format of `ui_tree`'s
  outline.
- **Not stable:** the wording of `note`, error messages and every text result apart from
  the parts above. Read them; don't match on them.

A minor release only adds to the stable parts, such as a new optional field, so ignore
fields you don't know. A change or removal is announced as deprecated first and happens
in the next major release. The same applies to the opt-in tools (`screenshot`, `record_start`,
`record_stop`), whose results are text.

## Session

### `devices`

Lists the iPhones and iPads this Mac knows. No parameters.

Returns text: a line saying which target the tools use now, a line for the Simulator,
then one line per device: `- <UDID>: <name and model>, iOS <version>, <state>`, where the
state is `ready`, `not ready:` and what to fix, or `not allowed by this server's
VOFOCUS_DEVICES`. Pass the UDID or name to `runner_start` as `device`.

### `runner_start`

Starts the runner, or attaches to one already running. Required before the other tools
(apart from `devices`).

| Parameter | Type | Default | Meaning |
|---|---|---|---|
| `device` | string | the server's default | A connected device's name or UDID, or `simulator` |
| `wait` | integer | 45 | Seconds to wait for the runner to be ready |
| `freshSimulator` | boolean | true | Simulator only: restart it first |

Returns text that starts with the runner's state (stable):

| Starts with | Meaning |
|---|---|
| `ready` | Ready; the rest names the target, and says if it attached to a runner started elsewhere |
| `starting` | Still building or starting; call `runner_status` until it's `ready` |
| `waiting` | Waiting for the user to do something on the device, which the text names |
| `finishing` | A previous runner is still finishing with the device; `runner_start` waits for it |
| `stopped` | Not running |
| `stopped unexpectedly` | It was ready, then something else ended it (`isError: true`), with the reason from xcodebuild's log; `runner_start` starts it again ([why](RUNNER-API.md#when-the-runner-stops-unexpectedly)) |
| `failed` | It exited before it was ready (`isError: true`), with the end of its log |

Switching to another target puts a sentence about the switch first. Once the runner is
ready, later items can say that VoiceOver was already on, that the device's volume was
turned down, or that the Caption Panel was turned on.

### `runner_status`

The runner's state, with the same text and notes as `runner_start`. No parameters.

### `runner_stop`

Puts back the settings VOFocus changed, turns VoiceOver off (unless it was on before the
runner started) and stops the runner. It also stops a recording (`record_start`); the
recording's report follows the text. No parameters.

Returns text saying what was put back and how the runner stopped.

## Apps

### `app_install`

| Parameter | Type | Default | Meaning |
|---|---|---|---|
| `path` | string | required | The `.app` bundle: a Simulator build for the Simulator, a signed device build for a device |

Returns text: `Installed <path>`.

### `app_launch`

Launches or relaunches an app, by default with VoiceOver on. Fails if the app isn't
installed, or (with `VOFOCUS_APPS`) isn't allowed.

| Parameter | Type | Default | Meaning |
|---|---|---|---|
| `bundleId` | string | required | The app's bundle ID |
| `arguments` | array of strings | none | Launch arguments |
| `environment` | object of strings | none | Launch environment variables |
| `voiceOver` | boolean | true | Run with VoiceOver on |
| `relaunch` | boolean | true | `false`: bring a running app to the front as it is, without applying `arguments` and `environment` |

Returns JSON:

| Field | Type | Meaning |
|---|---|---|
| `bundleId` | string | The app launched |
| `voiceOver` | boolean | Whether VoiceOver is on for this session |
| `utterance` | string, optional | Where VoiceOver landed, usually the app's name and the first element. Left out when VoiceOver didn't speak: with VoiceOver off, or on iOS 27.0 after a runner's first launch, since VoiceOver doesn't speak on a relaunch there |
| `appName` | string, optional | The app's name as VoiceOver says it, which starts `utterance` |
| `readyAfter` | number, optional | Seconds VoiceOver took to land after the launch. Left out with `relaunch: false` and with VoiceOver off |
| `wasRunning` | boolean, optional | Whether the app was open (in front or in the background) before. If `false`, `app_terminate` it when you're done. Left out when iOS couldn't say |
| `note` | string, optional | Something worth knowing that isn't an error: VoiceOver didn't announce the app, so where it landed is unknown; or the app was brought to the front without relaunching |

```json
{"appName": "Example", "bundleId": "com.example.App", "readyAfter": 2.4,
 "utterance": "Example Recipes Heading", "voiceOver": true, "wasRunning": false}
```

### `app_terminate`

Closes an app, as swiping it away in the app switcher does.

| Parameter | Type | Default | Meaning |
|---|---|---|---|
| `bundleId` | string | required | The app's bundle ID |

Returns JSON:

| Field | Type | Meaning |
|---|---|---|
| `bundleId` | string | The app |
| `wasRunning` | boolean | Whether it was running; `false` means there was nothing to close |

## VoiceOver

### `vo_move`

Moves VoiceOver one step, like a swipe.

| Parameter | Type | Default | Meaning |
|---|---|---|---|
| `direction` | `next`, `previous`, `in` or `out` | required | `next`/`previous`: swipe right/left. `in`/`out`: into or out of a container, with the grouped Navigation Style only (otherwise the error code is `navigationStyle`) |

Returns JSON:

| Field | Type | Meaning |
|---|---|---|
| `utterance` | string | What VoiceOver said. At the first or last element it repeats that element |

### `vo_walk`

VoiceOver's focus order: what it says at each stop.

| Parameter | Type | Default | Meaning |
|---|---|---|---|
| `from` | `start` or `current` | `start` | `start`: go back to the first element, then walk. `current`: walk on from the focused element |
| `direction` | `next` or `previous` | `next` | Which way to walk |
| `max` | integer | 50, or 150 with `until` | Most moves to make |
| `until` | string | none | Stop at the first stop whose speech contains this, ignoring case |

Returns JSON:

| Field | Type | Meaning |
|---|---|---|
| `stops` | array of strings | What VoiceOver said at each stop, in order, starting with the element the walk started on (so up to `max` + 1). With `until` found, the last stop is the one that said it |
| `reachedEnd` | boolean | `true` when VoiceOver stopped moving (the last element repeated). `false` when `max` ran out, `until` was found, or focus loops |
| `loopsBackTo` | integer, optional | When focus loops: the index in `stops` that moving on from the last stop returns to. A loop is an accessibility bug |
| `found` | boolean, optional | With `until`: whether a stop said it |
| `fullLabels` | array of objects, optional | For stops cut off at 64 characters on a device, the full label of the element the stop starts like (see below) |
| `note` | string, optional | Why the walk stopped early: `max` ran out (go on with `from: current`), or it reached the end without `until` |

Each `fullLabels` entry:

| Field | Type | Meaning |
|---|---|---|
| `stop` | integer | The index in `stops` |
| `label` | string | The element's full label, from the UI tree |
| `labelWhole` | boolean, optional | `true`: the stop already has the whole label; only what VoiceOver says after it (a trait or hint) was cut off |

```json
{"reachedEnd": true, "stops": ["Recipes Heading", "Search Search field",
 "Soup Button", "Bread Button"]}
```

### `vo_speech`

What VoiceOver last said, or waits until it says some text.

| Parameter | Type | Default | Meaning |
|---|---|---|---|
| `contains` | string | none | Wait until VoiceOver says this, ignoring case |
| `timeout` | number | 3 | Seconds to wait |

Returns JSON:

| Field | Type | Meaning |
|---|---|---|
| `utterance` | string | What VoiceOver last said; with `contains`, the speech that contains it |

If VoiceOver never says it, the call fails with the code `speechTimeout` and the last
thing heard.

### `vo_focus`

Moves VoiceOver focus to an element, as a single tap does with VoiceOver on.

| Parameter | Type | Default | Meaning |
|---|---|---|---|
| `element` | [element](#elements) | required | The element |

Returns JSON:

| Field | Type | Meaning |
|---|---|---|
| `utterance` | string | What VoiceOver said |
| `note` | string, optional | The element is a container (a list or scroll view), so VoiceOver focused what's at its center, which `utterance` names |

### `vo_activate`

Activates an element the way a VoiceOver user would, after moving focus to it.

| Parameter | Type | Default | Meaning |
|---|---|---|---|
| `element` | [element](#elements) | the element VoiceOver is on | The element; a container is refused (`badRequest`) |

Returns JSON:

| Field | Type | Meaning |
|---|---|---|
| `heard` | array of strings | Each new thing VoiceOver said while activating, in order; can be empty |
| `screenChanged` | boolean | Whether anything on screen (elements, labels, values) changed within about 1.5 seconds |
| `note` | string, optional | When nothing changed: that, and what covers the element where VOFocus taps, if anything. When `heard` is empty: why that isn't evidence a user hears nothing. Without `element`, when several elements read the same way and the screen didn't show which one VoiceOver is on: that it activated the first ([why](VOICEOVER-AUTOMATION.md#which-element-voiceover-is-on)) |

```json
{"heard": ["Saved"], "screenChanged": true}
```

### `vo_swipe`

A one-finger swipe up or down, which VoiceOver takes as its own gesture: it adjusts an
adjustable element, reads the next custom action, or moves by the rotor's setting.

| Parameter | Type | Default | Meaning |
|---|---|---|---|
| `direction` | `up` or `down` | required | Which way |
| `element` | [element](#elements) | the element VoiceOver is on | Move focus here first |

Returns JSON:

| Field | Type | Meaning |
|---|---|---|
| `utterance` | string, optional | What VoiceOver said after the swipe: a new value, an action, or the next item for the rotor's setting. If it said nothing new, the last thing it said. Left out with VoiceOver off |
| `value` | string, optional | The element's accessibility value afterwards. Only with `element`, and when it has one |
| `note` | string, optional | VoiceOver said nothing new, or said "… not found": nothing further in that direction |

### `vo_rotor`

Turns VoiceOver's rotor to a setting, such as Headings or Containers, so that `vo_swipe`
moves by it.

| Parameter | Type | Default | Meaning |
|---|---|---|---|
| `item` | string | required | The setting as VoiceOver says it, such as `Headings` |
| `list` | boolean | false | Also list everything the setting moves between |

Returns JSON:

| Field | Type | Meaning |
|---|---|---|
| `utterance` | string | The setting, as VoiceOver announced it |
| `turns` | integer | How many times the rotor turned to get there |
| `focus` | string, optional | What VoiceOver was on when the rotor turned: where `vo_swipe` moves from. With `list`, focus ends on the last item instead |
| `items` | array of strings, optional | With `list`: what VoiceOver says for each heading (container, link…) on the screen, in order, up to 60. For Containers, only the top level |
| `note` | string, optional | With `list`: that focus is on the last item, that none were found, or that some items read the same |

If the rotor has no such setting, the call fails with the code `rotor` and lists the
settings it has.

### `vo_navigation_style`

Reads VoiceOver's Navigation Style, or sets it. Setting it goes through the Settings
app, which ends the app session; `runner_stop` puts the original back.

| Parameter | Type | Default | Meaning |
|---|---|---|---|
| `style` | `flat` or `grouped` | none: read it | The style to set |

Returns JSON:

| Field | Type | Meaning |
|---|---|---|
| `style` | `flat` or `grouped` | The style now |
| `previous` | `flat` or `grouped` | The style before this call; the same as `style` when reading |

### `device_posture`

Reads the device's orientation and, on iPhone Duo, whether it's folded or open, or
changes them, so a check can see how the app's layout and VoiceOver's order adapt.
`runner_stop` (and the server, when the session ends) puts the original back. The hinge
can only be changed on the iPhone Duo Simulator: a test can't fold or open a physical
Duo, so the call fails and says so unless the device is already that way.

| Parameter | Type | Default | Meaning |
|---|---|---|---|
| `orientation` | `portrait`, `portraitUpsideDown`, `landscapeLeft` or `landscapeRight` | none: leave it | The orientation to turn to |
| `posture` | `folded` or `open` | none: leave it | iPhone Duo only |

With neither, it reads them. Returns JSON:

| Field | Type | Meaning |
|---|---|---|
| `orientation` | string | Now: one of the above, or `faceUp`, `faceDown` or `unknown` |
| `previousOrientation` | string | Before this call |
| `posture` | `folded`, `open` or `partlyOpen`, optional | iPhone Duo only: now |
| `previousPosture` | string, optional | iPhone Duo only: before this call |

Turned sideways or upside down, VoiceOver often says the orientation instead of
announcing the app when `app_launch` turns it on; then the landing is unknown and the
note says why;
`vo_walk` shows the order. On the Duo's inner display, `portrait` is the wider way up. The inner display has its
own VoiceOver limits; see
[VOICEOVER-AUTOMATION.md](VOICEOVER-AUTOMATION.md#iphone-duo).

## The UI tree and plain XCUI

### `ui_tree`

The app's UI as XCUI sees it, as an indented outline. It isn't VoiceOver's order.

| Parameter | Type | Default | Meaning |
|---|---|---|---|
| `within` | string | none | Only the part under the first element with this label or identifier |
| `contains` | string | none | Only elements whose label, identifier or value contains this, ignoring case, with the elements around them for context |
| `type` | string | none | Only elements of this type, such as `button` |
| `keyboard` | boolean | false | Include the on-screen keyboard's keys |
| `depth` | integer | all | Only this many levels |

Returns text, one element per line, indented two spaces per level (stable):

```
<type> "<label>" #<identifier> = <value> [x,y,width,height]
```

The label, identifier and value appear only when the element has them; the frame is in
points. Lines can end with `(N more inside…)` where `depth` cut them off, and a line
starting with `…` stands for a long run of elements of one type. Notes in parentheses
can follow the outline.

```
application "Example" [0,0,402,874]
  staticText "Recipes" [16,62,120,41]
  button "Soup" #soup [16,120,370,44]
  textField "Search" #search = Pasta [16,170,370,36]
```

### `ui_tap`

Taps or double-taps an element with plain XCUI. With VoiceOver on, a single tap only
moves focus.

| Parameter | Type | Default | Meaning |
|---|---|---|---|
| `element` | [element](#elements) | required | The element |
| `double` | boolean | false | Double tap |

Returns JSON. A single tap:

| Field | Type | Meaning |
|---|---|---|
| `ok` | boolean | Always `true` |
| `note` | string, optional | With VoiceOver on: the tap only moved focus |

A double tap returns the same fields as [`vo_activate`](#vo_activate): `heard`,
`screenChanged` and an optional `note`.

### `ui_type`

Types text into an element, or into whatever has keyboard focus.

| Parameter | Type | Default | Meaning |
|---|---|---|---|
| `text` | string | required | The text |
| `element` | [element](#elements) | what has keyboard focus | The field; without it and with nothing focused, the call fails (`noKeyboardFocus`) |

Returns JSON:

| Field | Type | Meaning |
|---|---|---|
| `heard` | array of strings | What VoiceOver said while typing, in order |
| `value` | string, optional | The field's value afterwards |
| `note` | string, optional | The text went in as from a hardware keyboard, so iOS hid the on-screen keyboard (a device) |

## Screenshots and recording

These tools return text. [AUDIO.md](AUDIO.md) shows example reports and the files they
save, including `report.json`.

### `screenshot`

Offered only with `VOFOCUS_SCREENSHOTS=1`.

| Parameter | Type | Default | Meaning |
|---|---|---|---|
| `width` | integer | 600 | Width in points |

Returns a JPEG image item, then the text `Screenshot, <width>×<height> points.`

### `record_start`

Offered only with `VOFOCUS_RECORDING=1`. Starts a video of the screen with sound, and
captions of what VoiceOver said after each call.

| Parameter | Type | Default | Meaning |
|---|---|---|---|
| `maxMinutes` | number | 10 | Stop after this many minutes (0.5 to 60) if `record_stop` isn't called |

Returns text saying it's recording; on a device, it asks you to have the user turn on
Do Not Disturb.

### `record_stop`

Offered only with `VOFOCUS_RECORDING=1`. Stops the recording. No parameters.

Returns text: why it stopped, if it stopped on its own; what was heard after each call
(the transcribed speech, cut-off words and sounds, per call); a line starting `Video:` with the path, length and size;
a line starting `Captions:` with the WebVTT file's path (or `No captions:` when
VoiceOver said nothing the tools reported); and notes.
