#!/bin/bash
# Fails if the repository contains something that identifies a real device: a
# physical device's UDID (8 hex digits, a dash, 16 more), or, on a Mac that knows
# devices, any of their UDIDs or names. Test data uses made-up UDIDs that start
# with 00000000.
#
#   scripts/check-private-ids.sh
#
# Runs in CI on every push and pull request (.github/workflows/checks.yml).
set -euo pipefail
cd "$(dirname "$0")/.."

status=0

# Physical-device UDIDs, except made-up ones.
found=$(git grep -nIE '[0-9A-Fa-f]{8}-[0-9A-Fa-f]{16}' -- . | python3 -I -c '
import re, sys
udid = re.compile(r"(?<![0-9A-Fa-f-])[0-9A-Fa-f]{8}-[0-9A-Fa-f]{16}(?![0-9A-Fa-f])")
for line in sys.stdin:
    text = line.split(":", 2)[-1]
    if any(not found.startswith("00000000") for found in udid.findall(text)):
        sys.stdout.write(line)
' || true)
if [[ -n "$found" ]]; then
  echo "Device UDIDs in the repository (use a made-up one starting with 00000000):"
  echo "$found"
  status=1
fi

# On a Mac, the devices it knows, by UDID and name.
if command -v xcrun > /dev/null && xcrun --find devicectl > /dev/null 2>&1; then
  json=$(mktemp)
  trap 'rm -f "$json"' EXIT
  if xcrun devicectl list devices -q -j "$json" > /dev/null 2>&1; then
    while IFS= read -r value; do
      [[ -z "$value" ]] && continue
      if found=$(git grep -nIF -- "$value" -- .); then
        echo "A device this Mac knows (\"$value\") is in the repository:"
        echo "$found"
        status=1
      fi
    done < <(python3 -I -c '
import json, sys
for d in json.load(open(sys.argv[1]))["result"]["devices"]:
    if d.get("hardwareProperties", {}).get("reality") != "physical":
        continue
    print(d["hardwareProperties"].get("udid", ""))
    print(d.get("deviceProperties", {}).get("name", ""))
' "$json")
  fi
fi

[[ $status == 0 ]] && echo "No device identifiers found."
exit $status
