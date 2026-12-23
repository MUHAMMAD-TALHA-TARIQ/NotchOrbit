# Voice changer

The panel's Mic tab turns the microphone into a voice changer. Its settings are under
Settings › Microphone.

## What it does

A **Mic tab** beside it that turns the microphone into a
voice changer: pick one of fifteen effects (Normal, Deep, Chipmunk, Robot, Echo, Cathedral,
Radio, Alien, Monster, Underwater, Telephone, Megaphone, Stadium, Ghost, Villain), fine-tune pitch (±12 semitones) and effect amount,
watch a live level meter, click the microphone name to pick which mic to listen to, *Play Through* to hear yourself (wear headphones), *Record*
the changed voice to an .m4a, and *Stay On* to keep the playthrough running after the
panel closes. **Use as Mic** turns the changed voice into a microphone for calls:
NotchOrbit plays it into a virtual loopback device, publishes that to macOS as a device
called **Notch Orbit Mic** and makes it the system microphone, so FaceTime uses it
automatically; Teams, Zoom, Slack, Discord… pick "Notch Orbit Mic" (or
"Same as system") in their microphone setting. Your real microphone is put back when
you switch it off or quit. The loopback driver is [BlackHole](https://existential.audio/blackhole/) (free, open
source); if it isn't installed, Settings offers a one-click download that verifies the
package's checksum and opens the installer. The same toggle is in the menu-bar menu,
and it resumes at the next launch. **Echo cancellation** (on by default) captures your
real mic through Apple's voice processing, so the other side of a call playing from your
speakers isn't sent back to them with the effect on it. The output device (and, with
echo cancellation off, the microphone) is also selectable in Settings.

## Playing sounds, music and videos through the mic

Choose a folder under Settings › Microphone › **Sounds folder**. The Mic tab then lists
every audio file (mp3, m4a, m4b, aac, wav, aif, aiff, caf, flac) and video (mp4, m4v,
mov) in it and in the folders inside it, up to 500, by name, in a scrollable list above
the effects. Click one to play it; click it again, or another, to stop or switch.

The file is mixed in after the voice effects (`AVAudioPlayerNode` → the post-effects
mixer), so it is not pitch-shifted, and it goes wherever the voice goes: into the call
while Use as Mic is on, to the speakers with Play Through, and into a recording. With
Use as Mic on and no Play Through you will not hear it yourself. Mute does not stop
it (it mutes only your voice), and **Sound volume** sets how loud it is. A video's sound track is exported to a
temporary .m4a first when the audio reader can't open the file directly; that file is
deleted when playback ends. The microphone has to be running (the Mic tab open, or Use
as Mic on) for there to be anything to play into.

## Changing the sound of chosen apps

Settings › Microphone › "Change the sound of apps" lists the running apps with a
checkbox each. Tick a browser or a music player and what it plays is mixed into the
voice before the effects, so it comes out in the chosen effect: into a call while Use
as Mic is on, through the speakers with Play Through, and into a recording. You still
hear the original from the speakers. Your microphone stays on alongside it; Mute
silences only your voice.

- It needs Screen Recording access (System Settings › Privacy & Security › Screen &
  System Audio Recording); the sound comes from ScreenCaptureKit, limited to the ticked
  apps, as stereo at 48 kHz mixed to mono (`SystemAudioCapture`). The list shows the
  reason when it can't start.
- A ticked app that is not running is remembered; capture starts when it launches and
  stops when the last ticked app quits.
- Don't tick the app you are on a call in: the other person's voice would come back to
  them in the effect.

## The optional Notch Orbit Mic driver

Without it, "Use as Mic" needs BlackHole and other apps list two entries (BlackHole 2ch
and Notch Orbit Mic), the second of which only exists while NotchOrbit runs. The driver
replaces both with one permanent microphone.

```
cd Driver
./build-driver.sh                       # builds Driver/build/out/NotchOrbitMic.driver
./install-driver.sh --remove-blackhole  # installs it and removes BlackHole 2ch (asks for your password)
```

