# Architecture

NotchOrbit is a single SwiftPM executable target with no third-party dependencies. It
uses AppKit for the overlay and panel (hand-drawn views), SwiftUI for the Settings and
Enroll Face windows, AVFoundation for the camera, AVAudioEngine and Core Audio for the
voice changer, and URLSession for the weather and the face server.

## How the overlay works

- Each display gets one transparent, click-through `NSPanel` above the menu bar
  (`OverlayWindow`), sized to the overlay only: a strip around the notch or island that
  grows while the panel is expanded.
- `NotchGeometry` finds the hardware notch from the screen's safe area, or defines a
  virtual island for displays without one. `NotchShapeBuilder` turns the shape
  parameters into a `CGPath` drawn by a shape layer.
- `OverlayView` positions the circles, swallows clicks that land on the overlay and
  lets everything else through. Clicking the gauge expands the shape into a panel
  hosting `StatsPanelView`.
- `StatsPanelView` draws the tab row and builds each tab's view on first use. The
  camera pipeline is released whenever the panel closes.
- Settings are one `Codable` struct (`AppSettings`) stored as JSON in `UserDefaults`
  under `NotchOrbit.settings`. Stored JSON is merged over the current defaults, so
  settings saved by an older version keep loading. Writes are coalesced.

## Project layout

