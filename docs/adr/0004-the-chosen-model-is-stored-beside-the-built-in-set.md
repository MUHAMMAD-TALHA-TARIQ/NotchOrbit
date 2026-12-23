# ADR-0004: The chosen model is stored beside the built-in set, not in place of it

Date: 2026-12-23

## Context

`FaceSettings.backdropScene` holds one of three built-in sets. Settings are one JSON blob;
`SettingsStore.decodeLenient` lays what was stored over the defaults key by key, for
dictionaries only.

## Decision

`backdropScene` stays as it is. Two fields are added: `customBackdrops`, the list of
imported models, and `backdropCustom`, the id of the chosen one or nil.
`FaceSettings.backdropChoice` is the model when `backdropCustom` names one in the list,
and the built-in set otherwise. `CustomBackdrop` decodes each field but its id with a
default.

## Alternatives considered

- **Changing `backdropScene` into a value that is a built-in set or a model.** Settings
  written by the new build would not decode in an older one, and removing the chosen
  model would need a fallback to be invented.

## Consequences

- Removing the chosen model falls back to the built-in set that was chosen before it.
- An older build reading newer settings ignores the two new fields.
- A struct stored in an array gets no defaults from `decodeLenient`, so each such struct
  must decode its own missing fields, as `CustomBackdrop` does.
