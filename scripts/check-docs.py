#!/usr/bin/env python3
"""Fails when the docs have fallen behind the code:

- every VOFOCUS_* setting the code or scripts use is described in README.md or docs/;
- every MCP tool is in README.md, and has its own section in docs/MCP-TOOLS.md;
- every runner endpoint is in docs/RUNNER-API.md;
- the version is the same in Installation.swift and project.yml.

    scripts/check-docs.py

Runs in CI on every push and pull request (.github/workflows/checks.yml). It checks
that things are mentioned, not that what's written is right: keep reading the docs.
"""
import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
# Set by VOFocus itself, between its own parts, or markers in its logs; not for
# people to set.
INTERNAL = {"VOFOCUS_BROADCAST", "VOFOCUS_HOST_HANDLES_INT", "VOFOCUS_LISTEN_ADDRESS",
            "VOFOCUS_READY", "VOFOCUS_STOPPED"}


def read(*globs):
    return "\n".join(p.read_text(errors="replace") for g in globs for p in sorted(ROOT.glob(g)) if p.is_file())


code = read("Host/Sources/**/*.swift", "Runner/**/*.swift", "Broadcast/**/*.swift", "scripts/*.sh", "scripts/*.py")
docs = read("README.md", "docs/*.md")
problems = []

for name in sorted(set(re.findall(r"\bVOFOCUS_[A-Z_]+[A-Z]\b", code)) - INTERNAL):
    if name not in docs:
        problems.append(f"{name} is used in the code but not described in README.md or docs/")

readme = (ROOT / "README.md").read_text()
catalog = (ROOT / "Host/Sources/vofocus-mcp/ToolCatalog.swift").read_text()
for tool in sorted(set(re.findall(r'name: "([a-z_]+)"', catalog))):
    if f"`{tool}`" not in readme:
        problems.append(f"MCP tool {tool} isn't in README.md")

# docs/MCP-TOOLS.md: a "### `tool`" section for every tool, and none for a tool that's gone.
mcp_tools = set(re.findall(r'name: "([a-z_]+)"', catalog))
sections = set(re.findall(r"^### `([a-z_]+)`\s*$", (ROOT / "docs/MCP-TOOLS.md").read_text(), re.M))
for tool in sorted(mcp_tools - sections):
    problems.append(f"MCP tool {tool} has no section (### `{tool}`) in docs/MCP-TOOLS.md")
for tool in sorted(sections - mcp_tools):
    problems.append(f"docs/MCP-TOOLS.md has a section for {tool}, which isn't an MCP tool")

runner_api = (ROOT / "docs/RUNNER-API.md").read_text()
for method, path in sorted(set(re.findall(r'case \("(GET|POST)", "(/[^"]*)"\)', read("Runner/*.swift")))):
    if path not in runner_api:
        problems.append(f"runner endpoint {method} {path} isn't in docs/RUNNER-API.md")

version = re.search(r'version = "([^"]+)"', (ROOT / "Host/Sources/VOFocusKit/Installation.swift").read_text()).group(1)
for found in re.findall(r'MARKETING_VERSION: "([^"]+)"', (ROOT / "project.yml").read_text()):
    if found != version:
        problems.append(f"project.yml has MARKETING_VERSION {found}, Installation.swift has {version}")

for problem in problems:
    print(problem)
sys.exit(1 if problems else 0)
