"""Build colour variants of Resources/AppIcon.icon with actool and make a contact sheet.

Usage: python icon_variants.py <out-dir>
Each variant: background gradient colour, bubble colour, stroke colour.
"""
import json
import pathlib
import shutil
import subprocess
import sys

from PIL import Image, ImageDraw, ImageFont

ROOT = pathlib.Path(__file__).resolve().parent.parent
SRC = ROOT / "Resources" / "AppIcon.icon"

VARIANTS = [
    # name, background, bubble, stroke
    ("1 Red (current)", "#e81123", "#ffffff", "#e81123"),
    ("2 Teal", "#00aec0", "#ffffff", "#00aec0"),
    ("3 Blue", "#0a84ff", "#ffffff", "#0a84ff"),
    ("4 Indigo", "#5e5ce6", "#ffffff", "#5e5ce6"),
    ("5 Orange", "#ff9f0a", "#ffffff", "#ff6a00"),
    ("6 Graphite + red", "#2c2c2e", "#e81123", "#ffffff"),
    ("7 Graphite + teal", "#1c1c1e", "#00aec0", "#ffffff"),
    ("8 Light + red", "#f2f2f7", "#e81123", "#ffffff"),
    ("9 Light + blue", "#f2f2f7", "#0a84ff", "#ffffff"),
]


# Round 2: iterations on "8 Light + red"
LIGHT_RED = [
    ("A Light + red (8)", "#f2f2f7", "#e81123", "#ffffff"),
    ("B Pure white + red", "#ffffff", "#e81123", "#ffffff"),
    ("C Light + coral", "#f2f2f7", "#ff3b30", "#ffffff"),
    ("D Light + crimson", "#f2f2f7", "#c8102e", "#ffffff"),
    ("E Blush + red", "#fff0f1", "#e81123", "#ffffff"),
    ("F Warm grey + red", "#ece8e4", "#e81123", "#ffffff"),
    ("G Light + red, pink ink", "#f2f2f7", "#e81123", "#ffd3d9"),
    ("H Cool grey + red", "#e4e7ec", "#e81123", "#ffffff"),
    ("I Light + red, dark ink", "#f2f2f7", "#e81123", "#2c2c2e"),
]
SETS = {"all": VARIANTS, "light-red": LIGHT_RED}


def srgb(hex_):
    r, g, b = (int(hex_[i:i + 2], 16) / 255 for i in (1, 3, 5))
    return f"extended-srgb:{r:.5f},{g:.5f},{b:.5f},1.00000"


def build(out: pathlib.Path, name, bg, bubble, stroke) -> pathlib.Path:
    slug = name.split()[0]
    d = out / f"variant-{slug}"
    shutil.rmtree(d, ignore_errors=True)
    icon = d / "AppIcon.icon"
    shutil.copytree(SRC, icon)
    spec = json.loads((icon / "icon.json").read_text())
    spec["fill"] = {"automatic-gradient": srgb(bg)}
    (icon / "icon.json").write_text(json.dumps(spec, indent=2))
    b = icon / "Assets" / "bubble.svg"
    b.write_text(b.read_text().replace('fill="#ffffff"', f'fill="{bubble}"'))
    s = icon / "Assets" / "stroke.svg"
    s.write_text(s.read_text().replace('stroke="#e81123"', f'stroke="{stroke}"'))
    comp = d / "compiled"
    comp.mkdir()
    subprocess.run(["xcrun", "actool", str(icon), "--compile", str(comp), "--app-icon", "AppIcon",
                    "--platform", "macosx", "--minimum-deployment-target", "14.0",
                    "--output-partial-info-plist", str(d / "p.plist")], check=True, capture_output=True)
    subprocess.run(["iconutil", "-c", "iconset", str(comp / "AppIcon.icns"), "-o", str(d / "x.iconset")],
                   check=True, capture_output=True)
    png = d / "preview.png"
    shutil.copy(d / "x.iconset" / "icon_128x128@2x.png", png)
    return png


def main():
    out = pathlib.Path(sys.argv[1])
    out.mkdir(parents=True, exist_ok=True)
    chosen = SETS[sys.argv[2]] if len(sys.argv) > 2 else VARIANTS
    pngs = [(v[0], build(out, *v)) for v in chosen]
    cell, cols = 300, 3
    rows = (len(pngs) + cols - 1) // cols
    sheet = Image.new("RGB", (cols * cell, rows * cell), "#ececec")
    font = ImageFont.truetype("/System/Library/Fonts/HelveticaNeue.ttc", 18)
    draw = ImageDraw.Draw(sheet)
    for i, (name, p) in enumerate(pngs):
        x, y = (i % cols) * cell, (i // cols) * cell
        img = Image.open(p).convert("RGBA")
        sheet.paste(img, (x + 22, y + 8), img)
        draw.text((x + cell / 2, y + 276), name, fill="#333333", font=font, anchor="mm")
    sheet.save(out / "icon-variants.png")
    print(out / "icon-variants.png")


if __name__ == "__main__":
    main()
