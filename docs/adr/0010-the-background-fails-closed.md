# ADR-0010: The background fails closed

Date: 2026-12-23

## Context

A person switches the background on to hide their room. The stage can fail to draw a
frame: no mask, no buffer, a GPU error.

## Decision

With the background on, a camera frame goes out composited or not at all. A frame that
cannot be drawn is dropped and logged, at most once a second. After 2 seconds without a
drawn frame the session ends and the panel says why.

## Alternatives considered

- **Falling back to the plain camera frame.** It would show the real room on a call the
  person believed was hiding it.

## Consequences

- A fault in the stage ends the session instead of degrading it.
- Every later way of providing a background (imported models, ADR-0005) has to end the
  same way: a set, or no frame.
