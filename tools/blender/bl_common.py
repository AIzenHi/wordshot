# Shared Blender helper code. Loaded inside Blender by build_roster.py (import bl_common).
import bpy, bmesh, math, json, os
from mathutils import Vector, Matrix, Euler


def cleanup_all():
    if bpy.context.object and bpy.context.object.mode != 'OBJECT':
        try:
            bpy.ops.object.mode_set(mode='OBJECT')
        except Exception:
            pass
    for obj in list(bpy.data.objects):
        bpy.data.objects.remove(obj, do_unlink=True)
    for coll in (bpy.data.meshes, bpy.data.curves, bpy.data.materials, bpy.data.lights,
                 bpy.data.cameras, bpy.data.images, bpy.data.node_groups):
        for block in list(coll):
            if block.users == 0:
                try:
                    coll.remove(block)
                except Exception:
                    pass


def select_only(obj):
    bpy.ops.object.select_all(action='DESELECT')
    obj.select_set(True)
    bpy.context.view_layer.objects.active = obj


def apply_all_mods(obj):
    select_only(obj)
    for m in list(obj.modifiers):
        try:
            bpy.ops.object.modifier_apply(modifier=m.name)
        except Exception as e:
            print('MOD_APPLY_FAIL', obj.name, m.name, repr(e))
    obj.select_set(False)


def make_mat(name, color, metallic=0.0, roughness=0.4, emission=None, emission_strength=0.0, alpha=1.0, coat=0.0):
    mat = bpy.data.materials.get(name)
    if mat is None:
        mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    bsdf = next((n for n in mat.node_tree.nodes if n.type == 'BSDF_PRINCIPLED'), None)
    bsdf.inputs['Base Color'].default_value = (color[0], color[1], color[2], 1.0)
    bsdf.inputs['Metallic'].default_value = metallic
    bsdf.inputs['Roughness'].default_value = roughness
    if coat > 0 and 'Coat Weight' in bsdf.inputs:
        bsdf.inputs['Coat Weight'].default_value = coat
    if emission is not None:
        ekey = 'Emission Color' if 'Emission Color' in bsdf.inputs else 'Emission'
        bsdf.inputs[ekey].default_value = (emission[0], emission[1], emission[2], 1.0)
        bsdf.inputs['Emission Strength'].default_value = emission_strength
    if alpha < 1.0:
        bsdf.inputs['Alpha'].default_value = alpha
        try:
            mat.blend_method = 'BLEND'
        except Exception:
            pass
    return mat


def shade_smooth_all(o):
    for p in o.data.polygons:
        p.use_smooth = True


def auto_sharp(o, angle=40.0):
    try:
        o.data.set_sharp_from_angle(angle=math.radians(angle))
    except Exception as e:
        print('AUTO_SHARP_FAIL', o.name, repr(e))


def set_mat(o, mat):
    o.data.materials.clear()
    o.data.materials.append(mat)


def add_weighted_normals(o):
    m = o.modifiers.new('WeightedNormal', 'WEIGHTED_NORMAL')
    m.keep_sharp = True
    m.weight = 50
    apply_all_mods(o)


def box(name, loc, size, mat, rot=(0, 0, 0), bevel=0.02, seg=3, subsurf=0, sharp=42.0, weighted=True):
    bpy.ops.mesh.primitive_cube_add(size=1.0, location=loc)
    o = bpy.context.active_object
    o.name = name
    o.scale = size
    bpy.ops.object.transform_apply(location=False, rotation=False, scale=True)
    if rot != (0, 0, 0):
        o.rotation_euler = rot
        bpy.ops.object.transform_apply(location=False, rotation=True, scale=False)
    if bevel > 0:
        b = o.modifiers.new('Bevel', 'BEVEL')
        b.width = min(bevel, min(size) * 0.49)
        b.segments = seg
        b.limit_method = 'ANGLE'
        b.angle_limit = math.radians(30)
    if subsurf > 0:
        s = o.modifiers.new('Subsurf', 'SUBSURF')
        s.levels = subsurf
        s.render_levels = subsurf
    apply_all_mods(o)
    shade_smooth_all(o)
    if sharp is not None:
        auto_sharp(o, sharp)
    if weighted and sharp is not None:
        add_weighted_normals(o)
    set_mat(o, mat)
    return o


def sphere(name, loc, radii, mat, seg=24, rings=12, rot=(0, 0, 0)):
    bpy.ops.mesh.primitive_uv_sphere_add(segments=seg, ring_count=rings, radius=1.0,
                                         location=loc, rotation=rot)
    o = bpy.context.active_object
    o.name = name
    o.scale = radii
    bpy.ops.object.transform_apply(location=False, rotation=True, scale=True)
    shade_smooth_all(o)
    set_mat(o, mat)
    return o


