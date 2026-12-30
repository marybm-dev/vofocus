# How VoiceOver behaves under automation

VOFocus drives real VoiceOver through Apple's `XCUIVoiceOverService`. VoiceOver under
automation doesn't always behave as it does under a person's finger. This page lists
what differs, and what VOFocus does about it. The [README](../README.md) covers setup
and use.

## Speech

- **`currentSpeech()` is the last thing VoiceOver said,** not a description of the
  focused element. Right after `enable()` it can be "VoiceOver on".
- **Captured speech is complete on the iOS 27.2 Simulator:** label, trait, value and
  hint, with no length limit. A value change captures just the new value ("on").
- **On a device, VoiceOver's speech can stop at 64 characters** (seen on iOS 27.2.1
  and 27.3), so "Character mode" can come back as "Character m". It's always so for
  `vo_speech`, `app_launch` and the speech heard while activating or typing, and also
  for some moves: `vo_move` and `vo_walk` usually get an element's speech whole, but
  not always. The MCP server marks speech of exactly 64 characters as probably cut off
  (`speechCutOff`); `ui_tree` has the full label and value.

## Gestures

- **XCUI can't send a real VoiceOver double tap.** A single `tap()` goes through
  VoiceOver and only moves focus. `doubleTap()` activates the element under the tap and
  ignores VoiceOver focus. So `/vo/activate` moves VoiceOver focus to the element, then
  activates it directly. That matches VoiceOver except for elements that override
  `accessibilityActivate()` or `accessibilityActivationPoint`. Without an element, it
  activates the element VoiceOver is on, found by matching speech to labels (see
  [Which element VoiceOver is on](#which-element-voiceover-is-on)). VoiceOver's
  keyboard command for activating (VO-Space), sent with XCUI's `typeKey`, doesn't
  reach VoiceOver either, though the rotor's keyboard commands do.
- **Adjustable controls work through synthesized swipes.** VoiceOver reads an XCUI swipe
  up or down as its own gesture. `/swipe` focuses the element, then swipes across the
  screen, since a swipe within a small element is too short to register.
- **Custom actions can be listed but not run.** There's no API to trigger the Actions
  rotor or an element's own VoiceOver activation. VOFocus can check that VoiceOver says
  "Actions available" and read each action's name with a swipe down. See
  [scenarios/README.md](../scenarios/README.md#custom-actions).
- **Apple has been asked for the missing pieces** (FB26172835): activating the element
  VoiceOver is on as VoiceOver does, performing a custom action by name, putting
  VoiceOver on a given element, choosing a rotor setting, and adjusting a value.
- **VoiceOver occasionally swallows a move,** especially right after it lands in an app.
  `/vo/walk` retries a repeated element once before treating it as the end of the screen.

## Which element VoiceOver is on

- **Nothing outside the app says which element VoiceOver is on.**
  `XCUIVoiceOverService` reports only speech: no element, frame or identifier. XCUI's
  `hasFocus` stays false for that element, and its snapshot is the same as any other's.
  UIKit's `UIAccessibility.focusedElement(using:)` answers only inside the app's own
  process, and the runner is a separate one: there it returns nil. So VOFocus matches
  the speech to labels in the accessibility tree.
- **Elements read the same way** (a row of buttons each read "Star, Button") can't be
  told apart by speech. VoiceOver draws its cursor, a box around the element it's on,
  into the screen, so in that case the runner looks at the screen:
  - **Walks:** when a move repeats the last stop's speech and other elements read the
    same way, `/vo/walk` compares the screen around them before and after the move. If
    the cursor moved, it's the next stop, not the end of the screen.
  - **Activating without an element:** of three or more elements read the same way,
    the cursor's is the one that looks different from all the others. With two, the
    screen can't say which, so `/vo/activate` activates the first and its `note` says
    so; give the element to be sure.
  - **The screen is read only then,** kept in memory and never sent
    ([SECURITY-MODEL.md](SECURITY-MODEL.md)).
- **Known limits,** since only something inside the app could say which element
  VoiceOver is on:
  - With only two elements read the same way, activating without naming one can't
    tell which is VoiceOver's (above).
  - `vo_focus` on an element that's off screen can land on another element with a
    similar label. Name it by `identifier`, or check `vo_speech` afterwards.

## Containers and the rotor

The rotor is VoiceOver's dial for what swiping up or down moves by, such as headings or
containers.

- **Moving into a container (`/vo/in`, `/vo/out`) needs Navigation Style Grouped.** In
  the default, Flat, they fail with `navigationStyle`, and swiping goes through every
  element of a container anyway. Skipping one in Flat takes the Containers rotor, which
  VOFocus turns with VoiceOver's keyboard command: a synthesized rotate gesture turns
  it on the Simulator but not on a device. See
  [scenarios/README.md](../scenarios/README.md#containers).
- **The Containers rotor stays at focus's level; the Headings rotor doesn't.** From
  outside a container, Containers skips the containers nested in it, and from inside
  one it goes to its siblings, then out past its parent. Headings goes through every
  heading in screen order, at any depth. At either end VoiceOver says "Heading not
  found" (Containers says nothing).

## iOS 27.0 bugs

iOS 27.0 has bugs, fixed in 27.2. Speech is capped at 64 characters on the Simulator
too, and turning VoiceOver off and on within one test process breaks it until the
Simulator restarts. So `runner.sh` restarts the Simulator first (`FRESH_SIM=0` skips
this).

## Simulator vs device

On a device, every focus API moved focus reliably. On the Simulator, programmatic focus
(`.layoutChanged`, `.screenChanged`, `@AccessibilityFocusState`) was intermittent, and
`AccessibilityNotification`'s focus notifications didn't move focus at all. The Simulator
also missed a real bug: an announcement posted while VoiceOver activates a button is cut
off on a device by VoiceOver's own speech for the button. **Use the Simulator for order
and speech checks; confirm focus and announcement checks on a device.**

An image whose only label comes from its asset name, such as SwiftUI's `Image("Vine")`,
is read as "Vine Image" on the Simulator. On an iPhone (iOS 27.2), VoiceOver described
the picture instead. A check of what such an image says can pass on one and fail on the
other; give the image a real label, or accept either in the scenario.

`scripts/flake.py` runs the smoke test several times and counts each check's failures.
On the iOS 27.2 Simulator (December 2026, 5 runs), one check failed by chance:
`swiftui-error`, in 2 of 5 runs, where VoiceOver stayed on the Continue button instead of
following `@AccessibilityFocusState` to the error. Every other check passed every run.
Scenarios that check focus the app moves give themselves `retries` for this.

On the iOS 27.3 Simulator (Xcode 27.3, December 2026), activating sometimes does nothing:
the double tap VOFocus sends through XCUI doesn't reach the button. Without retries, 8
of 9 presses on demo buttons worked; Settings' rows worked every time. On devices it's
rarer: an iPad with iOS 27.3 pressed every time, and an iPhone with the iOS 27.4 beta
missed one press in 5 smoke-test runs. VOFocus can't tell that from a button that
does nothing, so it reports what it sees: `vo_activate` returns `screenChanged: false`
with "Nothing on screen changed after the double tap." When a press should change the
screen, check `screenChanged`, retry, and confirm on a device. In one of about ten such
runs, the runner also stopped answering at the end and was stopped without turning
VoiceOver off; if VoiceOver stays on in a Simulator, turn it off in Settings >
Accessibility > VoiceOver.

On devices (iOS 27.2, December 2026), chance failures were rarer:

- **iPhone 14 Pro:** none in 4 runs.
- **iPad mini:** in 6 runs, the Headings rotor's list once read every heading twice,
  and once `vo_activate` neither moved focus nor pressed the button. Both passed in
  every other run.

A device recording sometimes doesn't start (December 2026: 4 of 13 iPad starts, 1 of 3
iPhone starts): the sheet shows, VoiceOver is on Start Sharing when it's pressed, and the
extension never reports starting. The runner then tries the whole start once more, which
started it in one of the two times it was needed.

On iOS 27.3 and the 27.4 beta (December 2026), the Headings rotor's list came back short
twice, once on each device: after the first swipe down, VoiceOver said nothing new
within 3 seconds, so the list stopped at the first heading (or was empty). It passed in
the other 5 iPhone runs. The runner now waits up to 8 seconds after that first swipe.

A device run fails if something else takes the device over. Two iPhone runs failed
during a phone call made from another device through the iPhone: activations did
nothing and a walk started on the status bar. Turn on Do Not Disturb, and don't take
calls on a test device or relay them through it, during a run. A notification banner
gets read instead of the app.

On iPad, the runner turns VoiceOver on at the Home Screen, because inside an app
VoiceOver announces the port side and hides where it landed.

On an iPad mini (iPadOS 27.2), iOS draws the "Automation Running" notice turned 90° from
the screen, in every orientation. It does this for any UI test, not just VOFocus's
runner, and it doesn't affect the run.

A Simulator used for automation grows. On iOS 27.2, iOS saves new pictures of the Lock
Screen wallpaper (in `data/Library/Application Support/PRBPosterExtensionDataStore`)
as automation starts it and switches apps, and never deletes old ones: a Simulator
used for about five weeks of VOFocus runs took 55 GB, 47 GB of it wallpaper pictures.
Check with `du -sh ~/Library/Developer/CoreSimulator/Devices/*`, and
get the space back with Device > Erase All Content and Settings (or `xcrun simctl erase
<UDID>`). Erasing removes the apps installed on it; VOFocus installs its own again on
the next run.

Settings sometimes ignores a tap. In one of six Simulator runs, the tap that turns on the
Caption Panel didn't change the switch, so the runner now taps once more when the switch
hasn't changed (#22).

## iPhone Duo

Tested on the iPhone Duo Simulator (iOS 27.3) and an iPhone Duo (iOS 27.4 beta), December
2026.

- **Folded (outer display), VOFocus works**: the demo scenarios and recordings pass. The
  Home Screen stays in portrait there, but some apps rotate.
- **Open (inner display), taps don't move VoiceOver's focus.** With VoiceOver on, an XCUI
  tap on an element leaves VoiceOver where it was, though it works folded and by hand. A
  sample with no VOFocus code shows it; it's reported to Apple as FB26172357. VOFocus
  moves VoiceOver to an element with a tap, so `vo_focus`, `vo_activate` with an element,
  and checks that start on one (such as look-alike walks) fail or swipe through the
  screen instead.
  Walks and swipes from where VoiceOver is work.
- **Open, VoiceOver says which side the port is on** ("Port on left" or "right") when it
  turns on inside an app, as on iPad, and doesn't announce the app: a session's landing is
  unknown after a 20-second wait.
- **On a device, an app launch during a run can turn the outer display off** while the
  phone is folded, and Xcode then waits for it to be unlocked. Opening and folding it
  again brought the display back.
- **The Simulator:** a VOFocus runner restarts the Simulator when it starts, which folds a
  Duo Simulator; `posture: open` (or `--posture open`, or `device_posture`) opens it
  again through XCUIDevice's hinge, and `orientation:` turns it. With two screens, a
  recording uses the one that isn't dark.

## Device volume

On a device, `runner_start` and `vofocus run` turn the volume down to 25% if it's
louder, by pressing the volume buttons, and back up at `runner_stop` or the end of the
run. `VOFOCUS_VOLUME` sets another percent, or `keep` leaves the volume alone. On the
Simulator, which plays through the Mac, it does nothing.

- VOFocus reads the volume after every press, so a press iOS ignores is pressed again
  and the level ends where it should.
- While nothing plays, iOS can send the buttons to the ringer instead. So VOFocus
  lowers the volume once VoiceOver is on, and VoiceOver's first words come at the old
  volume. A press that changes the ringer is undone, and VOFocus makes VoiceOver speak
  (moving focus forward and back) before trying again.
- An iPad held upside down swaps its volume buttons (an iPad mini on iPadOS 27.2; in
  both landscape orientations it didn't). A press that moves the volume the wrong way
  tells VOFocus to use the other button, and it remembers that for the orientation
  until the runner stops. Lying flat counts as an orientation of its own.

See [SECURITY-MODEL.md](SECURITY-MODEL.md) for what the runner reads and logs.
