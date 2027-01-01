#!/bin/bash
set -euo pipefail
probe_dir="$(cd "$(dirname "$0")" && pwd)"
app_source="$(cd "$probe_dir/../../.." && pwd)/Slate"
output="${1:-$probe_dir/probe.dylib}"
xcrun --sdk macosx clang -dynamiclib -fno-objc-arc -fblocks -undefined dynamic_lookup \
    -framework Cocoa -framework AVFoundation -framework AVKit -framework CoreMedia -framework CoreGraphics \
    -I "$app_source/Slate" -I "$app_source/OtherSources" \
    -I "$app_source/Controller" -I "$app_source/View" \
    "$probe_dir/probe.m" -o "$output"