```
Package.swift                  SwiftPM manifest (executable target)
Info.plist                     bundle metadata (LSUIElement = menu-bar app)
build.sh / run.sh / make-dmg.sh  assemble NotchOrbit.app, launch, package a DMG
Assets/                        app icon, DMG background (HiDPI TIFF), sample GIF (from Tools/generate-assets.swift)
CHANGELOG.md                   release notes
NotchOrbit.entitlements        hardened-runtime entitlements used with SIGN_IDENTITY
Sources/NotchOrbit/
  main.swift                   app bootstrap
  AppDelegate.swift            status item, menu, first-launch defaults, Settings window lifetime
  Debug.swift                  NOTCHORBIT_DEBUG flag (read once) and debugLog
  Settings.swift               model, UserDefaults store (writes coalesced)
  NotchGeometry.swift          one overlay target per display: real notch or virtual island
  NotchShapeBuilder.swift      CGPath for the overlay shape
  OverlayWindow.swift          transparent click-through NSPanel above the menu bar
  OverlayView.swift            draws the shape and positions the circles; sizes the window to the overlay
  CircleDiscView.swift         plain tinted disc
  StatViews.swift              stats mode circles: ring gauge (left) and emoji badge (right)
  StatsPanelView.swift         expanded panel: the chosen widgets' tabs and buttons, maximize (settings in the notch); tabs built on demand
  PanelDrawing.swift           tinted SF Symbol cache and text helpers shared by the panel views
  ToastView.swift              fading confirmation message used by the panel and camera view
  ClockPanelView.swift         Clock tab: time, date and month calendar
  CountdownTimer.swift         Timer widget's countdown state and TimerCenter (keeps it running with the panel closed, chimes at the end)
  TimerPanelView.swift         Timer tab: ring, preset lengths, start / pause / reset
  NotesPanelView.swift         Notes tab: scratchpad saved to Application Support (NotesStore)
  ClipboardHistory.swift       Clipboard tab: recent copied text, the pasteboard monitor (runs only while the widget is in the panel) and its list
  RadarModel.swift             Radar widget: devices found, signal smoothing, where a blip goes on the dial, ARP table parsing
  RadarScanner.swift           Radar widget's scanning (CoreBluetooth, IOBluetooth, CoreWLAN, arp), running only while the tab is open
  RadarPanelView.swift         Radar tab: dial with sweep, counts that filter by type, nearest devices, and a device's details
  ColorPicker.swift            Colour Picker widget: colour notations, swatch history, the eyedropper and its tab
  NetworkSpeed.swift           network speed in the Stats tab (NET chip): interface counters, rates, the sampler (only while the tab is open) and its view
  KeepAwake.swift              Keep Awake button: IOKit power assertion against display sleep
  CameraPreviewView.swift      AVCaptureSession webcam preview, photo / screenshot / record buttons
  FaceTransform.swift          Face Transform engine: finds / launches the deep-facial server, identities, enrolment, live WebSocket session, camera frames out and transformed frames back; session watchdog (connect timeout, stalled server or camera)
  FaceFrameEncoder.swift       camera frame → JPEG through VideoToolbox (ImageIO fallback); the gate that limits frames sent to the server
  FaceBackdrop.swift           Face Transform's 3D background: person mask (Vision), set (SceneKit) and composite (Metal) on each frame before it is encoded; the parallax, the fail-closed rule and the session object that applies it
  BackdropScenes.swift         the built-in 3D sets (Studio, Skyline, Orbit), built in code with no asset files, and the set made from an imported model (scaled, placed, lit, its animation looped, its sound removed)
  CustomBackdrops.swift        an imported 3D model, the choice between a built-in set and a model, and the maths that fits a model to the picture
  CustomBackdropLibrary.swift  what may be imported (.usdz, 100 MB, 2 million triangles, 12 models), where files are kept, removing and pruning them
  CustomBackdropViews.swift    Settings rows for imported models: preview, Zoom / Turn / Height, Add and Remove
  FacePanelViews.swift         Camera tab face UI: output feed, consent card, control row (Transform, face picker, Enroll, more) and the Enroll Face window
  ScreenCaptureService.swift   screenshots and recordings via /usr/sbin/screencapture
  MicLevelView.swift           AVAudioEngine input tap drawn as a segmented level meter
  VoiceChanger.swift           Mic tab engine: mic → sink/ring buffer → pitch, distortion, EQ, delay, reverb → output; recording; device aggregate; virtual microphone (loopback + default input); engines live on their own audio queue (never the main thread), with a start timeout, health check and restart limit
  BlackHoleInstaller.swift     downloads the BlackHole 2ch package, verifies its SHA-256 and opens Installer
  MicPanelView.swift           panel Mic tab: effect grid, pitch / effect / volume sliders, playthrough, record, stay-on
  SystemStats.swift            CPU / memory / GPU / disk / battery / app-count sampler
  WeatherService.swift         Open-Meteo fetch + Core Location / city search, WMO code → condition
  WeatherBadgeView.swift       weather mode badge (right): temperature + condition capsule
  WeatherPanelView.swift       panel Weather tab: animated scene, details, hourly curve
  ScreenRipple.swift           Screen Ripple controller: triggers, one overlay window per display, beat → effect pieces
  RippleRenderer.swift         Metal renderer and shader: the shockwave plus up to 24 effect pieces (rings, bubbles, glows)
  ScreenStill.swift            one still of a display for the shockwave to bend (ScreenCaptureKit, macOS 14+)
  LiveScreen.swift             live picture of a display as a Metal texture, for the music effects
  MusicListener.swift          system audio via ScreenCaptureKit and beat detection by spectral flux
  LockScreen.swift             lock state, and the private SkyLight calls that put a window above the lock screen
  AirDropWatcher.swift         spots files that arrive in Downloads over AirDrop
  AirDropPreviewPanel.swift    Quick Look card for what arrived
  HotKey.swift                 system-wide shortcuts through Carbon (no Accessibility permission)
  SettingsView.swift           SwiftUI settings: sidebar pages, previews, emoji field, privacy & reset
  SettingsWindowController.swift
```

## Footprint

NotchOrbit is built to stay out of the way when idle:

- The overlay window is only as large as the overlay itself (a strip around the notch,
  grown while the panel is open), and the shape layer is sized to the shape, not the
  window. Panel tabs are created when first opened; the camera pipeline is released
  whenever the panel closes, and the Settings window is released when it closes.
- Core Location, the audio HAL and the voice engine are only loaded by the features
  that use them (weather for the current location, the Mic tab / Use as Mic).
- Stats sampling pauses while the displays sleep; the GPU reading fetches one IO
  registry property instead of copying every accelerator property each tick; settings
  writes are coalesced; mouse tracking rejects most moves with one bounds check.
- "Use as Mic" with echo cancellation keeps Apple's voice-processing audio unit running
  for the whole session. That unit brings its own noise-suppression model and accounts
  for most of the memory in that mode; turn echo cancellation off if memory matters
  more than call quality.

