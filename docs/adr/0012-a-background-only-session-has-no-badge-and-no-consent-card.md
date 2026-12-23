# ADR-0012: A background-only session has no badge and no consent card

Date: 2026-12-23

## Context

A face-swap session needs the person on camera to agree each time, and the server draws
an AI TRANSFORMED badge on every frame, because a face is changed. A background-only
session changes no face.

## Decision

A background-only session starts without the confirmation card and without a chosen
face, and its frames carry no badge. It is treated like a virtual background in a call
app.

## Alternatives considered

- **A "VIRTUAL BACKGROUND" label on the frames.** The person's own face is shown, and
  call apps put no label on a virtual background.
- **The full consent card and badge.** The badge states that a face was changed, which
  would be false.

## Consequences

- The safeguards in `CONTRIBUTING.md` apply to face sessions exactly as before.
- Whether a session is a face session must never be decided by anything but the consent
  card (ADR-0013).
