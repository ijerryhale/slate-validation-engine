#!/bin/bash
set -euo pipefail

automation_dir="$(cd "$(dirname "$0")" && pwd)"
repo_root="$(cd "$automation_dir/../../.." && pwd)"
source "$automation_dir/slate_app.sh"

usage() {
    printf 'Usage: %s [path-to-Slate.app]\n' "$(basename "$0")"
    printf 'Verifies the public package and runs all three GUI tests in sequence.\n'
}
if [[ "${1:-}" == "--help" || "${1:-}" == "-h" ]]; then
    usage
    exit 0
fi
if [[ $# -gt 1 || "${1:-}" == -* ]]; then
    usage >&2
    exit 64
fi

source_app="${1:-${SLATE_APP_PATH:-$repo_root/slate-application/build/Release/Slate.app}}"
if [[ ! -x "$source_app/Contents/MacOS/Slate" || ! -f "$source_app/Contents/Info.plist" ]]; then
    printf 'Expected Slate.app at %s\n' "$source_app" >&2
    exit 66
fi

scratch="$(mktemp -d "${TMPDIR:-/tmp}/slate-public-suite.XXXXXX")"
trap 'rm -rf "$scratch"' EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
scratch="$(cd "$scratch" && pwd -P)"

"$repo_root/tools/verify_public_package.sh"

# Use the same signing identity and application path across the fresh launches.
unset SLATE_AUTOMATION_STAGED_APP
SLATE_AUTOMATION_STAGED_APP="$(stage_slate_app "$source_app" "$scratch" publicsuite)"
export SLATE_AUTOMATION_STAGED_APP
result=0
for suite in slate-failed-open slate-subtitle-order slate-sub25-acceptance; do
    printf '\nRunning %s\n' "$suite"
    "$automation_dir/$suite/run.sh" "$SLATE_AUTOMATION_STAGED_APP" || result=1
done
exit "$result"
