# Slate automation

## How the tests work

By default, the runners start a temporary copy of `Slate.app` with its bundled
helpers. They use known inputs, such as a movie, a package, or a subtitle file,
to repeat a scenario and check the result automatically.

- **From outside Slate**, the failed-open test sends Apple Events to load a
  movie and package, then attempts to open invalid files. It checks the error
  replies and compares the session before and after each attempt. [Apple Events reference](../../../docs/apple-events.md)
- **Inside Slate**, the subtitle runners compile a small test probe with Xcode
  and load it when Slate starts. The probe uses the same controller actions as
  the UI to seek the live player, then checks its clock, subtitle layout, and
  rendered pixels. A pixel check can catch a word clipped on screen even when
  it is present in the subtitle text.

## Run the samples

Build Slate with Xcode using the [repository quick start](../../../README.md#build-and-try-slateapp),
then run the full suite from the repository root in a macOS GUI session.

```sh
slate-application/_tools/automation/run_suite.sh
```

The full suite verifies the package and runs each GUI test in a fresh process.
The processes use one temporary app copy so Slate and its helpers can reuse
their leases between tests.

To run tests individually, use the commands below.
Each runner accepts a path to `Slate.app`. Pass the public Release build path
when verifying the public adapter. With no path specified, a runner can use an
available Debug build before falling back to `slate-application/build/Release/Slate.app`.

```sh
slate-application/_tools/automation/slate-failed-open/run.sh
slate-application/_tools/automation/slate-subtitle-order/run.sh
slate-application/_tools/automation/slate-sub25-acceptance/run.sh
```

1. **Failed opens.** Send public Apple Events and check that a rejected movie or package leaves the active review intact. [Failed-open test](slate-failed-open/README.md)
2. **Subtitle paint order.** Follow two TTML tracks through a cue gap and check which one paints on top. [Paint-order test](slate-subtitle-order/README.md)
3. **SUB25 live playback.** Step through subtitle playback, wrapping, clipping, and paint in the live player. [SUB25 test](slate-sub25-acceptance/README.md)
