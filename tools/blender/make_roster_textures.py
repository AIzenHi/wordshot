# -*- coding: utf-8 -*-
"""WORD SHOT M2 · P1 — generate v2 anime textures for the 5 new heroes (mira/blaze/luna/volt/echo).

Same pipeline & texture set as P0 make_nova_textures.py (nova keeps its own script/outputs):
  eye_l.png / eye_r.png   512x384 RGBA  anime eye (gradient iris, highlights, lashes) - hero iris colours
  mouth.png               256x128 RGBA  hero-specific mouth (cat / grin / small / smirk / determined)
  blush.png               256x160 RGBA  soft cheek blush
  hair_tex.png            64x512  RGB   root -> tip gradient + sheen band + strand variation
  skirt_tex.png           512x256 RGB   waist -> hem gradient, trim lines, pleats + hero motif
                                       (paw / flame / stars / bolt / wave)
  bodice_tex.png          1024x512 RGB  wrap top: base, flank panels, piping, back stripe, collar trim,
                                       belt, front seam + hero emblem (paw / flame / moon / bolt / note)
  contact.png             1024x1024 RGB QA sheet (not packed into GLB)

Usage:
  python -X utf8 tools\\blender\\make_roster_textures.py --root tools\\blender\\textures [--heroes mira,blaze,luna,volt,echo] [--new-only]
"""
import argparse
import math
import os
import sys

import numpy as np
from PIL import Image, ImageDraw, ImageFilter

sys.stdout.reconfigure(encoding="utf-8", errors="replace")

NEW_HEROES = ["mira", "blaze", "luna", "volt", "echo"]


def save(img, path):
    img.save(path, "PNG")
    print("TEX %s %dx%d %s" % (os.path.basename(path), img.size[0], img.size[1], img.mode), flush=True)


# ================================================================== hero palettes

