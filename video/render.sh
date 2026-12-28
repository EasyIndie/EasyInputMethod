#!/bin/sh
set -eu
chrome="/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"
if [ -x "$chrome" ]; then
    set -- "$@" --browser-executable="$PWD/chrome-cpu.sh"
fi
./node_modules/.bin/remotion render src/index.tsx "$@" --concurrency=3 --color-space=bt709
case "$1" in
    Brand|GuideFrame) python3 check-night.py "$2" ;;
esac
