# Runtime Package

This repository packages only reviewed public runtime and adapter surface.
The public app runs six bundled helpers as separate processes.

Include:

- public README, license, docs, schemas, fixtures, examples, and goldens
- public Slate.app adapter source that calls bundled helpers or renders
  documented report JSON
- public paneharness proof source
- the small reviewed universal `Runtime/slate` command-line runtime
- the reviewed universal build inputs under `slate-application/Runtime`
- small runtime manifests and checksums
- helper tools that verify examples and runtime artifacts

The current package is intentionally self-contained:

- `Runtime/slate` is present, universal `x86_64` + `arm64`, checksummed in
  `Runtime/manifest.json`, and usable by the golden-output verifier without
  extra setup.
- The public Xcode build links `libSlateRuntime.a` into Slate and embeds the
  six signed helper executables in `Slate.app/Contents/MacOS`. Paneharness
  uses those helpers from the Slate.app bundle beside it.
- `slate-application/public-application.json` records runtime checksums,
  expected build products, and the private source commit used to generate the
  package. The checksums cover the checked-in inputs. Xcode signs the copies
  inside the app during the build.
