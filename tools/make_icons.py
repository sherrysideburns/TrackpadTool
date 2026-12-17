"""Renders TrackpadTool's icons from the three-finger swipe pictogram (the
same drawing as GestureArt in Sources/TrackpadTool/Pictures.swift):

- the app icon: clear Liquid Glass (see-through glass, white fingertips)
  -> Resources/AppIcon.icns and Resources/AppIcon-1024.png
- the menu bar icon: the pictogram as a template image
  -> Resources/MenuBarIcon.png (18 px) and MenuBarIcon@2x.png (36 px)

The SVG sources are written next to this script. Needs rsvg-convert
(librsvg) and Pillow.

Usage: python3 tools/make_icons.py
"""
import subprocess
from pathlib import Path

from PIL import Image

ROOT = Path(__file__).resolve().parent.parent
TOOLS = ROOT / "tools"
RES = ROOT / "Resources"

# The pictogram, in GestureArt's 200 x 124 space: three fingertips in a
# slight arc (outer ones lower), a chevron on each side.
TIPS = [(70, 68), (100, 56), (130, 68)]
CHEVRONS = {"up": (100, 8), "down": (100, 116), "left": (38, 62), "right": (162, 62)}


def chevron_path(scale, ox, oy, size):
    out = []
    for d, (x, y) in CHEVRONS.items():
        px, py = ox + x * scale, oy + y * scale
        s = size * scale
        a, b = {
            "up": ((px - s, py + s), (px + s, py + s)),
            "down": ((px - s, py - s), (px + s, py - s)),
            "left": ((px + s, py - s), (px + s, py + s)),
            "right": ((px - s, py - s), (px - s, py + s)),
        }[d]
        out.append(f"M{a[0]:.1f},{a[1]:.1f} L{px:.1f},{py:.1f} L{b[0]:.1f},{b[1]:.1f}")
    return " ".join(out)


def tip_rects(scale, ox, oy, w, h):
    return "".join(
        f'<rect x="{ox + x * scale - w * scale / 2:.1f}" y="{oy + y * scale - h * scale / 2:.1f}" '
        f'width="{w * scale:.1f}" height="{h * scale:.1f}" rx="{w * scale / 2:.1f}"/>'
        for x, y in TIPS)


def app_icon_svg():
    S = 3.7
    ox, oy = 512 - 100 * S, 512 - 62 * S
    tips = tip_rects(S, ox, oy, 17.5, 46)
    chev = chevron_path(S, ox, oy, 12)
    sq = '<rect x="100" y="100" width="824" height="824" rx="185"/>'
    return f'''<svg xmlns="http://www.w3.org/2000/svg" width="1024" height="1024" viewBox="0 0 1024 1024">
<defs>
<linearGradient id="bgfill" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="#FFFFFF" stop-opacity="0.30"/><stop offset="1" stop-color="#FFFFFF" stop-opacity="0.12"/></linearGradient>
<linearGradient id="gf" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#FFFFFF" stop-opacity="0.95"/><stop offset="1" stop-color="#FFFFFF" stop-opacity="0.75"/></linearGradient>
<linearGradient id="edge" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="white" stop-opacity="0.6"/><stop offset="0.45" stop-color="white" stop-opacity="0"/><stop offset="1" stop-color="white" stop-opacity="0.24"/></linearGradient>
<linearGradient id="rim" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="white" stop-opacity="0.55"/><stop offset="0.35" stop-color="white" stop-opacity="0.05"/><stop offset="0.7" stop-color="white" stop-opacity="0.02"/><stop offset="1" stop-color="white" stop-opacity="0.3"/></linearGradient>
<radialGradient id="spec" cx="0.3" cy="0.12" r="0.75"><stop offset="0" stop-color="white" stop-opacity="0.28"/><stop offset="1" stop-color="white" stop-opacity="0"/></radialGradient>
<filter id="sh" x="-30%" y="-30%" width="160%" height="160%"><feGaussianBlur stdDeviation="16"/></filter>
<filter id="ish" x="-10%" y="-10%" width="120%" height="140%"><feGaussianBlur stdDeviation="40"/></filter>
<clipPath id="sq">{sq}</clipPath>
</defs>
<g opacity="0.35" filter="url(#ish)"><rect x="130" y="150" width="764" height="800" rx="185" fill="black"/></g>
<g clip-path="url(#sq)">
<rect x="100" y="100" width="824" height="824" fill="url(#bgfill)"/>
<rect x="100" y="100" width="824" height="824" fill="url(#spec)"/>
<g transform="translate(0,14)" filter="url(#sh)" opacity="0.3" fill="black" stroke="black" stroke-width="{9 * S:.1f}" stroke-linecap="round" stroke-linejoin="round">{tips}<path d="{chev}" fill="none"/></g>
<g fill="url(#gf)">{tips}</g>
<g fill="url(#edge)">{tips}</g>
<g fill="none" stroke="white" stroke-opacity="0.55" stroke-width="3">{tips}</g>
<path d="{chev}" fill="none" stroke="#FFFFFF" stroke-width="{10.5 * S:.1f}" stroke-linecap="round" stroke-linejoin="round"/>
<path d="{chev}" fill="none" stroke="white" stroke-opacity="0.35" stroke-width="3" stroke-linecap="round" stroke-linejoin="round" transform="translate(0,-4)"/>
</g>
<rect x="101.5" y="101.5" width="821" height="821" rx="184" fill="none" stroke="url(#rim)" stroke-width="3"/>
</svg>'''


