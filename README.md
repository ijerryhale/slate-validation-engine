# Slate Validation Engine

Slate Validation Engine checks Apple movie package metadata and observed
movie tracks and chapters. It produces readable readiness summaries and
structured findings for scripts and CI. This public evaluation repository
includes the command-line runtime, Slate.app, report schemas, and sample
packages with expected outputs.

# Slate.app

Slate.app is a macOS workspace for reviewing movies and delivery packages.
Each review window has its own playback, timeline, inspectors, and readiness
results. Play, scrub, and frame-step with a timecode overlay, then switch
views to inspect the details at the current frame.

![Slate.app Track View with the Open button at the top right, a TTML subtitle, embedded timecode, the track inspector, and readiness findings](docs/images/slate-track-view.png)

## Download Slate for macOS

The public preview runs on macOS 26 or later on Apple Silicon and Intel Macs.
[Download the signed Slate disk image](https://github.com/ijerryhale/slate-validation-engine/releases/download/v1.0.0-preview.3/Slate-1.0-macOS.dmg).

Double-click `Slate-1.0-macOS.dmg`, then open `Slate.app` or `paneharness.app`
from the mounted image. The image also includes `SlateUserManual.pdf` and
the public `fixtures/` folder. Open the samples directly from the image in
Slate, or use **Load Daily** and **Load Big** in paneharness.
If you copy the apps to another folder, keep them side by side with `fixtures/`.

## Try the supplied sample

The *Susie, the Little Blue Coupe* excerpt comes with four chapter stills,
embedded timecode, and fictional English subtitles.

1. Click **Open…** at the top right of a Slate window or press **⌘O**. Select the [sample manifest](fixtures/media_pkg/valid/source-chapters-crop.itmsp/metadata.xml).
2. Enable **View → Autoload Sidecars**. In the same window, use **Open…** again to select [`source-chapters-crop.mov`](fixtures/media_mov/valid/source-chapters-crop.mov). Keep the [TTML sidecar](fixtures/media_mov/valid/source-chapters-crop.ttml) beside the movie.
3. In **Track View**, seek to **1:06** to see the two-line subtitle shown above. Switch to **Chapter View** to inspect the chapter stills or **Package View** to review the metadata and poster.

Use **Open…** in a review window to replace its movie or package. To keep
that review open while you inspect other inputs, choose **File → New Window**
or press **⌘N**, then use **Open…** in the blank window.

## Workspace views

- **Track View** shows video, audio, timecode, and reference tracks. Load
  SRT, SCC, iTT, or TTML sidecars and review their cues against the picture.
- **Chapter View** shows chapter and image timecodes, chapter stills, and
  crop settings, with a zoomable inspector for checking picture edges.
- **Package View** brings together package identity, synopsis, poster art,
  and declared metadata. The readiness rail links findings to the relevant
  rows or fields.

## Quick Start

### Run the engine

```sh
./Runtime/slate report --observed-state fixtures/observed/movie.json
./Runtime/slate analyze --observed-state fixtures/observed/movie-issues.json
./Runtime/slate readiness --observed-state fixtures/observed/movie-issues.json
fixtures/verify_golden.sh
```

See the [CLI contract](docs/cli-contract.md) for inputs, exit codes, and report
formats. Golden outputs normalize checkout paths to `<repo>`.

### Build and try Slate.app

```sh
./slate-application/build_public_apps.sh
open slate-application/build/Release/Slate.app
```

With Xcode installed, the build produces `Slate.app` and `paneharness.app`
under `slate-application/build/Release`. Slate.app embeds all six runtime
helpers. You can move Slate.app on its own. To use paneharness, keep the two
app bundles together.

Follow the [sample instructions](fixtures/README.md) to open the movie,
package, and subtitles shown above. See the [Slate User Manual](slate-application/SlateUserManual.pdf)
for the workspace and the [Apple Events reference](docs/apple-events.md) for
automation.

### Automated tests

The public automation directory includes three runnable Slate.app tests. They
check that a failed open preserves the current session, that overlapping
subtitles draw in the expected order, and that subtitles wrap and clip
correctly during playback. [How the automation works and how to run it](slate-application/_tools/automation/README.md)

## Public Preview

Slate.app and the CLI run validation locally. In Slate.app, open a movie and
its package and choose **Validation → Show Readiness Report**. For scripted
reviews, pass a package manifest, observed-state JSON, or both to the CLI.
The report heading identifies the checks that ran for the supplied inputs.

Run `tools/verify_public_package.sh` and `tools/verify_runtime_manifest.sh` to
check the distribution. The [runtime package guide](docs/runtime-package.md)
describes the bundled app and engine components.

## License

The [Public Evaluation License](LICENSE.md) governs the included materials.
Commercial use and uses outside that license require separate written
permission from the copyright holder.

Visuals from 'Susie the Little Blue Coupe' (1952), Walt Disney Productions (Public Domain).
