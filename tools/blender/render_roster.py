# Render roster portraits (256x256 RGBA) and a lineup contact sheet with Blender Cycles CPU.
# Usage:
#   blender --background --factory-startup --python render_roster.py -- portraits <heroes_dir> <out_dir> [ids...]
#   blender --background --factory-startup --python render_roster.py -- lineup <heroes_dir> <out_file>
#   blender --background --factory-startup --python render_roster.py -- closeup <heroes_dir> <out_file> <id>
import sys, os, math, time
import bpy
from mathutils import Vector

ARGV = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
MODE = ARGV[0] if len(ARGV) > 0 else "portraits"
HEROES_DIR = ARGV[1] if len(ARGV) > 1 else "."
OUT = ARGV[2] if len(ARGV) > 2 else "."
IDS = ARGV[3:] if len(ARGV) > 3 else []

THEME = {
    "nova":  ((0.10, 0.68, 1.00), (1.00, 0.42, 0.06)),
    "mira":  ((0.10, 1.00, 0.85), (0.30, 0.90, 0.78)),
    "blaze": ((1.00, 0.20, 0.05), (1.00, 0.50, 0.08)),
    "luna":  ((0.66, 0.36, 1.00), (1.00, 0.86, 0.42)),
    "volt":  ((0.20, 0.56, 1.00), (1.00, 0.86, 0.14)),
    "echo":  ((0.16, 1.00, 0.52), (0.50, 1.00, 0.78)),
}
ORDER = ["nova", "mira", "blaze", "luna", "volt", "echo"]


def glb_path(hid):
    return os.path.join(HEROES_DIR, hid + ".glb").replace("\\", "/")


def reset_scene():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    scene = bpy.context.scene
    scene.render.engine = "CYCLES"
    scene.cycles.device = "CPU"
    scene.cycles.use_denoising = True
    try:
        scene.cycles.denoiser = "OPENIMAGEDENOISE"
    except Exception:
        pass
    scene.render.image_settings.file_format = "PNG"
    scene.render.resolution_percentage = 100
    scene.view_settings.view_transform = "AgX"
    try:
        scene.view_settings.look = "AgX - Medium High Contrast"
    except Exception:
        pass
    world = bpy.data.worlds.new("W")
    scene.world = world
    world.use_nodes = True
    bg = world.node_tree.nodes.get("Background")
    bg.inputs["Color"].default_value = (0.015, 0.018, 0.045, 1.0)
    bg.inputs["Strength"].default_value = 0.5
    return scene


def import_hero(hid, offset=(0, 0, 0)):
    bpy.ops.import_scene.gltf(filepath=glb_path(hid))
    objs = [o for o in bpy.context.selected_objects if o.type == "MESH"]
    root = bpy.data.objects.new("Root_" + hid, None)
    bpy.context.collection.objects.link(root)
    for o in objs:
        o.parent = root
    root.location = Vector(offset)
    bpy.context.view_layer.update()
    return root, objs


def add_area(name, pos, aim, energy, size_m, color):
    bpy.ops.object.light_add(type="AREA", location=pos)
    L = bpy.context.active_object
    L.name = name
    L.data.energy = energy
    L.data.size = size_m
    L.data.color = color
    L.rotation_euler = (Vector(aim) - Vector(pos)).to_track_quat("-Z", "Y").to_euler()
    return L


def _light_rig(hid, target, scale=1.0, back=True):
    main_col, accent_col = THEME.get(hid, ((0.5, 0.7, 1.0), (1.0, 0.5, 0.2)))
    add_area("Key", target + Vector((-1.6, -2.8, 1.7)) * scale, target, 150.0, 1.8, (1.0, 0.96, 0.90))
    add_area("Fill", target + Vector((2.2, -2.4, 0.8)) * scale, target, 70.0, 2.4, (0.66, 0.80, 1.0))
    add_area("Front", target + Vector((0.0, -3.4, 0.5)) * scale, target, 60.0, 2.6, (1.0, 0.96, 0.95))
    if back:
        add_area("RimL", target + Vector((-2.0, 2.2, 1.6)) * scale, target, 380.0, 1.6, main_col)
        add_area("RimR", target + Vector((2.1, 1.9, 1.3)) * scale, target, 320.0, 1.6, accent_col)


