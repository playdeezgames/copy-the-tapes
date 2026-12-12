"""Composes the OpenGame page art from the canvases tools/make_art.sh captured.

Usage: make_art.py RAW_DIR FONT_PNG OUT_DIR

The gallery shots are the 5x canvas (1600x1000) centred on the game's background at 1920x1080, so the
pixels stay whole. The banner is the 6x canvas (1920x1200) cut below the HUD, with the title in m5x7.
"""

import base64
import re
import sys
from pathlib import Path

from PIL import Image

BG = (0x05, 0x0A, 0x07)
CARD = (0xF2, 0xC1, 0x4E)
TEXT = (0xD8, 0xF5, 0xDC)
SIZE = (1920, 1080)
GALLERY = {3: "1-west-wall", 2: "2-copier", 6: "3-sleeve-table", 7: "4-last-tape", 4: "5-helpers", 8: "6-dirty-heads", 5: "7-order-desk", 1: "8-title"}
BANNER_SCENE = 9


def canvas(raw: Path, zoom: int, scene: int) -> Image.Image:
    dom = (raw / f"dom-{zoom}-{scene}.html").read_text()
    m = re.search(r'<pre id="art">data:image/png;base64,([A-Za-z0-9+/=]+)</pre>', dom)
    if not m:
        sys.exit(f"make_art.py: scene {scene} at {zoom}x drew nothing")
    out = raw / f"canvas-{zoom}-{scene}.png"
    out.write_bytes(base64.b64decode(m.group(1)))
    img = Image.open(out).convert("RGB")
    if img.size != (320 * zoom, 200 * zoom):
        sys.exit(f"make_art.py: scene {scene} at {zoom}x is {img.size}, not {320 * zoom}x{200 * zoom}")
    return img


class Font:
    """m5x7 as the page draws it: ASCII 32..126 in a 16x6 grid of 8x9 cells, baseline 7 down."""

    def __init__(self, path: Path):
        self.sheet = Image.open(path).convert("RGBA")
        self.adv = []
        for i in range(95):
            cx, cy = (i % 16) * 8, (i // 16) * 9
            right = -1
            for x in range(8):
                for y in range(9):
                    if self.sheet.getpixel((cx + x, cy + y))[3] > 0:
                        right = max(right, x)
            self.adv.append(3 if right < 0 else right + 2)

    def width(self, s: str, scale: int) -> int:
        return sum(self.adv[ord(c) - 32] for c in s) * scale

    def draw(self, img: Image.Image, x: int, y: int, s: str, rgb, scale: int) -> None:
        for c in s:
            i = ord(c) - 32
            cell = self.sheet.crop(((i % 16) * 8, (i // 16) * 9, (i % 16) * 8 + 8, (i // 16) * 9 + 9))
            cell = cell.resize((8 * scale, 9 * scale), Image.NEAREST)
            ink = Image.new("RGBA", cell.size, rgb + (255,))
            img.paste(ink, (x, y), cell)
            x += self.adv[i] * scale


def main() -> None:
    raw, font_path, out = Path(sys.argv[1]), Path(sys.argv[2]), Path(sys.argv[3])
    out.mkdir(parents=True, exist_ok=True)
    for scene, name in GALLERY.items():
        shot = Image.new("RGB", SIZE, BG)
        shot.paste(canvas(raw, 5, scene), ((SIZE[0] - 1600) // 2, (SIZE[1] - 1000) // 2))
        shot.save(out / f"shot-{name}.png")
    # The banner: the scene cut to 16:9 (the HUD rows top and bottom go), a dark band, the title.
    # The HUD's two rows end at about y 23 of 200; below them 1060 rows are left, and the last 20 are
    # background.
    big = Image.new("RGB", SIZE, BG)
    big.paste(canvas(raw, 6, BANNER_SCENE).crop((0, 140, 1920, 1200)), (0, 0))
    band = Image.new("RGBA", (1920, 300), BG + (225,))
    banner = big.convert("RGBA")
    banner.alpha_composite(band, (0, 700))
    font = Font(font_path)
    title, tag = "VHS BOOTLEGGER OF SPLORR!!", "Copy the master. Rewind. Fold. Sleeve. Box. Belt. Again."
    ts, gs = 11, 5
    font.draw(banner, (1920 - font.width(title, ts)) // 2, 730, title, CARD, ts)
    font.draw(banner, (1920 - font.width(tag, gs)) // 2, 880, tag, TEXT, gs)
    banner.convert("RGB").save(out / "banner.png")


if __name__ == "__main__":
    main()
