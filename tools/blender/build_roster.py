# Build the 6 WordShot heroes (AI-moe girls: Nova / Mira / Blaze / Luna / Volt / Echo) in Blender.
# Run inside Blender:
#   blender --background --factory-startup --python build_roster.py -- <out_dir> [--only id,id]
# Front faces Blender -Y (=> glTF +Z). Feet bottom at z=0, origin bottom-center.
# Exports one GLB per hero into <out_dir>/<id>.glb, verifies it and writes roster_report.json.
# Proportions: chibi anime girl, head ~44% of total height (about 1:2.2), big eyes, hair, school-idol outfit.
import sys, os, json, math, struct, traceback

HERE = os.path.dirname(os.path.abspath(__file__))
if HERE not in sys.path:
    sys.path.insert(0, HERE)
import bpy
from mathutils import Vector
import bl_common as B

ARGV = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
OUT_DIR = ARGV[0] if len(ARGV) > 0 else os.path.join(HERE, "out")
ONLY = None
for i, a in enumerate(ARGV):
    if a == "--only" and i + 1 < len(ARGV):
        ONLY = set(x.strip() for x in ARGV[i + 1].split(",") if x.strip())


# ------------------------------------------------------------------ local helpers

def cone(name, loc, r1, r2, depth, mat, rot=(0, 0, 0), verts=20):
    bpy.ops.mesh.primitive_cone_add(vertices=verts, radius1=r1, radius2=r2, depth=depth,
                                    location=loc, rotation=rot)
    o = bpy.context.active_object
    o.name = name
    bpy.ops.object.transform_apply(location=False, rotation=True, scale=True)
    B.shade_smooth_all(o)
    B.auto_sharp(o, 50)
    B.set_mat(o, mat)
    return o


def bar_xz(name, p, q, thick_x, thick_y, mat, y=0.0, bevel=0.006):
    """Rounded bar in the XZ plane from (x,z)=p to (x,z)=q, centered at y."""
    dx = q[0] - p[0]
    dz = q[1] - p[1]
    length = math.sqrt(dx * dx + dz * dz)
    cx = (p[0] + q[0]) * 0.5
    cz = (p[1] + q[1]) * 0.5
    ang = math.atan2(dx, dz)
    return B.box(name, (cx, y, cz), (thick_x, thick_y, length), mat, rot=(0, ang, 0),
                 bevel=bevel, seg=2, sharp=None, weighted=False)


def star_pts(cx, cz, r_out, r_in, points=5, rot_deg=90.0):
    pts = []
    for i in range(points * 2):
        a = math.radians(rot_deg) + math.pi * i / float(points)
        r = r_out if i % 2 == 0 else r_in
        pts.append((cx + math.cos(a) * r, cz + math.sin(a) * r))
    return pts


def bolt_pts(cx, cz, s):
    # 2D lightning bolt polygon (normalized shape * s), centered near (cx, cz)
    raw = [(0.35, 1.0), (-0.45, -0.05), (0.02, -0.05), (-0.32, -1.0), (0.48, 0.18), (0.0, 0.18)]
    return [(cx + x * s, cz + y * s) for (x, y) in raw]


def crescent_pts(cx, cz, R, r, off_x, n=10):
    ix = (R * R - r * r + off_x * off_x) / (2.0 * off_x)
    iz = math.sqrt(max(0.0, R * R - ix * ix))
    a_out = math.degrees(math.atan2(iz, ix))
    a_in = math.degrees(math.atan2(iz, ix - off_x))
    pts = []
    for i in range(n + 1):
        a = math.radians(a_out + (360.0 - 2.0 * a_out) * i / float(n))
        pts.append((cx + R * math.cos(a), cz + R * math.sin(a)))
    for i in range(n + 1):
        a = math.radians((360.0 - a_in) - (360.0 - 2.0 * a_in) * i / float(n))
        pts.append((cx + off_x + r * math.cos(a), cz + r * math.sin(a)))
    return pts


def hair_ribbon(name, pts, widths, mat, thickness=0.035, sub=6):
    """Flat hair lock / twin tail sweeping along pts (in X,Y,Z)."""
    return B.ribbon(name, pts, widths, mat, thickness=thickness, sub=sub, side_ref=(0.0, 1.0, 0.0), sharp=70.0)


def hair_lock(name, top, bot, w, mat, bulge=0.035, thick=0.04):
    """A tapered hair lock between two points (width w in the face-parallel plane)."""
    return B.capsule(name, top, bot, w, mat, seg=12, rings=6)


def palette(prefix, hair, hair_hi, eye, eye_hi, main, accent, accent_glow,
            skin=(0.96, 0.80, 0.70), white=(0.93, 0.94, 0.98), dark=(0.055, 0.060, 0.095),
            skirt=None, glow_strength=2.6, accent_strength=2.8, hair_rough=0.34):
    return {
        "skin": B.make_mat(prefix + "Skin", skin, metallic=0.0, roughness=0.58, coat=0.08),
        "blush": B.make_mat(prefix + "Blush", (0.98, 0.46, 0.50), metallic=0.0, roughness=0.7,
                            emission=(0.90, 0.36, 0.40), emission_strength=0.12),
        "hair": B.make_mat(prefix + "Hair", hair, metallic=0.10, roughness=hair_rough,
                           emission=tuple(c * 0.40 for c in hair), emission_strength=0.16, coat=0.25),
        "hair_hi": B.make_mat(prefix + "HairHi", hair_hi, metallic=0.05, roughness=0.25,
                              emission=hair_hi, emission_strength=0.9),
        "eye": B.make_mat(prefix + "Eye", tuple(c * 0.8 for c in eye), metallic=0.0, roughness=0.12,
                          emission=eye, emission_strength=0.45, coat=0.6),
        "eye_hi": B.make_mat(prefix + "EyeHi", (1.0, 1.0, 1.0), metallic=0.0, roughness=0.1,
                             emission=(1.0, 1.0, 1.0), emission_strength=2.2),
        "eye_dark": B.make_mat(prefix + "EyeDark", (0.03, 0.02, 0.06), metallic=0.0, roughness=0.2),
        "lash": B.make_mat(prefix + "Lash", (0.07, 0.045, 0.06), metallic=0.0, roughness=0.4),
        "mouth": B.make_mat(prefix + "Mouth", (0.62, 0.16, 0.20), metallic=0.0, roughness=0.5,
                            emission=(0.5, 0.1, 0.12), emission_strength=0.15),
        "tongue": B.make_mat(prefix + "Tongue", (0.92, 0.46, 0.48), metallic=0.0, roughness=0.6),
        "brow": B.make_mat(prefix + "Brow", tuple(c * 0.55 for c in hair), metallic=0.0, roughness=0.5),
        "nose": B.make_mat(prefix + "Nose", tuple(c * 0.90 for c in skin), metallic=0.0, roughness=0.6),
        "white": B.make_mat(prefix + "White", white, metallic=0.05, roughness=0.42, coat=0.2),
        "dark": B.make_mat(prefix + "Dark", dark, metallic=0.25, roughness=0.38),
        "main": B.make_mat(prefix + "Main", main, metallic=0.10, roughness=0.36, coat=0.25),
        "skirt": B.make_mat(prefix + "Skirt", skirt or main, metallic=0.08, roughness=0.40, coat=0.2),
        "accent": B.make_mat(prefix + "Accent", accent, metallic=0.12, roughness=0.32, coat=0.3),
        "glow": B.make_mat(prefix + "Glow", tuple(c * 0.80 for c in accent_glow), metallic=0.0,
                           roughness=0.20, emission=accent_glow, emission_strength=glow_strength),
        "accent_glow": B.make_mat(prefix + "AccentGlow", tuple(c * 0.80 for c in accent_glow), metallic=0.0,
                                  roughness=0.22, emission=accent_glow, emission_strength=accent_strength),
        "spark": B.make_mat(prefix + "Spark", (1.0, 1.0, 1.0), metallic=0.0, roughness=0.1,
                            emission=(0.92, 0.98, 1.0), emission_strength=3.0),
        "metal": B.make_mat(prefix + "Metal", (0.62, 0.66, 0.76), metallic=0.8, roughness=0.25),
    }


