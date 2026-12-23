# ADR-0007: The 3D background is a virtual set, drawn in NotchOrbit before the frame goes to the server

Date: 2026-12-23

## Context

Face Transform sends each camera frame to a face server on the same Mac, which swaps the
face, draws the AI TRANSFORMED badge and feeds the virtual camera. A background that
replaces the room has to be put into the picture somewhere along that path.

## Decision

- The background is a virtual 3D set behind the person: the person is cut out of the
  camera frame and drawn over it.
- It is drawn in NotchOrbit, between the frame gate and the JPEG encoder, so the server
  receives a frame that already has the set in it.
- The set moves at the session's frame rate, because it is part of each frame sent.

## Alternatives considered

- **A 360° environment, AR objects in the real room, or the video placed inside a 3D
  scene.** Not what was asked for.
- **Drawing it in the server.** Needs a segmentation model, a 3D renderer and model
  loading in Python, all competing with the swap for the one inference lock.
- **Drawing it in NotchOrbit after the swap.** Needs a camera system extension the
  current signing identity cannot ship, and cutting the person out of the server's frame
  again would erase the server-drawn badge.
- **A set at 30 frames a second behind a slower person.** Only possible by drawing after
  the swap, rejected above.

## Consequences

- The face server is unchanged and draws the badge exactly as before.
- The stage's cost is paid on the capture queue for every frame. On an M1 Pro: 20 to
  25 ms at the median with an idle GPU and generated frames, and 28 ms at the median
  (39 ms at the 90th percentile) at 1280×720 in a session with the real camera.
- Frames already on their way when the background is switched on still show the room.
