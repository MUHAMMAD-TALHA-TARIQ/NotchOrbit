# ADR-0002: An imported model is parsed inside the app, behind allowlist checks

Date: 2026-12-23

## Context

A `.usdz` is read by the system's USD reader (Model I/O, through SceneKit). NotchOrbit is
not sandboxed, so a file crafted to exploit a flaw in that reader would act with the
person's rights. The same reader runs when the file is previewed in Finder.

## Decision

The file is parsed in the app's own process. `CustomBackdropLibrary.add` is the only way a
file gets in, and it accepts one only from what it can check:

1. it was chosen by hand in the open panel (no link, no drag and drop, no watched folder);
2. its extension is `usdz` and it is a regular file of at most 100 MB;
3. NotchOrbit's copy of it is at most 100 MB and starts with the zip signature;
4. the parsed scene has something to draw and is within the triangle limit.

A refused file leaves nothing in NotchOrbit's folder. A model's id from the settings
becomes a path only after it parses as a UUID, and the path is built from the parsed
value. Logs record why a file was refused, never its name or path. `SECURITY.md` and the
guide tell people to add models only from sources they trust.

The owner accepted the remaining risk on 2026-12-23.

## Alternatives considered

- **Parsing in a helper process.** It would contain a reader flaw, but needs a second
  signed executable and a channel between the two, for a local app reading files the
  person chose.
- **Sandboxing the whole app.** NotchOrbit places a window above the menu bar, manages
  audio devices and launches the face server; it cannot run sandboxed as it is.

## Consequences

- The exposure is that of opening the same file in Quick Look, and it is written down.
- The checks are on NotchOrbit's copy, so what was checked is what is drawn.
- The size limit does not stop a model built to unpack into very large pictures from
  exhausting memory.
- If imports ever come from anywhere but the open panel, this decision has to be made
  again.