Screen Ripple creates nothing while it is off: no Metal device, capture stream, hotkey or
folder watcher. With it on, the overlay windows and renderer exist from the first ripple
and draw only while something is playing; with *Ripple with music* on, a small audio
stream runs all the time and the per-display picture streams run only while there are
beats.

Face Transform adds nothing while it is off. With the feature on and idle, the engine
holds no camera or GPU resources; during a session it costs about 7 MB in NotchOrbit.
The face server is a separate process and holds about 1 GB of models while it runs.

The 3D background exists only while a session runs with it switched on: the stage, its
SceneKit scene, Metal textures and Vision request are built when the session starts (or
when it is switched on mid-session) and freed when the session closes or it is switched
off. At most three output frames exist at once.

An imported model is read from disk when a session starts with it chosen or switches to
it, on the capture queue (about 0.4 s for an 86 MB file, during which no frame is sent),
and stays in memory for as long as it is shown. Moving its sliders does not read the
file again. The preview in Settings reads its own copy.

## Implementation notes

- The hardware notch can't be hidden; the overlay paints black over the menu bar
  around it so it *looks* wider, taller, squarer or pill-shaped.
- Set `NOTCHORBIT_DEBUG=1` when launching the executable to log the detected
  geometry and each stats sample to stderr. Add `NOTCHORBIT_DEBUG_TAB=mic` (or `stats`,
  `weather`, `camera`) to open the panel on that tab right after launch.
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
- Face Transform talks to the deep-facial server over `http://127.0.0.1:<port>` (health,
  identities) and `ws://127.0.0.1:<port>/ws/live`: a JSON `start` message carrying the
  identity, the performer's consent for that session, options and the virtual-camera
  request, then camera frames as JPEG (at most two in flight, 30 a second) and replies of
  `[u32 header length][JSON stats][JPEG]`. The server refuses a session without the
  consent flag, and NotchOrbit only sends it from the confirmation card. The transformed
  feed is shown unmirrored so the badge reads correctly. While a session runs the engine
  owns the camera; the tab's own session is stopped and its preview layer shows the
  engine's session as the input feed (unmirrored, to line up with the output). A server NotchOrbit
  launched logs to `~/Library/Logs/NotchOrbit/face-server.log`. `Info.plist` allows
  cleartext to local addresses only (`NSAllowsLocalNetworking`).
- The 3D background is drawn in NotchOrbit before the frame reaches the server, between
  the frame gate and the JPEG encoder. Drawing it in the server would have needed a
  segmentation model, a 3D renderer and model loading in Python, all competing with the
  swap for one inference lock. Drawing it after the swap would have needed a camera
  system extension, and cutting the person out of the server's frame again would have
  erased the server-drawn badge. The renderer is SceneKit's `SCNRenderer`, not
  RealityKit's `RealityRenderer`, because that one needs macOS 15 and only renders on
  the main actor, where every frame would compete with the notch. The cut-out is
  Vision's person segmentation at its balanced level: about 16 ms of the 22 to 28 ms a
  frame costs on an M1 Pro; the fast level was quicker but left holes in people. The
  camera frame is converted to BGRA at the size being sent by VideoToolbox, wrapped as
  an sRGB texture with its IOSurface (no copy), and blended over the set in linear
  light. The stage fails closed: with the background on, `FaceBackdropSession.outgoing`
  returns the composited frame or nothing, never the camera frame, and
  `BackdropFailureRule` ends the session after two seconds without one.
- The stage commits the set's scene changes (`SCNTransaction.flush()`) before it draws
  each frame. The capture queue has no run loop, so nothing else commits them, and without
  it every frame shows the set as it was built. Decisions are recorded in [adr/](adr/README.md).
- Measured on an M1 Pro (16 GB), macOS 27.2.1, on 2026-12-23, in a 40-minute
  background-only session with the real camera at 1280×720, while other programs were
  running: the virtual camera received 29.9 frames a second; the stage took 28 ms a
  frame at the median and 39 ms at the 90th percentile, against a target of 35 ms;
  NotchOrbit's footprint during the session was 257 MB (peak 289 MB). Not measured: the
  frame rate of a face-swap session with the background on against off.
