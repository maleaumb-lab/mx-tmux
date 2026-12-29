#!/bin/zsh
# Builds the hover helper (hover.swift) with the Command Line Tools swiftc (no Xcode). MT_HOVER overrides the target.
set -e
S=${0:A:h}; T=${MT_HOVER:-$HOME/Library/Application Support/MultitaskTmux/hover}
mkdir -p "${T:h}"
swiftc -O -target arm64-apple-macos13.0 -o "$T.new" "$S/hover.swift"
mv -f "$T.new" "$T"; echo "built $T"
