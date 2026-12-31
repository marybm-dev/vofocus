# Scenarios

A scenario is a YAML file describing one VoiceOver check: launch an app, take some
steps, and compare what VoiceOver says with what you expect. `vofocus run` runs them
unattended and exits 1 if any fail, so they work as CI checks.

```yaml
version: 1                              # optional; the format version (see below)
name: Saving moves VoiceOver focus to the confirmation banner
app:
  bundleId: com.example.App            # ${NAME} is replaced with environment variable NAME
  install: build/App.app                # optional; relative to this file
  arguments: [-Screen, edit-profile]    # launch arguments that open the screen under test
  environment: {MOCK_API: "1"}          # optional launch environment
retries: 2                              # optional; rerun after a failure (the Simulator is flaky)
deviceOnly: false                       # optional; true skips it on the Simulator
navigationStyle: grouped                # optional; see "Containers" below
orientation: landscapeLeft              # optional; see "Orientation and iPhone Duo" below
posture: open                           # optional; iPhone Duo, folded or open
steps:
  - landing: Edit Profile Heading       # where VoiceOver landed at launch
  - walk: [Edit Profile Heading, Save Button, Cancel Button]   # the whole focus order
  - focus: {identifier: save, expect: Save Button}             # move focus to an element
  - activate:                           # activate the focused element (VoiceOver double tap)
  - speech: Saved successfully          # wait (3 s) until VoiceOver says this
```

`version` is the scenario format. Leave it out or set it to 1; a later VOFocus that
changes what a file means will read a new number, and older files keep working.
`vofocus run` refuses a version it doesn't know rather than guess.

## Steps