def _sphere_pt(hx, hy, hz, x_frac, z_frac, front=True):
    """Point on the head ellipsoid at normalized x/z fractions; y on the front (negative) surface."""
    r2 = max(0.0, 1.0 - x_frac * x_frac - z_frac * z_frac)
    y = hy * math.sqrt(r2)
    return (hx * x_frac, (-y if front else y), hz * z_frac)


def girl_core(P, *, head=(0.245, 0.215, 0.215), head_z=1.00, torso_w=0.165, torso_d=0.125,
              torso_top=0.78, torso_bot=0.42, skirt_top=0.42, skirt_bot=0.215, skirt_r=0.255,
              leg_x=0.082, arm_out=0.115, eye_scale=1.0, mouth_mode="smile", smile_w=1.0,
              skirt_mat=None, sock_mat=None, collar_mat=None, bow_mat=None, chest_icon="gem",
              chest_icon_mat=None, sleeve_scale=1.0, hand_size=1.0, sock_h=0.20):
    """Shared chibi anime-girl base. Returns a dict of anchor coordinates."""
    hx, hy, hz = head
    skm = skirt_mat or P["skirt"]
    som = sock_mat or P["white"]
    colm = collar_mat or P["white"]
    bowm = bow_mat or P["accent"]
    iconm = chest_icon_mat or P["glow"]

    # ---- legs & shoes (bottom z=0)
    for s in (-1, 1):
        lx = s * leg_x
        # thigh (skin) from under the skirt to the sock top
        B.capsule("Thigh", (lx, 0.0, skirt_bot + 0.07), (lx, 0.0, sock_h + 0.015), 0.050, P["skin"], seg=14, rings=6)
        # knee-high sock
        B.capsule("Sock", (lx, 0.0, sock_h + 0.02), (lx, 0.0, 0.085), 0.052, som, seg=14, rings=6)
        B.torus("SockBand", (lx, 0.0, sock_h + 0.022), 0.053, 0.012, bowm, maj_seg=16, min_seg=6)
        # shoe: rounded box + toe + cuff glow
        B.box("Shoe", (lx, -0.035, 0.050), (0.115, 0.20, 0.088), som, bevel=0.036, seg=4, sharp=None, weighted=False)
        B.box("ShoeToe", (lx, -0.105, 0.046), (0.108, 0.085, 0.070), bowm, bevel=0.030, seg=3, sharp=None, weighted=False)
        B.box("ShoeSole", (lx, -0.03, 0.012), (0.118, 0.205, 0.024), P["dark"], bevel=0.010, seg=2, sharp=None, weighted=False)
        B.sphere("ShoeGem", (lx, -0.150, 0.058), (0.020, 0.014, 0.020), P["glow"], seg=12, rings=6)

    # ---- underskirt / pelvis + skirt (cone, wide at the bottom)
    B.sphere("Pelvis", (0.0, 0.0, skirt_top - 0.03), (torso_w * 0.95, torso_d * 0.95, 0.10), skm, seg=18, rings=9)
    h_sk = skirt_top - skirt_bot
    cone("Skirt", (0.0, 0.0, (skirt_top + skirt_bot) * 0.5), skirt_r, torso_w * 1.02, h_sk, skm, verts=28)
    # white frill ring at the hem + glowing trim
    B.torus("SkirtHem", (0.0, 0.0, skirt_bot + 0.012), skirt_r * 0.98, 0.022, P["white"], maj_seg=30, min_seg=8,
            scale=(1.0, 1.0, 0.75))
    B.torus("SkirtTrim", (0.0, 0.0, skirt_bot + 0.052), skirt_r * 0.90, 0.012, P["glow"], maj_seg=30, min_seg=6,
            scale=(1.0, 1.0, 0.8))
    # pleat ridges (8 thin bars around the skirt)
    for k in range(8):
        a = math.pi * 2.0 * k / 8.0 + math.pi / 8.0
        rr_top = torso_w * 1.03
        p_top = (math.cos(a) * rr_top, math.sin(a) * rr_top, skirt_top - 0.03)
        p_bot = (math.cos(a) * (skirt_r + 0.006), math.sin(a) * (skirt_r + 0.006), skirt_bot + 0.035)
        B.capsule("Pleat_%d" % k, p_top, p_bot, 0.014, P["white"], seg=8, rings=4)

    # ---- torso (blouse)
    tz = (torso_top + torso_bot) * 0.5
    th = torso_top - torso_bot
    B.sphere("Torso", (0.0, 0.0, tz), (torso_w, torso_d, th * 0.60), P["white"], seg=22, rings=11)
    # waist sash
    B.torus("Sash", (0.0, 0.0, torso_bot + 0.02), torso_w * 0.86, 0.030, P["main"], maj_seg=24, min_seg=8,
            scale=(1.0, 0.80, 0.68))
    B.sphere("SashGem", (0.0, -torso_d * 0.86, torso_bot + 0.02), (0.030, 0.020, 0.030), P["glow"], seg=12, rings=6)

    # ---- sailor collar + ribbon bow + chest icon
    B.box("CollarBack", (0.0, torso_d * 0.55, torso_top - 0.028), (torso_w * 2.0, 0.10, 0.038), colm,
          bevel=0.014, seg=2, sharp=None, weighted=False)
    for s in (-1, 1):
        B.box("CollarLapel", (s * torso_w * 0.52, -torso_d * 0.62, torso_top - 0.070), (0.115, 0.045, 0.115), colm,
              rot=(0.22, 0.0, s * 0.42), bevel=0.014, seg=2, sharp=None, weighted=False)
    bw = 1.0
    for s in (-1, 1):
        B.box("BowLoop", (s * 0.062 * bw, -torso_d * 0.98, torso_top - 0.105), (0.090, 0.030, 0.070), bowm,
              rot=(0.10, s * 0.42, 0.0), bevel=0.018, seg=3, sharp=None, weighted=False)
        B.box("BowTail", (s * 0.042 * bw, -torso_d * 0.96, torso_top - 0.168), (0.042, 0.024, 0.085), bowm,
              rot=(0.12, s * 0.30, 0.0), bevel=0.010, seg=2, sharp=None, weighted=False)
    B.sphere("BowKnot", (0.0, -torso_d * 1.02, torso_top - 0.105), (0.030, 0.024, 0.032), P["glow"], seg=12, rings=6)
    cz_ic = torso_top - 0.215
    if chest_icon == "gem":
        B.sphere("ChestIcon", (0.0, -torso_d * 0.925, cz_ic), (0.036, 0.022, 0.042), iconm, seg=14, rings=7)
        B.torus("ChestRing", (0.0, -torso_d * 0.90, cz_ic), 0.052, 0.011, P["metal"], rot=(math.pi / 2, 0, 0),
                maj_seg=18, min_seg=6)
    elif chest_icon == "star":
        B.prism_xz("ChestStar", star_pts(0.0, cz_ic, 0.052, 0.023, 5), -torso_d * 0.98, -torso_d * 0.86, iconm, bevel=0.006)
    elif chest_icon == "heart":
        B.sphere("ChestHeartL", (-0.024, -torso_d * 0.93, cz_ic + 0.012), (0.027, 0.02, 0.027), iconm, seg=12, rings=6)
        B.sphere("ChestHeartR", (0.024, -torso_d * 0.93, cz_ic + 0.012), (0.027, 0.02, 0.027), iconm, seg=12, rings=6)
        cone("ChestHeartTip", (0.0, -torso_d * 0.93, cz_ic - 0.026), 0.040, 0.002, 0.055, iconm,
               rot=(math.pi, 0.0, 0.0), verts=14)
    elif chest_icon == "bolt":
        B.prism_xz("ChestBolt", bolt_pts(0.0, cz_ic, 0.050), -torso_d * 0.98, -torso_d * 0.86, iconm, bevel=0.004)
    elif chest_icon == "note":
        B.sphere("ChestNoteHead", (-0.020, -torso_d * 0.94, cz_ic - 0.016), (0.024, 0.018, 0.020), iconm, seg=12, rings=6)
        B.box("ChestNoteStem", (0.000, -torso_d * 0.94, cz_ic + 0.020), (0.012, 0.018, 0.072), iconm,
              bevel=0.005, seg=2, sharp=None, weighted=False)
        B.box("ChestNoteFlag", (0.024, -torso_d * 0.94, cz_ic + 0.046), (0.050, 0.018, 0.018), iconm,
              rot=(0.0, 0.5, 0.0), bevel=0.006, seg=2, sharp=None, weighted=False)

    # ---- arms: puffed sleeve + skin arm + cuff + hand
    for s in (-1, 1):
        sx = s * (torso_w + 0.022)
        sh = (sx, 0.0, torso_top - 0.055)
        el = (sx + s * arm_out * 0.55, -0.02, torso_top - 0.175)
        hd = (sx + s * arm_out, -0.085, torso_top - 0.300)
        B.sphere("Sleeve", (sx + s * 0.018, 0.0, torso_top - 0.062), (0.074 * sleeve_scale, 0.072 * sleeve_scale, 0.070 * sleeve_scale),
                 P["white"], seg=16, rings=8)
        B.torus("SleeveTrim", (sx + s * 0.040, 0.0, torso_top - 0.098), 0.060 * sleeve_scale, 0.012, P["glow"],
                rot=(0.0, s * 0.55, 0.0), maj_seg=16, min_seg=6)
        B.capsule("UpperArm", sh, el, 0.033, P["skin"], seg=12, rings=6)
        B.capsule("ForeArm", el, hd, 0.031, P["skin"], seg=12, rings=6)
        B.torus("WristCuff", (hd[0] - s * 0.006, hd[1] + 0.006, hd[2] + 0.024), 0.036, 0.014, P["main"],
                rot=(0.45, -s * 0.5, 0.0), maj_seg=14, min_seg=6)
        B.sphere("Hand", hd, (0.046 * hand_size, 0.050 * hand_size, 0.046 * hand_size), P["skin"], seg=14, rings=7)
        B.sphere("Thumb", (hd[0] - s * 0.030, hd[1] - 0.028, hd[2] + 0.012), (0.020, 0.024, 0.022), P["skin"], seg=10, rings=5)

    # ---- neck
    B.cyl("Neck", (0.0, 0.0, torso_top + 0.045), 0.050, 0.11, P["skin"], verts=16, bevel=0.012, seg=2)

    # ---- head
    B.sphere("Head", (0.0, 0.0, head_z), (hx, hy, hz), P["skin"], seg=36, rings=18)

    # ---- face: eyes (sclera + iris + pupil + highlights), lashes, brows, blush, nose, mouth
    ex_frac = 0.415
    ez_frac = -0.030
    for s in (-1, 1):
        ex = hx * ex_frac * s
        ez = head_z + hz * ez_frac
        ey_surf = -hy * math.sqrt(max(0.05, 1.0 - ex_frac * ex_frac - ez_frac * ez_frac))
        # sclera (white of the eye) - tall oval, slightly tilted outward at the top
        B.sphere("EyeWhite", (ex, ey_surf + 0.012, ez), (0.072 * eye_scale, 0.022, 0.090 * eye_scale), P["white"],
                 seg=20, rings=10)
        # iris (glowing color)
        B.sphere("Iris", (ex, ey_surf - 0.004, ez - 0.006), (0.050 * eye_scale, 0.020, 0.070 * eye_scale),
                 P["eye"], seg=20, rings=10)
        # pupil (dark, tall)
        B.sphere("Pupil", (ex, ey_surf - 0.016, ez - 0.008), (0.024 * eye_scale, 0.014, 0.040 * eye_scale),
                 P["eye_dark"], seg=14, rings=7)
        # big highlight (top-left) + small highlight (bottom-right)
        B.sphere("EyeHi1", (ex - 0.022, ey_surf - 0.026, ez + 0.030), (0.020, 0.010, 0.023), P["eye_hi"], seg=12, rings=6)
        B.sphere("EyeHi2", (ex + 0.024, ey_surf - 0.024, ez - 0.036), (0.010, 0.008, 0.011), P["eye_hi"], seg=10, rings=5)
        # upper lash line (thick dark arc sitting on the top rim of the eye) + outer wing
        B.sphere("Lash", (ex + s * 0.006, ey_surf - 0.014, ez + 0.068 * eye_scale), (0.080 * eye_scale, 0.020, 0.014),
                 P["lash"], seg=18, rings=8, rot=(0.0, 0.0, s * 0.08))
        B.sphere("LashWing", (ex + s * 0.078 * eye_scale, ey_surf + 0.004, ez + 0.066 * eye_scale),
                 (0.026, 0.014, 0.012), P["lash"], seg=12, rings=6, rot=(0.0, 0.0, s * 0.55))
        # eyebrow (thin, well above the eye; peeks through the fringe)
        B.sphere("Brow", (ex, ey_surf - 0.004, ez + 0.152 * eye_scale), (0.044, 0.012, 0.008), P["brow"],
                 seg=14, rings=6, rot=(0.0, 0.0, s * -0.10))
        # cheek blush (below the outer corner of the eye)
        B.sphere("Blush", (s * hx * 0.640, -hy * 0.700, head_z - hz * 0.395), (0.046, 0.012, 0.022), P["blush"],
                 seg=14, rings=7, rot=(0.0, 0.0, s * 0.42))
    # nose (tiny)
    B.sphere("Nose", (0.0, -hy * 0.985, head_z - hz * 0.245), (0.013, 0.014, 0.011), P["nose"], seg=10, rings=5)
    # mouth (tiny, below the nose)
    mz = head_z - hz * 0.505
    my = -hy * 0.985
    if mouth_mode == "smile":
        B.sphere("Mouth", (0.0, my + 0.008, mz), (0.040 * smile_w, 0.018, 0.022), P["mouth"], seg=16, rings=8)
        B.sphere("MouthLine", (0.0, my - 0.004, mz + 0.014), (0.044 * smile_w, 0.009, 0.007), P["lash"], seg=12, rings=6)
        B.sphere("Tongue", (0.0, my + 0.000, mz - 0.008), (0.024 * smile_w, 0.012, 0.012), P["tongue"], seg=12, rings=6)
    elif mouth_mode == "cat":
        for s in (-1, 1):
            B.sphere("MouthW", (s * 0.019 * smile_w, my, mz - 0.004), (0.022 * smile_w, 0.010, 0.010), P["mouth"],
                     seg=12, rings=6, rot=(0.0, 0.0, s * 0.55))
        B.sphere("MouthDot", (0.0, my - 0.003, mz + 0.008), (0.010, 0.008, 0.010), P["mouth"], seg=10, rings=5)
    elif mouth_mode == "small":
        B.sphere("Mouth", (0.0, my + 0.004, mz), (0.024 * smile_w, 0.014, 0.012), P["mouth"], seg=12, rings=6)
    elif mouth_mode == "cool":
        B.sphere("Mouth", (0.0, my + 0.004, mz), (0.030 * smile_w, 0.012, 0.009), P["mouth"], seg=12, rings=6)
    elif mouth_mode == "grin":
        B.sphere("Mouth", (0.0, my + 0.004, mz), (0.056 * smile_w, 0.018, 0.030), P["mouth"], seg=16, rings=8)
        B.sphere("MouthTeeth", (0.0, my - 0.008, mz + 0.012), (0.044 * smile_w, 0.010, 0.010), P["white"], seg=12, rings=6)

    return {
        "hx": hx, "hy": hy, "hz": hz, "hz_c": head_z, "torso_w": torso_w, "torso_d": torso_d,
        "torso_top": torso_top, "torso_bot": torso_bot, "skirt_top": skirt_top, "skirt_bot": skirt_bot,
        "skirt_r": skirt_r, "leg_x": leg_x, "head_top": head_z + hz, "eye_frac": (ex_frac, ez_frac),
    }


