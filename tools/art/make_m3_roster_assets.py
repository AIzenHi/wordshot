"""Build WordShot M3 portraits and ultimate CG pages from the finished AI-parkour renders.

The source PNGs contain a rendered front view in the left 1024 px square and the
back view in the right square.  M3 uses the front render, so the avatars and
ultimate pages stay consistent with the replacement GLBs and voice identities.

Usage:
  python tools/art/make_m3_roster_assets.py --source <ai-parkour/models>
"""

from __future__ import annotations

import argparse
import math
from pathlib import Path

from PIL import Image, ImageDraw, ImageFilter


MAPPING = {
    "nova": "chatgpt",
    "mira": "gemini",
    "blaze": "deepseek",
    "luna": "kimi",
    "volt": "glm",
    "echo": "claude",
}

# Dark, primary and accent colours deliberately follow each source character,
# while remaining compatible with the existing WordShot HUD accents.
PALETTES = {
    "nova": ((14, 18, 42), (255, 130, 68), (69, 211, 255)),
    "mira": ((20, 16, 48), (143, 105, 255), (91, 224, 238)),
    "blaze": ((34, 10, 18), (255, 79, 44), (255, 174, 66)),
    "luna": ((16, 16, 46), (151, 112, 255), (255, 218, 112)),
    "volt": ((9, 20, 38), (76, 148, 255), (255, 204, 64)),
    "echo": ((13, 29, 31), (255, 129, 69), (87, 245, 169)),
}


def clamp8(value: float) -> int:
    return max(0, min(255, int(value)))


def mix(a: tuple[int, int, int], b: tuple[int, int, int], t: float) -> tuple[int, int, int]:
    return tuple(clamp8(a[i] * (1.0 - t) + b[i] * t) for i in range(3))


def front_render(source_png: Path) -> Image.Image:
    raw = Image.open(source_png).convert("RGBA")
    front = raw.crop((0, 0, 1024, 1024))
    bbox = front.getchannel("A").getbbox()
    if bbox is None:
        raise ValueError(f"empty front render: {source_png}")
    return front.crop(bbox)


def make_portrait(front: Image.Image) -> Image.Image:
    """Square, transparent avatar focused on the face and shoulder line."""
    w, h = front.size
    crop_size = min(w, int(h * 0.60))
    cx = w * 0.50
    top = 0
    box = (
        int(max(0, cx - crop_size / 2)),
        top,
        int(min(w, cx + crop_size / 2)),
        top + crop_size,
    )
    crop = front.crop(box)
    # Centre safely if the computed crop reaches an edge.
    square = Image.new("RGBA", (crop_size, crop_size), (0, 0, 0, 0))
    square.alpha_composite(crop, (0, 0))
    return square.resize((512, 512), Image.Resampling.LANCZOS)


def make_cutin(front: Image.Image, palette: tuple[tuple[int, int, int], ...]) -> Image.Image:
    """1536x768 ultimate page: rich stage, a large clear front render, no baked text."""
    dark, primary, accent = palette
    width, height = 1536, 768
    bg = Image.new("RGBA", (width, height), dark + (255,))
    pixels = bg.load()
    cx, cy = width * 0.50, height * 0.43
    for y in range(height):
        for x in range(width):
            dx = (x - cx) / 760.0
            dy = (y - cy) / 510.0
            radius = min(1.0, math.sqrt(dx * dx + dy * dy))
            glow = max(0.0, 1.0 - radius) ** 2.15
            side = max(0.0, 1.0 - abs(x - width * 0.5) / (width * 0.55))
            base = mix(dark, primary, 0.12 + glow * 0.68 + side * 0.06)
            if glow > 0.62:
                base = mix(base, accent, (glow - 0.62) * 0.85)
            pixels[x, y] = base + (255,)

    # Directional light shafts and tech shards.  These are background graphics;
    # the figure and all labels remain cleanly separated.
    fx = Image.new("RGBA", (width, height), (0, 0, 0, 0))
    d = ImageDraw.Draw(fx)
    for i in range(18):
        x = 80 + i * 95
        skew = 240
        alpha = 18 + (i * 11) % 34
        col = accent if i % 3 else primary
        d.polygon(
            [(x, 0), (x + 38, 0), (x + skew + 38, height), (x + skew, height)],
            fill=col + (alpha,),
        )
    for i in range(14):
        x = 70 + (i * 211) % 1390
        y = 70 + (i * 97) % 540
        length = 80 + (i * 53) % 180
        col = accent if i % 2 else primary
        d.line([(x, y), (x + length, y - length * 0.28)], fill=col + (105,), width=3 + i % 3)
        d.ellipse((x - 5, y - 5, x + 5, y + 5), fill=col + (150,))
    d.arc((90, -180, 710, 520), 302, 412, fill=primary + (125,), width=18)
    d.arc((1160, 150, 1720, 720), 118, 220, fill=accent + (105,), width=14)
    fx = fx.filter(ImageFilter.GaussianBlur(0.45))
    bg.alpha_composite(fx)

    # Clear floor line and spotlight pool.
    d = ImageDraw.Draw(bg)
    d.ellipse((368, 600, 1168, 752), fill=(dark[0], dark[1], dark[2], 170))
    d.ellipse((425, 625, 1111, 724), outline=accent + (130,), width=5)
    d.ellipse((486, 645, 1050, 704), outline=primary + (130,), width=3)

    # Figure: slightly higher than the old bust-only page so head and emblem
    # read immediately, while the feet remain above the caption band.
    target_h = 700
    scale = target_h / float(front.height)
    target_w = int(front.width * scale)
    figure = front.resize((target_w, target_h), Image.Resampling.LANCZOS)
    glow = Image.new("RGBA", figure.size, accent + (0,))
    glow.putalpha(figure.getchannel("A").point(lambda a: int(a * 0.44)))
    glow = glow.filter(ImageFilter.GaussianBlur(28))
    fx_pos = (width // 2 - target_w // 2, 6)
    bg.alpha_composite(glow, (fx_pos[0] - 8, fx_pos[1] + 6))
    bg.alpha_composite(figure, fx_pos)

    # A dark cinematic lower band keeps the UI name/subtitle readable even if
    # a later layout change places them closer to the card.
    band = Image.new("RGBA", (width, height), (0, 0, 0, 0))
    bd = ImageDraw.Draw(band)
    for y in range(600, height):
        a = int(205 * ((y - 600) / (height - 600)) ** 1.35)
        bd.line([(0, y), (width, y)], fill=dark + (a,))
    bg.alpha_composite(band)
    return bg.convert("RGB")


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--source", required=True, type=Path)
    parser.add_argument("--project", default=Path(__file__).resolve().parents[2], type=Path)
    args = parser.parse_args()

    portrait_dir = args.project / "ui" / "portraits"
    cutin_dir = args.project / "ui" / "cutins"
    portrait_dir.mkdir(parents=True, exist_ok=True)
    cutin_dir.mkdir(parents=True, exist_ok=True)

    for hero, source_name in MAPPING.items():
        render = front_render(args.source / f"{source_name}_0.png")
        portrait = make_portrait(render)
        cutin = make_cutin(render, PALETTES[hero])
        portrait.save(portrait_dir / f"{hero}.png", optimize=True)
        cutin.save(cutin_dir / f"{hero}.png", optimize=True)
        print(f"{hero:5s} <- {source_name:8s} portrait={portrait.size} cutin={cutin.size}")


if __name__ == "__main__":
    main()
