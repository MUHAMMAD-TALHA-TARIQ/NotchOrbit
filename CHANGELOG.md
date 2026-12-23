# Changelog

## 3.1.0 — 2026-12-23

A 3D background for Face Transform, from built-in sets or your own model and with or
without the face swap; widgets you choose for the panel; every settings page inside the
notch; and a long list of voice changer additions and fixes.

- **Your own 3D model as the background.** *Add 3D Model…* (Settings › Camera & Face
  Swap › 3D background) takes a `.usdz` file and lists it after the built-in sets, in
  Settings and in the Camera tab's ⋯ menu. NotchOrbit fits the model to the picture, with
  Zoom, Turn and Height sliders and a preview, and plays its animation in a loop. Up to
  12 models of up to 100 MB each; a model that cannot be loaded never lets your room
  show. Add models only from sources you trust: NotchOrbit reads the file itself.
- **The 3D background without the face swap.** A new *Swap my face* switch (Settings ›
  Camera & Face Swap, and *Face Swap* in the Camera tab's ⋯ menu) is independent of the
  3D background. With the swap off and the background on, **Start Background** runs a
  session that shows your own face in front of the set, on the output feed, in photos
  and on the virtual camera, with no face to choose, no confirmation and no badge,
  because no face is changed. The swap can be switched off during a face session without
  a gap; switching it on always goes through the confirmation card. Needs the matching
  deep-facial update.
- **A 3D background for Face Transform.** Settings › Camera & Face Swap › *Replace my room
  with a 3D set* (also in the Camera tab's ⋯ menu) cuts you out of the camera picture
  and draws a set behind you during a session: a studio, a night skyline or a planet in
  orbit, each built in code, moving slowly and shifting a little as you move. The output
  feed, saved photos and the virtual camera show it, and it can be switched on, off or
  to another set while a session runs. The face server is unchanged, so the AI
  TRANSFORMED badge is drawn exactly as before. If the set can't be drawn the session
  stops rather than show your room. It adds 22 to 28 ms a frame on an M1 Pro, depending
  on the picture size (28 ms at 1280×720 in a session with the real camera, which still
  reached the virtual camera at 30 frames a second), and nothing while it is off.
- **The Mic tab's buttons work after maximizing or restoring.** When the panel changed
  size, only the tab's header (the level meter) was redrawn; the effect chips and
  buttons on screen were the old drawing stretched to the new size, while clicks were
  tested against the new layout, so a click on a button missed it. Every custom-drawn
  tab now redraws when its size changes.
- **Maximize and restore answer at once.** The settings inside the maximized panel were
  built in the click that maximized it and torn down in the click that restored it,
  which froze the panel before the animation could start. They are now built and
  removed after the animation. Measured on the Mic tab: maximize blocked the app for
  about 60 ms (280 ms the first time) and now 12 ms (83 ms the first time); restore
  about 34 ms and now 25 ms.
- **Play Through during Use as Mic is no longer a tenth of a second late.** The copy
  you hear came from the level meter's tap, which hands sound over 100 ms at a time.
  It is now read straight from the microphone other apps read and played on the
  system output in 512-frame (about 11 ms) steps, and follows the output when it
  changes (headphones connected). The old path remains as a fallback.
- **Hear yourself while Use as Mic is on.** The voice was only played into the
  microphone other apps read, so nothing came out of your speakers or headphones. Play
  Through now plays a copy on the system output in that case (about a tenth of a second
  behind), at the Play Through volume. Switching Use as Mic on no longer switches Play
  Through on by itself.
- **A faster, more responsive notch.** The panel opens, closes and maximizes in 0.22 s
  (was 0.32 s) and its content fades in sooner; tabs highlight under the pointer, flash
  when clicked and fade into each other; Escape steps back one level (maximized →
  normal → closed) when the panel has the keyboard. The maximized panel is wider
  (960 pt, was 800), and the Mic tab's sound list shows four columns there.
- **Change the sound of chosen apps.** Settings › Microphone has a scrollable checkbox
  list of the running apps. The sound of each ticked app (a video in a browser, music)
  goes through the voice effects together with your voice, and out wherever the voice
  goes (Use as Mic, Play Through, a recording). It needs Screen Recording access.
  Nothing is captured while no ticked app is running.
- **Mute only mutes your voice.** Sounds from the sound list and the ticked apps' sound
  keep playing while Mute is on.
- **A disconnected headset no longer leaves the voice silent.** When the chosen
  microphone was gone, the first device in the list was used; that could be an iPhone
  Continuity microphone, which delivers nothing. The built-in microphone is now
  preferred, then other real microphones, with an iPhone last.
- **Use as Mic no longer goes silent when Play Through is off.** The chain played at
  volume 0 unless Play Through was on, so switching it off while Use as Mic was on sent
  silence to every call. Use as Mic now always sends the voice, at full level.
- A "Notch Orbit Mic" aggregate left behind after its loopback driver was removed is now
  cleaned up (it showed as a second, dead entry).
- **Optional "Notch Orbit Mic" driver.** `Driver/build-driver.sh` builds a loopback
  driver (BlackHole 0.7.1 at a pinned commit, GPL-3.0, with its build-time options and a
  one-line patch) that shows other apps a single microphone called Notch Orbit Mic and
  reports it as a USB device, because WhatsApp hides virtual ones.
  `Driver/install-driver.sh` installs it (administrator password; Core Audio restarts).
  When it is installed NotchOrbit plays the voice into its hidden feed device instead of
  publishing an aggregate around BlackHole; without it nothing changes.
- **Play sounds, music and videos through the mic.** Choose a folder under Settings ›
  Microphone › Sounds folder and the Mic tab lists every audio and video file in it (and
  in the folders inside it, up to 500) in a scrollable list above the effects: two
  columns, four when maximized. Click one to play it into your voice, click it again to
  stop. It goes wherever the voice goes: the call while Use as Mic is on, the speakers
  with Play Through, and a recording. Voice effects are not applied to it, Mute does
  not stop it, and Sound volume in Settings sets its level. Videos play their sound track.
- The expanded window is taller (500 pt) so the Mic tab is no longer cut off at the
  bottom; the test that guards this now checks every tab, not only the camera.
- **Voice changer keeps a call alive.** While "Use as Mic" is on, a start that failed
  (a Bluetooth headset still switching to call mode, a microphone that wasn't ready, the
  audio devices changing too often) used to stay failed, and the call heard silence until
  the feature was switched off and on. It is now tried again after 2, 4, 8, 15 and then
  every 30 seconds, and straight away when the audio devices change. If echo cancellation
  can't start, the voice carries on without it instead of stopping. A playback engine
  that reports running but has stopped taking audio is rebuilt. With echo cancellation
  on, macOS is asked for the least possible lowering of other sound (the call itself).
- **Five more voice effects**: Telephone, Megaphone, Stadium, Ghost and Villain (fifteen
  in all).
- **Mute, Noise Gate and Boost** in the Mic tab and Settings › Microphone. Mute sends
  silence to calls and playthrough without stopping the microphone, and is cleared at
  launch. Noise Gate cuts background noise between words. Boost makes the voice 6 dB
  louder with a limiter so it can't clip. With all three off they cost nothing: the
  samples are passed on untouched.
- **The Mic tab fits its panel.** In the small panel the effects sit five to a row with
  two rows of buttons; maximized they spread to eight larger chips per row and a single
  row of buttons. Chips take the height that is left, a button too narrow for its words
  shows its symbol alone, and the level meter narrows with the tab.
- The Use as Mic instructions no longer say WhatsApp can pick Notch Orbit Mic: its
  microphone menu does not list the device. docs/VOICE_CHANGER.md records why and what
  was measured.
- The voice level is only measured while the Mic tab is showing it, not while the voice
  only feeds a call.
- **Settings inside the notch.** The panel's tab row now ends with a maximize button
  (it replaces the gear). Clicking it stretches the panel to 960 pt wide and shows every
  settings page below the open tab, so nothing needs the separate window (still in the
  menu-bar menu). While maximized the panel stays open when you click elsewhere; click
  the button again to shrink it or the gauge to close it.
- **Widgets.** A new Settings › Widgets page lists what the expanded notch holds. Remove
  any of System Stats, Weather, Microphone, Camera, Screenshot and Screen Recording with
  −, and add them back with +. The panel always keeps one tab. Drag a widget in that
  list to change its place in the tab row; buttons can sit between tabs, new widgets go
  to the end, and the panel opens on the first tab in the list.
- **Network speed in the Stats tab.** A NET chip next to the other readings shows the
  download speed; click it for download and upload speed now, a one-minute graph of both
  and how much moved while the tab was open. Read from the system's interface counters,
  only while the Stats tab is open.
- **Clock & Calendar**, a new widget to add: the time, the date and this month's calendar.
- **Four more widgets to add** under Settings › Widgets:
  - **Timer**: a countdown with preset lengths (1–60 min, or −/+ a minute up to three
    hours), pause and reset. It keeps running with the panel closed, shows the time left
    on its tab, and chimes three times when it ends.
  - **Notes**: a scratchpad that saves itself as you type, to
    `~/Library/Application Support/NotchOrbit/notes.txt`. The panel takes the keyboard
    while this tab is open, without bringing NotchOrbit in front of the app you are in.
  - **Clipboard History**: the last 20 pieces of copied text; click one to copy it again.
    The clipboard is only watched while this widget is in the panel, the history is kept
    in memory only, and copies that a password manager marks as secret are skipped.
  - **Keep Awake**: a button that stops the display sleeping while it is on.
  - **Radar**: a dial with a sweeping beam showing what is around: Bluetooth devices,
    Wi-Fi networks in range and the devices on your own network, with counts and the
    nearest ones by name and signal strength. A blip's distance from the centre is its
    signal strength; radios don't report direction, so each device just keeps a fixed
    slot. The three counts are the filter: click one to hide or show that kind. Click a
    device in the list or on the dial for its details (signal, rough Bluetooth distance,
    maker, Wi-Fi channel and security, IP and hardware address, how long it has been
    around). It scans only while its tab is open and asks for Bluetooth (and Local Network)
    access the first time; it sends one byte to your router each time the tab opens, which
    is what makes macOS offer the Local Network choice. A Mac has no cellular radio, so phones on cellular only show
    up through their Bluetooth, hotspot or Wi-Fi presence.
  - **Colour Picker**: the system eyedropper for any colour on screen. The hex is copied
    as you pick; the tab shows hex, RGB and HSL (click one to copy it) and your last 14
    swatches, which are kept between launches.
  With many widgets the icon tabs narrow so the row still fits the normal panel; with
  nearly all of them the Stats tab becomes an icon too.
- **Face Transform**: the folder chooser in Settings › Camera & Face Swap now refuses a
  folder that isn't the deep-facial project and says why, instead of saving it and failing
  later when a session starts.
- **Voice changer no longer blocks the app.** Building, starting and stopping the audio
  engines and every CoreAudio device query now run on their own queue instead of the main
  thread (a start measured 2.4 s with a Bluetooth microphone and echo cancellation). A
  start that never completes is reported after 12 s, a running chain is checked every two
  seconds and recovers from a stopped engine or a silent microphone, and restarts are
  limited to five in twenty seconds so a flapping device can't loop. The Camera tab's
  level meter starts off the main thread too.
- **Lower standing voice delay.** When the microphone's clock runs ahead of the output's,
  the backlog is trimmed at 4096 frames back to 1024 instead of filling the whole buffer
  (about 170 ms at 48 kHz) and staying there.
- **Face Transform sends frames faster and can't hang.** Camera frames are scaled and
  compressed by VideoToolbox (3.2–3.9 ms a frame, was 7.8–11.3 ms). The 30-a-second limit
  no longer drops frames that arrive a hair early. A server that stops answering is probed
  with two frames per 1.5 s instead of being sent every frame, and the session ends with a
  message when the server doesn't accept it within 10 s, or stops answering (or the
  camera stops) for 8 s.
- The microphone other apps see while "Use as Mic" is on is now called **Notch Orbit Mic**
  (was "NotchOrbit Microphone"); a device left under the old name is replaced.
- Unit tests (`swift test`) for the folder check, the widgets (timer, notes, clipboard,
  keep awake, radar), the tab row, the maximized
  panel's sizes, the face send gate, encoder and watchdog, and the voice ring buffer,
  restart limit and health check.

## 3.0.0 — 2026-11-27

Screen Ripple, a new feature with its own Settings page. It is off by default: until
you switch it on NotchOrbit does not look at the screen or listen to the Mac's sound,
and creates none of the objects the feature uses.

- **Shockwave**: a ring of light crosses every display, bending what is on screen as it
  passes (one wave shared by all displays, so it travels from one to the next). Set it
  off with ⌃⌥T (from the top of the screen) or ⌃⌥R (at the pointer), from the menu-bar
  menu, or from Settings › Screen Ripple.
- **AirDrop**: a file arriving in Downloads over AirDrop ripples from the centre of the
  screen and shows what arrived in a Quick Look card with Open and Show in Finder.
- **Lock and unlock**: a ripple when the Mac locks and another when it unlocks. The
  ripple is drawn over the lock screen itself, as light only; anything received over
  AirDrop while locked waits for the unlock before its card appears.
- **Ripple with music**: NotchOrbit finds the beat in whatever the Mac is playing and
  draws to it. Four effects, plus Shuffle: *Liquid Glass Rings*, *Soap Bubbles*, *Rain on
  Water* (all three bend a live picture of the screen) and *Aurora Glow* (light only).
  Bass hits make the large gesture and step the colour round the wheel; snares and
  hi-hats answer with a smaller one in the opposite colour; harder hits are larger.
- The sound is analysed as it plays and never recorded or stored. Both the sound and
  the picture of the screen come through the Screen Recording permission.
- `NOTCHORBIT_DEBUG_RIPPLE=1` (with `NOTCHORBIT_DEBUG=1`) switches the feature on for one
  run and logs how much of the screen each effect changed.

Known limits: the lock-screen ripple relies on private window-server calls and may stop
working in a later macOS (the rest of the feature is unaffected); the one-shot shockwave
bends the screen on macOS 14 or later and is light only on macOS 13; while music plays
the effects use a live capture of each display, which costs some CPU and shows the
system's screen-recording indicator. The app is 3.7 MB and the DMG 2.3 MB.

## 2.0.1 — 2026-11-13

- Settings › General › About shows "Developed by Muhammad Talha Tariq", a link to the
  source code and the licence; the developer credit is also in the Settings sidebar.

## 2.0.0 — 2026-11-13

- Face Transform (Settings › Camera & Face Swap, off by default): the Camera tab can show
  you as an enrolled identity, using the local deep-facial server. Input and output
  feeds side by side with a control row (Transform, face picker, Enroll Face, more),
  per-session consent card, native enrolment window with the consent attestations, live
  option changes, snapshot of the transformed frame,
  optional output to the server's virtual camera with "Keep running", a Stop item in the
  menu-bar menu, and server start / stop from NotchOrbit. The server's AI TRANSFORMED
  badge is on every transformed frame.

- The version is shown at the top of the menu-bar menu (and in the status item's
  tooltip), as well as in Settings.
- `build.sh` uses an installed Xcode when the Command Line Tools are selected (SwiftUI's
  macros need Xcode's compiler plugin).
- Screenshots of Face Transform (Camera tab, Settings page, Enroll Face window) rendered
  by `Tools/render-screenshots.swift` with stand-in feeds.
- Open-source release: MIT licence, restructured README, documentation under `docs/`,
  contributing and security notes, and a GitHub Actions build.
- Settings: one page per feature. The Mic tab's options moved from System Stats to a
  new Microphone page, the Camera tab's options joined Face Transform on Camera & Face
  Swap, and the capture folder moved to General. The descriptive "Expanded panel" rows
  and the duplicate session row were removed. The voice engine and audio device lists
  are no longer loaded just by opening the System Stats page.
- Face Transform memory: the camera session and video output only exist during a
  session, frames are encoded with VideoToolbox + ImageIO instead of Core Image, the
  output feed is decoded at display size, and frames no longer queue up for the main
  thread (one slot, newest wins). A live session costs about 7 MB in the engine, down
  from about 15 MB, and creating the engine costs nothing measurable.

## 1.3.0 — 2026-11-09

Performance and footprint release. No new features; behaviour is unchanged unless
noted.

### Measured (14" MacBook Pro + two external displays, stats and weather on, headless)

| | 1.2.0 | 1.3.0 |
|---|---|---|
| Footprint, idle, Use as Mic off | 21 MB | 19 MB |
| Footprint, panel open on Stats tab | 30 MB | 26 MB |
| Idle CPU after 40 s (Use as Mic on) | 3.5 % | 0.1 % |
| Overlay window surface, built-in display | 1728 × 360 pt | 548 × 52 pt |
| Overlay window surface, each external display | 2560 × 360 pt | 548 × 78 pt |
| App bundle | 3.6 MB | 2.7 MB |
| DMG | 5.3 MB | 2.1 MB |

With "Use as Mic" and echo cancellation on, Apple's voice-processing unit adds about
45 MB of its own (a noise-suppression model) in either version; that is the largest
single cost of the app and is outside NotchOrbit's code.

### Memory

- Overlay windows now cover only the overlay (a strip around the notch or island),
  growing while the panel is expanded, instead of the full display width at the
  panel's height; the overlay shape layer is sized to the shape rather than the window.
- The expanded panel and its tabs are built on first use. The camera tab's capture
  session, preview layer and audio engine are released whenever the panel closes.
- The Settings window (SwiftUI) is released when closed instead of staying resident.
- Core Location is only started by weather mode with "Current location" or by the
  Settings privacy rows; a chosen city never loads it.
- The audio HAL and voice engine are only touched by features that use them. Launch
  and quit no longer query audio devices unless "Use as Mic" has been used before.
- The unused animated-image playback code was removed.

### CPU and energy

- Stats sampling pauses while the displays sleep.
- The GPU reading reads one IO registry property per accelerator (matched once)
  instead of copying every property of every accelerator every tick.
- Settings writes are coalesced (one write per half second of changes instead of one
  per slider tick); pending changes are flushed on quit.
- Panel icons are rasterised once and cached; they were re-rendered from their vector
  form on every redraw. The Mic tab only redraws its header for level-meter ticks,
  and the Camera tab's level meter updates at most 30 times a second.
- The debug flag is read once instead of copying the process environment on every
  mouse move and stats tick.
- The webcam preview runs at 720p rather than the camera's native resolution.

### Storage

- App icon: 1.5 MB → 0.77 MB. The generator now renders in 16-bit and converts to
  8-bit without the gradient dithering that bloated the PNG layers.
- DMG background: the two PNGs (1.5 MB, with the 2x copy never used by Finder) are
  replaced by one 0.37 MB HiDPI TIFF that is sharp on Retina displays.
- Release builds use `-Osize` and are fully stripped (universal binary about 11%
  smaller); `ARCHS=arm64 ./build.sh` gives a single-architecture build at half the
  size. The DMG is LZMA-compressed. `./build.sh clean` removes build products.

## 1.2.0

- Mic tab: voice effects, playthrough, recording, "Use as Mic" via a loopback driver
  with echo cancellation.
- Weather tab and full-screen weather scenes.