PAL = {
    "mira": {
        # mint / pale-mint (+ pink & white for the playful uniform)
        "eye": dict(top=(0.015, 0.30, 0.30), mid=(0.06, 0.72, 0.58), bot=(0.72, 1.0, 0.92),
                    ring=(0.0, 0.10, 0.13), pupil=(0.01, 0.08, 0.10), glow=(0.30, 0.52, 0.42),
                    lash=(24, 54, 50), lash2=(70, 120, 108), crease=(110, 140, 128)),
        "hair": dict(root=(0.02, 0.46, 0.38), mid=(0.08, 0.80, 0.66), tip=(0.50, 0.98, 0.86)),
        "skirt": dict(a=(0.95, 0.98, 0.98), b=(0.80, 0.97, 0.93), hem=(0.10, 0.82, 0.70),
                      trim=(1.0, 0.52, 0.68), trim2=(0.66, 1.0, 0.93), motif="paw",
                      motif3=(0.10, 0.88, 0.72), motif_accent=(1.0, 0.55, 0.70)),
        "bodice": dict(a=(0.94, 0.97, 0.97), panel=(0.10, 0.82, 0.70), panel_d=(0.04, 0.60, 0.52),
                       pipe=(0.66, 1.0, 0.93), back=(0.10, 0.88, 0.72), trim=(0.12, 0.86, 0.74),
                       em_blob=(1.0, 0.52, 0.68), em_star=(0.10, 0.88, 0.72), em_core=(1.0, 1.0, 1.0),
                       motif="paw", chevron=(1.0, 0.52, 0.68)),
    },
    "blaze": {
        # red-orange hair, flame-orange accent, red/black/gold uniform
        "eye": dict(top=(0.34, 0.04, 0.01), mid=(0.97, 0.34, 0.04), bot=(1.0, 0.86, 0.36),
                    ring=(0.16, 0.02, 0.0), pupil=(0.12, 0.02, 0.0), glow=(0.55, 0.34, 0.08),
                    lash=(46, 16, 10), lash2=(130, 50, 30), crease=(150, 70, 46)),
        "hair": dict(root=(0.52, 0.05, 0.01), mid=(0.93, 0.20, 0.04), tip=(1.0, 0.56, 0.10)),
        "skirt": dict(a=(0.92, 0.90, 0.90), b=(0.90, 0.62, 0.50), hem=(0.62, 0.06, 0.03),
                      trim=(1.0, 0.62, 0.10), trim2=(1.0, 0.88, 0.44), motif="flame",
                      motif3=(1.0, 0.56, 0.08), motif_accent=(1.0, 0.86, 0.40)),
        "bodice": dict(a=(0.88, 0.86, 0.88), panel=(0.64, 0.08, 0.04), panel_d=(0.36, 0.03, 0.02),
                       pipe=(1.0, 0.62, 0.10), back=(0.98, 0.24, 0.06), trim=(0.66, 0.08, 0.04),
                       em_blob=(1.0, 0.56, 0.08), em_star=(0.62, 0.06, 0.03), em_core=(1.0, 0.94, 0.62),
                       motif="flame", chevron=(1.0, 0.62, 0.10)),
    },
    "luna": {
        # purple hair, moon-gold accent, deep violet night-gown + gold stars
        "eye": dict(top=(0.16, 0.06, 0.42), mid=(0.56, 0.32, 0.96), bot=(1.0, 0.92, 0.62),
                    ring=(0.05, 0.02, 0.16), pupil=(0.04, 0.02, 0.12), glow=(0.46, 0.38, 0.28),
                    lash=(34, 22, 58), lash2=(96, 80, 138), crease=(128, 110, 150)),
        "hair": dict(root=(0.20, 0.08, 0.46), mid=(0.50, 0.28, 0.92), tip=(0.82, 0.68, 1.0)),
        "skirt": dict(a=(0.19, 0.10, 0.40), b=(0.30, 0.16, 0.56), hem=(0.10, 0.06, 0.24),
                      trim=(1.0, 0.86, 0.44), trim2=(0.80, 0.66, 1.0), motif="star",
                      motif3=(1.0, 0.86, 0.44), motif_accent=(0.92, 0.84, 1.0)),
        "bodice": dict(a=(0.22, 0.12, 0.44), panel=(0.34, 0.18, 0.62), panel_d=(0.14, 0.07, 0.30),
                       pipe=(1.0, 0.86, 0.44), back=(0.14, 0.08, 0.32), trim=(0.56, 0.36, 0.96),
                       em_blob=(1.0, 0.86, 0.44), em_star=(0.30, 0.16, 0.58), em_core=(1.0, 0.97, 0.82),
                       motif="moon", chevron=(1.0, 0.86, 0.44)),
    },
    "volt": {
        # gold hair, electric-blue accent, yellow/blue tech uniform
        "eye": dict(top=(0.36, 0.22, 0.0), mid=(1.0, 0.74, 0.10), bot=(1.0, 0.98, 0.72),
                    ring=(0.14, 0.08, 0.0), pupil=(0.10, 0.06, 0.0), glow=(0.50, 0.44, 0.16),
                    lash=(52, 36, 10), lash2=(140, 104, 44), crease=(160, 130, 70)),
        "hair": dict(root=(0.62, 0.40, 0.02), mid=(1.0, 0.78, 0.12), tip=(1.0, 0.95, 0.58)),
        "skirt": dict(a=(0.94, 0.94, 0.92), b=(0.74, 0.84, 1.0), hem=(0.10, 0.40, 0.86),
                      trim=(1.0, 0.82, 0.14), trim2=(0.66, 0.86, 1.0), motif="bolt",
                      motif3=(1.0, 0.82, 0.14), motif_accent=(0.20, 0.50, 1.0)),
        "bodice": dict(a=(0.92, 0.93, 0.94), panel=(0.10, 0.44, 0.88), panel_d=(0.05, 0.26, 0.62),
                       pipe=(1.0, 0.84, 0.16), back=(0.10, 0.40, 0.86), trim=(0.10, 0.48, 0.92),
                       em_blob=(1.0, 0.82, 0.14), em_star=(0.08, 0.36, 0.82), em_core=(1.0, 1.0, 1.0),
                       motif="bolt", chevron=(1.0, 0.82, 0.14)),
    },
    "echo": {
        # green hair, light-green accent, singer uniform
        "eye": dict(top=(0.01, 0.30, 0.16), mid=(0.10, 0.76, 0.44), bot=(0.72, 1.0, 0.86),
                    ring=(0.0, 0.10, 0.06), pupil=(0.0, 0.08, 0.05), glow=(0.30, 0.54, 0.36),
                    lash=(14, 48, 34), lash2=(70, 130, 102), crease=(110, 150, 132)),
        "hair": dict(root=(0.03, 0.40, 0.20), mid=(0.10, 0.80, 0.44), tip=(0.52, 1.0, 0.78)),
        "skirt": dict(a=(0.95, 0.98, 0.96), b=(0.74, 0.97, 0.86), hem=(0.04, 0.66, 0.36),
                      trim=(0.55, 1.0, 0.80), trim2=(0.10, 0.92, 0.52), motif="wave",
                      motif3=(0.08, 0.86, 0.48), motif_accent=(0.60, 1.0, 0.86)),
        "bodice": dict(a=(0.92, 0.98, 0.94), panel=(0.06, 0.66, 0.36), panel_d=(0.03, 0.46, 0.26),
                       pipe=(0.55, 1.0, 0.80), back=(0.06, 0.74, 0.40), trim=(0.10, 0.90, 0.52),
                       em_blob=(0.55, 1.0, 0.80), em_star=(0.06, 0.70, 0.38), em_core=(1.0, 1.0, 1.0),
                       motif="note", chevron=(0.55, 1.0, 0.80)),
    },
}


# ================================================================== eye