def cyl(name, loc, radius, depth, mat, rot=(0, 0, 0), verts=24, bevel=0.01, seg=2,
        sharp=42.0, scale=(1, 1, 1)):
    bpy.ops.mesh.primitive_cylinder_add(vertices=verts, radius=radius, depth=depth,
                                        location=loc, rotation=rot)
    o = bpy.context.active_object
    o.name = name
    o.scale = scale
    bpy.ops.object.transform_apply(location=False, rotation=True, scale=True)
    if bevel > 0:
        b = o.modifiers.new('Bevel', 'BEVEL')
        b.width = bevel
        b.segments = seg
        b.limit_method = 'ANGLE'
        b.angle_limit = math.radians(30)
        apply_all_mods(o)
    shade_smooth_all(o)
    if sharp is not None:
        auto_sharp(o, sharp)
        add_weighted_normals(o)
    set_mat(o, mat)
    return o


def torus(name, loc, major, minor, mat, rot=(0, 0, 0), scale=(1, 1, 1), maj_seg=28, min_seg=10):
    bpy.ops.mesh.primitive_torus_add(major_segments=maj_seg, minor_segments=min_seg,
                                     major_radius=major, minor_radius=minor,
                                     location=loc, rotation=rot)
    o = bpy.context.active_object
    o.name = name
    o.scale = scale
    bpy.ops.object.transform_apply(location=False, rotation=True, scale=True)
    shade_smooth_all(o)
    auto_sharp(o, 60)
    set_mat(o, mat)
    return o


def capsule(name, p1, p2, radius, mat, seg=14, rings=8):
    p1 = Vector(p1)
    p2 = Vector(p2)
    d = p2 - p1
    L = d.length
    mid = (p1 + p2) / 2.0
    rot = d.to_track_quat('Z', 'Y').to_euler()
    bpy.ops.mesh.primitive_cylinder_add(vertices=seg, radius=radius, depth=L, location=mid, rotation=rot)
    o = bpy.context.active_object
    o.name = name
    bpy.ops.object.transform_apply(location=False, rotation=True, scale=True)
    shade_smooth_all(o)
    set_mat(o, mat)
    sphere(name + '_c1', p1, (radius, radius, radius), mat, seg=seg, rings=rings)
    sphere(name + '_c2', p2, (radius, radius, radius), mat, seg=seg, rings=rings)
    return o


def prism_xz(name, pts, y0, y1, mat, bevel=0.0):
    """Extruded 2D polygon (points are (x, z)) between planes y=y0 and y=y1."""
    bm = bmesh.new()
    vs0 = [bm.verts.new((x, y0, z)) for (x, z) in pts]
    vs1 = [bm.verts.new((x, y1, z)) for (x, z) in pts]
    n = len(pts)
    bm.faces.new(vs0)
    bm.faces.new(list(reversed(vs1)))
    for i in range(n):
        j = (i + 1) % n
        bm.faces.new([vs0[i], vs0[j], vs1[j], vs1[i]])
    bmesh.ops.recalc_face_normals(bm, faces=list(bm.faces))
    me = bpy.data.meshes.new(name)
    bm.to_mesh(me)
    bm.free()
    o = bpy.data.objects.new(name, me)
    bpy.context.collection.objects.link(o)
    if bevel > 0:
        b = o.modifiers.new('Bevel', 'BEVEL')
        b.width = bevel
        b.segments = 2
        b.limit_method = 'ANGLE'
        b.angle_limit = math.radians(30)
        apply_all_mods(o)
    shade_smooth_all(o)
    auto_sharp(o, 50)
    set_mat(o, mat)
    return o


def ribbon(name, points, widths, mat, thickness=0.012, sub=6, side_ref=(0, 1, 0), sharp=65.0):
    pts = [Vector(p) for p in points]
    ext = [pts[0] + (pts[0] - pts[1])] + pts + [pts[-1] + (pts[-1] - pts[-2])]

    def catmull(p0, p1, p2, p3, t):
        return 0.5 * ((2 * p1) + (-p0 + p2) * t + (2 * p0 - 5 * p1 + 4 * p2 - p3) * t * t +
                      (-p0 + 3 * p1 - 3 * p2 + p3) * t * t * t)

    cur_pts = []
    cur_w = []
    for i in range(1, len(ext) - 2):
        p0, p1, p2, p3 = ext[i - 1], ext[i], ext[i + 1], ext[i + 2]
        w1, w2 = widths[i - 1], widths[i]
        for s in range(sub):
            t = s / float(sub)
            cur_pts.append(catmull(p0, p1, p2, p3, t))
            cur_w.append(w1 * (1 - t) + w2 * t)
    cur_pts.append(pts[-1])
    cur_w.append(widths[-1])

    bm = bmesh.new()
    rows = []
    ref = Vector(side_ref)
    for i, (p, w) in enumerate(zip(cur_pts, cur_w)):
        if i == 0:
            tan = cur_pts[1] - cur_pts[0]
        elif i == len(cur_pts) - 1:
            tan = cur_pts[-1] - cur_pts[-2]
        else:
            tan = cur_pts[i + 1] - cur_pts[i - 1]
        if tan.length < 1e-6:
            tan = Vector((1, 0, 0))
        tan.normalize()
        side = tan.cross(ref)
        if side.length < 1e-4:
            side = tan.cross(Vector((1, 0, 0)))
        side.normalize()
        rows.append([bm.verts.new(p - side * (w / 2.0)), bm.verts.new(p + side * (w / 2.0))])
    for i in range(len(rows) - 1):
        bm.faces.new([rows[i][0], rows[i][1], rows[i + 1][1], rows[i + 1][0]])
    bmesh.ops.recalc_face_normals(bm, faces=list(bm.faces))
    me = bpy.data.meshes.new(name)
    bm.to_mesh(me)
    bm.free()
    o = bpy.data.objects.new(name, me)
    bpy.context.collection.objects.link(o)
    sol = o.modifiers.new('Solidify', 'SOLIDIFY')
    sol.thickness = thickness
    sol.offset = 0.0
    apply_all_mods(o)
    shade_smooth_all(o)
    auto_sharp(o, sharp)
    set_mat(o, mat)
    return o


