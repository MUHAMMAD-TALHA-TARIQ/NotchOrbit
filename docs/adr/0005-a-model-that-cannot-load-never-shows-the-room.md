# ADR-0005: A model that cannot be loaded never lets the room show

Date: 2026-12-23

## Context

With the 3D background on, a camera frame goes out composited or not at all. An imported
model adds a new way for the set to be unavailable: its file can be missing or unreadable
when a session starts, or when the person switches to it during one.

## Decision

- At session start, a model that does not load means the stage is not built, and the
  session does not start: "The 3D background could not start."
- During a session, the stage builds the new set first and swaps only when that worked.
  On failure it goes on drawing the set it had, and the panel says the model could not be
  loaded.
- A model is loaded on the capture queue, as a built-in set is built there. Moving a
  slider reframes the set in use without reading the file again.

## Alternatives considered

- **Ending the session on a failed switch.** Harsh for a menu click, and the room is
  hidden either way.
- **Sending the camera frame.** Forbidden: it would show the room on a call the person
  believes is hiding it.
- **Loading on a separate queue.** More states to get wrong, to avoid about 0.4 s of held
  picture for a file at the size limit.

## Consequences

- After a failed switch the settings name one set while the picture shows another, until
  the person chooses again. The notice says why.
- While a large model loads, no frame is sent and the output holds its last picture. The
  watchdog ends a session after 8 s without a camera frame, far above the load time at
  the limit.
- Removing a model in the instant its stage is still being built ends the session with
  "could not start": the fail-closed outcome, in a window of under half a second.