def make_eye(ep, mirror=False, W=512, H=384):
    xs = (np.arange(W) + 0.5) / W
    ys = (np.arange(H) + 0.5) / H
    X, Y = np.meshgrid(xs, ys)
    TILT = -0.10
    Yt = Y + TILT * (X - 0.5)
    cx, half = 0.50, 0.445
    q = np.clip(1.0 - ((X - cx) / half) ** 2, 0.0, 1.0)
    y_top = 0.47 - 0.335 * np.sqrt(q)
    y_bot = 0.47 + 0.335 * (q ** 0.62)
    inside = (q > 1e-4) & (Yt >= y_top) & (Yt <= y_bot)
    mask_s = inside.astype(np.float64)
    out = np.zeros((H, W, 4), dtype=np.float64)

    shade = np.clip((Yt - y_top) / 0.34, 0.0, 1.0)
    sc = np.zeros((H, W, 3))
    sc[..., 0] = 0.80 + 0.20 * shade
    sc[..., 1] = 0.83 + 0.17 * shade
    sc[..., 2] = 0.93 + 0.07 * shade
    out[..., :3] = sc
    out[..., 3] = mask_s

    icx, icy, irx, iry = 0.485, 0.515, 0.285, 0.375
    r_ell = ((X - icx) / irx) ** 2 + ((Yt - icy) / iry) ** 2
    iris_m = np.clip((1.0 - r_ell) * 26.0, 0.0, 1.0) * mask_s
    t = np.clip((Yt - (icy - iry)) / (2 * iry), 0.0, 1.0)
    top_c = np.array(ep["top"])
    mid_c = np.array(ep["mid"])
    bot_c = np.array(ep["bot"])
    g1 = np.clip(t / 0.55, 0.0, 1.0)[..., None]
    g2 = np.clip((t - 0.55) / 0.45, 0.0, 1.0)[..., None]
    iris_col = np.where(t[..., None] < 0.55, top_c * (1 - g1) + mid_c * g1, mid_c * (1 - g2) + bot_c * g2)
    ang = np.arctan2(Yt - icy, X - icx)
    rad = np.sqrt(r_ell)
    fibre = 0.90 + 0.10 * np.sin(ang * 26.0 + rad * 6.0)
    iris_col = iris_col * fibre[..., None]
    ring = np.clip((rad - 0.86) / 0.10, 0.0, 1.0)
    dark_ring = np.array(ep["ring"])
    iris_col = iris_col * (1 - ring[..., None] * 0.85) + dark_ring * (ring[..., None] * 0.85)
    lid_sh = np.clip(((Yt - (icy - iry)) / (2 * iry) - 0.30) / 0.30, 0.0, 1.0)
    iris_col = iris_col * (0.66 + 0.34 * lid_sh[..., None])
    pr = ((X - icx) / 0.105) ** 2 + ((Yt - (icy - 0.01)) / 0.165) ** 2
    pm = np.clip((1.0 - pr) * 4.0, 0.0, 1.0)[..., None]
    iris_col = iris_col * (1 - pm * 0.92) + np.array(ep["pupil"]) * (pm * 0.92)
    glow = np.clip(1.0 - np.abs(Yt - (icy + 0.22)) / 0.13, 0.0, 1.0) * np.clip(1.0 - np.abs(X - icx) / 0.20, 0.0, 1.0)
    iris_col = np.clip(iris_col + glow[..., None] * np.array(ep["glow"]), 0.0, 1.0)

    out[..., :3] = out[..., :3] * (1 - iris_m[..., None]) + iris_col * iris_m[..., None]

    img = Image.fromarray((np.clip(out, 0, 1) * 255).astype(np.uint8), "RGBA")
    d = ImageDraw.Draw(img, "RGBA")

    hi = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    dh = ImageDraw.Draw(hi, "RGBA")
    dh.ellipse([(0.30 - 0.088) * W, (0.33 - 0.105) * H, (0.30 + 0.088) * W, (0.33 + 0.105) * H], fill=(255, 255, 255, 250))
    dh.ellipse([(0.62 - 0.048) * W, (0.695 - 0.055) * H, (0.62 + 0.048) * W, (0.695 + 0.055) * H], fill=(255, 255, 255, 215))
    dh.ellipse([(0.665 - 0.024) * W, (0.27 - 0.028) * H, (0.665 + 0.024) * W, (0.27 + 0.028) * H], fill=(255, 255, 255, 235))
    dh.ellipse([(0.44 - 0.018) * W, (0.80 - 0.020) * H, (0.44 + 0.018) * W, (0.80 + 0.020) * H], fill=(230, 250, 255, 200))
    hi = hi.filter(ImageFilter.GaussianBlur(1.2))
    hmask = Image.fromarray((mask_s * 255).astype(np.uint8), "L")
    img.paste(hi, (0, 0), Image.composite(hi.split()[3], Image.new("L", (W, H), 0), hmask))
    d = ImageDraw.Draw(img, "RGBA")

    lash_col = ep["lash"] + (255,)
    n = 120
    poly_top, poly_bot = [], []
    for i in range(n + 1):
        x = 0.045 + (0.935 - 0.045) * i / n
        u = i / float(n)
        qq = max(0.0, 1.0 - ((x - cx) / half) ** 2)
        yt = 0.47 - 0.335 * math.sqrt(qq) + TILT * (x - 0.5)
        th = 0.012 + 0.082 * (math.sin(math.pi * min(1.0, max(0.0, (u - 0.02) / 0.96))) ** 0.85)
        th *= 0.55 + 0.45 * min(1.0, u / 0.35)
        yb = yt + 0.022 + 0.018 * math.sin(math.pi * u)
        poly_top.append((x * W, (yt - th * 1.02) * H))
        poly_bot.append((x * W, yb * H))
    d.polygon(poly_top + poly_bot[::-1], fill=lash_col)
    wing = [(0.84 * W, 0.30 * H), (0.985 * W, 0.175 * H), (0.975 * W, 0.255 * H), (0.925 * W, 0.375 * H)]
    d.polygon(wing, fill=lash_col)
    d.line([(0.79 * W, 0.21 * H), (0.835 * W, 0.155 * H)], fill=lash_col, width=int(0.018 * W))
    d.line([(0.875 * W, 0.245 * H), (0.95 * W, 0.185 * H)], fill=lash_col, width=int(0.016 * W))
    low = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    dlw = ImageDraw.Draw(low, "RGBA")
    lash2 = ep["lash2"] + (150,)
    for i in range(36):
        x0 = 0.68 + 0.27 * i / 36.0
        x1 = 0.68 + 0.27 * (i + 1) / 36.0
        qq0 = max(0.0, 1.0 - ((x0 - cx) / half) ** 2)
        qq1 = max(0.0, 1.0 - ((x1 - cx) / half) ** 2)
        y0 = 0.47 + 0.335 * (qq0 ** 0.62) + TILT * (x0 - 0.5) + 0.016
        y1 = 0.47 + 0.335 * (qq1 ** 0.62) + TILT * (x1 - 0.5) + 0.016
        dlw.line([(x0 * W, y0 * H), (x1 * W, y1 * H)], fill=lash2, width=int(0.010 * W))
    img.alpha_composite(low.filter(ImageFilter.GaussianBlur(0.8)))
    crease = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    dc = ImageDraw.Draw(crease, "RGBA")
    cr = ep["crease"] + (130,)
    for i in range(40):
        x0 = 0.20 + 0.56 * i / 40.0
        x1 = 0.20 + 0.56 * (i + 1) / 40.0
        qq0 = max(0.0, 1.0 - ((x0 - cx) / half) ** 2)
        qq1 = max(0.0, 1.0 - ((x1 - cx) / half) ** 2)
        y0 = 0.47 - 0.335 * math.sqrt(qq0) - 0.105 + TILT * (x0 - 0.5)
        y1 = 0.47 - 0.335 * math.sqrt(qq1) - 0.105 + TILT * (x1 - 0.5)
        dc.line([(x0 * W, y0 * H), (x1 * W, y1 * H)], fill=cr, width=int(0.010 * W))
    img.alpha_composite(crease.filter(ImageFilter.GaussianBlur(1.6)))
    if mirror:
        img = img.transpose(Image.FLIP_LEFT_RIGHT)
    return img


