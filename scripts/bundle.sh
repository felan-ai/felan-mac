#!/usr/bin/env bash
set -euo pipefail

configuration=${1:-release}
if [[ $# -gt 1 || ( "$configuration" != release && "$configuration" != debug ) ]]; then
  printf 'Usage: %s [release|debug]\n' "$0" >&2
  exit 2
fi

cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.."
root=$(pwd -P)
swift build --configuration "$configuration" >&2
bin_path=$(swift build --configuration "$configuration" --show-bin-path)

mkdir -p "$root/build"
stage=$(mktemp -d "$root/build/.Felan.XXXXXX")
trap 'rm -rf -- "$stage"' EXIT
app="$stage/Felan.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
install -m 755 "$bin_path/FelanMac" "$app/Contents/MacOS/Felan"
install -m 644 "$root/Resources/Info.plist" "$app/Contents/Info.plist"
install -m 644 "$root/Resources/AppIcon.icns" "$app/Contents/Resources/AppIcon.icns"
# Set FELAN_SIGN_IDENTITY to a certificate such as "Apple Development" to sign with it
# instead of an ad-hoc signature.
codesign --force --sign "${FELAN_SIGN_IDENTITY:--}" --options runtime --entitlements "$root/Resources/Felan.entitlements" "$app"

bundle="$root/build/Felan.app"
rm -rf -- "$bundle"
mv -- "$app" "$bundle"
printf '%s\n' "$bundle"