def menubar_svg():
    # Black on transparent (a template image): macOS colours it for the
    # light or dark menu bar. Fingertips and chevrons a little bolder than in
    # the app so they hold up at 18 pt.
    # The chevrons sit further out than in the app, so there's a clear gap
    # between them and the fingertips at this size.
    vb = (6, -30, 188, 188)
    tips = tip_rects(1, 0, 0, 20, 48)
    global CHEVRONS
    app_chevrons = CHEVRONS
    CHEVRONS = {"up": (100, -8), "down": (100, 132), "left": (22, 62), "right": (178, 62)}
    chev = chevron_path(1, 0, 0, 13)
    CHEVRONS = app_chevrons
    return f'''<svg xmlns="http://www.w3.org/2000/svg" width="512" height="512" viewBox="{vb[0]} {vb[1]} {vb[2]} {vb[3]}">
<g fill="black">{tips}</g>
<path d="{chev}" fill="none" stroke="black" stroke-width="13" stroke-linecap="round" stroke-linejoin="round"/>
</svg>'''


def render(svg_path, png_path, size):
    subprocess.run(["rsvg-convert", "-w", str(size), "-h", str(size), str(svg_path), "-o", str(png_path)], check=True)


def main():
    app_svg = TOOLS / "AppIcon.svg"
    app_svg.write_text(app_icon_svg())
    big = TOOLS / "_AppIcon-1024.png"
    render(app_svg, big, 1024)
    icon = Image.open(big).convert("RGBA")
    icon.save(RES / "AppIcon-1024.png")
    icon.save(RES / "AppIcon.icns", sizes=[(16, 16), (32, 32), (64, 64), (128, 128),
                                           (256, 256), (512, 512), (1024, 1024)])
    big.unlink()

    mb_svg = TOOLS / "MenuBarIcon.svg"
    mb_svg.write_text(menubar_svg())
    big = TOOLS / "_mb.png"
    render(mb_svg, big, 512)
    mb = Image.open(big).convert("RGBA")
    mb.resize((36, 36), Image.LANCZOS).save(RES / "MenuBarIcon@2x.png")
    mb.resize((18, 18), Image.LANCZOS).save(RES / "MenuBarIcon.png")
    big.unlink()
    print("wrote AppIcon.icns, AppIcon-1024.png, MenuBarIcon.png, MenuBarIcon@2x.png")


if __name__ == "__main__":
    main()
