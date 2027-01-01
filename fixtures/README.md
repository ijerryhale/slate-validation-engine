# Slate Validation Public Fixtures

This is the public fixture set for the `slate-validation-engine` repository.
The `source-chapters-crop` sample pairs the reference movie with a package
manifest, four chapter stills with crop values, and a fictional English TTML
sidecar. It serves the user manual, Slate.app adapter smoke tests, and the
cross-format subtitle and caption corpus.

In Slate, click the title-bar **Open…** button or press **⌘O** and select the
sample's [`metadata.xml`](media_pkg/valid/source-chapters-crop.itmsp/metadata.xml).
Enable **View → Autoload Sidecars**, then use **Open…** in the same window to
select [`source-chapters-crop.mov`](media_mov/valid/source-chapters-crop.mov).
Seek to **1:06** to see a two-line subtitle. Use **File → New Window** (**⌘N**)
before opening a different input if you want to keep the sample review open.

The set proves:

- Apple manifest XML input
- package JSON input
- canonical report generation
- readiness/analyze/report CLI commands
- warning and blocker exit codes
- chapter-image path handling with tiny generated images
- text-role package parsing with tiny SRT, SCC, ITT, and TTML sidecars
- app-oriented package probes for mixed asset roles, reconciliation, and
  normal-to-dense package layouts
- chapter crops and embedded timecode for UI inspection smoke tests
- valid and invalid SRT, SCC, ITT, and TTML subtitle/caption cases
- full-duration subtitle timing and a short DFXP nested-timing case

Most package fixtures deliberately omit movie or sound media. The single
public movie is the timing reference for the [subtitle corpus](media_sub/README.md).

For TTML color and background checks, turn off **View → Autoload Sidecars**
before opening the reference movie and load one test sidecar at a time.
Use [colors-wrapped-spans.ttml](media_sub/valid/ttml/colors-wrapped-spans.ttml)
to inspect highlights across a line break and [region-background-lifetime.ttml](media_sub/valid/ttml/region-background-lifetime.ttml)
to see which backgrounds remain after a cue ends. The [TTML playback guide](media_sub/valid/ttml/README.md#color-and-background-playback-checks)
gives pause times and expected results.

`valid` means the fixture is parseable and intentionally shaped. It does not
mean the current validation result exits `0`.

The machine-readable package and subtitle fixture inventory is `fixtures.json`.

## Application package fixtures

`fixtures.json` lists six additional packages under `applicationFixtures`:

- `asset-role-mixed.itmsp` combines video, audio, text, and image role cues.
- `reconcile-mixed-role.itmsp` exercises declared asset roles that conflict
  with the referenced media.
- `reconcile-text-coverage.itmsp` exercises declared subtitle coverage when
  the movie has no observed text counterpart. Turn off **View → Autoload Sidecars**
  before opening the movie for this check.
- `ui-small.itmsp` provides a daily-size, two-locale package for UI inspection.
- `ui-large.itmsp` provides a dense, eight-locale package with larger chapter,
  cast, crew, platform, and poster sections.
- `chapter-readiness-errors.itmsp` pairs with the public reference movie and
  supplies out-of-range chapter times, missing image files, and incomplete
  localized titles. Open both files in Slate and use Chapter View to inspect
  the declared chapters and readiness findings for those inputs.

These inputs are not CLI golden-output cases. Their supplied subtitle and
image dependencies are listed in `supportFiles`; private movie and sound
assets remain outside the public fixture set. Generated chapter and poster
probes live under `media_img/valid`.

Examples and normalized golden outputs live under `examples` and `golden`.
Golden output files replace the absolute checkout path with `<repo>` so the
same files can be reviewed and verified from any clone location.
