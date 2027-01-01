# SUB25 live subtitle acceptance

This probe drives the real player through SRT, SCC, iTT, and TTML playback. It checks seeks, track toggles and reimport, window resizing, clipping, writing direction, and background paint.

## Run the saved probe

Run from the public repository root in a macOS GUI session with Xcode.

```sh
slate-application/_tools/automation/slate-sub25-acceptance/run.sh
```

Pass a Slate app bundle as the first argument to choose a build. The runner generates a blank 16:9 movie with the subtitle fixtures’ frame rate and duration, compiles the probe, and runs a temporary copy of the app. The generated movie gives the pixel checks a consistent picture shape. [Runner source](run.sh)

## Follow one check

1. `startProbe()` starts `runChecks()` on a background queue. The probe opens the movie, imports sidecars, and sends player and window actions to the main queue. [Probe source](probe.m)
2. `testWrap()` seeks to 8.5 seconds, narrows the window, and widens it again. At each size it samples the rendered ink for `visible.` and confirms the word is inside the clip on a later line. [Layout checks](layout-checks.m)
3. Each group prints `PASS`. An assertion failure prints `FAIL` and exits `1`. A complete run writes the completion marker, prints `PASS SUB25 live subtitle acceptance`, and exits `0`. The runner checks the marker before reporting success.

The [subtitle paint-order test](../slate-subtitle-order/README.md) covers the order of overlapping sidecars after a seek.
