#!/bin/bash
set -euo pipefail

sample_dir="$(cd "$(dirname "$0")" && pwd)"
repo_root="$(cd "$sample_dir/../../../.." && pwd)"
source "$sample_dir/../slate_app.sh"

usage() {
    printf 'Usage: %s [path-to-Slate.app]\n' "$(basename "$0")"
    printf 'Requires Xcode and a macOS GUI session. Defaults to %s.\n' "$(default_slate_app "$repo_root")"
}
if [[ "${1:-}" == "--help" || "${1:-}" == "-h" ]]; then
    usage
    exit 0
fi
if [[ $# -gt 1 || "${1:-}" == -* ]]; then
    usage >&2
    exit 64
fi

source_app="${1:-${SLATE_APP_PATH:-$(default_slate_app "$repo_root")}}"
movie="${SLATE_PROBE_MOVIE:-$repo_root/fixtures/media_mov/valid/source-chapters-crop.mov}"
if [[ ! -x "$source_app/Contents/MacOS/Slate" || ! -f "$source_app/Contents/Info.plist" ]]; then
    printf 'Expected Slate.app at %s\n' "$source_app" >&2
    exit 66
fi
if [[ ! -r "$movie" ]]; then
    printf 'Reference movie not found at %s\n' "$movie" >&2
    exit 66
fi
movie="$(cd "$(dirname "$movie")" && pwd)/$(basename "$movie")"

scratch="$(mktemp -d "${TMPDIR:-/tmp}/slate-subtitle-order.XXXXXX")"
app_pid=
watchdog_pid=
cleanup() {
    if [[ -n "$watchdog_pid" ]]; then
        kill "$watchdog_pid" 2>/dev/null || true
        wait "$watchdog_pid" 2>/dev/null || true
    fi
    if [[ -n "$app_pid" ]]; then
        kill "$app_pid" 2>/dev/null || true
        wait "$app_pid" 2>/dev/null || true
    fi
    rm -rf "$scratch"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

app="$(stage_slate_app "$source_app" "$scratch" subtitleorder)"
bash "$sample_dir/build.sh" "$scratch/probe.dylib"

# dyld loads the probe into the same process as the real player.
env DYLD_INSERT_LIBRARIES="$scratch/probe.dylib" SLATE_PROBE_DIR="$scratch" \
    SLATE_PROBE_MOVIE="$movie" SLATE_PROBE_FIXTURE_DIR="$sample_dir" \
    "$app/Contents/MacOS/Slate" -ApplePersistenceIgnoreState YES -AutoloadSidecarsEnabled NO &
app_pid=$!
(
    sleep 45 &
    sleep_pid=$!
    trap 'kill "$sleep_pid" 2>/dev/null || true; exit 0' TERM
    wait "$sleep_pid"
    printf 'Subtitle order probe timed out after 45 seconds.\n' >&2
    kill -KILL "$app_pid" 2>/dev/null || true
) &
watchdog_pid=$!

status=0
wait "$app_pid" || status=$?
app_pid=
if [[ $status -ne 0 ]]; then
    exit "$status"
fi
if [[ ! -f "$scratch/passed" ]]; then
    printf 'Slate exited before the subtitle order probe finished.\n' >&2
    exit 1
fi
