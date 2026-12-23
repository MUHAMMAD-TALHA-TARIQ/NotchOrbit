# ADR-0008: The set is rendered with SceneKit's `SCNRenderer`

Date: 2026-12-23

## Context

The set has to be drawn off screen into a Metal texture, on the capture queue, on every
macOS version the app supports (13 and later), and the same renderer has to be able to
draw models a person imports.

## Decision

SceneKit's `SCNRenderer` draws the set into the output frame's texture, with 4× MSAA,
in the same command buffer as the pass that puts the person on top.

## Alternatives considered

- **RealityKit's `RealityRenderer`.** Needs macOS 15, and its render calls are main-actor
  only, so every frame would compete with the notch interface.
- **Hand-written Metal shaders.** Imported models would need a second renderer written
  from scratch.

## Consequences

- SceneKit no longer gains features. It is chosen for its reach back to macOS 13 and
  because it renders off the main thread.
- A change to the scene is only drawn after `SCNTransaction.flush()` on the thread that
  made it. The stage calls it before each frame; without it every frame showed the set
  as it was built.
