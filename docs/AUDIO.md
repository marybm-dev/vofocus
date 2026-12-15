# Hearing VoiceOver

The runner reports what VoiceOver *meant* to say; a recording shows what it actually
said and played. [The README](../README.md) says how to turn this on. This page adds example output,
privacy details, what's saved, how the analysis works, and its limits.

The sound comes from a **screen recording with sound**: `vofocus run --video <folder>
--video-sound`, or `record_start` and `record_stop` for agents (`VOFOCUS_RECORDING=1`).
The MP4's sound track is copied to a WAV (`<scenario>.wav`) and analyzed on the Mac. A
device's screen recording comes from the broadcast extension (ReplayKit), over a cable
or Wi-Fi, and has VoiceOver's speech and sounds, such as focus moves and screen
changes. (On iOS 27.2 devices VoiceOver often reads the element at the end again
instead of playing the boundary "bonk".)

1.0 removed the audio-only recording (`vofocus run --audio`, and the `audio_start` and
`audio_report` tools), deprecated in 0.13.0, along with the camera permission it
needed ([#15](https://github.com/marybm-dev/vofocus/issues/15)). It recorded a device
over USB only, and not every device sent its audio; a screen recording got VoiceOver's
speech on every device tried.

A scenario run with sound prints what was heard under each step:

```
PASS  Moving past both ends (edges.yml, 17 s)
    ✓ previous: Traits Heading
    ✓ next: Notifications Switch button off Double tap to toggle setting.
    ✓ next: Share Button Shares this page
    heard, in /tmp/videos: edges.wav
      previous: heard nothing; sounds: boundary (nothing further)
      next: heard "Notification.", cut off (1 of 9 words)
      next: heard nothing; sounds: focus moved
```

Agents get the same from `record_stop`, which reports what was heard after each call
since `record_start`, along with the video's path:

```
Heard (transcription can mishear clipped words):
  vo_move previous: heard nothing; sounds: boundary (nothing further)
  vo_move next: heard "Notification,", cut off (1 of 9 words); sounds: focus moved
Video: build/recordings/20261211-120502/screen.mp4 (24 s, 2.1 MB)
```

Transcribing adds a few seconds after a recording stops. A screen recording stops on
`record_stop`, on `runner_stop`, when the server exits, or after `maxMinutes` (default
10), so nothing records unnoticed. A report after an automatic stop still covers what
was recorded. On a device, a screen recording works over the cable or Wi-Fi; see
[ARCHITECTURE.md](ARCHITECTURE.md#recording-video-and-what-was-heard) for how it
travels.

## Privacy

### Simulator

- **Never the microphone.** A Core Audio process tap receives only the audio that
  specific processes send to the speakers.
- **Only VoiceOver, only on the chosen Simulator.** The taps are on two processes
  found through that Simulator's own launchd: VoiceOver (`vot`, speech) and the
  system sound server (VoiceOver's sounds). Other apps, other Simulators and the Mac
  aren't recorded.
- **Transcribed on the Mac** with Apple's SpeechAnalyzer. Nothing is uploaded; the
  first run downloads Apple's speech model.
- macOS asks once for permission to record system audio (System Settings > Privacy &
  Security > Screen & System Audio Recording), for the app running `vofocus`.

### Device

A screen recording's sound comes from the broadcast extension: the sound every app
plays, VoiceOver included, whatever the volume. Never the microphone. It works over the
cable or Wi-Fi, needs no macOS permission, and has VoiceOver's speech and sounds. Turn
on Do Not Disturb. It's transcribed on the Mac, as on the Simulator.

## What it saves

For each scenario, beside the video:

| File | |
|---|---|
| `<scenario>.wav` | The screen recording's sound track, speech and sounds together (MCP: `screen.wav`, beside `screen.mp4`) |
| `<scenario>.json` (MCP: `report.json`, beside the recording) | Each step with what was reported, heard, cut off and the sounds; every word with its time; every sound with its file name and match score |

## How it works

- **Sounds** are found by matching the recording against VoiceOver's own sound
  files, which the Simulator runtime ships (`VoiceOverTouch.app/Sounds`; read in
  place, never copied). Recorded on their own, real sounds match at 0.95–1.00; the
  threshold is 0.9. What each sound means is inferred from Apple's file names and
  when they play; Apple doesn't document them.
- **Speech** is matched to steps by content, not just time, because VoiceOver's audio
  lags the runner: a step often finishes before its speech is heard.
  Among equally good matches, each word goes to the step that started most recently
  before it; speech can't belong to a step that started after it began, except steps
  that only wait for speech (`speech`, `vo_speech`).
- **When each word is heard** comes from the recording, not only the transcriber. The
  transcriber leaves no gaps between words, so a word after a pause seems to start in
  the silence before it, up to most of a second early: it would go to the step
  before, and speech with a pause in it would seem continuous. Each word is trimmed
  to the sound within it, in 10 ms steps.
- **Sounds** go by time: VoiceOver plays them as soon as it acts, 0.1–0.2 s after a step.
- **"Heard speech that wasn't transcribed"** means the recording was loud enough for
  speech during the step but the transcriber returned no words, which happens with
  short isolated words ("Undo"). Listen to the recording.
- **Speech and sounds arrive mixed** in the sound track, on the Simulator and on a
  device. Sounds are matched against the Simulator runtime's sound files (for a
  device, the runtime with its iOS version, or the newest), and match at 0.97–1.00
  when they don't overlap speech.
- **"But the recording heard …"** follows a failed `speech` step when the recording
  has the expected words around that step. The runner sees speech only through
  `currentSpeech()`, which is the last utterance VoiceOver *queued*, not the one it's
  speaking: when an app's announcement and VoiceOver's own speech (a switch's "on")
  are queued together, VoiceOver speaks both but the runner only ever sees the second.
  The hint doesn't change the result, since transcription can mishear; it tells you the app
  did announce. Whole amounts match with or without zero cents ("$35.00" and "$35").
- **Cut off** means VoiceOver stopped mid-way and the next step's speech followed
  immediately.
- **VoiceOver restarts** as a new process when an app launches with VoiceOver, and
  speaks at once, so the recorder recognizes the new process directly (its executable,
  and the Simulator's launchd_sim as parent) and taps it within milliseconds.

## In CI

Tried on GitHub's hosted `xcode-27` runners (November 2026) with the workflow's
`audio` input, which now records videos with sound (`--video --video-sound`). It doesn't work there yet:

- **System audio permission:** nobody can answer macOS's permission prompt, so the
  recordings are silent. Writing the permission into the TCC databases with `sudo`
  was tried: the system database accepted it, but the user database, where this
  permission applies, couldn't be changed. The workflow no longer tries.
- **Speed:** starting and stopping a recording blocks for minutes, apparently waiting
  on that prompt. When starting with sound takes over 20 seconds, VOFocus records the
  rest of the run's videos without sound, and notes when a recording is silent.
- **Transcription:** on-device transcription reports that it doesn't support en-US on
  those machines, so there'd be no speech even with the permission. The sounds would
  still be found.

On a self-hosted Mac runner, run VOFocus once by hand from the same user and app
(such as Terminal) so the permission can be granted, then let CI use it.

## Limits

- Hearing VoiceOver needs macOS 26 or later, for Apple's SpeechAnalyzer. On an older
  macOS, a screen recording with sound has no report of what was heard, and the rest
  of VOFocus works as usual.
- VoiceOver's sounds are found only sometimes: a sound that overlaps speech, such as
  the boundary sound while VoiceOver is still reading, is missed, and a short run
  can report none. Watch the video to see where focus went. On a device,
  VoiceOver also often reads the element at the end again instead of playing the
  boundary sound.
- Every launch starts with "VoiceOver off. VoiceOver on.": the runner turns VoiceOver
  on for each launch.
- A `walk` first moves back to the first element, so its recording has that pass
  (in reverse order, ending with the boundary sound on the Simulator) before the walk
  itself.
- Unusual names are often misheard, and differently from run to run.
  Giving the transcriber the runner's reported speech as context helped little in
  testing, and would bias the recording toward what the runner already saw, so it
  isn't used.
- Transcription normalizes ("2" → "two") and mishears clipped words ("bezel" for
  "Basil"); comparisons allow for small differences. Listen to the WAV to judge
  pronunciation.
- Short words said on their own can be missed entirely ("Two" in "Two button",
  sometimes): the step then shows only the rest, or "heard speech that wasn't
  transcribed".
- On the Simulator, recording sound needs macOS's system audio permission, which
  nobody can grant on a CI machine, so GitHub-hosted runners record silence (see
  [In CI](#in-ci)). A device's screen recording needs no macOS permission.
- The runner activates elements directly rather than with a real VoiceOver double
  tap, so speech VoiceOver would say on a double tap (and that could cut off an
  announcement) doesn't happen here.
- The sound server can only be recorded once it has played something, so the very
  first sound after a Simulator restart can be missed.
- Agent-driven runs move fast, so walks naturally cut each stop short.