| Step | What it does | Expectation |
|---|---|---|
| `landing: <text>` | Checks where VoiceOver landed when the app launched | the landing, without the app name |
| `walk: [<text>, …]` | Walks the whole screen from the first element | one entry per stop, same count |
| `next: <text>` / `previous: <text>` | One swipe right or left | what VoiceOver said |
| `in: <text>` / `out: <text>` | Into or out of a container; needs `navigationStyle: grouped` (see [Containers](#containers)) | what VoiceOver said |
| `rotor: <setting>` | Turns VoiceOver's rotor to a setting, as said aloud (`Containers`, `Headings`); a `swipe: down` or `swipe: up` after it then moves by that setting | none |
| `current: <text>` | What VoiceOver last said, without moving focus: where focus is after an action | what VoiceOver said |
| `focus: {<element>, expect: <text>}` | Moves VoiceOver focus to an element | what VoiceOver said (optional) |
| `activate:` or `activate: {<element>}` | Activates the focused element, or moves focus to the given one first | none |
| `swipe: up` or `swipe: {direction: down, <element>, expect: <text>}` | VoiceOver's one-finger swipe up or down: increments or decrements an adjustable element (slider, `accessibilityAdjustableAction`), or reads the next custom action. With an element, focus moves there first | the new value or action (optional) |
| `speech: <text>` or `speech: {expect: <text>, timeout: 5}` | Waits until VoiceOver says it (default 3 s): use after anything that moves focus or announces. Also passes on speech heard while the previous `activate`, double `tap` or `type` ran, since those block until the app is idle and an announcement made meanwhile is often replaced (by "selected", "on") before it could be seen | required |
| `tap: {<element>, double: true}` | A plain tap (with VoiceOver on, a single tap only moves focus) | none |
| `type: {text: <text>, <element>}` | Types into an element, or whatever has keyboard focus | none |
| `wait: <seconds>` | Pauses | none |

A `walk` also fails, whatever it expects, if focus **loops** (swiping on returns to an
earlier element instead of stopping at the end) or never ends:

```
✗ walk
    focus loops: after "0", swiping on returns to "RESUME Button" (stop 2), so VoiceOver never reaches the end of the screen.
```

An element is any of `identifier` (accessibilityIdentifier), `label`, `type` (such as
`button` or `staticText`), plus `index` when several match and `timeout` (seconds to
wait for it, default 3).

## Matching

Expected text matches speech that **contains** it, so `Save` matches "Save Button".
VoiceOver puts spaces before commas when it reads some labels ("Toppings , Fresh" for
the label "Toppings, Fresh"), so plain text ignores spaces before punctuation and extra
whitespace. Wrap it in slashes for a regular expression, which matches the speech as
is: `/^Quantity: [0-9]+$/`. Speech is what
VoiceOver says, including traits, values and hints on iOS 27.2 ("Notifications Switch
button off Double tap to toggle setting.").

## VoiceOver settings change the speech

Expectations match what VoiceOver says on that device, and some VoiceOver settings
change it. Tested on an iPad mini (iOS 27.2), one setting at a time, against the demo
scenarios:

| Settings → Accessibility → VoiceOver → Verbosity | What changes |
| --- | --- |
| **Controls: Speak Before** | Traits come first: "Button Save", "Heading Forecast". `expect: Save Button` fails; `expect: Save` still passes. |
| **Controls: Don't Speak** | No traits: "Save", "Servings 2" (no "adjustable"). |
| **Hints: Never** | No hints: "Notifications Switch button off". |
| **Actions** not set to Speak | No "Actions available" (see [Custom actions](#custom-actions)). |
| Numbers (Digits), Punctuation (All), List Position, Container Descriptions | Nothing in the demo scenarios. |

So run checks on devices that use the default Verbosity settings (Controls: Speak
After, Hints: Always, Actions: Speak), and prefer expectations that don't depend on
them: the label alone (`Save`) passes with every Controls setting, where `Save Button`
doesn't. Speech rate and voice don't change the text VOFocus reads.

## Custom actions

VOFocus can't run custom actions (the Actions rotor) or an element's own VoiceOver
activation (`accessibilityActivate()`, SwiftUI's unnamed `.accessibilityAction { }`):
there's no API for it. It can check that VoiceOver announces them, though: on iOS 27.2
VoiceOver ends the element's speech with "Actions available". On a device, set
Settings → Accessibility → VoiceOver → Verbosity → Actions to **Speak** first; with
nothing selected there, VoiceOver doesn't mention actions and the check fails.

```yaml
  - focus: {identifier: photo, expect: Actions available}
```

This catches actions that a refactor silently removed. Check what each action does by
hand with VoiceOver on a device. (`activate:` on such an element runs its tap handler,
not its VoiceOver activation.)

## Containers

A container is a group VoiceOver knows as one thing: a SwiftUI view with
`.accessibilityElement(children: .contain)` and a label, or a UIKit view with an
`accessibilityContainerType`. How VoiceOver moves through one depends on
Settings → Accessibility → VoiceOver → **Navigation Style**:

- **Flat** (the default): swiping right goes into each container and through every
  element, and VoiceOver names the container on the way in ("Shipping card Ship to").
  To skip a whole container, turn the rotor to Containers and swipe down:

  ```yaml
    - rotor: Containers
    - focus: {label: Checkout}
    - swipe: {direction: down, expect: Shipping card}   # the next container
  ```

- **Grouped**: each container is one stop. `in:` enters it and `out:` leaves it. Give
  the scenario `navigationStyle: grouped`.

  ```yaml
  navigationStyle: grouped
  steps:
    - next: Shipping card
    - in: Ship to
    - out: Shipping card
  ```

`vofocus run` assumes Flat and skips grouped scenarios. With
`--navigation-style grouped` it switches the setting in the device's Settings app for
the run (English Settings only), runs only the grouped scenarios, and switches it back
afterwards. It changes a setting on your device, so it's opt-in. If you've already set
Grouped yourself, pass it too; nothing changes.

The rotor keeps its setting after a run, as it does for a person. VOFocus turns it
with VoiceOver's keyboard command (VO-Command-Right Arrow), which works on the
Simulator and on a device. A synthesized two-finger rotate turns it only on the
Simulator, so VOFocus uses that only when the keyboard gets no answer.

## Orientation and iPhone Duo

`orientation:` (`portrait`, `portraitUpsideDown`, `landscapeLeft` or `landscapeRight`)
turns the device or Simulator before the scenario, as a person turning it would, so the
app's layout and VoiceOver's order follow. `posture:` (`folded` or `open`) folds or
opens an iPhone Duo Simulator. `vofocus run --orientation …` and `--posture …` do the
same for every scenario in a run; a scenario's own keys win. A scenario without them
runs with the device as it was before the run. Everything is put back afterwards.

Turned sideways or upside down, VoiceOver often says the orientation ("Landscape left")
when it turns on, instead of announcing the app, so a `landing:` step can fail there with
a note saying so: check the order with `walk:` instead (iOS 27.3 Simulator, December 2026).

Turning works on a device too: XCUI turns a physical iPhone's screen (iOS 27.4 beta,
December 2026). A test can't fold or open a physical iPhone Duo, so a scenario that
needs the other posture is skipped and says so; fold or open it by hand. To try every combination, run
the same scenarios once per `--orientation` and `--posture`. On the Duo's inner display
a tap doesn't move VoiceOver's focus (an iOS bug, FB26172357), so steps that go to an
element fail there; see
[VOICEOVER-AUTOMATION.md](../docs/VOICEOVER-AUTOMATION.md#iphone-duo).

## Recording

Leave expectations out (`landing:`, `walk:`, `next:`, `focus: {identifier: save}`) and
run `vofocus record <file>`: it runs the steps and prints the scenario with what
VoiceOver actually said filled in. `--write` saves it over the file. **Review the
recording before committing it**: it captures whatever VoiceOver did, bugs included.
Recording keeps `${NAME}` placeholders but not comments.

## Simulator or device

Order and speech checks are reliable on the Simulator. Focus and announcement checks
are flaky there (and the Simulator missed a cut-off announcement that a device caught),
so give those `retries` on the Simulator and confirm them on a device
(`--device <UDID>`). Mark checks the Simulator can't do at all with `deviceOnly: true`.

## The demo scenarios

`demo/` checks the demo app. They find it through `DEMO_BUNDLE_ID` and `DEMO_APP`,
which `vofocus demo` sets after building the app (`scripts/build-demo.sh`). It works from
a Homebrew install, which includes the demo app's sources and these scenarios, and from
a checkout:

```sh
vofocus demo                          # all of them, on the Simulator
vofocus demo static-order toggle      # only these
vofocus demo --device <UDID>          # a connected device
```

In a checkout, `scripts/demo.sh` sets the same variables for any command:

```sh
scripts/demo.sh run scenarios/demo
scripts/demo.sh record scenarios/demo/static-order.yml --write
```