`./install-driver.sh` alone keeps BlackHole; `--uninstall` removes the driver. Core Audio
restarts during the install, so do it when you are not on a call, then quit and reopen
NotchOrbit.

- It is BlackHole 0.7.1 (commit `e2b22aa`), built with its own options: device 1 is
  input-only and named "Notch Orbit Mic" (UID `NotchOrbitMic_UID`); device 2 is a hidden,
  output-only feed (UID `NotchOrbitMic_2_UID`) that NotchOrbit finds by UID and plays
  into. The two share one buffer. Sample rates 44.1 and 48 kHz.
- One source change: the devices report the USB transport type instead of "virtual",
  because WhatsApp leaves virtual and aggregate devices out of its microphone list.
  Whether WhatsApp then lists it, and whether it gets sound from it, is not established.
- It is ad-hoc signed and built for this Mac. BlackHole is GPL-3.0: shipping this driver
  with NotchOrbit needs a licence from Existential Audio.
- NotchOrbit uses the driver whenever its microphone is listed and its feed resolves,
  and never captures from it.

## Mute, Noise Gate and Boost

Three switches above the Mic tab's bottom row (also in Settings › Microphone):

- **Mute** sends silence to calls and playthrough while the microphone keeps running, so
  unmuting is instant. It is cleared when NotchOrbit starts.
- **Noise Gate** closes when the microphone drops below about −44 dBFS and opens again
  above about −38 dBFS, staying open for 180 ms after the last sound so words aren't
  clipped.
- **Boost** adds 6 dB and limits peaks to −1 dBFS.

## Using the changed voice on calls

1. Install a loopback audio driver. Settings › Microphone shows whether one is present
   and offers a one-click install of [BlackHole 2ch](https://existential.audio/blackhole/):
   NotchOrbit downloads the publisher's package, checks its SHA-256 and opens the
   installer (macOS asks for your password; a driver cannot be installed silently).
   Loopback, VB-Cable and Soundflower are recognised too.
2. Turn on **Use as Mic** in the Mic tab, in Settings, or in the menu-bar menu.
3. FaceTime follows the system microphone automatically. In Teams, Zoom, Slack, Discord
   choose **Notch Orbit Mic** (or "Same as system").

### WhatsApp and other apps that use Apple's voice processing

WhatsApp's microphone menu does not list Notch Orbit Mic, and nothing NotchOrbit does
can make it. Observed on 2026-12-12 with Use as Mic on and Notch Orbit Mic as the system
microphone: WhatsApp's in-call menu listed only the AirPods (Bluetooth), the iPhone
Continuity microphone and the built-in microphone. It left out all three software
devices on the Mac — Notch Orbit Mic (an aggregate, transport type `grup`), BlackHole
2ch and Microsoft Teams Audio (both `virt`) — and its "Use system setting" entry named
the AirPods, not the system microphone. So WhatsApp hides virtual and aggregate devices
as a class; a renamed loopback driver would be hidden in the same way.

Separately, Apple's voice-processing audio unit (`VoiceProcessingIO`, which call apps
commonly use for echo cancellation) did not pass the loopback's audio in a test on
macOS 27.2: with speech playing into BlackHole at a peak of 0.70, a plain input unit read
0.70 from it, while the voice-processing unit read exactly 0 with BlackHole 2ch as the
system microphone and 0.007–0.018 (the same with and without the speech) with the
aggregate as the system microphone. An app built on that unit will therefore send
silence from this microphone whatever it is called. Whether WhatsApp is such an app has
not been established.
4. Keep your speakers or headphones as the output device. Do not select the loopback
   device as an output anywhere.

Your real microphone is restored when you switch the feature off or quit. To hear what
the call hears, switch **Play Through** on: a second engine reads the microphone other
apps read (through a private aggregate device pairing it with the system output) and
plays it there in 512-frame steps, about 11 ms each way at 48 kHz. If that engine can't
start, a copy from the level meter's tap is played instead, about a tenth of a second
late. Use headphones, or the microphone picks it up.

