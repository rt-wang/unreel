"""Draws the app icon: an empty film reel (a ring with one dot) in near-black
on a warm bone background. Rendered at 2x and downscaled for clean edges.

    python3 scripts/make_icon.py Unreel/Resources/Assets.xcassets/AppIcon.appiconset/AppIcon.png
"""
import sys
from PIL import Image, ImageDraw

S = 2048
BONE = (247, 244, 236)
INK = (14, 14, 12)

img = Image.new("RGB", (S, S), BONE)
d = ImageDraw.Draw(img)
cx, cy, r = S / 2, S / 2, 620
d.ellipse([cx - r, cy - r, cx + r, cy + r], outline=INK, width=64)
d.ellipse([cx - 90, cy - 90, cx + 90, cy + 90], fill=INK)
img.resize((1024, 1024), Image.LANCZOS).save(sys.argv[1])
