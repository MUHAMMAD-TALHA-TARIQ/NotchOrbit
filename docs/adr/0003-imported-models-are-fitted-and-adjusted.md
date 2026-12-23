# ADR-0003: An imported model is fitted to the picture automatically and adjusted with three sliders

Date: 2026-12-23

## Context

Four sample models had no camera and no lights, and their sizes ran from 1.6 to 1,600
units. Most models are a single object, not a room built to stand behind someone.

## Decision

- Every model is scaled so its longest side is 10 units and stood on the ground with its
  middle over the origin, whatever units it was made in.
- NotchOrbit adds its own camera (48° field of view) and never looks through one in the
  file. `BackdropFraming`, a pure function, places it: at Zoom 1 the whole model is in a
  16:9 picture however it is turned.
- Each model has **Zoom** (0.5× to 4×), **Turn** (−180° to 180°) and **Height** (−1 to 1).
  Values from the settings are clamped where they are used.
- A model with no light gets an ambient and a directional light; one with no background
  gets a dark gradient, and a pale one as its lighting environment.
- Settings shows a still preview of the chosen model that redraws when a slider moves.

The owner chose the sliders and the preview on 2026-12-23.

## Alternatives considered

- **Automatic fit only.** No way to fix a model that comes out small, sideways or seen
  from too low.
- **Using the file's camera, and refusing files without one.** Most files have none.
- **One dark gradient as both background and lighting environment.** Physically based
  materials came out dim in the prototype.
- **No preview.** Sliders with nothing to look at outside a session.
- **An animated preview.** It would draw for as long as Settings is open.

## Consequences

- A room model needs zooming in until the camera is inside it; the guide says so.
- A camera placed carefully in a file is ignored.
- The preview reads its own copy of the model, so a model a session is also drawing is in
  memory twice while the preview is on screen.
- The preview's view and the rows that open the file panel have no unit test; the rules
  beneath them do.
