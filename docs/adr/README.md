# Architecture decisions

One file per decision, numbered in the order they were recorded. Each says what was
chosen, what else was considered, and what the choice costs.

| # | Decision |
|---|---|
| [0001](0001-imported-backdrops-are-usdz-copies.md) | An imported 3D background is a `.usdz` file, copied into NotchOrbit's own folder, within fixed limits |
| [0002](0002-imported-models-are-parsed-in-the-app.md) | An imported model is parsed inside the app, behind allowlist checks |
| [0003](0003-imported-models-are-fitted-and-adjusted.md) | An imported model is fitted to the picture automatically and adjusted with three sliders |
| [0004](0004-the-chosen-model-is-stored-beside-the-built-in-set.md) | The chosen model is stored beside the built-in set, not in place of it |
| [0005](0005-a-model-that-cannot-load-never-shows-the-room.md) | A model that cannot be loaded never lets the room show |
| [0006](0006-model-animation-plays-on-the-session-clock.md) | A model's animation plays on the session clock, and its sound is left unloaded |
| [0007](0007-the-3d-background-is-drawn-in-notchorbit-before-the-swap.md) | The 3D background is a virtual set, drawn in NotchOrbit before the frame goes to the server |
| [0008](0008-the-set-is-rendered-with-scenekit.md) | The set is rendered with SceneKit's `SCNRenderer` |
| [0009](0009-the-person-is-cut-out-with-vision-at-the-balanced-level.md) | The person is cut out with Vision at the balanced level, and the mask drives the parallax |
| [0010](0010-the-background-fails-closed.md) | The background fails closed |
| [0011](0011-a-background-only-session-goes-through-the-face-server.md) | A background-only session reaches calls through a background mode in the face server |
| [0012](0012-a-background-only-session-has-no-badge-and-no-consent-card.md) | A background-only session has no badge and no consent card |
| [0013](0013-the-swap-can-be-dropped-in-a-session-but-not-added.md) | The swap can be dropped inside a session, but turning it on needs a new one |
| [0014](0014-unit-tests-run-in-ci.md) | The unit tests run in CI |
