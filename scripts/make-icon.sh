#!/usr/bin/env bash
set -euo pipefail

# Redraws Resources/AppIcon.icns. Run it after changing the mark in FelanMark.swift.
cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.."
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT

swiftc -parse-as-library -O scripts/make-icon.swift Sources/FelanMac/Shared/FelanMark.swift -o "$work/make-icon"
"$work/make-icon" "$work/AppIcon.iconset"
iconutil --convert icns --output Resources/AppIcon.icns "$work/AppIcon.iconset"
printf '%s\n' Resources/AppIcon.icns