# ------------------------------------------------------------------ hair helpers

def _surf(C, xf, zf, push=0.0):
    """Point on the front of the head ellipsoid at normalized x/z; pushed out toward -Y."""
    hx, hy, hz, hz_c = C["hx"], C["hy"], C["hz"], C["hz_c"]
    r2 = max(0.03, 1.0 - xf * xf - zf * zf)
    return (hx * xf, -hy * math.sqrt(r2) - push, hz_c + hz * zf)


def hair_cap(P, C, thick=0.026):
    """Hair shell around the top/back of the head; emerges from the forehead at the hairline."""
    hx, hy, hz, hz_c = C["hx"], C["hy"], C["hz"], C["hz_c"]
    B.sphere("HairCap", (0.0, 0.038, hz_c + 0.030), (hx + thick, hy + 0.004, hz + thick), P["hair"], seg=34, rings=17)
    B.sphere("HairBack", (0.0, hy * 0.42, hz_c - hz * 0.30), (hx + thick * 0.7, hy * 0.74, hz * 0.86), P["hair"], seg=28, rings=14)


def hair_bangs(P, C, count=5, tip_zf=0.40, root_zf=0.84, width=0.105, glow=True, sweep=0.06):
    """Short anime fringe: teardrop locks hanging from the hairline to just above the eyes."""
    hx, hy, hz, hz_c = C["hx"], C["hy"], C["hz"], C["hz_c"]
    for i in range(count):
        xf = -0.74 + 1.48 * i / float(count - 1)
        a = abs(xf)
        p0 = _surf(C, xf * 0.74, root_zf, 0.004)
        p1 = _surf(C, xf * 0.96, root_zf - 0.10, 0.006)
        p2 = _surf(C, xf * 1.04, (root_zf + tip_zf) * 0.5, 0.008)
        p3 = _surf(C, xf * 1.06 + (sweep * (1 if xf >= 0 else -1) * a), tip_zf + 0.10 * a, 0.010)
        w = width * (1.0 - 0.18 * a)
        hair_ribbon("Bang_%d" % i, [p0, p1, p2, p3], [w * 0.62, w * 0.98, w * 0.86, w * 0.26], P["hair"],
                    thickness=0.050, sub=5)
        B.sphere("BangTip_%d" % i, p3, (w * 0.15, 0.022, w * 0.15), P["hair"], seg=12, rings=6)
    if glow:
        # twin shine bands on the fringe (anime hair highlight)
        for s in (-1, 1):
            p = _surf(C, s * 0.30, root_zf - 0.085, 0.046)
            B.sphere("BangGlow_%d" % s, p, (hx * 0.26, 0.014, 0.020), P["hair_hi"], seg=16, rings=8,
                     rot=(0.32, 0.0, s * -0.30))


