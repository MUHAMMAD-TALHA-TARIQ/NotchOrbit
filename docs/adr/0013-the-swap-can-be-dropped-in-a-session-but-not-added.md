# ADR-0013: The swap can be dropped inside a session, but turning it on needs a new one

Date: 2026-12-23

## Context

The person can change the "Swap my face" switch while a session runs. The virtual camera
belongs to one session at a time.

## Decision

- Switching the swap off during a face session sends one `mode` message. The server
  drops its pipeline and the session carries on as a background-only one, with no gap.
- Switching the swap on during a background-only session ends that session and shows
  the confirmation card. A face session starts only from that card.

## Alternatives considered

- **Ending the face session and starting a background one.** A new session that asks for
  the virtual camera before the old one has let go runs without it.
- **Only stopping.** Leaves a call on a dead camera.
- **Turning the swap on inside a running session.** Consent would be asked of a session
  already running.

## Consequences

- Turning the swap on always costs a restart of the session.
- There is one way into a face session, `start(performerConsent:)`, and nothing else may
  set the consent flag.
