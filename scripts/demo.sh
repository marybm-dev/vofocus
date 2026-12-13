#!/usr/bin/env bash
# Builds the demo app (scripts/build-demo.sh) and runs this checkout's vofocus with
# DEMO_BUNDLE_ID and DEMO_APP set, so the scenarios in scenarios/demo can find it. For
# any command, such as record; `vofocus demo` does the same for run.
#
#   scripts/demo.sh run scenarios/demo
#   scripts/demo.sh run scenarios/demo --device <UDID or name>
#   scripts/demo.sh record scenarios/demo/static-order.yml --write
set -euo pipefail
cd "$(dirname "$0")/.."

DEVICE_ARGS=()
args=("$@")
for ((i = 0; i < ${#args[@]}; i++)); do
  [[ "${args[$i]}" == "--device" ]] && DEVICE_ARGS=(--device "${args[$((i + 1))]:-}")
done

DEMO=$(scripts/build-demo.sh ${DEVICE_ARGS[@]+"${DEVICE_ARGS[@]}"})
DEMO_BUNDLE_ID=$(sed -n 's/^DEMO_BUNDLE_ID=//p' <<< "$DEMO")
DEMO_APP=$(sed -n 's/^DEMO_APP=//p' <<< "$DEMO")
export DEMO_BUNDLE_ID DEMO_APP

swift build -c release --package-path Host --product vofocus > /dev/null
exec Host/.build/release/vofocus "$@"