# ================================================================== mouth / blush

def make_mouth(style="smile", W=256, H=128, line=(120, 42, 44)):
    """style: smile | cat | grin | small | smirk."""
    img = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    d = ImageDraw.Draw(img, "RGBA")
    col = line + (255,)
    if style == "smile":
        pts = []
        for i in range(25):
            t = i / 24.0
            x = 0.14 + 0.72 * t
            y = 0.36 + 0.30 * math.sin(math.pi * t) ** 1.2
            pts.append((x * W, y * H))
        d.line(pts, fill=col, width=int(0.07 * W), joint="curve")
        for p in (pts[0], pts[-1]):
            r = 0.035 * W
            d.ellipse([p[0] - r, p[1] - r, p[0] + r, p[1] + r], fill=col)
    elif style == "cat":
        # playful "w" cat mouth: two small arcs
        for side in (-1, 1):
            pts = []
            for i in range(17):
                t = i / 16.0
                x = 0.5 + side * 0.02 + side * 0.24 * t
                y = 0.40 + 0.20 * math.sin(math.pi * t) ** 1.1
                pts.append((x * W, y * H))
            d.line(pts, fill=col, width=int(0.058 * W), joint="curve")
            for p in (pts[0], pts[-1]):
                r = 0.029 * W
                d.ellipse([p[0] - r, p[1] - r, p[0] + r, p[1] + r], fill=col)
    elif style == "grin":
        # open energetic grin with white teeth
        d.pieslice([0.24 * W, 0.10 * H, 0.76 * W, 0.86 * H], 10, 170, fill=(120, 36, 40, 255))
        d.chord([0.27 * W, 0.14 * H, 0.73 * W, 0.60 * H], 10, 170, fill=(255, 248, 246, 255))
        d.ellipse([0.42 * W, 0.60 * H, 0.58 * W, 0.80 * H], fill=(232, 104, 110, 255))
    elif style == "small":
        pts = []
        for i in range(17):
            t = i / 16.0
            x = 0.32 + 0.36 * t
            y = 0.44 + 0.13 * math.sin(math.pi * t)
            pts.append((x * W, y * H))
        d.line(pts, fill=col, width=int(0.052 * W), joint="curve")
        for p in (pts[0], pts[-1]):
            r = 0.026 * W
            d.ellipse([p[0] - r, p[1] - r, p[0] + r, p[1] + r], fill=col)
    elif style == "smirk":
        # confident one-sided smile with a tiny fang
        pts = []
        for i in range(21):
            t = i / 20.0
            x = 0.22 + 0.60 * t
            y = 0.46 - 0.05 * t + 0.20 * math.sin(math.pi * t) ** 1.2
            pts.append((x * W, y * H))
        d.line(pts, fill=col, width=int(0.058 * W), joint="curve")
        for p in (pts[0], pts[-1]):
            r = 0.029 * W
            d.ellipse([p[0] - r, p[1] - r, p[0] + r, p[1] + r], fill=col)
        # small white fang
        d.polygon([(0.55 * W, 0.45 * H), (0.62 * W, 0.47 * H), (0.585 * W, 0.60 * H)], fill=(255, 250, 248, 255))
    elif style == "determined":
        # cheerful open "ah" mouth (idol)
        d.pieslice([0.28 * W, 0.16 * H, 0.72 * W, 0.90 * H], 15, 165, fill=(128, 38, 42, 255))
        d.chord([0.31 * W, 0.20 * H, 0.69 * W, 0.58 * H], 12, 168, fill=(255, 248, 246, 255))
        d.ellipse([0.44 * W, 0.62 * H, 0.56 * W, 0.82 * H], fill=(236, 110, 116, 255))
    lip = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    dl = ImageDraw.Draw(lip, "RGBA")
    if style in ("smile", "cat", "small", "smirk"):
        dl.ellipse([0.34 * W, 0.58 * H, 0.66 * W, 0.84 * H], fill=(255, 130, 140, 110))
        lip = lip.filter(ImageFilter.GaussianBlur(5))
    img.alpha_composite(lip)
    return img


def make_blush(W=256, H=160):
    xs = (np.arange(W) + 0.5) / W
    ys = (np.arange(H) + 0.5) / H
    X, Y = np.meshgrid(xs, ys)
    r2 = ((X - 0.5) / 0.42) ** 2 + ((Y - 0.5) / 0.36) ** 2
    a = np.exp(-r2 * 3.2) * 0.62
    arr = np.zeros((H, W, 4))
    arr[..., 0] = 1.0
    arr[..., 1] = 0.42
    arr[..., 2] = 0.48
    arr[..., 3] = a
    img = Image.fromarray((np.clip(arr, 0, 1) * 255).astype(np.uint8), "RGBA")
    d = ImageDraw.Draw(img, "RGBA")
    for k in (-1, 0, 1):
        x0 = 0.5 + k * 0.11
        d.line([((x0 - 0.03) * W, 0.60 * H), ((x0 + 0.03) * W, 0.42 * H)], fill=(255, 120, 130, 120), width=max(2, int(0.018 * W)))
    return img.filter(ImageFilter.GaussianBlur(1.0))


