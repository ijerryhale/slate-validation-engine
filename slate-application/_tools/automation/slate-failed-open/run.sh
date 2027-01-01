#!/bin/bash
set -euo pipefail

sample_dir="$(cd "$(dirname "$0")" && pwd)"
repo_root="$(cd "$sample_dir/../../../.." && pwd)"
source "$sample_dir/../slate_app.sh"

usage() {
    printf 'Usage: %s [--current-session] [path-to-Slate.app]\n' "$(basename "$0")"
    printf 'Checks that failed movie and package opens preserve the loaded session.\n'
}
if [[ "${1:-}" == "--help" || "${1:-}" == "-h" ]]; then
    usage
    exit 0
fi
current_session=0
if [[ "${1:-}" == "--current-session" ]]; then
    current_session=1
    shift
fi
if [[ $# -gt 1 || "${1:-}" == -* ]]; then
    usage >&2
    exit 64
fi

app="${1:-${SLATE_APP_PATH:-$(default_slate_app "$repo_root")}}"
if [[ ! -x "$app/Contents/MacOS/Slate" || ! -f "$app/Contents/Info.plist" ]]; then
    printf 'Expected Slate.app at %s\n' "$app" >&2
    exit 66
fi
app="$(cd "$app" && pwd -P)"
fixture_root="${SLATE_FIXTURE_ROOT:-$repo_root/fixtures}"
movie="${SLATE_FIXTURE_MOVIE:-$fixture_root/media_mov/valid/source-chapters-crop.mov}"
package="${SLATE_FIXTURE_PACKAGE:-$fixture_root/media_pkg/valid/source-chapters-crop.itmsp/metadata.xml}"

scratch="$(mktemp -d "${TMPDIR:-/tmp}/slate-failed-open.XXXXXX")"
scratch="$(cd "$scratch" && pwd -P)"
app_pid=
cleanup() {
    if [[ -n "$app_pid" ]]; then
        kill "$app_pid" 2>/dev/null || true
    fi
    rm -rf "$scratch"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

if [[ "$current_session" == 0 ]]; then
    app="$(stage_slate_app "$app" "$scratch")"
    open -na "$app" --stderr "$scratch/app.log" --args -ApplePersistenceIgnoreState YES -AutoloadSidecarsEnabled NO
    for ((attempt = 0; attempt < 50; attempt++)); do
        app_pid="$(/bin/ps -A -o pid= -o comm= | awk -v executable="$app/Contents/MacOS/Slate" '
            { pid = $1; sub(/^[[:space:]]*[[:digit:]]+[[:space:]]+/, "") }
            $0 == executable && !found { found = pid }
            END { if (found) print found }
        ')"
        if [[ -n "$app_pid" ]]; then
            break
        fi
        sleep 0.1
    done
    if [[ -z "$app_pid" ]]; then
        printf 'Could not find the temporary Slate app process.\n' >&2
        exit 1
    fi
fi

status=0
/usr/bin/python3 - "$app" "$scratch" "$current_session" "$movie" "$package" <<'PY' || status=$?
import json
from pathlib import Path
import subprocess
import sys
import time

app, scratch, current_session, movie, package = sys.argv[1:]


def require(condition, message):
    if not condition:
        raise SystemExit(f"FAIL {message}")


def event(code, value, *, ok=True):
    argument = "(eventArgument as real)" if code == "SSEC" else "eventArgument"
    target = app.replace('\\', '\\\\').replace('"', '\\"')
    script = f"""on run argv
    set eventArgument to item 1 of argv
    tell application "{target}" to «event SLAT{code}» {argument}
end run
"""
    reply = subprocess.run(
        ["/usr/bin/osascript", "-", str(value)],
        input=script, capture_output=True, text=True, timeout=20,
    )
    require(reply.returncode == 0, f"{code} Apple Event failed: {reply.stderr.strip()}")
    try:
        payload = json.loads(reply.stdout)
    except json.JSONDecodeError as error:
        raise SystemExit(f"FAIL {code} returned invalid JSON: {reply.stdout!r}") from error
    require(
        isinstance(payload, dict) and payload.get("schemaVersion") == "operatorResult.v1"
        and payload.get("eventClass") == "SLAT" and payload.get("eventID") == code
        and payload.get("ok") is ok,
        f"{code} returned an unexpected reply: {payload}",
    )
    if ok:
        require("result" in payload, f"{code} reply is missing its result")
        return payload["result"]
    error = payload.get("error")
    require(
        isinstance(error, dict) and error.get("code") == "openFailed"
        and isinstance(error.get("appleEventError"), int) and error.get("message"),
        f"{code} expected an openFailed error for {value}, got {error}",
    )


def wait_for_snapshot(condition, message):
    deadline = time.monotonic() + 5
    while time.monotonic() < deadline:
        snapshot = event("SNAP", "status")
        if condition(snapshot):
            return snapshot
        time.sleep(0.1)
    raise SystemExit(f"FAIL {message}")


def matches_path(snapshot, key, expected):
    actual = snapshot.get(key)
    return isinstance(actual, str) and bool(actual) and Path(actual).resolve() == expected


if current_session == "0":
    movie = Path(movie).resolve()
    package = Path(package).resolve()
    require(movie.is_file() and package.is_file(), f"missing fixture movie or package: {movie}, {package}")
    event("FPTH", movie)
    wait_for_snapshot(
        lambda snapshot: matches_path(snapshot, "moviePath", movie) and snapshot.get("durationSeconds", 0) > 0,
        f"Slate did not finish opening {movie}",
    )
    event("FPTH", package)
    event("SSEC", 12.5)
    before = wait_for_snapshot(
        lambda snapshot: abs(snapshot.get("playbackSeconds", 0) - 12.5) <= 0.05,
        "Slate did not reach 12.5 seconds after the seek",
    )
    require(matches_path(before, "moviePath", movie), f"unexpected loaded movie: {before}")
    require(matches_path(before, "packagePath", package), f"unexpected loaded package: {before}")
else:
    before = event("SNAP", "status")

keys = ("moviePath", "packagePath", "durationSeconds", "playbackSeconds")
require(
    all(key in before for key in keys) and before["moviePath"] and before["packagePath"]
    and before["durationSeconds"] > 0,
    f"expected a loaded movie and package before testing rejected opens: {before}",
)

for name, content in [("rejected.mov", "Not a movie.\n"), ("rejected.json", "{\n")]:
    path = Path(scratch, name)
    path.write_text(content, encoding="utf-8")
    event("FPTH", path, ok=False)
    after = event("SNAP", "status")
    for key in keys:
        require(after.get(key) == before[key], f"{name} changed {key} from {before[key]!r} to {after.get(key)!r}")
    print(f"PASS {name} returned openFailed and preserved the session")
PY
if [[ "$status" != 0 && -n "$app_pid" ]]; then
    tail -20 "$scratch/app.log" >&2
fi
exit "$status"
