# Hearing VoiceOver (experimental)

A recording with sound reports what VoiceOver actually played at each step:
`vofocus run --video <folder> --video-sound`, or `record_start` and `record_stop` for
agents (`VOFOCUS_RECORDING=1`). It's the video's own sound track, copied to a WAV
(`<scenario>.wav`) and analyzed on the Mac:

```
PASS  Moving past both ends (edges.yml, 17 s)
    ✓ previous: Traits Heading
    ✓ next: Notifications Switch button off Double tap to toggle setting.
    ✓ next: Share Button Shares this page
    audio (experimental), in /tmp/videos: edges.wav
      previous: heard nothing; sounds: boundary (nothing further)
      next: heard "Notification.", cut off (1 of 9 words)
      next: heard nothing; sounds: focus moved
```

Agents get the same from `record_stop`, which reports what was heard after each call
since `record_start`, along with the video's path:

```
Heard (experimental; transcription can mishear clipped words):
  vo_move previous: heard nothing; sounds: boundary (nothing further)
  vo_move next: heard "Notification,", cut off (1 of 9 words); sounds: focus moved
Video: build/recordings/20261211-120502/screen.mp4 (24 s, 2.1 MB)
```

It's opt-in, with the recording, and transcribing adds a few seconds after it stops. A
recording stops on `record_stop`, on `runner_stop`, when the server exits, or after
`maxMinutes` (default 10), so nothing records unnoticed. A report after an automatic
stop still covers what was recorded. On a device, the recording comes from VOFocus's
broadcast extension (see the README's Screenshots and videos), over the cable or Wi-Fi.

`vofocus run --audio <folder>`, and the `audio_start` and `audio_report` tools, record
the audio alone, the ways described below, and report the same. On a device they're the
only way to hear VoiceOver's sounds (focus moves, the boundary bonk): a device's
recording comes from ReplayKit, whose sound has VoiceOver's speech but not its sounds.

The text the runner reports is what VoiceOver *meant* to say. The audio shows what
was actually spoken: speech cut off by the next change, speech never heard at all,
and VoiceOver's sounds (the boundary "bonk", focus moves, screen changes), which the
text doesn't include.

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

- **From a recording:** the broadcast extension's sound track: the sound every app
  plays, VoiceOver included, whatever the volume, never the microphone, over the cable
  or Wi-Fi, with no macOS permission. It has VoiceOver's speech but not its sounds.
  Turn on Do Not Disturb. The rest of this section is about `--audio` and `audio_start`
  on a device.
- **The phone's own output, over USB, the way QuickTime records an iPhone.** Not the
  phone's microphone or the Mac's.
- **But everything the phone plays,** not only VoiceOver: notifications and other apps
  too, which is why VOFocus asks you to **turn on Do Not Disturb** on the phone
  (`--audio` prints it; `audio_start` tells the agent to tell you). The phone's
  speaker is silent while recording.
- **Camera permission.** macOS files an iPhone's capture stream under camera access,
  as it does for QuickTime, and asks once for the app running VOFocus. The Mac's camera
  isn't used. Microphone permission isn't needed: tested with fresh apps, audio came
  through with camera allowed and microphone explicitly denied, and didn't with only
  microphone access.
- **What people see:** while the iPhone is recorded, macOS shows the green camera
  indicator in the menu bar, and Control Center lists the app running VOFocus under the
  camera icon, because the iPhone's stream counts as a camera. The Mac's camera isn't
  used. There's no microphone indicator (unless that app also has microphone access
  from something else).
- **Alternative without camera permission:** AirPlay mirroring to the Mac plays the
  phone's audio through a Mac process, which the Simulator's process tap could record
  with only system audio permission. It has to be started by hand on the phone each
  time and runs over Wi-Fi (more latency), so it isn't built yet.
- Transcribed on the Mac, as on the Simulator.
- **If a recording is silent,** check Camera access for the app running VOFocus, and
  that the phone isn't playing to Bluetooth headphones or a car. If the runner also
  stops a few seconds after `audio_start` (the connection to the phone drops when
  recording starts), the phone's audio is stuck: disconnect Bluetooth audio, restart
  the phone and plug it back in. On one phone that was the only fix: recording failed
  on every try until a restart, then worked.

## What it saves

For each scenario, in the folder (with `--video --video-sound`, beside the video):

