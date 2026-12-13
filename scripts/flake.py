#!/usr/bin/env python3
"""Runs the end-to-end smoke test (scripts/mcp_smoke.py) several times and counts
each check's failures, to measure how often checks fail by chance.

    scripts/flake.py                       # 5 runs on the Simulator
    scripts/flake.py 10                    # 10 runs
    VOFOCUS_DEVICE=<UDID> scripts/flake.py # on a connected device

It takes mcp_smoke.py's settings (VOFOCUS_MCP, VOFOCUS_DEVICE, SIM_NAME). Each run's
output goes to build/flake/run-<n>.log. Prints, per check that failed at least once,
how many runs it failed in, then exits 1 if any run failed.
"""
import collections
import os
import pathlib
import re
import subprocess
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
runs = int(sys.argv[1]) if len(sys.argv) > 1 else 5
logs = ROOT / "build/flake"
logs.mkdir(parents=True, exist_ok=True)

failed_checks = collections.Counter()
failed_runs = 0
for run in range(1, runs + 1):
    result = subprocess.run([sys.executable, str(ROOT / "scripts/mcp_smoke.py")], cwd=ROOT,
                            capture_output=True, text=True)
    output = result.stdout + result.stderr
    (logs / f"run-{run}.log").write_text(output)
    failures = re.findall(r"^\s*FAIL\s+(.+)$", output, re.MULTILINE)
    # A run that ended without its summary (a crash, a runner that never started).
    if result.returncode != 0 and not failures:
        failures = [f"run ended early (exit {result.returncode}); see build/flake/run-{run}.log"]
    failed_checks.update(set(failures))
    failed_runs += bool(failures)
    print(f"run {run}/{runs}: {'passed' if not failures else f'{len(failures)} failed'}", flush=True)

print(f"\n{runs - failed_runs} of {runs} runs passed.")
for check, count in failed_checks.most_common():
    print(f"  {count}/{runs}  {check}")
sys.exit(1 if failed_runs else 0)