def side_locks(P, C, length=0.30, w=0.058, xf=0.985, spread=0.045, glow=True):
    """Two long locks framing the cheeks, falling from the temples to the chest."""
    hx, hy, hz, hz_c = C["hx"], C["hy"], C["hz"], C["hz_c"]
    for s in (-1, 1):
        x0 = s * hx * xf
        pts = [(x0 * 0.78, -hy * 0.20, hz_c + hz * 0.66),
               (x0 * 0.98, -hy * 0.36, hz_c + hz * 0.24),
               (x0 * 1.06 + s * spread * 0.4, -hy * 0.46, hz_c - hz * 0.40),
               (x0 * 1.04 + s * spread, -hy * 0.50, hz_c - hz * 0.60 - length)]
        hair_ribbon("SideLock_%d" % s, pts, [w * 0.72, w * 1.0, w * 0.84, w * 0.42], P["hair"], thickness=0.050, sub=5)
        B.sphere("SideLockTip_%d" % s, pts[-1], (w * 0.42, 0.028, w * 0.42), P["hair"], seg=12, rings=6)
        if glow:
            B.sphere("SideLockGem_%d" % s, (x0 * 1.10 + s * 0.004, -hy * 0.50, hz_c - hz * 0.50),
                     (0.020, 0.020, 0.020), P["glow"], seg=10, rings=5)


def back_hair_long(P, C, length=0.42, w=0.20, sway=0.02):
    """Long back hair sheet falling from the back of the head to the waist/hips."""
    hx, hy, hz, hz_c = C["hx"], C["hy"], C["hz"], C["hz_c"]
    back_y = hy * 0.72
    for s in (-1, 1):
        pts = [(s * 0.030, back_y + 0.015, hz_c + hz * 0.10),
               (s * (0.075 + 0.02), back_y + 0.060, hz_c - hz * 0.55),
               (s * (w + sway * s * 0.2), back_y + 0.095, hz_c - hz - length * 0.35),
               (s * (w + 0.045), back_y + 0.075, hz_c - hz - length)]
        hair_ribbon("BackHair_%d" % s, pts, [0.17, 0.24, 0.24, 0.11], P["hair"], thickness=0.060, sub=6)
        B.sphere("BackHairTip_%d" % s, pts[-1], (0.085, 0.040, 0.060), P["hair"], seg=14, rings=7)
    B.sphere("BackHairMid", (0.0, back_y + 0.075, hz_c - hz * 1.35), (hx * 0.86, 0.085, 0.20), P["hair"], seg=20, rings=10)


def twin_tail(P, C, *, x_out=0.30, drop=0.52, w=0.085, curve=0.10, mat=None, tip_mat=None,
              tie_mat=None, tie_glow=True, up=0.16):
    """Two bouncy twin tails tied high on the sides; with glowing hair ties."""
    hx, hy, hz, hz_c = C["hx"], C["hy"], C["hz"], C["hz_c"]
    m = mat or P["hair"]
    tm = tip_mat or P["hair_hi"]
    for s in (-1, 1):
        base = (s * (hx + 0.045), 0.045, hz_c + hz * 0.58)
        pts = [base,
               (s * (hx + 0.045 + x_out * 0.62), 0.075, hz_c + hz * 0.58 + up),
               (s * (hx + 0.045 + x_out), 0.105, hz_c + hz * 0.32),
               (s * (hx + 0.045 + x_out + curve * 0.35), 0.120, hz_c - drop * 0.30),
               (s * (hx + 0.045 + x_out - curve * 0.20), 0.100, hz_c - drop * 0.68),
               (s * (hx + 0.045 + x_out - curve * 0.85), 0.070, hz_c - drop)]
        hair_ribbon("TwinTail_%d" % s, pts, [w * 0.55, w * 0.95, w * 1.18, w * 1.12, w * 0.85, w * 0.36], m,
                    thickness=0.085, sub=6)
        B.sphere("TwinTailTip_%d" % s, pts[-1], (w * 0.38, 0.045, w * 0.38), tm, seg=14, rings=7)
        # hair tie: glowing ring + gem
        B.torus("HairTie_%d" % s, (base[0] + s * 0.012, base[1], base[2] + 0.020), w * 0.62, 0.022,
                tie_mat or P["glow"], rot=(0.25, s * 0.62, 0.0), maj_seg=18, min_seg=7)
        if tie_glow:
            B.sphere("HairTieGem_%d" % s, (base[0] + s * 0.055, base[1] - 0.025, base[2] + 0.030),
                     (0.030, 0.030, 0.030), P["spark"], seg=12, rings=6)


