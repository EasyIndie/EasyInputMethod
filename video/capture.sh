#!/bin/bash
# Native state capture. No onscreen windows or system events.
set -euo pipefail
cd "$(dirname "$0")/.."
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
trap 'exit 1' INT TERM
mkdir -p "$work/Resources" video/public
cp data/generated/{wubi86-core,pinyin-core,pinyin-chars,B0-runtime}.tsv modules/keymap/data/key-roots-wubi86.tsv data/sources/wubi86-level3-codes.tsv "$work/Resources/"
cargo build --locked --release -p ime-ffi
swiftc -warnings-as-errors -I crates/ime-ffi/include video/Example.swift video/main.swift \
    platforms/macos/Sources/{ImeSession,Config,CandidateWindow,InHostTextInput,WindowPlacement,CaretPlacement,LearningHints,Practice,PracticeWindow,PassageBank,PassageWindow,PracticeAnswerView,PracticeExplanationView,RootNotes}.swift \
    modules/keymap/Sources/{KeyboardMapView,KeymapPanelView,KeyRootLayout}.swift \
    target/release/libime_ffi.a -framework AppKit -o "$work/capture"
"$work/capture" "$work" "$PWD/video/public"
