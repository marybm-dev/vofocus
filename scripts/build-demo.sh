#!/usr/bin/env bash
# Builds the demo app (DemoApp/) for the scenarios in scenarios/demo and prints where it
# is, as two lines on stdout (build progress goes to stderr):
#
#   DEMO_BUNDLE_ID=<bundle prefix>.DemoApp
#   DEMO_APP=<build folder>/DerivedData/Build/Products/Debug-iphonesimulator/DemoApp.app
#
#   scripts/build-demo.sh                          # for the Simulator (SIM_NAME)
#   scripts/build-demo.sh --device <UDID or name>  # for a connected device
#
# `vofocus demo` and scripts/demo.sh run it. Like runner.sh, it builds into
# VOFOCUS_BUILD_DIR: build/ in a checkout by default; an installed vofocus sets it to
# ~/Library/Caches/vofocus, since the installed files are read-only.
set -euo pipefail
cd "$(dirname "$0")/.."
. scripts/lib.sh

DEVICE=""
if [[ "${1:-}" == "--device" ]]; then
  DEVICE="${2:?device name or UDID required}"
fi

BUILD="${VOFOCUS_BUILD_DIR:-$PWD/build}"
mkdir -p "$BUILD"
generate_project >&2
if [[ -n "$DEVICE" ]]; then
  DESTINATION=$(device_destination "$DEVICE")
  DERIVED="$BUILD/DerivedData-device"
  PRODUCTS="$DERIVED/Build/Products/Debug-iphoneos"
else
  DESTINATION=$(sim_destination)
  DERIVED="$BUILD/DerivedData"
  PRODUCTS="$DERIVED/Build/Products/Debug-iphonesimulator"
fi
echo "Building the demo app..." >&2
xcodebuild build -project VOFocus.xcodeproj -scheme DemoApp -destination "$DESTINATION" \
  -derivedDataPath "$DERIVED" -allowProvisioningUpdates -quiet ${SIGNING_ARGS[@]+"${SIGNING_ARGS[@]}"} >&2

# The bundle prefix from Config/Project.xcconfig, overridden by Config/Local.xcconfig and
# then by `vofocus setup`'s signing.xcconfig when they exist (an installed copy and CI
# machines have neither).
PREFIX=""
for config in Config/Project.xcconfig Config/Local.xcconfig "$SIGNING_CONFIG"; do
  [[ -f "$config" ]] || continue
  value=$(sed -n 's/^VOFOCUS_BUNDLE_PREFIX *= *//p' "$config")
  [[ -n "$value" ]] && PREFIX="$value"
done
echo "DEMO_BUNDLE_ID=$PREFIX.DemoApp"
echo "DEMO_APP=$PRODUCTS/DemoApp.app"
