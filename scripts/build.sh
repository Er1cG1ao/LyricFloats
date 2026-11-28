#!/usr/bin/env bash
set -euo pipefail

if [[ "$(uname -s)" != Darwin ]]; then
    printf '%s\n' 'LyricFloats requires macOS and an Xcode Swift 6 toolchain.' >&2
    exit 1
fi

cd -P -- "$(dirname -- "${BASH_SOURCE[0]}")/.."

check_trash_path() {
    case "$1/" in
        */.Trash/*|*/.Trashes/*)
            printf 'Build path is in the Trash: %s\n' "$1" >&2
            printf '%s\n' 'Restore or copy LyricFloats to a regular folder, then open a new Terminal there.' >&2
            exit 1
            ;;
    esac
}

check_trash_path "$PWD"
if [[ -d dist ]]; then
    check_trash_path "$(cd -P -- dist && pwd -P)"
fi

config="${LYRICFLOATS_CONFIGURATION:-release}"
identity="${LYRICFLOATS_SIGN_IDENTITY:--}"
resources="$PWD/Sources/LyricFloats/Resources"

xcrun swift build --configuration "$config" --product LyricFloats
bin_path="$(xcrun swift build --configuration "$config" --show-bin-path)"
mkdir -p dist
dist_path="$(cd -P -- dist && pwd -P)"
check_trash_path "$dist_path"
staging="$(mktemp -d "$dist_path/.lyricfloats.XXXXXX")"
preserve_staging=false
trap 'if [[ "$preserve_staging" == false ]]; then rm -rf -- "$staging"; fi' EXIT
app="$staging/LyricFloats.app"
mkdir -p "$app/Contents/MacOS"
install -m 755 "$bin_path/LyricFloats" "$app/Contents/MacOS/LyricFloats"
install -m 644 "$resources/Info.plist" "$app/Contents/Info.plist"
asset_output="$app/Contents/Resources"
mkdir -p "$asset_output/zh-Hans.lproj"
install -m 644 "$resources"/zh-Hans.lproj/*.strings "$asset_output/zh-Hans.lproj/"

sdk_version="$(xcrun --sdk macosx --show-sdk-version)"
if [[ "${sdk_version%%.*}" -ge 26 ]] && xcrun --sdk macosx --find actool >/dev/null 2>&1; then
    icon_info="$staging/IconInfo.plist"
    xcrun --sdk macosx actool --compile "$asset_output" \
        --platform macosx --target-device mac --minimum-deployment-target 14.0 \
        --development-region en --warnings --errors \
        --app-icon LyricFloats --output-partial-info-plist "$icon_info" \
        "$resources/LyricFloats.icon" >&2
    /usr/libexec/PlistBuddy -c "Merge \"$icon_info\"" "$app/Contents/Info.plist"
else
    install -m 644 "$resources/LyricFloatsLegacy.icns" "$asset_output/"
    plutil -insert CFBundleIconFile -string LyricFloatsLegacy "$app/Contents/Info.plist"
fi
plutil -lint "$app/Contents/Info.plist" >/dev/null
codesign --force --sign "$identity" --options runtime --timestamp=none \
    --entitlements "$resources/LyricFloats.entitlements" "$app"
codesign --verify --strict "$app"

destination="$dist_path/LyricFloats.app"
if [[ -e "$destination" ]]; then
    [[ -f "$destination/Contents/Info.plist" ]]
    [[ "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$destination/Contents/Info.plist")" == app.lyricfloats.probe ]]
    preserve_staging=true
    mv -- "$destination" "$staging/previous.app"
fi
if ! mv -- "$app" "$destination"; then
    if [[ -d "$staging/previous.app" ]]; then
        if mv -- "$staging/previous.app" "$destination"; then
            preserve_staging=false
        else
            printf 'Previous app preserved at: %s\n' "$staging/previous.app" >&2
        fi
    fi
    exit 1
fi
preserve_staging=false
printf '%s\n' "$destination"
