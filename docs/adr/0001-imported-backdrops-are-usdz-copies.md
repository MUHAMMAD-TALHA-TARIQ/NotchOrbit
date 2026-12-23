# ADR-0001: An imported 3D background is a `.usdz` file, copied into NotchOrbit's own folder, within fixed limits

Date: 2026-12-23

## Context

Face Transform draws a 3D set behind the person with SceneKit. People asked to use their
own models next to the three built-in sets. A model file is untrusted input, it can be
large, and it has to stay available for as long as it is in the Set list.

Measured on an M1 Pro at the session's picture size (1280 × 720, 4 samples a pixel), one
textured mesh:

| Triangles | File | Load | Draw, median | Memory added |
|---|---|---|---|---|
| 250,000 | 17.8 MB | 88 ms | 0.7 ms | 61 MB |
| 2,000,000 | 86 MB | 395 ms | 1.7 ms | 371 MB |
| 4,000,000 | 283 MB | 1,372 ms | 2.5 ms | 797 MB |

## Decision

- Only `.usdz` is accepted.
- **Add 3D Model…** copies the file to
  `~/Library/Application Support/NotchOrbit/Backdrops/<UUID>.usdz`. The model's entry in
  the settings holds that UUID, a display name and its framing.
- Limits: 100 MB a file, about 2,000,000 triangles (an estimate: a polygon counts as two,
  and each subdivision level multiplies by four), and 12 models.
- A file in that folder that no model in the settings names is deleted after each import
  and removal.

## Alternatives considered

- **`.glb` / `.gltf`.** SceneKit has no reader for them, so a third-party parser would be
  added to an app that has no dependencies.
- **`.usda` / `.usdc`.** They can refer to files outside themselves; a `.usdz` is one
  self-contained archive.
- **`.obj`, `.scn`, `.dae`, `.reality`.** No animation, legacy, or readable only by
  RealityKit.
- **Keeping the original file's path instead of a copy.** Breaks when the file is moved or
  its disk is unplugged, in the middle of a call at worst.
- **No limits.** Drawing is not the constraint (2,000,000 triangles draw in 1.7 ms);
  memory is, and it reached 800 MB with a 283 MB file.
- **Timing a draw at import to refuse slow models.** Triangle count alone does not
  threaten the frame rate, so the check would refuse nothing it should.

## Consequences

- A model keeps working after its original is moved or deleted, at the cost of a second
  copy on disk until it is removed.
- The limits are on the file, not on the memory it unpacks to: a picture inside a model
  can decode to many times its size in the file.
- Models made in other formats have to be converted first (Reality Converter, Blender).
- A model with many materials or transparent surfaces costs more to draw than its triangle
  count suggests; that case was not measured, and neither was skeleton animation.