# ================================================================== hair

def make_hair_tex(hp, W=64, H=512, seed=5):
    """Top row (v=1 in Blender / v=0 in glTF) = ROOT; bottom row = TIP (bright)."""
    v = np.linspace(0.0, 1.0, H)[:, None]
    root = np.array(hp["root"])
    mid = np.array(hp["mid"])
    tip = np.array(hp["tip"])
    a = np.clip(v / 0.55, 0, 1)
    b = np.clip((v - 0.55) / 0.45, 0, 1)
    col = np.where(v[:, :, None] < 0.55, root * (1 - a[..., None]) + mid * a[..., None], mid * (1 - b[..., None]) + tip * b[..., None])
    # sheen band (anime hair highlight) around 30% down the lock
    sheen = np.exp(-((v - 0.30) / 0.045) ** 2) * 0.22
    col = col + (1.0 - col) * sheen[..., None] * np.array([1.0, 0.95, 0.9])
    rng = np.random.default_rng(seed)
    strands = 0.90 + 0.10 * rng.random(W)[None, :, None]
    col = col * strands
    arr = (np.clip(col, 0, 1) * 255).astype(np.uint8)
    return Image.fromarray(arr, "RGB")


# ================================================================== motif primitives (boolean masks, H x W)

def _grid(W, H):
    xs = (np.arange(W) + 0.5) / W
    ys = (np.arange(H) + 0.5) / H
    return np.meshgrid(xs, ys)


def m_star(px, py, r_out, r_in, rot=0.0, soft=1.6):
    """5-point star mask given pixel offsets px,py from centre. r_out/r_in in pixels."""
    a = np.arctan2(py, px) + rot
    # angular radius of a 5-point star: piecewise between outer & inner
    k = np.abs(((a / (2 * math.pi / 5.0)) % 1.0) - 0.5) * 2.0  # 0 at outer tip, 1 at valley
    r = np.sqrt(px * px + py * py)
    edge = r_out + (r_in - r_out) * k
    return np.clip((edge - r) / soft + 0.5, 0, 1)


def m_circle(px, py, r, soft=1.4):
    return np.clip((r - np.sqrt(px * px + py * py)) / soft + 0.5, 0, 1)


def m_diamond(px, py, rx, ry, soft=1.6):
    d = np.abs(px) / rx + np.abs(py) / ry
    return np.clip((1.0 - d) * min(rx, ry) / soft + 0.5, 0, 1)


def m_4star(px, py, rx, ry, soft=1.3, p=0.55):
    r = (np.abs(px) / rx) ** p + (np.abs(py) / ry) ** p
    return np.clip((1.0 - r) * min(rx, ry) / soft + 0.5, 0, 1)


def m_rasters_poly(pts, W, H, ss=3):
    """Rasterise a normalised polygon (list of (x,y) in 0..1) to a soft H x W mask."""
    im = Image.new("L", (W * ss, H * ss), 0)
    ImageDraw.Draw(im).polygon([(x * W * ss, y * H * ss) for (x, y) in pts], fill=255)
    im = im.resize((W, H), Image.LANCZOS)
    return np.asarray(im).astype(np.float64) / 255.0


def m_paw(px, py, s, soft=1.5):
    """Cat paw print centred on 0,0; s = overall radius in px (pad ~0.42 s, 4 toes)."""
    m = m_circle(px, py + 0.30 * s, 0.44 * s, soft)
    for (dx, dy, rr) in ((-0.62, -0.30, 0.20), (-0.22, -0.62, 0.21), (0.22, -0.62, 0.21), (0.62, -0.30, 0.20)):
        m = np.maximum(m, m_circle(px - dx * s, py - dy * s, rr * s, soft))
    return m


def poly_mask(poly, s, px, py, ss=3):
    """Rasterise a normalised polygon [(x,y) in -1..1] scaled by s px, centred on the px/py offset grid."""
    H, W = px.shape
    im = Image.new("L", (W * ss, H * ss), 0)
    ImageDraw.Draw(im).polygon([((W * 0.5 + x * s) * ss, (H * 0.5 - y * s) * ss) for (x, y) in poly], fill=255)
    im = im.resize((W, H), Image.LANCZOS)
    return np.asarray(im).astype(np.float64) / 255.0


def m_bolt_off(px, py, s, ss=3):
    """Lightning bolt mask from px/py offset grids (px,py in px, 0 at centre)."""
    raw = [(0.35, 1.0), (-0.45, -0.05), (0.02, -0.05), (-0.32, -1.0), (0.48, 0.18), (0.0, 0.18)]
    return poly_mask(raw, s, px, py, ss)


def m_flame_off(px, py, s):
    """Teardrop flame silhouette: round bottom (y>0) narrowing to a wavy tip (y<0)."""
    nx = px / s
    ny = -py / s  # up positive
    # half width as function of height: wide low, pointed top with a S-curve sway
    wy = np.where(ny > -0.2, np.sqrt(np.clip(1.0 - ((ny - 0.35) / 0.65) ** 2, 0, 1)) * 0.78,
                  np.clip(1.0 - (ny + 0.2) / 1.1, 0, 1) ** 0.9 * 0.78)
    sway = 0.38 * np.clip((ny - 0.25) / 0.9, 0, 1) ** 1.4
    inner = np.clip((wy - np.abs(nx - sway)) * s / 1.8 + 0.5, 0, 1)
    inner = inner * (ny > -0.92) * (ny < 1.04)
    return inner


