#!/usr/bin/env bash
# Puts VOFocus's broadcast extension (screen recording on a device) into the runner app,
# or takes it out, and re-signs the app.
#
# Xcode builds the extension (target VOFocusBroadcast) but can't embed it in the runner
# app it generates for the UI test bundle, so this copies it into the app's PlugIns
# after build-for-testing. It's only there while recording is on (VOFOCUS_BROADCAST=1,
# set by the MCP server with VOFOCUS_RECORDING=1 and by `vofocus run --video` on a
# device): otherwise it's removed, so a device has it only while it can be used.
#
#   scripts/embed-broadcast.sh <path to VOFocusRunner-Runner.app> <on|off>
set -euo pipefail
cd "$(dirname "$0")/.."

APP="${1:?path to VOFocusRunner-Runner.app required}"
WANT="${2:?on or off required}"
EXTENSION="$(dirname "$APP")/VOFocusBroadcast.appex"
EMBEDDED="$APP/PlugIns/VOFocusBroadcast.appex"

if [[ "$WANT" == "on" ]]; then
  [[ -d "$EXTENSION" ]] || { echo "The broadcast extension wasn't built ($EXTENSION)." >&2; exit 1; }
  mkdir -p "$APP/PlugIns"
  rm -rf "$EMBEDDED"
  cp -R "$EXTENSION" "$EMBEDDED"
else
  [[ -d "$EMBEDDED" ]] || exit 0
  rm -rf "$EMBEDDED"
  rmdir "$APP/PlugIns" 2> /dev/null || true
fi

# Re-sign the app around its new contents with the certificate Xcode signed it with.
# The extension keeps Xcode's own signature and profile.
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT
codesign -d --extract-certificates="$WORK/cert" "$APP" 2> /dev/null
IDENTITY=$(openssl x509 -inform DER -in "$WORK/cert0" -noout -fingerprint -sha1 | sed 's/.*=//; s/://g')
codesign --force --sign "$IDENTITY" --preserve-metadata=identifier,entitlements,flags \
  --generate-entitlement-der "$APP" 2> /dev/null
codesign --verify --strict --deep "$APP"
