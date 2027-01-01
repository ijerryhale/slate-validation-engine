# Subtitle paint order

Run from the public repository root in a macOS GUI session with Xcode.

```sh
slate-application/_tools/automation/slate-subtitle-order/run.sh
```

Pass a Slate app bundle as the first argument to choose a build. The runner copies the app, compiles the probe, and launches the copy with automatic sidecar loading disabled. The sample uses the current reference movie by default. `SLATE_PROBE_MOVIE` can point to another reference movie.

Read [a.ttml](a.ttml) and [b.ttml](b.ttml) first. Both tracks use the same rectangle. A paints red and has a gap from 2 to 4 seconds. B paints blue continuously from 1 to 8 seconds. The probe imports A before B through Slate’s track controller.

| Movie time | Expected result |
| --- | --- |
| 1.5 s before the gap | Both cues are active. Blue paints over red. |
| 3.0 s in the gap | The original blue clip is the only remaining view. |
| 4.5 s after the gap | The second red cue, `A returns`, paints underneath blue. |
| 1.5 s after seeking backward | The original red cue returns. Blue stays on top. |

Follow `runChecks()` for the sequence, then `expectOverlap()` for the assertions. Each overlap check reads the composition order, checks the attached clip views, and samples a pixel in the shared background. The pixel check distinguishes the rendered result from the composition’s intended order. [Probe source](probe.m)

The original bug made the red cue paint over blue at 4.5 seconds. The current app passes all four checkpoints and the runner exits `0`.
