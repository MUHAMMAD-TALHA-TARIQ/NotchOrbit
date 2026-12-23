# ADR-0014: The unit tests run in CI

Date: 2026-12-23

## Context

The GitHub workflow built the app and ran no tests. The 3D background added most of the
project's tests.

## Decision

The workflow runs `swift test` after the build, on a pinned runner image with a pinned
checkout action.

## Alternatives considered

- **Leaving CI build-only.** The tests would run on no pull request.

## Consequences

- Tests that draw with Metal, SceneKit and Vision have to pass on GitHub's runner, which
  had not been tried when this was recorded.
- There is still no check of how much of a change its tests cover.
