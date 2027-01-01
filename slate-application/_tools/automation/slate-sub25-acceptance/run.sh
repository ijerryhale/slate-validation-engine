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
subtitles="$repo_root/fixtures/media_sub"
if [[ ! -x "$source_app/Contents/MacOS/Slate" || ! -f "$source_app/Contents/Info.plist" ]]; then
    printf 'Expected Slate.app at %s\n' "$source_app" >&2
    exit 66
fi
if [[ ! -d "$subtitles" ]]; then
    printf 'Subtitle fixtures not found at %s\n' "$subtitles" >&2
    exit 66
fi

scratch="$(mktemp -d "${TMPDIR:-/tmp}/slate-sub25-acceptance.XXXXXX")"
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

bash "$sample_dir/build.sh" "$scratch/probe.dylib"
mkdir -p "$scratch/fixtures/media_mov/valid"
ln -s "$subtitles" "$scratch/fixtures/media_sub"
movie="$scratch/fixtures/media_mov/valid/reference.mov"
xcrun --sdk macosx swift "$sample_dir/make_reference.swift" "$movie"

app="$(stage_slate_app "$source_app" "$scratch" sub25acceptance)"

# dyld loads the probe into the same process as the real player.
env DYLD_INSERT_LIBRARIES="$scratch/probe.dylib" SLATE_SUB25_PROBE="$scratch" \
    SLATE_SUB25_MOVIE="$movie" \
    "$app/Contents/MacOS/Slate" -ApplePersistenceIgnoreState YES -AutoloadSidecarsEnabled NO &
app_pid=$!
(
    sleep 90 &
    sleep_pid=$!
    trap 'kill "$sleep_pid" 2>/dev/null || true; exit 0' TERM
    wait "$sleep_pid"
    printf 'SUB25 playback probe timed out after 90 seconds.\n' >&2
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
    printf 'Slate exited before the SUB25 playback probe finished.\n' >&2
    exit 1
fi
