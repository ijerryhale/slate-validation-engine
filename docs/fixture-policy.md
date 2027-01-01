# Fixture Policy

The public fixture set stays compact. The
[`source-chapters-crop` sample](../fixtures/media_pkg/valid/source-chapters-crop.itmsp/)
uses the single public movie fixture. It supports the user manual, app adapter
smoke tests, and subtitle timing checks.

It may include:

- tiny Apple manifest XML fixtures
- tiny package JSON fixtures
- generated chapter or poster images
- SRT, SCC, ITT, and TTML subtitle/caption sidecars with valid and invalid
  cases
- golden stdout files for CLI examples
- one public movie fixture for Slate.app UI smoke tests

`valid` means the fixture is parseable and intentionally shaped. It does not
mean the validation result exits `0`; several public fixtures intentionally
produce warnings or blockers because large media is omitted.

For `fixtures/media_sub`, valid full-duration sidecars include a cue through the
reference movie’s 75.176-second out. Its embedded non-drop timecode runs at
30000/1001 fps. Invalid cases include malformed files and cues outside the
reference movie timeline. The fixture manifest records the movie and timing
contract.