- A face session has a mode (`FaceTransform.SessionMode`). `face` is the session there
  always was. `background` runs with the face swap off and the 3D background on: the
  `start` message says so and carries no identity and no consent, and the server builds
  no pipeline, returns each frame as it was sent and draws no badge. It still goes
  through the server because the server owns the only route to a call, OBS Virtual
  Camera. Switching the swap off mid-session is one `mode` message, which makes the
  server drop its pipeline; it is not a reconnect, because the virtual camera belongs to
  one session at a time and a second session that asks before the first has let go runs
  without it. Nothing turns the swap on inside a session: `start(performerConsent:)`,
  called only from the confirmation card, is the one way into a face session.
- Screen Ripple draws in one transparent, click-through window per display at screen-saver
  level, with a Metal view that is paused whenever nothing is playing. The shader takes
  one shockwave and up to 24 effect pieces; everything that bends the picture adds to a
  single displacement, so the screen texture is sampled once (three taps, split slightly
  by colour) however many pieces overlap, and only the bent area is opaque. The shockwave
  bends a still taken when it starts; the music effects bend a live ScreenCaptureKit
  stream of each display (30 frames a second, IOSurfaces wrapped as textures without a
  copy, NotchOrbit's own windows left out). The Metal shader is compiled from source at
  first use, so the build needs no Metal toolchain.
- Beats: a second, 2 × 2 pixel ScreenCaptureKit stream carries the system audio. Each
  2048-sample window (hop 512) is turned into a spectrum; a beat is a rise in the 40–170 Hz
  or 2–9 kHz band that stands clear of that band's last 1.5 s (mean plus a multiple of the
  deviation), which makes it independent of volume. Nothing is kept beyond that history.
- Lock screen: no public window level is above the lock screen, but the window server
  stacks whole spaces by an absolute level. `LockScreen` creates a space at level 400 (the
  lock screen's is 300) with private SkyLight calls, looked up with `dlsym` so a macOS
  without them only loses the lock-screen ripple, and moves the ripple windows into it.
  While locked nothing is captured: a picture taken then could be of the desktop behind
  the lock screen.
- AirDrop has no public "received" notification. Files it delivers are quarantined by
  `sharingd`, whose name is in the file's `com.apple.quarantine` attribute; the watcher
  looks for that on new files in Downloads.
- Weather: one request to `api.open-meteo.com` per refresh (coordinates only; no account,
  no tracking) and `geocoding-api.open-meteo.com` for the city search. The last reading is
  cached for up to three hours so the circle has something to show right after launch.
- Stats readings: CPU is the busy share of all cores since the previous sample; memory
  matches Activity Monitor's "Memory Used" (app + wired + compressed); GPU comes from the
  graphics driver's `Device Utilization %` counter in the IO registry; disk is the used
  share of the startup volume; battery is the internal battery's charge (hidden on
  desktops); apps counts applications that show in the Dock / ⌘-Tab switcher, and the
  ring is full at 20 of them.

## Debugging

- `NOTCHORBIT_DEBUG=1` logs geometry, clicks and stats samples to stderr.
- `NOTCHORBIT_DEBUG_TAB=stats|weather|mic|camera|clock|timer|notes|clipboard|radar|colors` opens the panel on that tab after launch;
  add `NOTCHORBIT_DEBUG_MAXIMIZE=1` to maximize it as well.
- `NOTCHORBIT_DEBUG_RIPPLE=1` switches Screen Ripple and all its triggers on for that run
  without changing the stored settings, plays one ripple at launch and logs each beat and
  the share of screen pixels each effect changed.
- Run the executable inside the bundle to see the log:
  `NOTCHORBIT_DEBUG=1 build/NotchOrbit.app/Contents/MacOS/NotchOrbit`
- A face server launched by NotchOrbit logs to `~/Library/Logs/NotchOrbit/face-server.log`.
- With `NOTCHORBIT_DEBUG=1` the 3D background logs one line per 60 frames with the
  median, 90th-percentile and slowest composite time. Frames it could not draw are
  logged with `NSLog` whatever the flag, at most once a second.
- `footprint -p $(pgrep -x NotchOrbit)` and `heap -s $(pgrep -x NotchOrbit)` show where memory goes.
