#!/bin/bash
set -uo pipefail

if cd -P -- "$(dirname -- "${BASH_SOURCE[0]}")" &&
   ./scripts/build.sh &&
   open "$PWD/dist/LyricFloats.app"; then
    exit 0
fi

printf '\n构建或打开失败。上方是具体错误。\n' >&2
if [[ -t 0 ]]; then
    read -r -p '按 Return 关闭。' ignored
fi
exit 1