def m_note_off(px, py, s):
    """Eighth note mask (note head at lower-left, stem up right, flag)."""
    H, W = px.shape
    m = m_circle(px + 0.30 * s, py - 0.52 * s, 0.30 * s, 1.4)
    stem = np.clip((0.10 * s - np.abs(px)) / 1.4 + 0.5, 0, 1) * ((py < 0.55 * s) & (py > -0.90 * s))
    # curved flag: band along a quadratic
    ty = np.clip((py + 0.90 * s) / (0.56 * s), 0, 1)
    fx = 0.0 + 0.44 * s * np.sin(ty * math.pi * 0.5)
    flag = np.clip((0.11 * s - np.abs(px - fx)) / 1.4 + 0.5, 0, 1) * ((py < -0.34 * s) & (py > -0.92 * s))
    return np.maximum(np.maximum(m, stem), flag)


def m_wave_off(px, py, s):
    """Sound-wave arcs: three concentric arcs opening to the right (like volume / equaliser)."""
    r = np.sqrt(px * px + py * py)
    ang = np.arctan2(py, px)
    m = np.zeros_like(r)
    for k, rad in enumerate((0.42 * s, 0.74 * s, 1.06 * s)):
        band = np.clip((0.085 * s - np.abs(r - rad)) / 1.4 + 0.5, 0, 1)
        sector = ((ang > -0.72) & (ang < 0.72)).astype(np.float64)
        m = np.maximum(m, band * sector)
    return m


# ================================================================== skirt

def _motif_mask(kind, px, py, s):
    if kind == "paw":
        return m_paw(px, py, s)
    if kind == "flame":
        return m_flame_off(px, py, s)
    if kind == "bolt":
        return m_bolt_off(px, py, s)
    if kind == "note":
        return m_note_off(px, py, s)
    if kind == "wave":
        return m_wave_off(px, py, s)
    if kind == "star":
        return m_star(px, py, s, s * 0.45)
    return np.zeros_like(px)


def _col_blend(col, mask, rgb):
    rgb = np.array(rgb)
    return col * (1 - mask[..., None]) + rgb[None, None, :] * mask[..., None]


def make_skirt_tex(sp, W=512, H=256):
    """v: 0 = waist (top rows), 1 = hem (bottom rows)."""
    v = np.linspace(0.0, 1.0, H)[:, None]           # (H, 1)  0 = waist, 1 = hem
    a = np.array(sp["a"])[None, :]                  # (1, 3)
    b = np.array(sp["b"])[None, :]
    hem = np.array(sp["hem"])[None, :]
    trim = np.array(sp["trim"])[None, :]
    trim2 = np.array(sp["trim2"])[None, :]
    # three-stop column gradient: a (waist) -> b (72%) -> hem (hem band), smooth at the junction
    t1 = np.clip(v / 0.69, 0.0, 1.0)
    t2 = np.clip((v - 0.75) / 0.25, 0.0, 1.0)
    col_h = np.where(v < 0.72, a * (1 - t1) + b * t1, b * (1 - t2) + hem * t2)
    col = np.repeat(col_h[:, None, :], W, axis=1)   # (H, W, 3)
    # trim lines above the band and at the very hem
    line1 = np.exp(-((v - 0.715) / 0.010) ** 2)[..., None]
    col = col * (1 - line1) + trim * line1
    line2 = np.exp(-((v - 0.960) / 0.009) ** 2)[..., None]
    col = col * (1 - line2 * 0.85) + trim * line2 * 0.85
    # thin accent seam at waist
    line0 = np.exp(-((v - 0.06) / 0.012) ** 2)[..., None]
    col = col * (1 - line0 * 0.7) + trim2 * line0 * 0.7
    # motif band running around the skirt between v=0.74 and v=0.92 (just above hem trim)
    X, Y = _grid(W, H)
    band_v = (v > 0.735) & (v < 0.935)
    n_mot = 8
    for k in range(n_mot):
        mu = (k + 0.5) / n_mot
        mv = 0.838
        px = (X - mu) * W
        py = (Y - mv) * H
        # clip to the band so motifs do not bleed over the trim lines
        mask = _motif_mask(sp["motif"], px, py, 22.0) * ((Y > 0.735) & (Y < 0.935))
        col = _col_blend(col, mask * 0.96, sp["motif3"])
    # small accent dots between motifs
    for k in range(n_mot):
        mu = k / float(n_mot)
        px = (X - mu) * W
        py = (Y - 0.838) * H
        mask = m_star(px, py, 8.0, 3.6) * ((Y > 0.74) & (Y < 0.93))
        col = _col_blend(col, mask * 0.9, sp["motif_accent"])
    # pleat shading stripes (warp diagonally a little so pleats read like real folds)
    x = np.arange(W)[None, :] + (np.arange(H)[:, None] - 128) * 0.22
    pleat = 0.86 + 0.14 * np.cos(x / W * math.pi * 2 * 16.0)
    col = col * pleat[:, :, None]
    arr = (np.clip(col, 0, 1) * 255).astype(np.uint8)
    return Image.fromarray(arr, "RGB")


# ================================================================== bodice

