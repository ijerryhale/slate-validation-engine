#!/bin/bash

default_slate_app() {
    local public_root="$1"
    local private_app="$public_root/../build/Debug/Slate.app"
    local public_debug_app="$public_root/slate-application/build/Debug/Slate.app"
    if [[ -f "$public_root/../Slate.xcodeproj/project.pbxproj" && -x "$private_app/Contents/MacOS/Slate" ]]; then
        printf '%s\n' "$private_app"
    elif [[ -x "$public_debug_app/Contents/MacOS/Slate" ]]; then
        printf '%s\n' "$public_debug_app"
    else
        printf '%s\n' "$public_root/slate-application/build/Release/Slate.app"
    fi
}

stage_slate_app() {
    local source_app="$1"
    local scratch="$2"
    local bundle_suffix="${3:-}"
    if [[ "$source_app" == "${SLATE_AUTOMATION_STAGED_APP:-}" ]]; then
        printf '%s\n' "$source_app"
        return
    fi

    local staged_app="$scratch/Slate.app"
    ditto "$source_app" "$staged_app" || return
    if [[ -n "$bundle_suffix" ]]; then
        /usr/libexec/PlistBuddy -c "Set CFBundleIdentifier com.tmt.slate.$bundle_suffix.${scratch##*.}" \
            "$staged_app/Contents/Info.plist" || return
        /usr/bin/codesign --force --sign - --timestamp=none "$staged_app" || return
    fi
    printf '%s\n' "$staged_app"
}

