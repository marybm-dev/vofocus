"""Generates the diagrams in docs/, a light and a dark SVG for each, from scripts/diagrams/.

    python3 scripts/architecture-diagram.py docs
"""
import os
import sys

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "diagrams"))
sys.dont_write_bytecode = True

import common  # noqa: E402

DIAGRAMS = ["overview", "session", "recording"]

if __name__ == "__main__":
    out = sys.argv[1]
    only = sys.argv[2:] or DIAGRAMS
    for module_name in only:
        d = __import__(module_name)
        for theme_name, theme in common.THEMES.items():
            c = common.Canvas(theme, d.W, d.H, d.TITLE, d.DESC)
            d.draw(c)
            with open(f"{out}/{d.NAME}-{theme_name}.svg", "w") as f:
                f.write(c.svg() + "\n")
            print(f"wrote {out}/{d.NAME}-{theme_name}.svg")
