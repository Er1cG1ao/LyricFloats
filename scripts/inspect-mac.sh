#!/usr/bin/env bash
set -euo pipefail

if [[ "$(uname -s)" != Darwin ]]; then
    printf '%s\n' 'Music.app environment inspection requires macOS.' >&2
    exit 1
fi

sw_vers
uname -m
sysctl -n machdep.cpu.brand_string 2>/dev/null || true
xcrun swift --version
xcodebuild -version
printf 'macOS SDK %s\n' "$(xcrun --sdk macosx --show-sdk-version)"

music="/System/Applications/Music.app"
if [[ -d "$music" ]]; then
    /usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$music/Contents/Info.plist" |
        awk '{ print "Music.app " $0 }'
    if [[ -x /usr/bin/sdef ]]; then
        /usr/bin/sdef "$music" |
            awk '/name="(player state|player position|current track|persistent ID|duration)" .*code=/ { sub(/^ +/, ""); print }'
    elif [[ -r "$music/Contents/Resources/Music.sdef" ]]; then
        awk '/name="(player state|player position|current track|persistent ID|duration)" .*code=/ { sub(/^ +/, ""); print }' \
            "$music/Contents/Resources/Music.sdef"
    else
        printf '%s\n' 'Music scripting dictionary unavailable; inspect it in Script Editor.'
    fi
fi

cache_root="${HOME}/Library/Caches/com.apple.Music"
for entry in Cache.db Cache.db-wal Cache.db-shm fsCachedData; do
    if [[ -r "$cache_root/$entry" ]]; then
        printf '%s · readable\n' "$entry"
    elif [[ -e "$cache_root/$entry" ]]; then
        printf '%s · present, unreadable\n' "$entry"
    else
        printf '%s · absent or inaccessible\n' "$entry"
    fi
done