def chevron(name, center, width, height, bar_w, depth, mat, point_up=True, bevel=0.006):
    """Two angled rounded bars forming a chevron in the XZ plane, facing -Y."""
    cx, cy, cz = center
    theta = math.atan2(height, width / 2.0)
    seg_len = math.sqrt((width / 2.0) ** 2 + height ** 2) + bar_w * 0.45
    a_left = -theta if point_up else theta
    a_right = theta if point_up else -theta
    box(name + '_L', (cx - width / 4.0, cy, cz), (seg_len, depth, bar_w), mat,
        rot=(0, a_left, 0), bevel=bevel, seg=2, sharp=None, weighted=False)
    box(name + '_R', (cx + width / 4.0, cy, cz), (seg_len, depth, bar_w), mat,
        rot=(0, a_right, 0), bevel=bevel, seg=2, sharp=None, weighted=False)


def finalize_asset(name, origin=(0.0, 0.0, 0.0)):
    meshes = [o for o in bpy.data.objects if o.type == 'MESH']
    bpy.ops.object.select_all(action='DESELECT')
    for o in meshes:
        o.select_set(True)
    bpy.context.view_layer.objects.active = meshes[0]
    bpy.ops.object.join()
    obj = bpy.context.active_object
    obj.name = name
    obj.data.name = name + '_Mesh'
    bpy.context.scene.cursor.location = origin
    bpy.ops.object.origin_set(type='ORIGIN_CURSOR')
    obj.location = origin
    bpy.context.view_layer.update()
    # purge unused material slots
    try:
        bpy.ops.object.material_slot_remove_unused()
    except Exception:
        pass
    return obj


def stats_of(obj):
    me = obj.data
    me.calc_loop_triangles()
    mw = obj.matrix_world
    xs = []; ys = []; zs = []
    for v in me.vertices:
        w = mw @ v.co
        xs.append(w.x); ys.append(w.y); zs.append(w.z)
    bbox = {
        'min': [round(min(xs), 4), round(min(ys), 4), round(min(zs), 4)],
        'max': [round(max(xs), 4), round(max(ys), 4), round(max(zs), 4)],
        'size': [round(max(xs) - min(xs), 4), round(max(ys) - min(ys), 4), round(max(zs) - min(zs), 4)],
    }
    mats = []
    for m in obj.data.materials:
        if m is None or not m.use_nodes:
            continue
        b = next((n for n in m.node_tree.nodes if n.type == 'BSDF_PRINCIPLED'), None)
        d = {'name': m.name}
        if b:
            d['base_color'] = [round(x, 4) for x in b.inputs['Base Color'].default_value[:3]]
            d['metallic'] = round(b.inputs['Metallic'].default_value, 3)
            d['roughness'] = round(b.inputs['Roughness'].default_value, 3)
            ekey = 'Emission Color' if 'Emission Color' in b.inputs else 'Emission'
            ec = b.inputs[ekey].default_value
            es = b.inputs['Emission Strength'].default_value
            d['emission_color'] = [round(x, 4) for x in ec[:3]]
            d['emission_strength'] = round(es, 3)
            d['is_emissive'] = bool(es > 0.01 and max(ec[:3]) > 0.001)
        mats.append(d)
    return {
        'name': obj.name,
        'vertices': len(me.vertices),
        'faces': len(me.polygons),
        'tris': len(me.loop_triangles),
        'material_count': len([m for m in obj.data.materials if m is not None]),
        'materials': mats,
        'emissive_material_count': sum(1 for m in mats if m.get('is_emissive')),
        'bbox_blender_xyz': bbox,
        'origin_blender': [round(x, 4) for x in obj.location],
    }
