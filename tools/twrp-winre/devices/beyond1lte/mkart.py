# SPDX-License-Identifier: BSD-2-Clause-Patent
"""Card-style art for the Galaxy S10 WinRE screens (s10-0.2, 2026-12-18; user: "thiết kế cái twrp cho nó đẹp tí").

The S10 pages keep the WinRE structure (Choose an option -> Troubleshoot -> Advanced) but draw each option as a
rounded card with a coloured icon chip and a chevron, and the confirm buttons as rounded pills. Everything here is
generated from geometry and from the project's own icon masks (assets/images/winre_ic_*.png, white-on-black line
drawings from mkassets.py); nothing is taken from Microsoft.

Device rules (the same ones mkassets.py documents):
  * every bitmap is OPAQUE - TWRP's upscaler blends RGB without alpha weighting, so a shape carried in alpha smears.
    Card corners are therefore painted in the page colour (black), chip corners in the card colour, and so on.
  * every image is declared retainaspect="1", so TWRP scales it by min(1440/1080, 3040/1920) = 4/3 on both axes,
    while <placement> x/y/w/h scale by 4/3 across and 3040/1920 down. A card that must cover a button of logical
    height H is therefore drawn H * (3040/1920) / (4/3) = H * 1.1875 pixels tall (CARD_H below).

    python devices/beyond1lte/mkart.py            # writes devices/beyond1lte/images/*.png
"""

from __future__ import annotations

from pathlib import Path

from PIL import Image, ImageDraw

HERE = Path(__file__).resolve().parent
ICONS = HERE.parent.parent / "assets" / "images"
OUT = HERE / "images"

SS = 4                      # supersampling for antialiased edges

PAGE = (0, 0, 0)
CARD = (0x17, 0x19, 0x1E)
CARD_EDGE = (0x2A, 0x2E, 0x36)
CHEVRON = (0x6E, 0x74, 0x80)
PILL_PRIMARY = (0x00, 0x67, 0xC0)
PILL_PRIMARY_EDGE = (0x1A, 0x86, 0xE0)
PILL_SECONDARY = (0x22, 0x25, 0x2C)
PILL_SECONDARY_EDGE = (0x34, 0x39, 0x42)

# Panel maths (beyond1lte): see the module docstring.
SCALE_MIN = 1440 / 1080
SCALE_Y = 3040 / 1920
Y_FIX = SCALE_Y / SCALE_MIN          # 1.1875

CARD_W, CARD_LOGICAL_H = 864, 200
CARD_H = round(CARD_LOGICAL_H * Y_FIX)      # 238
CARD_R = 20
CHIP = 120
CHIP_R = 30
GLYPH = 66
PILL_W, PILL_LOGICAL_H = 400, 110
PILL_H = round(PILL_LOGICAL_H * Y_FIX)      # 131
CHEV = 40

# chip background, glyph colour - one hue per kind of action
PALETTE = {
    "continue":     ((0x0B, 0x2E, 0x4F), (0x60, 0xCD, 0xFF)),
    "disk":         ((0x2B, 0x1F, 0x4A), (0xB9, 0x9C, 0xFF)),
    "troubleshoot": ((0x3B, 0x2B, 0x0C), (0xFF, 0xC8, 0x5C)),
    "poweroff":     ((0x40, 0x14, 0x18), (0xFF, 0x8A, 0x8A)),
    "repair":       ((0x0C, 0x37, 0x31), (0x5E, 0xE6, 0xC4)),
    "tools":        ((0x0B, 0x2E, 0x4F), (0x60, 0xCD, 0xFF)),
    "ticket":       ((0x3B, 0x2B, 0x0C), (0xFF, 0xC8, 0x5C)),
    "check":        ((0x10, 0x36, 0x1C), (0x6C, 0xCB, 0x5F)),
    "save":         ((0x0B, 0x2E, 0x4F), (0x60, 0xCD, 0xFF)),
    "debug":        ((0x24, 0x26, 0x2D), (0xD0, 0xD4, 0xDC)),
    "download":     ((0x2B, 0x1F, 0x4A), (0xB9, 0x9C, 0xFF)),
    "recovery":     ((0x0C, 0x37, 0x31), (0x5E, 0xE6, 0xC4)),
}


def rounded(w: int, h: int, r: int, fill, edge, outside, edge_px: float = 1.5) -> Image.Image:
    """Opaque rounded rectangle, antialiased by supersampling; `outside` paints the corners."""
    big = Image.new("RGB", (w * SS, h * SS), outside)
    d = ImageDraw.Draw(big)
    d.rounded_rectangle((0, 0, w * SS - 1, h * SS - 1), radius=r * SS, fill=edge if edge else fill)
    if edge:
        e = round(edge_px * SS)
        d.rounded_rectangle((e, e, w * SS - 1 - e, h * SS - 1 - e), radius=max(r * SS - e, 0), fill=fill)
    return big.resize((w, h), Image.LANCZOS)


def tint(mask: Image.Image, bg, fg) -> Image.Image:
    """White-on-black mask -> fg on bg, keeping the antialiasing of the mask."""
    m = mask.convert("L")
    return Image.composite(Image.new("RGB", m.size, fg), Image.new("RGB", m.size, bg), m)


def chip(name: str) -> Image.Image:
    bg, fg = PALETTE[name]
    img = rounded(CHIP, CHIP, CHIP_R, bg, None, CARD)
    mask = Image.open(ICONS / f"winre_ic_{name}.png").convert("L")
    box = mask.getbbox()
    mask = mask.crop(box)
    k = GLYPH / max(mask.size)
    mask = mask.resize((max(1, round(mask.width * k)), max(1, round(mask.height * k))), Image.LANCZOS)
    glyph = tint(mask, bg, fg)
    img.paste(glyph, ((CHIP - glyph.width) // 2, (CHIP - glyph.height) // 2))
    return img


def chevron() -> Image.Image:
    big = Image.new("RGB", (CHEV * SS, CHEV * SS), CARD)
    d = ImageDraw.Draw(big)
    s = CHEV * SS
    w = round(3.2 * SS)
    pts = [(s * 0.38, s * 0.22), (s * 0.64, s * 0.5), (s * 0.38, s * 0.78)]
    d.line(pts, fill=CHEVRON, width=w, joint="curve")
    for p in (pts[0], pts[2]):
        d.ellipse((p[0] - w / 2, p[1] - w / 2, p[0] + w / 2, p[1] + w / 2), fill=CHEVRON)
    return big.resize((CHEV, CHEV), Image.LANCZOS)


def build() -> dict[str, Image.Image]:
    out = {
        "s10_card": rounded(CARD_W, CARD_H, CARD_R, CARD, CARD_EDGE, PAGE),
        "s10_chevron": chevron(),
        "s10_pill": rounded(PILL_W, PILL_H, PILL_H // 2, PILL_PRIMARY, PILL_PRIMARY_EDGE, PAGE),
        "s10_pill2": rounded(PILL_W, PILL_H, PILL_H // 2, PILL_SECONDARY, PILL_SECONDARY_EDGE, PAGE),
    }
    for name in PALETTE:
        out[f"s10_chip_{name}"] = chip(name)
    return out


def main() -> None:
    OUT.mkdir(exist_ok=True)
    for old in OUT.glob("s10_*.png"):
        old.unlink()
    for name, img in build().items():
        img.save(OUT / f"{name}.png")
    print(f"{len(list(OUT.glob('s10_*.png')))} images in {OUT}")


if __name__ == "__main__":
    main()