def make_bodice_tex(bp, W=1024, H=512):
    """Cylindrical wrap for the fitted top. u=0.5 is the FRONT centre; u=0/1 is the BACK centre.
    Row 0 (top) = collar, row H-1 = waist. Periodic at the back seam."""
    xs = (np.arange(W) + 0.5) / W
    ys = (np.arange(H) + 0.5) / H
    X, Y = np.meshgrid(xs, ys)
    v = 1.0 - Y  # 1 at collar (row 0), 0 at waist (bottom)
    base = np.array(bp["a"])
    col = np.zeros((H, W, 3)) + base
    col *= (0.93 + 0.07 * np.sin(np.pi * v))[..., None]
    panel = np.array(bp["panel"])
    panel_d = np.array(bp["panel_d"])
    pipe = np.array(bp["pipe"])
    back = np.array(bp["back"])
    trim = np.array(bp["trim"])

    def band(u0, soft=0.004):
        d = np.abs(((X - u0 + 0.5) % 1.0) - 0.5)
        return 1.0 - np.clip(d / soft, 0.0, 1.0)

    # flank panels: u in [0.05,0.30] and [0.70,0.95]
    for (a_, b_) in ((0.05, 0.30), (0.70, 0.95)):
        m = ((X >= a_) & (X <= b_)).astype(np.float64)
        m = np.clip(m + band(a_, 0.006) + band(b_, 0.006), 0.0, 1.0)
        shade = np.clip((v - 0.1) / 0.9, 0, 1)[..., None]
        col = col * (1 - m[..., None]) + (panel_d * (1 - shade) + panel * shade) * m[..., None]
    for u_e in (0.05, 0.30, 0.70, 0.95):
        d = np.abs(((X - u_e + 0.5) % 1.0) - 0.5)
        line = np.exp(-(d / 0.0045) ** 2)
        col = _col_blend(col, line, pipe)
    # back centre stripe with piping edges (u wraps at 0/1)
    d0 = np.minimum(X, 1.0 - X)
    m_back = np.clip((0.035 - d0) / 0.004, 0, 1)
    col = _col_blend(col, m_back, back)
    for u_e in (0.035, 0.965):
        d = np.abs(((X - u_e + 0.5) % 1.0) - 0.5)
        line = np.exp(-(d / 0.004) ** 2)
        col = _col_blend(col, line, pipe)
    # collar trim band at the top
    top_m = np.clip((v - 0.86) / 0.02, 0, 1)
    col = col * (1 - top_m[..., None] * 0.88) + trim * (top_m[..., None] * 0.88)
    line = np.exp(-((v - 0.855) / 0.008) ** 2)
    col = _col_blend(col, line, pipe)
    # waist belt at the bottom
    belt = np.clip((0.085 - v) / 0.012, 0, 1)
    col = _col_blend(col, belt, panel_d)
    line = np.exp(-((v - 0.090) / 0.008) ** 2)
    col = _col_blend(col, line, pipe)
    # front centre glowing seam
    d_f = np.abs(X - 0.5)
    seam = np.exp(-(d_f / 0.004) ** 2) * np.clip((v - 0.12) / 0.05, 0, 1) * np.clip((0.80 - v) / 0.05, 0, 1)
    col = _col_blend(col, seam, pipe)
    # two subtle princess seams
    for u_e in (0.385, 0.615):
        line = np.exp(-((X - u_e) / 0.0028) ** 2) * np.clip((v - 0.14) / 0.04, 0, 1) * np.clip((0.82 - v) / 0.04, 0, 1)
        col = col * (1 - line[..., None] * 0.35) + trim * (line[..., None] * 0.35)
    # ---- hero emblem centred at (u=0.5, v=0.63)
    cx_, cy_ = 0.5 * W, (1.0 - 0.63) * H
    px = np.arange(W)[None, :] - cx_
    py = np.arange(H)[:, None] - cy_
    motif = bp["motif"]
    if motif == "paw":
        # pink round back-badge + mint paw print
        dm = m_circle(px, py, 52.0, 2.2)
        col = _col_blend(col, dm, bp["em_blob"])
        ringm = np.clip((4.5 - np.abs(np.sqrt(px * px + py * py) - 56.0)) / 1.6 + 0.5, 0, 1)
        col = _col_blend(col, ringm, bp["em_star"])
        paw = m_paw(px, py + 2.0, 36.0, 1.8)
        col = _col_blend(col, paw, bp["em_star"])
        core = m_circle(px, py + 2.0 + 0.30 * 36.0, 0.20 * 36.0, 1.4)
        col = _col_blend(col, core * 0.85, bp["em_core"])
    elif motif == "flame":
        # dark red badge + layered flame
        dm = m_diamond(px, py, 60.0, 66.0, 2.0)
        col = _col_blend(col, dm, bp["em_star"])
        fl = m_flame_off(px, py + 4.0, 62.0)
        col = _col_blend(col, fl, bp["em_blob"])
        fl2 = m_flame_off(px * 1.35, (py + 16.0) * 1.35, 46.0)
        col = _col_blend(col, fl2, bp["em_core"])
        fl3 = m_flame_off(px * 2.1, (py + 26.0) * 2.1, 34.0)
        col = _col_blend(col, fl3, bp["em_blob"])
    elif motif == "moon":
        # gold crescent + small star, sitting on a soft indigo disc
        dm = m_circle(px, py, 58.0, 2.6)
        col = _col_blend(col, dm * 0.55, bp["em_star"])
        ringm = np.clip((3.6 - np.abs(np.sqrt(px * px + py * py) - 58.0)) / 1.6 + 0.5, 0, 1)
        col = _col_blend(col, ringm, bp["em_blob"])
        moon = np.clip((m_circle(px, py, 42.0, 1.8) - m_circle(px - 18.0, py - 10.0, 36.0, 1.8)) * 1.0, 0, 1)
        col = _col_blend(col, moon, bp["em_blob"])
        st = m_4star(px - 26.0, py + 12.0, 16.0, 16.0, 1.2, 0.55)
        col = _col_blend(col, st, bp["em_core"])
        st2 = m_4star(px + 24.0, py + 22.0, 8.0, 8.0, 1.2, 0.55)
        col = _col_blend(col, st2, bp["em_core"])
    elif motif == "bolt":
        dm = m_diamond(px, py, 58.0, 66.0, 2.0)
        col = _col_blend(col, dm, bp["em_star"])
        inner = m_diamond(px, py, 48.0, 56.0, 2.0)
        col = _col_blend(col, inner, bp["em_blob"])
        bl = m_bolt_off(px, py, 48.0)
        col = _col_blend(col, bl, bp["em_core"])
        core = m_bolt_off(px, py, 28.0)
        col = _col_blend(col, core, bp["em_star"])
    elif motif == "note":
        # mint disc + green eighth note + two little wave arcs
        dm = m_circle(px, py, 52.0, 2.2)
        col = _col_blend(col, dm, bp["em_blob"])
        ringm = np.clip((4.0 - np.abs(np.sqrt(px * px + py * py) - 56.0)) / 1.6 + 0.5, 0, 1)
        col = _col_blend(col, ringm, bp["em_star"])
        nt = m_note_off(px + 4.0, py, 34.0)
        col = _col_blend(col, nt, bp["em_star"])
        wv = m_wave_off(px - 18.0, py, 30.0)
        col = _col_blend(col, wv * 0.9, bp["em_core"])
    # tiny chevrons under the emblem
    for k in (-1, 1):
        r_ch = np.abs(px - k * 22.0) / 8.0 + np.abs(py - 70.0) / 4.0
        chm = np.clip((1.0 - r_ch) * 4.0, 0, 1)
        col = _col_blend(col, chm, bp["chevron"])
    arr = (np.clip(col, 0, 1) * 255).astype(np.uint8)
    return Image.fromarray(arr, "RGB")


