# Failed opens preserve the session

Run from the public repository root in a macOS GUI session.

```sh
slate-application/_tools/automation/slate-failed-open/run.sh
```

Pass a `Slate.app` path as the first argument to choose a build. The runner launches a temporary copy with its bundled helpers and addresses Apple Events to that copy by path. macOS requires Automation permission for the terminal or host app to control Slate.

1. Open the supplied movie and matching package. Seek to 12.5 seconds and read a status snapshot of the active review.
2. Attempt to open a malformed movie and a malformed package. Each attempt must return `openFailed`.
3. After each attempt, compare the movie path, package path, duration, and playhead to the first snapshot.

The full operator sweep calls the same script with `--current-session` after it loads its movie and package and seeks. That option tests the existing session without preparing or closing it. [Runner](run.sh) · [Public Apple Events](../../../../docs/apple-events.md)