def ahoge(P, C, mat=None, h=0.20, lean=0.10):
    """Upward hair antenna (ahoge) that reads as a lively anime accent."""
    m = mat or P["hair"]
    hx, hy, hz, hz_c = C["hx"], C["hy"], C["hz"], C["hz_c"]
    top = (0.0, 0.0, hz_c + hz + 0.030)
    pts = [top, (0.012, 0.0, top[2] + h * 0.42), (lean * 0.45, 0.0, top[2] + h * 0.80), (lean, 0.01, top[2] + h)]
    hair_ribbon("Ahoge", pts, [0.062, 0.050, 0.032, 0.010], m, thickness=0.036, sub=5)


def headset(P, C, *, cup_r=0.085, band=True, glow_ring=True, band_mat=None, big=False):
    """Headphones: band over the head + ear cups on both sides with glowing rings."""
    hx, hy, hz, hz_c = C["hx"], C["hy"], C["hz"], C["hz_c"]
    r_band = hx + 0.030
    if band:
        n = 10
        pts = []
        for i in range(n + 1):
            a = math.pi * (0.06 + 0.88 * i / n)
            pts.append((math.cos(a) * r_band, 0.020, hz_c + 0.015 + math.sin(a) * (hz + 0.026)))
        for i in range(n):
            B.capsule("Band_%d" % i, pts[i], pts[i + 1], 0.026 if not big else 0.032, band_mat or P["dark"], seg=10, rings=5)
    cr = cup_r * (1.18 if big else 1.0)
    for s in (-1, 1):
        cx = s * (hx + 0.040)
        cz = hz_c - 0.012
        B.cyl("EarCup", (cx, 0.020, cz), cr, 0.070, P["dark"] if not big else P["white"],
              rot=(0.0, math.pi / 2, 0.0), verts=22, bevel=0.018, seg=2)
        B.cyl("EarCupFace", (cx + s * 0.040, 0.020, cz), cr * 0.72, 0.024, P["main"],
              rot=(0.0, math.pi / 2, 0.0), verts=20, bevel=0.008, seg=2)
        if glow_ring:
            B.torus("EarCupRing", (cx + s * 0.054, 0.020, cz), cr * 0.50, 0.013, P["glow"],
                    rot=(0.0, math.pi / 2, 0.0), maj_seg=20, min_seg=6)
            B.sphere("EarCupDot", (cx + s * 0.060, 0.016, cz), (0.016, 0.030, 0.030), P["spark"], seg=12, rings=6)
        # tiny mic boom on the left cup (viewer's right = +X side)
        if s == 1 and big:
            B.capsule("MicBoom", (cx + 0.010, -0.050, cz - 0.045), (cx - 0.055, -hy * 0.92, cz - 0.095), 0.011, P["dark"], seg=8, rings=4)
            B.sphere("MicTip", (cx - 0.060, -hy * 0.95, cz - 0.098), (0.020, 0.020, 0.020), P["glow"], seg=10, rings=5)


def star_halo(P, C, radius=0.165, z_off=0.265, tilt=0.22, thick=0.018, mat=None, count=3):
    """A floating tilted neon ring above the head with little stars on it."""
    m = mat or P["glow"]
    hx, hy, hz, hz_c = C["hx"], C["hy"], C["hz"], C["hz_c"]
    cz = hz_c + hz + z_off
    B.torus("HaloRing", (0.0, 0.03, cz), radius, thick, m, rot=(tilt, 0.0, 0.0), maj_seg=30, min_seg=8)
    for k in range(count):
        a = math.pi * 2.0 * k / count + 0.4
        px = math.cos(a) * radius
        py = 0.03 + math.sin(a) * radius * math.cos(tilt)
        pz = cz - math.sin(a) * radius * math.sin(tilt)
        B.sphere("HaloStar_%d" % k, (px, py, pz), (0.030, 0.030, 0.030), P["spark"], seg=12, rings=6)


# ------------------------------------------------------------------ heroes

def build_nova():
    # 诺瓦 NOVA — 万能助手: orange long hair + cyan hair ornament / holographic headset / star halo
    P = palette("Nova", hair=(0.96, 0.36, 0.06), hair_hi=(1.00, 0.62, 0.22), eye=(0.10, 0.78, 0.98),
                eye_hi=(0.70, 0.95, 1.0), main=(0.05, 0.55, 0.72), accent=(0.10, 0.85, 1.00),
                accent_glow=(0.10, 0.88, 1.00), skirt=(0.04, 0.42, 0.62))
    C = girl_core(P, head=(0.245, 0.215, 0.215), head_z=1.005, skirt_r=0.250, sock_mat=P["white"],
                  bow_mat=P["accent"], chest_icon="star", sleeve_scale=0.95, sock_h=0.205)
    hair_cap(P, C)
    back_hair_long(P, C, length=0.44, w=0.185)
    hair_bangs(P, C, count=5, tip_zf=0.36, width=0.105)
    side_locks(P, C, length=0.34, w=0.058)
    ahoge(P, C, h=0.19, lean=0.16)
    # cyan hair ornament: a headband arc + side star clips
    hx, hy, hz, hz_c = C["hx"], C["hy"], C["hz"], C["hz_c"]
    for i in range(9):
        a = math.radians(24.0 + 132.0 * i / 8.0)
        px = math.cos(a) * (hx + 0.034)
        pz = hz_c + 0.035 + math.sin(a) * (hz + 0.036)
        B.sphere("Band_%d" % i, (px, -0.005 + 0.02 * math.sin(a), pz), (0.040, 0.040, 0.040), P["accent"], seg=12, rings=6)
    for s in (-1, 1):
        B.prism_xz("ClipStar", star_pts(s * (hx + 0.050), hz_c + hz * 0.52, 0.058, 0.026, 5),
                   -0.030, 0.030, P["spark"], bevel=0.006)
    headset(P, C, cup_r=0.082, big=True)
    star_halo(P, C, radius=0.170, z_off=0.240, tilt=0.20, thick=0.018)
    return C


def build_mira():
    # 米拉 MIRA — 猫系语料官: mint twin tails + cat-ear headphones, big eyes, short skirt
    P = palette("Mira", hair=(0.02, 0.58, 0.48), hair_hi=(0.16, 0.92, 0.76), eye=(0.03, 0.72, 0.52),
                eye_hi=(0.70, 1.0, 0.92), main=(0.04, 0.50, 0.46), accent=(0.10, 0.92, 0.78),
                accent_glow=(0.12, 1.00, 0.84), skirt=(0.80, 0.96, 0.92))
    C = girl_core(P, head=(0.250, 0.220, 0.218), head_z=1.000, skirt_r=0.275, skirt_bot=0.190,
                  eye_scale=1.16, mouth_mode="cat", sock_h=0.175, sock_mat=P["white"], bow_mat=P["accent"],
                  chest_icon="gem", sleeve_scale=0.95, hand_size=0.96)
    hair_cap(P, C)
    twin_tail(P, C, x_out=0.315, drop=0.56, w=0.088, curve=0.13, up=0.17, tip_mat=P["hair_hi"])
    hair_bangs(P, C, count=5, tip_zf=0.40, width=0.108)
    side_locks(P, C, length=0.28, w=0.056)
    headset(P, C, cup_r=0.088, big=True)
    # cat ears on the headband
    hx, hy, hz, hz_c = C["hx"], C["hy"], C["hz"], C["hz_c"]
    top_z = hz_c + hz + 0.030
    for s in (-1, 1):
        bx = s * 0.150
        outer = [(bx - 0.085, top_z - 0.010), (bx + 0.085, top_z - 0.010), (bx + s * 0.030, top_z + 0.190)]
        B.prism_xz("CatEar", outer, -0.045, 0.050, P["main"], bevel=0.018)
        inner = [(bx - 0.040, top_z + 0.022), (bx + 0.040, top_z + 0.022), (bx + s * 0.016, top_z + 0.128)]
        B.prism_xz("CatEarInner", inner, -0.058, -0.030, P["glow"], bevel=0.006)
        B.sphere("CatEarTip", (bx + s * 0.028, 0.002, top_z + 0.180), (0.030, 0.036, 0.030), P["hair_hi"], seg=12, rings=6)
    # little cat tail peeking out behind the skirt
    B.ribbon("CatTail", [(0.05, 0.170, 0.36), (0.15, 0.300, 0.40), (0.26, 0.360, 0.54), (0.315, 0.320, 0.70),
                         (0.26, 0.250, 0.80)], [0.070, 0.082, 0.076, 0.058, 0.030], P["main"], thickness=0.036, sub=5)
    B.sphere("CatTailTip", (0.26, 0.250, 0.80), (0.040, 0.040, 0.040), P["glow"], seg=12, rings=6)
    return C


