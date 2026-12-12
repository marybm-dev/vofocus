"""Shared look for the docs/ diagrams: themes, styles and a small SVG canvas.

Each diagram module defines NAME (the file stem in docs/), TITLE, DESC (the long
description screen readers get), W, H and draw(c), and is listed in DIAGRAMS in
scripts/architecture-diagram.py, which writes a light and a dark SVG for each.
"""

SANS = "-apple-system, BlinkMacSystemFont, 'Segoe UI', Helvetica, Arial, sans-serif"
MONO = "ui-monospace, SFMono-Regular, Menlo, Consolas, monospace"

# mac: the Mac side (blue). dev: the device side (green). aud: recording and
# sound (purple). ring: VoiceOver's focus outline.
THEMES = {
    "light": dict(bg="#f6f7f9", mac="#e8eef8", dev="#eaf4ef", box="#ffffff", line="#c9d0da",
                  acc="#2856c9", devc="#1f7a52", aud="#8a4fbf", ring="#111111", chip="#eceff4",
                  muted="#5b6676", text="#16202e", audbox="#f6effc"),
    "dark": dict(bg="#0d1117", mac="#1a2638", dev="#172a23", box="#18202b", line="#354152",
                 acc="#7fa2ff", devc="#5fcf9a", aud="#c9a2ff", ring="#f2f2f2", chip="#212b38",
                 muted="#9aa6b6", text="#e6ebf2", audbox="#221d2e"),
}


def esc(s):
    return s.replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;")


class Canvas:
    """Collects SVG elements. Classes (see style()): boxes box, box-mcp (blue), box-run
    (green), box-kit (dashed blue), box-aud (dashed purple); zones zone-mac, zone-dev;
    text t-zone, t-title, t-sub, t-mono, t-edge, plus colour t-acc, t-dev, t-aud; lines
    edge, edge-acc, edge-dev, edge-aud, with heads h, ha, hd, hu."""

    def __init__(self, t, w, h, title, desc):
        self.t, self.w, self.h, self.o = t, w, h, []
        a = self.o.append
        a(f'<svg xmlns="http://www.w3.org/2000/svg" width="{w}" height="{h}" viewBox="0 0 {w} {h}" '
          'role="img" aria-labelledby="svg-title svg-desc">')
        a(f'<title id="svg-title">{esc(title)}</title>')
        a(f'<desc id="svg-desc">{esc(desc)}</desc>')
        a(style(t))
        a(f'<rect class="bg" width="{w}" height="{h}" rx="14"/>')
        a('<defs>')
        for mid, cls in [("h", "head"), ("ha", "head-acc"), ("hd", "head-dev"), ("hu", "head-aud")]:
            a(f'<marker id="{mid}" viewBox="0 0 10 10" refX="9" refY="5" markerWidth="7" markerHeight="7" '
              f'orient="auto-start-reverse"><path class="{cls}" d="M0,0 L10,5 L0,10 z"/></marker>')
        a('</defs>')

    def raw(self, s):
        self.o.append(s)

    def rect(self, x, y, w, h, cls="box", rx=10):
        self.o.append(f'<rect class="{cls}" x="{x}" y="{y}" width="{w}" height="{h}" rx="{rx}"/>')

    box = rect

    def text(self, x, y, s, cls, anchor=None):
        a = f' text-anchor="{anchor}"' if anchor else ""
        self.o.append(f'<text class="{cls}" x="{x}" y="{y}"{a}>{esc(s)}</text>')

    def lines(self, x, y, rows, cls="t-sub", step=17):
        """Several lines of text, one under the other."""
        for i, s in enumerate(rows):
            self.text(x, y + i * step, s, cls)

    def line(self, d, cls="edge", head="h", start=False, dashed=False):
        m = f' marker-start="url(#{head})"' if start else ""
        c = cls + (" dashed" if dashed else "")
        self.o.append(f'<path class="{c}" d="{d}" marker-end="url(#{head})"{m}/>')

    def chip(self, x, y, w, h, label, rx=6):
        self.rect(x, y, w, h, "chip", rx)
        self.text(x + w / 2, y + h / 2 + 4, label, "t-mono", "middle")

    def svg(self):
        return "\n".join(self.o + ["</svg>"])


def style(t):
    return f"""<style>
.bg{{fill:{t['bg']}}} .zone-mac{{fill:{t['mac']}}} .zone-dev{{fill:{t['dev']}}}
.box{{fill:{t['box']};stroke:{t['line']};stroke-width:1.25}}
.box-kit{{fill:none;stroke:{t['acc']};stroke-width:1.25;stroke-dasharray:4 4}}
.box-run{{fill:{t['box']};stroke:{t['devc']};stroke-width:2}}
.box-mcp{{fill:{t['box']};stroke:{t['acc']};stroke-width:2}}
.box-aud{{fill:{t['audbox']};stroke:{t['aud']};stroke-width:1.5;stroke-dasharray:6 3}}
.ring{{fill:none;stroke:{t['ring']};stroke-width:3}} .chip{{fill:{t['chip']}}}
.t-zone{{font:600 13px {MONO};letter-spacing:.08em;fill:{t['muted']}}}
.t-title{{font:600 14.5px {SANS};fill:{t['text']}}} .t-sub{{font:400 12px {SANS};fill:{t['muted']}}}
.t-mono{{font:500 11.5px {MONO};fill:{t['text']}}} .t-edge{{font:400 11px {MONO};fill:{t['muted']}}}
.t-acc{{fill:{t['acc']}}} .t-dev{{fill:{t['devc']}}} .t-aud{{fill:{t['aud']}}}
.edge{{stroke:{t['muted']};stroke-width:1.5;fill:none}} .edge-acc{{stroke:{t['acc']};stroke-width:2;fill:none}}
.edge-dev{{stroke:{t['devc']};stroke-width:2;fill:none}} .edge-aud{{stroke:{t['aud']};stroke-width:2;fill:none;stroke-dasharray:2 4;stroke-linecap:round}}
.dashed{{stroke-dasharray:5 4}}
.head{{fill:{t['muted']}}} .head-acc{{fill:{t['acc']}}} .head-dev{{fill:{t['devc']}}} .head-aud{{fill:{t['aud']}}}
</style>"""
