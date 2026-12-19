# SPDX-License-Identifier: BSD-2-Clause-Patent
"""Card-style art and motion (s10-0.4: spinner, tick, bars, splash wordmark) for the Galaxy S10 WinRE screens (s10-0.2, 2026-12-18; user: "thiết kế cái twrp cho nó đẹp tí").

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


# ------------------------------------------------------------------ s10-0.4: motion
ACCENT = (0x60, 0xCD, 0xFF)
OK_GREEN = (0x6C, 0xCB, 0x5F)
FAIL_RED = (0xFF, 0x8A, 0x8A)
SPIN = 132                  # spinner frame (logical px, retainaspect -> 176 on the panel)
SPIN_FRAMES = 60
CHECK = 200
CHECK_FRAMES = 30
BAR_W, BAR_H = 864, 12
FONTS = HERE.parent.parent / "fonts"


def _ease(t: float) -> float:
    """ease-in-out (smoothstep-ish, sharper) on 0..1"""
    t = max(0.0, min(1.0, t))
    return t * t * t * (t * (6 * t - 15) + 10)


def spinner_frames() -> list[Image.Image]:
    """Five dots chasing round a ring, each one eased and started a little after the previous one
    (the classic boot-dots motion, drawn here from geometry)."""
    import math
    out = []
    R = SPIN * SS * 0.40
    dot = SPIN * SS * 0.055
    c = SPIN * SS / 2
    for f in range(SPIN_FRAMES):
        big = Image.new("RGB", (SPIN * SS, SPIN * SS), PAGE)
        d = ImageDraw.Draw(big)
        for k in range(5):
            t = (f / SPIN_FRAMES - k * 0.045) % 1.0
            a = -math.pi / 2 + 2 * math.pi * _ease(t)
            x, y = c + R * math.cos(a), c + R * math.sin(a)
            d.ellipse((x - dot, y - dot, x + dot, y + dot), fill=(255, 255, 255))
        out.append(big.resize((SPIN, SPIN), Image.LANCZOS))
    return out


def check_frames() -> list[Image.Image]:
    """Ring sweeps round, then the tick draws itself; the last frame holds (<loop frame="last">)."""
    import math
    out = []
    S = CHECK * SS
    w = round(CHECK * SS * 0.05)
    box = (w, w, S - w, S - w)
    tick = [(S * 0.30, S * 0.52), (S * 0.44, S * 0.66), (S * 0.71, S * 0.38)]
    l1 = math.dist(tick[0], tick[1]); l2 = math.dist(tick[1], tick[2])
    for f in range(CHECK_FRAMES):
        t = f / (CHECK_FRAMES - 1)
        big = Image.new("RGB", (S, S), PAGE)
        d = ImageDraw.Draw(big)
        ring = _ease(min(1.0, t / 0.55))
        d.ellipse(box, fill=(0x0F, 0x26, 0x14))
        if ring > 0:
            d.arc(box, -90, -90 + 360 * ring, fill=OK_GREEN, width=w)
        k = _ease(max(0.0, (t - 0.45) / 0.55)) * (l1 + l2)
        if k > 0:
            pts = [tick[0]]
            if k <= l1:
                pts.append((tick[0][0] + (tick[1][0] - tick[0][0]) * k / l1, tick[0][1] + (tick[1][1] - tick[0][1]) * k / l1))
            else:
                k2 = (k - l1) / l2
                pts += [tick[1], (tick[1][0] + (tick[2][0] - tick[1][0]) * k2, tick[1][1] + (tick[2][1] - tick[1][1]) * k2)]
            d.line(pts, fill=OK_GREEN, width=round(w * 1.25), joint="curve")
            for p in (pts[0], pts[-1]):
                r = w * 1.25 / 2
                d.ellipse((p[0] - r, p[1] - r, p[0] + r, p[1] + r), fill=OK_GREEN)
        out.append(big.resize((CHECK, CHECK), Image.LANCZOS))
    return out


def fail_mark() -> Image.Image:
    S = CHECK * SS
    w = round(CHECK * SS * 0.05)
    big = Image.new("RGB", (S, S), PAGE)
    d = ImageDraw.Draw(big)
    d.ellipse((w, w, S - w, S - w), fill=(0x2E, 0x10, 0x12), outline=FAIL_RED, width=w)
    bw = w * 1.3
    d.rounded_rectangle((S / 2 - bw / 2, S * 0.27, S / 2 + bw / 2, S * 0.60), radius=bw / 2, fill=FAIL_RED)
    d.ellipse((S / 2 - bw * 0.75, S * 0.68, S / 2 + bw * 0.75, S * 0.68 + bw * 1.5), fill=FAIL_RED)
    return big.resize((CHECK, CHECK), Image.LANCZOS)


def bar(fill) -> Image.Image:
    return rounded(BAR_W, BAR_H, BAR_H // 2, fill, None, PAGE)


def logo() -> Image.Image:
    """Splash wordmark, rendered from the open fonts in fonts/ (SIL OFL): no text engine runs at splash time."""
    from PIL import ImageFont
    W, H = 760, 250
    big = Image.new("RGB", (W * 2, H * 2), PAGE)
    d = ImageDraw.Draw(big)
    f1 = ImageFont.truetype(str(FONTS / "winre-light.ttf"), 96 * 2)
    f2 = ImageFont.truetype(str(FONTS / "winre-regular.ttf"), 26 * 2)
    d.text((W, H * 0.80), "Recovery", font=f1, fill=(255, 255, 255), anchor="ms")
    d.text((W, H * 1.30), "GALAXY S10  ·  WINDOWS ON ARM", font=f2, fill=ACCENT, anchor="ms")
    return big.resize((W, H), Image.LANCZOS)


def build_anims() -> dict[str, Image.Image]:
    out = {}
    for i, im in enumerate(spinner_frames(), 1):
        out[f"s10spin{i:03d}"] = im
    for i, im in enumerate(check_frames(), 1):
        out[f"s10check{i:03d}"] = im
    return out


def build() -> dict[str, Image.Image]:
    out = {
        "s10_card": rounded(CARD_W, CARD_H, CARD_R, CARD, CARD_EDGE, PAGE),
        "s10_chevron": chevron(),
        "s10_pill": rounded(PILL_W, PILL_H, PILL_H // 2, PILL_PRIMARY, PILL_PRIMARY_EDGE, PAGE),
        "s10_pill2": rounded(PILL_W, PILL_H, PILL_H // 2, PILL_SECONDARY, PILL_SECONDARY_EDGE, PAGE),
    }
    for name in PALETTE:
        out[f"s10_chip_{name}"] = chip(name)
    out["s10_fail"] = fail_mark()
    out["s10_bar_empty"] = bar((0x2A, 0x2E, 0x36))
    out["s10_bar_full"] = bar(ACCENT)
    out["s10_logo"] = logo()
    return out


def main() -> None:
    OUT.mkdir(exist_ok=True)
    for old in OUT.glob("s10_*.png"):
        old.unlink()
    for name, img in build().items():
        img.save(OUT / f"{name}.png")
    print(f"{len(list(OUT.glob('s10_*.png')))} images in {OUT}")
    # animations: devices/beyond1lte/anim/<name>NNN.png, one TWRP <animation> per name (frames load until one is missing)
    anim = HERE / "anim"
    anim.mkdir(exist_ok=True)
    for old in anim.glob("s10*.png"):
        old.unlink()
    for name, img in build_anims().items():
        img.save(anim / f"{name}.png")
    print(f"{len(list(anim.glob('s10*.png')))} animation frames in {anim}")


if __name__ == "__main__":
    main()
