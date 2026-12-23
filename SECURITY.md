# Security

## Reporting a vulnerability

Please do not open a public issue for a security problem. Use GitHub's private
reporting instead: the repository's **Security** tab › **Report a vulnerability**.
Include the version, what the issue allows and how to reproduce it. You will get a reply
as soon as the report has been looked at.

## What is in scope

- The app talking to anything other than the documented endpoints: Open-Meteo for
  weather, the BlackHole download (checksum verified) and the face server on `127.0.0.1`.
- Camera, microphone, screen capture or system-audio capture running when the user did
  not ask for it (Screen Ripple must do neither while it is switched off, and must not
  capture the screen while the Mac is locked).
- Ways to start a Face Transform session, or enrol a face, without the confirmations.
- Problems in how settings or captures are written to disk.
- A 3D model reaching NotchOrbit by any route other than **Add 3D Model…**, or a model id
  in the settings being used to read or delete a file outside
  `~/Library/Application Support/NotchOrbit/Backdrops/`.

## Notes

- NotchOrbit is not sandboxed. It needs to place a window above the menu bar, manage
  audio devices and launch the face server.
- A 3D model you add (`.usdz`) is parsed inside NotchOrbit by the system's USD reader.
  NotchOrbit checks the file's extension, size and archive signature before parsing it
  and what the scene holds afterwards, but a flaw in the reader itself would run with
  your rights, as it would when the same file is previewed in Finder. The size limit is
  on the file, so a model built to unpack into very large pictures can still exhaust
  memory. Add models only from sources you trust.
- Screen Ripple's lock-screen ripple uses private window-server (SkyLight) calls to place
  its click-through window above the lock screen. The window takes no input and shows
  only light.
- Release builds signed with a Developer ID use the hardened runtime with only the
  camera and microphone entitlements.
- The face server is a separate project; report problems in it to that project.