# ================================================================== QA contact sheet

def build_contact(tex_dir, hero, pal):
    sheet = Image.new("RGB", (1024, 1024), (246, 224, 212))
    eye_l = Image.open(os.path.join(tex_dir, "eye_l.png"))
    eye_r = Image.open(os.path.join(tex_dir, "eye_r.png"))
    mouth = Image.open(os.path.join(tex_dir, "mouth.png"))
    blush = Image.open(os.path.join(tex_dir, "blush.png"))
    hair = Image.open(os.path.join(tex_dir, "hair_tex.png"))
    skirt = Image.open(os.path.join(tex_dir, "skirt_tex.png"))
    bodice = Image.open(os.path.join(tex_dir, "bodice_tex.png"))
    for i, im in enumerate([eye_l, eye_r]):
        big = im.resize((512, 384))
        sheet.paste(big, (i * 512, 0), big)
    sheet.paste(mouth.resize((256, 128)), (0, 400), mouth.resize((256, 128)))
    sheet.paste(blush.resize((256, 160)), (260, 392), blush.resize((256, 160)))
    sheet.paste(hair.resize((64, 512)), (540, 400))
    sheet.paste(skirt.resize((400, 200)), (620, 400))
    sheet.paste(bodice.resize((512, 256)), (0, 770))
    dark = Image.new("RGB", (512, 384), (18, 18, 36))
    dark.paste(eye_r, (0, 0), eye_r)
    sheet.paste(dark, (0, 640))
    # skirt + bodice preview strip on the right
    sheet.paste(bodice.resize((256, 128)), (520, 620))
    sheet.paste(skirt.resize((256, 128)), (520, 760))
    sheet.paste(hair.resize((32, 256)), (788, 620))
    sheet.paste(mouth.resize((128, 64)), (830, 620), mouth.resize((128, 64)))
    save(sheet, os.path.join(tex_dir, "contact.png"))


# ================================================================== main

MOUTH_STYLE = {
    "mira": ("cat", (112, 44, 50)),
    "blaze": ("grin", (130, 36, 30)),
    "luna": ("small", (112, 46, 66)),
    "volt": ("smirk", (116, 46, 34)),
    "echo": ("determined", (112, 40, 44)),
}


def make_hero(hero, root):
    pal = PAL[hero]
    out = os.path.join(root, hero)
    os.makedirs(out, exist_ok=True)
    ep = pal["eye"]
    save(make_eye(ep, mirror=True), os.path.join(out, "eye_l.png"))
    save(make_eye(ep, mirror=False), os.path.join(out, "eye_r.png"))
    mstyle, mline = MOUTH_STYLE[hero]
    save(make_mouth(mstyle, line=mline), os.path.join(out, "mouth.png"))
    save(make_blush(), os.path.join(out, "blush.png"))
    save(make_hair_tex(pal["hair"], seed=sum(ord(c) for c in hero) % 97 + 5), os.path.join(out, "hair_tex.png"))
    save(make_skirt_tex(pal["skirt"]), os.path.join(out, "skirt_tex.png"))
    save(make_bodice_tex(pal["bodice"]), os.path.join(out, "bodice_tex.png"))
    build_contact(out, hero, pal)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--root", required=True, help="textures root dir, e.g. tools/blender/textures")
    ap.add_argument("--heroes", default=",".join(NEW_HEROES))
    a = ap.parse_args()
    heroes = [x.strip() for x in a.heroes.split(",") if x.strip()]
    for h in heroes:
        if h not in PAL:
            print("SKIP unknown hero", h)
            continue
        print("=== TEXTURES", h, "===", flush=True)
        make_hero(h, a.root)
    print("ROSTER_TEXTURES_DONE", flush=True)


if __name__ == "__main__":
    main()
