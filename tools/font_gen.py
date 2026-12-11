#!/usr/bin/env python3
"""Generates lidar/src/font8x16.hex, the character ROM for the HDMI display.

Characters 32..127 (96 of them), 16 rows each, one byte per row with bit 7 the
leftmost pixel. Glyphs come from Pillow's built-in bitmap font (6x11 cells),
placed in an 8x16 cell.

    python3 lidar/tools/font_gen.py            # writes the hex file
    python3 lidar/tools/font_gen.py preview x.png  # also saves a preview image
"""
import sys
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

FIRST, COUNT, W, H = 32, 96, 8, 16
OUT = Path(__file__).resolve().parent.parent / "src" / "font8x16.hex"


def glyph_rows(font, ch):
    im = Image.new("1", (W, H), 0)
    ImageDraw.Draw(im).text((1, 2), ch, font=font, fill=1)
    rows = []
    for y in range(H):
        b = 0
        for x in range(W):
            if im.getpixel((x, y)):
                b |= 0x80 >> x
        rows.append(b)
    return rows


def main():
    font = ImageFont.load_default()
    glyphs = [glyph_rows(font, chr(c)) if c < 127 else [0] * H
              for c in range(FIRST, FIRST + COUNT)]
    with open(OUT, "w") as f:
        for g in glyphs:
            f.write("".join(f"{b:02x}\n" for b in g))
    print(f"wrote {OUT} ({COUNT * H} bytes)")
    if len(sys.argv) == 3 and sys.argv[1] == "preview":
        im = Image.new("L", (16 * W, 6 * H), 0)
        for i, g in enumerate(glyphs):
            for y, b in enumerate(g):
                for x in range(W):
                    if b & (0x80 >> x):
                        im.putpixel(((i % 16) * W + x, (i // 16) * H + y), 255)
        im.resize((im.width * 4, im.height * 4), Image.NEAREST).save(sys.argv[2])
        print(f"preview {sys.argv[2]}")


if __name__ == "__main__":
    main()