def build_blaze():
    # 布雷兹 BLAZE — 烈焰声优: red-orange short hair + flame crown spikes + flame ahoge, energetic grin
    P = palette("Blaze", hair=(0.95, 0.20, 0.05), hair_hi=(1.00, 0.56, 0.10), eye=(1.00, 0.38, 0.06),
                eye_hi=(1.0, 0.86, 0.55), main=(0.72, 0.10, 0.04), accent=(1.00, 0.50, 0.08),
                accent_glow=(1.00, 0.52, 0.08), skirt=(0.16, 0.12, 0.15), dark=(0.09, 0.07, 0.08),
                glow_strength=3.0)
    P["sock"] = P["accent"]
    C = girl_core(P, head=(0.248, 0.216, 0.216), head_z=1.000, skirt_r=0.265, skirt_bot=0.200,
                  eye_scale=1.08, mouth_mode="grin", smile_w=1.15, sock_mat=P["accent"], sock_h=0.20,
                  bow_mat=P["accent"], chest_icon="heart", chest_icon_mat=P["glow"], sleeve_scale=0.92)
    hair_cap(P, C)
    hair_bangs(P, C, count=5, tip_zf=0.44, width=0.112)
    side_locks(P, C, length=0.20, w=0.056, spread=0.055)
    ahoge(P, C, h=0.24, lean=0.10)
    # flame crown: 5 flame-shaped spikes rising from the hairline + 2 side tufts
    hx, hy, hz, hz_c = C["hx"], C["hy"], C["hz"], C["hz_c"]
    top_z = hz_c + hz
    for i, (xf, h, lean) in enumerate([(-0.62, 0.15, -0.055), (-0.30, 0.22, -0.030), (0.0, 0.27, 0.0),
                                       (0.30, 0.22, 0.030), (0.62, 0.15, 0.055)]):
        pts = [(hx * xf * 0.92, -0.010, top_z + 0.018),
               (hx * xf * 0.98 + lean * 0.4, -0.008, top_z + h * 0.42),
               (hx * xf * 0.90 + lean, 0.0, top_z + h * 0.80),
               (hx * xf * 0.86 + lean * 1.5, 0.010, top_z + h)]
        hair_ribbon("Flame_%d" % i, pts, [0.090, 0.074, 0.048, 0.012], P["hair"], thickness=0.064, sub=5)
        B.sphere("FlameCore_%d" % i, (hx * xf * 0.95 + lean * 0.6, -0.030, top_z + h * 0.48),
                 (0.030, 0.020, 0.042), P["glow"], seg=12, rings=6)
    for s in (-1, 1):
        # flame tufts on the temples
        pts = [(s * (hx + 0.020), -hy * 0.25, hz_c + 0.070), (s * (hx + 0.105), -hy * 0.22, hz_c + 0.150),
               (s * (hx + 0.150), -hy * 0.16, hz_c + 0.240)]
        hair_ribbon("TempleFlame_%d" % s, pts, [0.085, 0.062, 0.014], P["accent"], thickness=0.048, sub=5)
        # glowing hairpin
        B.sphere("Hairpin", (s * (hx * 0.80), -hy * 0.62, hz_c + hz * 0.64), (0.030, 0.022, 0.030), P["glow"], seg=12, rings=6)
    # short back hair
    B.sphere("ShortBack", (0.0, hy * 0.52, hz_c - hz * 0.36), (hx * 0.94, hy * 0.60, hz * 0.66), P["hair"], seg=24, rings=12)
    return C


def build_luna():
    # 露娜 LUNA — 星月绘师: purple long hair + crescent forehead ornament + star cape, quiet
    P = palette("Luna", hair=(0.44, 0.24, 0.86), hair_hi=(0.78, 0.62, 1.00), eye=(0.62, 0.40, 1.00),
                eye_hi=(0.92, 0.86, 1.0), main=(0.34, 0.20, 0.62), accent=(1.00, 0.86, 0.42),
                accent_glow=(1.00, 0.86, 0.42), skirt=(0.86, 0.84, 0.96), dark=(0.12, 0.10, 0.24),
                glow_strength=2.8)
    C = girl_core(P, head=(0.245, 0.215, 0.215), head_z=1.005, skirt_r=0.300, skirt_bot=0.165,
                  eye_scale=1.06, mouth_mode="small", sock_mat=P["white"], sock_h=0.26, bow_mat=P["accent"],
                  chest_icon="star", chest_icon_mat=P["glow"], sleeve_scale=1.0)
    hair_cap(P, C)
    back_hair_long(P, C, length=0.56, w=0.205)
    hair_bangs(P, C, count=5, tip_zf=0.37, width=0.106)
    side_locks(P, C, length=0.40, w=0.060)
    # crescent moon forehead ornament
    hx, hy, hz, hz_c = C["hx"], C["hy"], C["hz"], C["hz_c"]
    B.prism_xz("MoonOrn", crescent_pts(0.0, hz_c + hz * 0.60, 0.062, 0.052, 0.026, n=9), -hy * 0.92 - 0.030,
               -hy * 0.92 + 0.020, P["accent_glow"], bevel=0.006)
    B.sphere("MoonGem", (0.0, -hy * 0.94, hz_c + hz * 0.60), (0.020, 0.020, 0.020), P["glow"], seg=10, rings=5)
    # thin hair circlet with a hanging jewel
    for s in (-1, 1):
        B.sphere("Circlet", (s * hx * 0.42, -hy * 0.86, hz_c + hz * 0.74), (0.022, 0.020, 0.022), P["metal"], seg=10, rings=5)
        B.sphere("CircletStar", (s * hx * 0.86, -hy * 0.50, hz_c + hz * 0.66), (0.030, 0.026, 0.030), P["accent_glow"], seg=10, rings=5)
    # star cape: a wide draped cloth behind the back, pinned at the shoulders
    tt = C["torso_top"]
    cape_pts = [(-0.22, 0.115, tt + 0.010), (0.0, 0.165, tt - 0.050), (0.22, 0.115, tt + 0.010)]
    for s in (-1, 1):
        # two draped cloth panels from the shoulders down to the calves
        pts = [(s * 0.200, 0.125, tt + 0.005), (s * 0.255, 0.185, tt - 0.200), (s * 0.310, 0.225, 0.52),
               (s * 0.365, 0.235, 0.30), (s * 0.390, 0.215, 0.175)]
        hair_ribbon("CapePanel_%d" % s, pts, [0.150, 0.210, 0.250, 0.270, 0.200], P["dark"], thickness=0.035, sub=5)
        B.torus("CapeClasp", (s * 0.185, -C["torso_d"] * 0.70, tt - 0.045), 0.036, 0.013, P["accent_glow"],
                rot=(math.pi / 2, 0.0, 0.0), maj_seg=16, min_seg=6)
    # stars scattered on the cape
    for i, (sx, sz) in enumerate([(-0.285, 0.50), (0.300, 0.44), (-0.345, 0.30), (0.365, 0.255), (0.0, 0.57)]):
        B.prism_xz("CapeStar_%d" % i, star_pts(sx, sz, 0.042, 0.019, 5), 0.228, 0.262, P["accent_glow"], bevel=0.006)
    # hair ornament: small stars on the twin sidelocks
    for s in (-1, 1):
        B.prism_xz("HairStar_%d" % s, star_pts(s * (hx * 1.02 + 0.03), hz_c - hz * 0.66, 0.046, 0.020, 5),
                   -hy * 0.52 - 0.040, -hy * 0.52 - 0.010, P["accent_glow"], bevel=0.005)
    return C