| File | |
|---|---|
| `<scenario>.wav` | A recording's sound track, speech and sounds together (MCP: `screen.wav`, beside `screen.mp4`) |
| `<scenario>-speech.wav` | `--audio`: VoiceOver's speech, for listening to (device: `<scenario>.wav`, speech and sounds together) |
| `<scenario>-sounds.wav` | VoiceOver's sounds (Simulator only) |
| `<scenario>.json` (MCP: `report.json`, beside the recording, or in the build folder's `audio/<time>/` for `audio_report`) | Each step with what was reported, heard, cut off and the sounds; every word with its time; every sound with its file name and match score |

## How it works

- **Sounds** are found by matching the sounds recording against VoiceOver's own sound
  files, which the Simulator runtime ships (`VoiceOverTouch.app/Sounds`; read in
  place, never copied). Recorded on their own, real sounds match at 0.95–1.00; the
  threshold is 0.9. What each sound means is inferred from Apple's file names and
  when they play; Apple doesn't document them.
- **Speech** is matched to steps by content, not just time, because VoiceOver's audio
  lags the runner: a step often finishes before its speech is heard.
  Among equally good matches, each word goes to the step that started most recently
  before it; speech can't belong to a step that started after it began, except steps
  that only wait for speech (`speech`, `vo_speech`).
- **Sounds** go by time: VoiceOver plays them as soon as it acts, 0.1–0.2 s after a step.
- **"Heard speech that wasn't transcribed"** means the recording was loud enough for
  speech during the step but the transcriber returned no words, which happens with
  short isolated words ("Undo"). Listen to the recording.
- **On a device** speech and sounds arrive mixed in one recording. Sounds are matched
  against the files of the installed Simulator runtime with the phone's iOS version
  (or the newest), and still match at 0.97–1.00 when they don't overlap speech.
- **"But the recording heard …"** follows a failed `speech` step when the recording
  has the expected words around that step. The runner sees speech only through
  `currentSpeech()`, which is the last utterance VoiceOver *queued*, not the one it's
  speaking: when an app's announcement and VoiceOver's own speech (a switch's "on")
  are queued together, VoiceOver speaks both but the runner only ever sees the second.
  The hint doesn't change the result, since audio is experimental; it tells you the app
  did announce. Whole amounts match with or without zero cents ("$35.00" and "$35").
- **Cut off** means VoiceOver stopped mid-way and the next step's speech followed
  immediately.
- **VoiceOver restarts** as a new process when an app launches with VoiceOver, and
  speaks at once, so the recorder recognizes the new process directly (its executable,
  and the Simulator's launchd_sim as parent) and taps it within milliseconds.

## In CI

Tried on GitHub's hosted `xcode-27` runners (November 2026) with the workflow's
`audio` input. It doesn't work there yet:

- **System audio permission:** nobody can answer macOS's permission prompt, so the
  recordings are silent. Writing the permission into the TCC databases with `sudo`
  was tried: the system database accepted it, but the user database, where this
  permission applies, couldn't be changed. The workflow no longer tries.
- **Speed:** starting and stopping a recording blocks for minutes, apparently waiting
  on that prompt. VOFocus now stops recording for the rest of the run when starting
  takes over 20 seconds, and notes when a recording is silent.
- **Transcription:** on-device transcription reports that it doesn't support en-US on
  those machines, so there'd be no speech even with the permission. The sounds would
  still be found.

On a self-hosted Mac runner, run VOFocus once by hand from the same user and app
(such as Terminal) so the permission can be granted, then let CI use it.

## Limits

- macOS 26 or later. Devices over USB only (no Wi-Fi).
- On a device, sounds that overlap speech can be missed, and on some screens moving
  back from the first element repeats it instead of playing the boundary sound
  (others do play it).
- Every launch starts with "VoiceOver off. VoiceOver on.": the runner turns VoiceOver
  on for each launch.
- A `walk` first moves back to the first element, so its recording has that pass
  (in reverse order, ending with the boundary sound) before the walk itself.
- Unusual names are often misheard, and differently from run to run.
  Giving the transcriber the runner's reported speech as context helped little in
  testing, and would bias the recording toward what the runner already saw, so it
  isn't used.
- Transcription normalizes ("2" → "two") and mishears clipped words ("bezel" for
  "Basil"); comparisons allow for small differences. Listen to the WAV to judge
  pronunciation.
- The runner activates elements directly rather than with a real VoiceOver double
  tap, so speech VoiceOver would say on a double tap (and that could cut off an
  announcement) doesn't happen here.
- The sound server can only be recorded once it has played something, so the very
  first sound after a Simulator restart can be missed.
- Agent-driven runs move fast, so walks naturally cut each stop short.
