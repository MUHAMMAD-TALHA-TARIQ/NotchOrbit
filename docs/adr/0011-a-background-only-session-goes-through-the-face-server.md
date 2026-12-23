# ADR-0011: A background-only session reaches calls through a background mode in the face server

Date: 2026-12-23

## Context

The 3D background first ran only inside a face-swap session. People asked to use it with
their own face, with its own switch. The face server owns the only route from NotchOrbit
to a video call: OBS Virtual Camera.

## Decision

- With the swap off and the background on, a session shows the person's own face in
  front of the set in the preview, in saved photos and on the virtual camera.
- The session's `start` message carries `mode: background`, no identity and no consent.
  The server builds no face pipeline, returns each frame as it was sent and feeds the
  virtual camera.

## Alternatives considered

- **Showing it inside NotchOrbit only.** The purpose is streaming; a picture that cannot
  reach a call does not serve it.
- **NotchOrbit feeding OBS Virtual Camera itself.** No server needed and the camera's
  full frame rate, but new low-level camera code not proven on this Mac, two writers to
  one camera, and a second preview and shutter path.
- **NotchOrbit's own camera extension.** Needs a Developer ID the project does not have.
- **A `swap: false` option on a face session.** Would demand an enrolled face and
  consent for a session that uses neither.

## Consequences

- A background-only session keeps the face server running with about 1 GB of models it
  does not use.
- NotchOrbit and the server have to be updated together; nothing checks that they are.