def build_volt():
    # 伏特 VOLT — 算力闪电: gold twin tails + lightning ornaments + battery backpack, lively
    P = palette("Volt", hair=(1.00, 0.78, 0.10), hair_hi=(1.00, 0.94, 0.55), eye=(1.00, 0.80, 0.12),
                eye_hi=(1.0, 0.98, 0.75), main=(0.10, 0.45, 0.92), accent=(1.00, 0.86, 0.14),
                accent_glow=(1.00, 0.86, 0.14), skirt=(0.10, 0.36, 0.78), dark=(0.06, 0.09, 0.20),
                glow_strength=2.8)
    P["sock"] = P["white"]
    C = girl_core(P, head=(0.246, 0.216, 0.214), head_z=1.000, skirt_r=0.260, skirt_bot=0.205,
                  eye_scale=1.10, mouth_mode="smile", smile_w=1.05, sock_mat=P["white"], sock_h=0.20,
                  bow_mat=P["accent"], chest_icon="bolt", chest_icon_mat=P["glow"], sleeve_scale=0.92)
    hair_cap(P, C)
    twin_tail(P, C, x_out=0.300, drop=0.50, w=0.090, curve=0.10, up=0.15, tip_mat=P["hair_hi"],
              tie_mat=P["glow"])
    hair_bangs(P, C, count=5, tip_zf=0.41, width=0.108)
    side_locks(P, C, length=0.24, w=0.054, glow=False)
    ahoge(P, C, h=0.22, lean=0.12)
    # lightning bolt hair ornaments on both sides + one on the bangs
    hx, hy, hz, hz_c = C["hx"], C["hy"], C["hz"], C["hz_c"]
    for s in (-1, 1):
        B.prism_xz("BoltOrn_%d" % s, bolt_pts(s * (hx + 0.020), hz_c + hz * 0.70, 0.082),
                   -hy * 0.40 - 0.045, -hy * 0.40 - 0.010, P["accent_glow"], bevel=0.008)
        B.sphere("BoltGem_%d" % s, (s * (hx + 0.020), -hy * 0.40 - 0.050, hz_c + hz * 0.70), (0.020, 0.018, 0.020),
                 P["spark"], seg=10, rings=5)
    # battery backpack: rounded box + terminal cap + 3 glowing charge bars
    tt, td = C["torso_top"], C["torso_d"]
    by = td + 0.105
    B.box("BatteryPack", (0.0, by, tt - 0.200), (0.230, 0.130, 0.330), P["white"], bevel=0.045, seg=3, sharp=None, weighted=False)
    B.box("BatteryTop", (0.0, by, tt - 0.028), (0.110, 0.090, 0.040), P["dark"], bevel=0.014, seg=2, sharp=None, weighted=False)
    B.box("BatteryBand", (0.0, by + 0.010, tt - 0.200), (0.246, 0.130, 0.050), P["main"], bevel=0.014, seg=2, sharp=None, weighted=False)
    for k in range(3):
        B.box("Charge_%d" % k, (0.0, by + 0.072, tt - 0.120 - k * 0.080), (0.140, 0.020, 0.052), P["glow"],
              bevel=0.008, seg=2, sharp=None, weighted=False)
    B.sphere("BatteryLight", (0.0, by + 0.060, tt - 0.015), (0.034, 0.030, 0.034), P["spark"], seg=12, rings=6)
    # shoulder straps
    for s in (-1, 1):
        B.capsule("Strap", (s * 0.105, -td * 0.60, tt + 0.035), (s * 0.105, by - 0.030, tt + 0.040), 0.022, P["main"], seg=10, rings=5)
        B.capsule("StrapBack", (s * 0.105, by - 0.030, tt + 0.040), (s * 0.105, by + 0.010, tt - 0.070), 0.022, P["main"], seg=10, rings=5)
    return C


def build_echo():
    # 艾可 ECHO — 声波歌姬: green short hair + side ponytail + big headphones + music notes, cool
    P = palette("Echo", hair=(0.10, 0.72, 0.40), hair_hi=(0.44, 1.00, 0.70), eye=(0.16, 0.92, 0.56),
                eye_hi=(0.80, 1.0, 0.90), main=(0.06, 0.42, 0.32), accent=(0.18, 0.96, 0.56),
                accent_glow=(0.20, 1.00, 0.60), skirt=(0.86, 0.94, 0.92), dark=(0.05, 0.08, 0.10),
                glow_strength=3.0)
    C = girl_core(P, head=(0.246, 0.216, 0.214), head_z=1.000, skirt_r=0.250, skirt_bot=0.215,
                  eye_scale=1.04, mouth_mode="cool", smile_w=1.0, sock_mat=P["white"], sock_h=0.22,
                  bow_mat=P["accent"], chest_icon="note", chest_icon_mat=P["glow"], sleeve_scale=0.94)
    hair_cap(P, C)
    hair_bangs(P, C, count=5, tip_zf=0.41, width=0.108)
    side_locks(P, C, length=0.17, w=0.056, spread=0.040)
    # short back hair with a flipped end
    hx, hy, hz, hz_c = C["hx"], C["hy"], C["hz"], C["hz_c"]
    B.sphere("ShortBack", (0.0, hy * 0.56, hz_c - hz * 0.34), (hx * 0.98, hy * 0.62, hz * 0.70), P["hair"], seg=24, rings=12)
    # side ponytail on the viewer's right (+X), falling over the shoulder
    pts = [(hx + 0.030, 0.060, hz_c + hz * 0.36), (hx + 0.150, 0.075, hz_c + hz * 0.30),
           (hx + 0.225, 0.090, hz_c - 0.050), (hx + 0.205, 0.085, hz_c - 0.300),
           (hx + 0.150, 0.060, hz_c - 0.520)]
    hair_ribbon("SideTail", pts, [0.060, 0.110, 0.128, 0.105, 0.036], P["hair"], thickness=0.080, sub=6)
    B.sphere("SideTailTip", pts[-1], (0.042, 0.042, 0.050), P["hair_hi"], seg=14, rings=7)
    B.torus("SideTie", (hx + 0.050, 0.060, hz_c + hz * 0.36), 0.066, 0.024, P["glow"], rot=(0.0, 0.70, 0.0), maj_seg=18, min_seg=7)
    headset(P, C, cup_r=0.104, big=True)
    # music-note ornaments floating beside the head
    for i, (nx, ny, nz, sc) in enumerate([(-(hx + 0.175), -0.020, hz_c + 0.175, 0.070), (hx + 0.235, -0.040, hz_c + 0.300, 0.058)]):
        B.sphere("NoteHead_%d" % i, (nx - 0.022 * sc / 0.06, ny, nz - 0.020 * sc / 0.06), (0.036 * sc / 0.06, 0.022, 0.028 * sc / 0.06),
                 P["glow"], seg=12, rings=6, rot=(0.0, 0.0, 0.35))
        B.box("NoteStem_%d" % i, (nx + 0.022 * sc / 0.06, ny, nz + 0.032 * sc / 0.06), (0.014, 0.018, 0.100 * sc / 0.06), P["glow"],
              bevel=0.005, seg=2, sharp=None, weighted=False)
        B.box("NoteFlag_%d" % i, (nx + 0.060 * sc / 0.06, ny, nz + 0.070 * sc / 0.06), (0.066 * sc / 0.06, 0.018, 0.022), P["glow"],
              rot=(0.0, 0.55, 0.0), bevel=0.006, seg=2, sharp=None, weighted=False)
    # small glowing "sound wave" arcs on the headband
    for i in range(5):
        a = math.radians(62.0 + 56.0 * i / 4.0)
        px = math.cos(a) * (hx + 0.062)
        pz = hz_c + 0.015 + math.sin(a) * (hz + 0.070)
        B.sphere("WaveDot_%d" % i, (px, 0.015, pz), (0.030, 0.030, 0.030), P["spark"], seg=10, rings=5)
    return C


