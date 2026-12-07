# Vault format fixtures

Sample files for the format in `../vault-format.md`. Every Dephx Notes implementation (iPad today; Mac, Android, Windows and Linux later) must read them identically, and its tests should load them from this folder. Change a fixture only together with the format, and never edit an expected output by hand.

| File | What it checks |
|---|---|
| `basic.strokes.json` | Two pen strokes on lined paper, one with a move transform and lowered point opacity. The smallest complete note. |
| `basic.preview.svg` | The exact `preview.svg` for `basic.strokes.json` with paper drawn. Renderers must match it byte for byte. |
| `all-inks.strokes.json` | One stroke per tool: `pen`, `monoline`, `fountain_pen`, `watercolor`, `pencil`, `marker`, `crayon`, `reed`, plus `other` with the unknown ink id `com.example.future`, which must be kept as is. |
| `seven-field-points.strokes.json` | Older points with only 7 values. Readers apply the documented defaults: `height = width`, `opacity = 1`, `secondary_scale = 1`, `threshold = 0`. No `text_boxes` key, which reads as none. |
| `newer-schema.strokes.json` | `schema_version` 2 with fields this version does not know (`layers`, a stroke `layer`, a 12th point value). It must still be read, and the note must open read-only so it is never overwritten. |
| `companion-with-user-edits.md` | A handwritten companion at `Work/Sprint Ideas.md` with extra frontmatter keys and text added in another editor. Updating it with its current title, paper, date and preview path must leave every byte unchanged. |

In the Swift package, `FixtureTests` reads every file here. After an intended change to the SVG renderer, regenerate `basic.preview.svg` by running the tests once with `DEPHX_UPDATE_FIXTURES=1` and review the diff before committing.