def render_portrait(hid):
    scene = reset_scene()
    root, objs = import_hero(hid)
    mn = Vector((1e9, 1e9, 1e9)); mx = Vector((-1e9, -1e9, -1e9))
    for o in objs:
        for c in o.bound_box:
            w = o.matrix_world @ Vector(c)
            for i in range(3):
                mn[i] = min(mn[i], w[i]); mx[i] = max(mx[i], w[i])
    height = mx.z - mn.z

    scene.render.resolution_x = 256
    scene.render.resolution_y = 256
    scene.cycles.samples = 28
    scene.render.film_transparent = True
    scene.render.image_settings.color_mode = "RGBA"

    # half-body/head-shoulders portrait: camera front 3/4, framed on head + upper body
    az = math.radians(18.0)
    el = math.radians(5.0)
    lens = 70.0
    sensor = 36.0
    fit_h = height * 0.74
    fov = 2.0 * math.atan((sensor * 0.5) / lens)
    dist = fit_h * 0.5 / math.tan(fov * 0.5)
    target = Vector((0.0, 0.0, height * 0.70))
    cam_dir = Vector((math.sin(az) * math.cos(el), -math.cos(az) * math.cos(el), math.sin(el)))
    bpy.ops.object.camera_add(location=target + cam_dir * dist)
    cam = bpy.context.active_object
    cam.data.lens = lens
    cam.data.sensor_width = sensor
    cam.rotation_euler = (target - cam.location).to_track_quat("-Z", "Y").to_euler()
    scene.camera = cam

    main_col, accent_col = THEME.get(hid, ((0.5, 0.7, 1.0), (1.0, 0.5, 0.2)))
    scene.view_settings.exposure = -0.15
    _light_rig(hid, target, scale=0.95)
    # glowing ring behind the character (halo disc)
    bpy.ops.mesh.primitive_torus_add(major_segments=48, minor_segments=12, major_radius=0.56, minor_radius=0.028,
                                     location=(0, 0.55, height * 0.70), rotation=(math.pi / 2 - 0.15, 0, 0))
    ring = bpy.context.active_object
    m = bpy.data.materials.new("RingGlow")
    m.use_nodes = True
    b = next(n for n in m.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
    b.inputs["Base Color"].default_value = (main_col[0] * 0.5, main_col[1] * 0.5, main_col[2] * 0.5, 1)
    ek = "Emission Color" if "Emission Color" in b.inputs else "Emission"
    b.inputs[ek].default_value = (main_col[0], main_col[1], main_col[2], 1)
    b.inputs["Emission Strength"].default_value = 5.0
    ring.data.materials.append(m)

    path = os.path.join(OUT, hid + ".png").replace("\\", "/")
    scene.render.filepath = path
    t0 = time.time()
    bpy.ops.render.render(write_still=True)
    print("PORTRAIT %s %s %.1fs" % (hid, path, time.time() - t0), flush=True)


def render_lineup():
    scene = reset_scene()
    ids = IDS if IDS else ORDER
    for i, hid in enumerate(ids):
        x = (i - (len(ids) - 1) * 0.5) * 1.02
        import_hero(hid, (x, 0.0, 0.0))
    bpy.context.view_layer.update()
    scene.render.resolution_x = 1600
    scene.render.resolution_y = 620
    scene.cycles.samples = 36
    scene.render.film_transparent = False

    bpy.ops.mesh.primitive_plane_add(size=80, location=(0, 0, 0))
    ground = bpy.context.active_object
    gm = bpy.data.materials.new("Ground")
    gm.use_nodes = True
    gb = next(n for n in gm.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
    gb.inputs["Base Color"].default_value = (0.020, 0.025, 0.055, 1)
    gb.inputs["Roughness"].default_value = 0.30
    gb.inputs["Metallic"].default_value = 0.30
    ground.data.materials.append(gm)

    target = Vector((0.0, 0.0, 0.80))
    az = math.radians(0.0)
    el = math.radians(7.0)
    lens = 50.0
    sensor = 36.0
    aspect = 1600.0 / 620.0
    half_w = 0.5 * len(ids) * 1.02 + 0.40
    half_fov_h = math.atan((sensor * 0.5) / lens)
    half_fov_v = math.atan(math.tan(half_fov_h) / aspect)
    dist = max(half_w / math.tan(half_fov_h), 1.0 / math.tan(half_fov_v))
    cam_dir = Vector((math.sin(az) * math.cos(el), -math.cos(az) * math.cos(el), math.sin(el)))
    bpy.ops.object.camera_add(location=target + cam_dir * dist)
    cam = bpy.context.active_object
    cam.data.lens = lens
    cam.data.sensor_width = sensor
    cam.rotation_euler = (target - cam.location).to_track_quat("-Z", "Y").to_euler()
    scene.camera = cam

    for i, hid in enumerate(ids):
        x = (i - (len(ids) - 1) * 0.5) * 1.02
        main_col, accent_col = THEME.get(hid, ((0.5, 0.7, 1.0), (1.0, 0.5, 0.2)))
        add_area("Rim_" + hid, (x - 0.6, 1.5, 1.5), (x, 0.0, 1.0), 80.0, 0.8, main_col)
        add_area("Rim2_" + hid, (x + 0.6, 1.5, 1.5), (x, 0.0, 1.0), 60.0, 0.8, accent_col)
    add_area("KeyL", (-4.5, -6.0, 5.0), (0, 0, 0.9), 900.0, 5.0, (1.0, 0.96, 0.92))
    add_area("KeyR", (4.5, -6.0, 5.0), (0, 0, 0.9), 800.0, 5.0, (0.90, 0.94, 1.0))
    add_area("TopFill", (0.0, -1.0, 5.5), (0, 0, 0.9), 380.0, 5.0, (0.85, 0.90, 1.0))

    path = OUT.replace("\\", "/")
    scene.render.filepath = path
    t0 = time.time()
    bpy.ops.render.render(write_still=True)
    print("LINEUP %s %.1fs" % (path, time.time() - t0), flush=True)


def render_closeup(hid):
    # Front close-up of the face for visual QA during modelling (not shipped in ui/portraits).
    scene = reset_scene()
    root, objs = import_hero(hid)
    scene.render.resolution_x = 640
    scene.render.resolution_y = 640
    scene.cycles.samples = 24
    scene.render.film_transparent = False
    bpy.ops.mesh.primitive_plane_add(size=40, location=(0, 0, 0))
    ground = bpy.context.active_object
    gm = bpy.data.materials.new("G")
    gm.use_nodes = True
    gb = next(n for n in gm.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
    gb.inputs["Base Color"].default_value = (0.03, 0.035, 0.07, 1)
    ground.data.materials.append(gm)
    target = Vector((0.0, 0.0, 1.18))
    lens = 70.0
    sensor = 36.0
    fit_h = 0.95
    fov = 2.0 * math.atan((sensor * 0.5) / lens)
    dist = fit_h * 0.5 / math.tan(fov * 0.5)
    az = math.radians(float(os.environ.get("WS_AZ", "0")))
    el = math.radians(4.0)
    cam_dir = Vector((math.sin(az) * math.cos(el), -math.cos(az) * math.cos(el), math.sin(el)))
    bpy.ops.object.camera_add(location=target + cam_dir * dist)
    cam = bpy.context.active_object
    cam.data.lens = lens
    cam.data.sensor_width = sensor
    cam.rotation_euler = (target - cam.location).to_track_quat("-Z", "Y").to_euler()
    scene.camera = cam
    _light_rig(hid, target, scale=0.8, back=True)
    path = OUT.replace("\\", "/")
    scene.render.filepath = path
    t0 = time.time()
    bpy.ops.render.render(write_still=True)
    print("CLOSEUP %s %s %.1fs" % (hid, path, time.time() - t0), flush=True)


if MODE == "portraits":
    os.makedirs(OUT, exist_ok=True)
    for hid in (IDS if IDS else ORDER):
        render_portrait(hid)
    print("PORTRAITS_DONE", flush=True)
elif MODE == "lineup":
    render_lineup()
    print("LINEUP_DONE", flush=True)
elif MODE == "closeup":
    render_closeup(IDS[0] if IDS else "mira")
    print("CLOSEUP_DONE", flush=True)
