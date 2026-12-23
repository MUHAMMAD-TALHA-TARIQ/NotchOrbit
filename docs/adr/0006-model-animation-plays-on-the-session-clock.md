# ADR-0006: A model's animation plays on the session clock, and its sound is left unloaded

Date: 2026-12-23

## Context

The request was for a live background. The built-in sets move as a function of the time
the stage passes to them, so they keep the session's frame rate. A model file can carry
animation and sound.

## Decision

- Every animation in the file is set to repeat for ever and is played by the renderer from
  the time it is given, so it follows the session clock and starts from its beginning
  with the session's first frame.
- Nothing strips sound. SceneKit's USD reader does not load it: a file that declares two
  sounds gave no audio player on any node, straight after loading or a second later.
  `CustomBackdropSetTests.testSoundInAFileIsNotLoaded` fails if a later macOS changes that.
- The stage commits the scene's changes (`SCNTransaction.flush()`) before it draws each
  frame and after each change of set.

## Alternatives considered

- **Ignoring animation.** Not what was asked for.
- **Removing every audio player when the set is built.** Tried: SceneKit attaches a node's
  players a moment after the node is moved, so a removal made while building is undone.
- **Muting the renderer's audio engine.** Creating it would start audio hardware for every
  session, in an app that already runs its own audio engine.
- **Relying on SceneKit to pick up scene changes by itself.** It does not on a queue with
  no run loop. Without the commit, every frame showed a set exactly as it was built: the
  built-in sets stood still and the parallax never moved, until a test compared drawn
  frames instead of nodes.

## Consequences

- If a later macOS starts to load a model's sound, the test fails and the set must then
  silence the model itself.
- Tests for anything that should move compare drawn frames at two times, one of them on a
  queue with no run loop.
- Skeleton animation was not verified: no sample was available.
