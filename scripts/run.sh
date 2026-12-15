#!/usr/bin/env bash
set -euo pipefail

# Installs a debug build into ~/Applications and opens it there. macOS refuses notification
# permission to apps launched from other folders, such as build/.
here=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)
# macOS ties Accessibility and other permissions to the signature. An ad-hoc signature changes on
# every build, so prefer a development certificate when the keychain has one.
if [[ -z "${FELAN_SIGN_IDENTITY:-}" ]] && security find-identity -v -p codesigning | grep -q '"Apple Development'; then
  export FELAN_SIGN_IDENTITY="Apple Development"
fi
built=$("$here/bundle.sh" debug)
target="$HOME/Applications/Felan.app"

if [[ -e "$target" ]]; then
  existing=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$target/Contents/Info.plist" 2>/dev/null || true)
  if [[ "$existing" != ai.felan.mac ]]; then
    printf '%s is another app, not replacing it\n' "$target" >&2
    exit 1
  fi
fi

osascript -e 'tell application id "ai.felan.mac" to quit' >/dev/null 2>&1 || true
while pgrep -qf "$target/Contents/MacOS/Felan"; do sleep 0.2; done
mkdir -p "$HOME/Applications"
rm -rf -- "$target"
ditto "$built" "$target"
open "$target"
printf '%s\n' "$target"
