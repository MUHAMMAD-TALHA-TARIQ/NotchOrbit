# ADR-0009: The person is cut out with Vision at the balanced level, and the mask drives the parallax

Date: 2026-12-23

## Context

Each frame needs a mask of the person, and the set shifts a little as the person moves.
Vision's person segmentation has three quality levels. Measured on an M1 Pro with a
1280×720 frame: fast 7.7 ms, balanced 16.4 ms, accurate 53 ms.

## Decision

- The mask is made at the balanced level, fixed in code.
- The person's position, which moves the set's camera, is read from that same mask.
- A frame is made in order: the mask first, then one GPU pass for the set and the person.
- The whole stage is to take 35 ms or less at the 90th percentile.

## Alternatives considered

- **The fast level.** 5 to 8 ms quicker, but it left holes in people in a test photo.
- **A user setting for the level.** There was no requirement for one.
- **A separate face detector for the parallax.** A second request per frame for
  information the mask already holds.
- **Drawing the set while the mask is made.** Measured to gain about 1 ms, inside the
  noise, at the cost of a second command buffer and a one-frame lag in the parallax.

## Consequences

- The mask is most of the stage's cost.
- In a 40-minute session with the real camera at 1280×720 (M1 Pro, macOS 27.2.1,
  2026-12-23, other programs running), the stage took 28 ms at the median and 39 ms at
  the 90th percentile. That is over the 35 ms target; the virtual camera still received
  29.9 frames a second.
