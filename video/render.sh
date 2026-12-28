#!/bin/sh
set -eu
chrome="/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"
if [ -x "$chrome" ]; then
    set -- "$@" --browser-executable="$chrome" --gl=angle
fi
exec ./node_modules/.bin/remotion render src/index.tsx "$@" --concurrency=3 --color-space=bt709