HEROES = [
    ("nova", "Nova", 1.60, build_nova),
    ("mira", "Mira", 1.52, build_mira),
    ("blaze", "Blaze", 1.56, build_blaze),
    ("luna", "Luna", 1.58, build_luna),
    ("volt", "Volt", 1.54, build_volt),
    ("echo", "Echo", 1.56, build_echo),
]


# ------------------------------------------------------------------ finalize & verify

def bbox_world(obj):
    mw = obj.matrix_world
    xs, ys, zs = [], [], []
    for v in obj.data.vertices:
        w = mw @ v.co
        xs.append(w.x); ys.append(w.y); zs.append(w.z)
    return (min(xs), min(ys), min(zs)), (max(xs), max(ys), max(zs))


def finalize_hero(name, target_h):
    obj = B.finalize_asset(name)
    B.select_only(obj)
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
    mn, mx = bbox_world(obj)
    h = mx[2] - mn[2]
    sc = target_h / h
    obj.scale = (sc, sc, sc)
    bpy.ops.object.transform_apply(location=False, rotation=False, scale=True)
    mn, mx = bbox_world(obj)
    obj.location.z -= mn[2]
    # center x/y on the body (the origin should sit at the body's center-bottom, not on a tail)
    obj.location.x -= (mn[0] + mx[0]) * 0.5
    bpy.ops.object.transform_apply(location=True, rotation=False, scale=False)
    bpy.context.view_layer.update()
    return obj


def parse_glb(path):
    data = open(path, "rb").read()
    magic, version, length = struct.unpack_from("<4sII", data, 0)
    off = 12
    js = None
    while off < length:
        clen, ctype = struct.unpack_from("<II", data, off)
        chunk = data[off + 8: off + 8 + clen]
        if ctype == 0x4E4F534A:
            js = json.loads(chunk.decode("utf-8"))
        off += 8 + clen + ((4 - clen % 4) % 4)
    mats = js.get("materials", [])
    total_tris = 0
    prims = 0
    gmin = [1e9] * 3
    gmax = [-1e9] * 3
    for mesh in js.get("meshes", []):
        for p in mesh.get("primitives", []):
            prims += 1
            acc = js["accessors"][p["attributes"]["POSITION"]]
            pmin = acc.get("min"); pmax = acc.get("max")
            if pmin and pmax:
                for i in range(3):
                    gmin[i] = min(gmin[i], pmin[i]); gmax[i] = max(gmax[i], pmax[i])
            if "indices" in p:
                total_tris += js["accessors"][p["indices"]]["count"] // 3
    emis = []
    for m in mats:
        ef = m.get("emissiveFactor")
        es = m.get("extensions", {}).get("KHR_materials_emissive_strength", {}).get("emissiveStrength", 0)
        if ef and max(ef) > 0.01 and (es or 1.0) > 0.01:
            emis.append(m.get("name"))
    return {
        "magic": magic.decode("ascii", "replace"), "version": version,
        "declared_length": length, "actual_length": len(data),
        "mesh_count": len(js.get("meshes", [])), "primitive_count": prims,
        "materials_count": len(mats),
        "emissive_materials": emis,
        "total_triangles": total_tris,
        "gltf_bbox_min": [round(x, 4) for x in gmin],
        "gltf_bbox_max": [round(x, 4) for x in gmax],
        "gltf_bbox_size_xyz": [round(gmax[i] - gmin[i], 4) for i in range(3)],
    }


def main():
    os.makedirs(OUT_DIR, exist_ok=True)
    report = []
    for hid, name, target_h, fn in HEROES:
        if ONLY is not None and hid not in ONLY:
            continue
        print("=== BUILD %s (%s) ===" % (hid, name), flush=True)
        try:
            B.cleanup_all()
            fn()
            obj = finalize_hero(name, target_h)
            st = B.stats_of(obj)
            glb_path = os.path.join(OUT_DIR, "%s.glb" % hid).replace("\\", "/")
            # report path: relative to the working directory (or bare file name for absolute output dirs)
            rel_path = os.path.basename(glb_path) if os.path.isabs(OUT_DIR) else os.path.relpath(glb_path).replace("\\", "/")
            B.select_only(obj)
            bpy.ops.export_scene.gltf(filepath=glb_path, export_format="GLB", use_selection=True,
                                      export_apply=True, export_yup=True, export_materials="EXPORT")
            glb = parse_glb(glb_path)
            h = glb["gltf_bbox_size_xyz"][1]
            entry = {
                "id": hid, "name": name, "file": "%s.glb" % hid, "path": rel_path,
                "size_bytes": os.path.getsize(glb_path),
                "blender": {"vertices": st["vertices"], "tris": st["tris"],
                            "materials": [m["name"] for m in st["materials"]],
                            "emissive_materials": [m["name"] for m in st["materials"] if m.get("is_emissive")],
                            "bbox_min": st["bbox_blender_xyz"]["min"],
                            "bbox_max": st["bbox_blender_xyz"]["max"],
                            "bbox_size": st["bbox_blender_xyz"]["size"]},
                "glb": glb,
                "checks": {
                    "exists": os.path.exists(glb_path),
                    "magic_ok": glb["magic"] == "glTF" and glb["version"] == 2 and glb["actual_length"] == glb["declared_length"],
                    "height_ok": 1.45 <= h <= 1.75,
                    "feet_y0": abs(glb["gltf_bbox_min"][1]) <= 0.008,
                    "tris_ok": 8000 <= glb["total_triangles"] <= 90000,
                    "emissive_present": len(glb["emissive_materials"]) >= 2,
                    "front_plus_z": glb["gltf_bbox_max"][2] > 0.18,
                },
            }
            report.append(entry)
            print("HERO_RESULT " + json.dumps({
                "id": hid, "size": entry["size_bytes"], "tris": glb["total_triangles"],
                "height": h, "min_y": glb["gltf_bbox_min"][1],
                "materials": glb["materials_count"], "emissive": glb["emissive_materials"],
                "checks": entry["checks"]}, ensure_ascii=False), flush=True)
        except Exception as e:
            print("HERO_FAIL %s: %s" % (hid, repr(e)), flush=True)
            traceback.print_exc()
            report.append({"id": hid, "name": name, "error": repr(e), "trace": traceback.format_exc()})
    rp = os.path.join(OUT_DIR, "roster_report.json")
    with open(rp, "w", encoding="utf-8") as f:
        json.dump(report, f, ensure_ascii=False, indent=2)
    print("ROSTER_DONE count=%d report=%s" % (len(report), rp), flush=True)


main()