## How it works

- Voice effects run on two engines. The capture side owns the microphone: with echo
  cancellation it is Apple's `VoiceProcessingIO` audio unit driven directly (echo
  cancellation, noise suppression and gain control, with the system default output as the
  echo reference — it cancels audio played by *other* processes, i.e. the other side of a
  call). Its input side is pinned to the real microphone (`kAudioOutputUnitProperty_CurrentDevice`
  on the input scope, element 1) because the system default input is the loopback device
  while "Use as Mic" is on; the unit needs ~0.5 s between that and initialisation or its
  input side never starts, so the start is delayed, verified and retried. Otherwise the
  capture is an AVAudioEngine input node on the chosen mic. `AVAudioEngine`'s own `setVoiceProcessingEnabled` fails to initialise on
  Apple-silicon MacBooks under macOS 27, which is why the unit is used bare. Either way
  the frames go into a small ring buffer that an `AVAudioSourceNode` in the playback
  engine drains into the effect chain and out to the chosen output device (one device
  buffer of latency, ~10 ms). AVAudioEngine won't feed the
  input node into a converter-type unit such as `AVAudioUnitTimePitch`, which is the other
  reason for the split. The macOS reverb only renders stereo, so the chain is mono up to
  the reverb and stereo after it. An I/O unit serves both directions from a single device,
  so an output-only device (speakers) or a non-default mic is wrapped in a private
  aggregate device for the duration.
- Mute, the noise gate, boost and its limiter (`VoiceDynamics`) run on the samples as the
  playback engine's source node takes them from the ring buffer, before the effects. With
  all of them off the samples are not touched.
- A running chain is checked every two seconds. A stopped playback engine is started
  again in place; one that is still not taking audio at the next check, or a microphone
  that has delivered nothing for two checks, gets the chain rebuilt. A chain that fails
  while "Use as Mic" is on is retried with a growing delay (`VoiceRecovery`) and at once
  when the default devices change.
- "Use as Mic" needs a loopback driver because only an audio driver can present a new
  input device to other apps. NotchOrbit looks for BlackHole, Loopback, VB-Cable or
  Soundflower (a device with both an input and an output side), plays the processed voice
  into it, publishes a public aggregate device named "Notch Orbit Mic" (UID
  `com.talha.NotchOrbit.microphone`) that wraps it — so other apps' pickers show
  NotchOrbit's name instead of the driver's — and sets that as the system default input
  (FaceTime's microphone picker *is* the system default). Public aggregates survive the
  creating process, so the device is reused if it already exists and removed on disable,
  quit and at launch when the feature is off. NotchOrbit's own capture is always pinned to a real microphone, and the
  capture restarts when the default devices change, so the loopback device can never feed
  back into itself. The real mic is restored on disable, quit and at launch.

## Troubleshooting

| Symptom | Likely cause |
|---|---|
| "Needs a virtual audio device" | No loopback driver installed; install BlackHole from Settings › Microphone |
| Callers hear an echo of themselves | Echo cancellation is off, or you are on speakers with it off; turn it on or use headphones |
| You can't hear the call | The system output is the loopback device; pick your speakers in System Settings › Sound › Output |
| Feedback squeal with Play Through | Speakers feeding the microphone; use headphones |
| Echo cancellation fails to start | The voice carries on without it by itself; the Mic tab header shows which microphone is in use |
| The call hears nothing | Check Mute in the Mic tab. If the Mic tab header shows an error, the chain is retried by itself while Use as Mic is on (after 2, 4, 8, 15, then every 30 s, and whenever the audio devices change) |
| The app you call from lists "BlackHole 2ch" as well as "Notch Orbit Mic" | Expected: the loopback driver's own device can't be hidden. Pick Notch Orbit Mic |
| The app lost Notch Orbit Mic after NotchOrbit restarted | The device only exists while NotchOrbit runs with Use as Mic on; pick it again in that app |
