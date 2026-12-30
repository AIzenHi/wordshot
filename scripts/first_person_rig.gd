extends Node3D
# WORD SHOT v2 — first-person rig: procedural arms + gloves + hero-themed gun under the camera.
# No GLB: every part is a primitive mesh with StandardMaterial3D. Fully animated in code:
#   idle breathing, aim sway/lag, fire recoil spring + muzzle flash + smoke rings + shell casings,
#   reload (dip / mag out / mag in / rack), ult active glow, ult cast pose, hit feedback.
# Public API (kept stable for selftest / main):
#   setup(camera, hero), set_hero(hero), update(dt, aim_yaw, aim_pitch, state_info),
#   fire(recoil), reload(dur), set_ult_active(on), show_ult_cast(hero, dur), flash_hit(kind), visible

const Cfg = preload("res://scripts/game_config.gd")

const REST_POS := Vector3(0.30, -0.265, -0.56)
const REST_ROT_DEG := Vector3(2.0, -7.0, -3.0)
const GUN_SCALE := 0.92

var camera: Camera3D = null
var hero: Dictionary = {}
var hero_id: String = ""
var built: bool = false

var gun: Node3D = null            # the whole weapon (moves with recoil / reload / cast)
var gun_body: Node3D = null       # inner body (decor + parts live here)
var decor_root: Node3D = null     # hero-specific ornaments (rebuilt on set_hero)
var mag_node: Node3D = null       # magazine (slides out during reload)
var slide_node: Node3D = null     # slide (racks during reload)
var arm_r: Node3D = null          # right forearm + glove
var arm_l: Node3D = null          # left forearm + glove
var muzzle: Node3D = null         # local (0, 0.05, -0.40) marker in gun space
var muzzle_flash: MeshInstance3D = null
var muzzle_light: OmniLight3D = null
var hit_ring: MeshInstance3D = null
var flash_mat: StandardMaterial3D = null
var ring_mat: StandardMaterial3D = null
var glow_mat: StandardMaterial3D = null     # emissive accent strips
var glow2_mat: StandardMaterial3D = null    # emissive hero color strips
var body_mat: StandardMaterial3D = null     # main chassis color
var body_hi: StandardMaterial3D = null      # top/slide color
var matte_mat: StandardMaterial3D = null    # grip / dark parts
var glove_mat: StandardMaterial3D = null    # gloves (hero.color)
var glove_hi: StandardMaterial3D = null     # glove cuff (hero.accent)
var skin_mat: StandardMaterial3D = null     # wrist/skin hint
var base_glow_color: Color = Color(0.1, 0.85, 1.0)
var base_primary_color: Color = Color(1.0, 0.45, 0.08)

# ---- animation state (readable by selftest)
var recoil_offset: float = 0.0     # current recoil displacement (m, toward camera)
var recoil_vel: float = 0.0
var flash_t: float = 0.0
var reload_t: float = 0.0
var reload_dur: float = 1.0
var ult_active: bool = false
var cast_t: float = 0.0
var cast_dur: float = 0.0
var hit_t: float = 0.0
var hit_kind: String = ""
var anim_t: float = 0.0
var sway: Vector2 = Vector2.ZERO
var last_aim: Vector2 = Vector2.ZERO
var shells: Array = []             # active casing dicts
var smoke: Array = []              # active smoke ring dicts
var fire_count: int = 0
var reload_count: int = 0
var cast_count: int = 0
var hit_count: int = 0
var max_shells_alive: int = 0
var _rng := RandomNumberGenerator.new()


func setup(cam: Camera3D, h: Dictionary) -> void:
	camera = cam
	if camera != null and is_inside_tree() and get_parent() == null:
		camera.add_child(self)
	name = "FirstPersonRig"
	_rng.seed = 20261230
	_build_materials()
	_build_if_needed()
	visible = false
	set_hero(h)


func set_hero(h: Dictionary) -> void:
	hero = h if h != null else {}
	hero_id = str(hero.get("id", Cfg.HERO_DEFAULT))
	base_glow_color = hero.get("accent", Color(0.10, 0.85, 1.0))
	base_primary_color = hero.get("color", Color(1.0, 0.45, 0.08))
	_apply_hero_colors()
	_rebuild_decor()


func _build_materials() -> void:
	body_mat = StandardMaterial3D.new()
	body_mat.roughness = 0.35
	body_mat.metallic = 0.55
	body_hi = StandardMaterial3D.new()
	body_hi.roughness = 0.25
	body_hi.metallic = 0.65
	matte_mat = StandardMaterial3D.new()
	matte_mat.albedo_color = Color(0.055, 0.065, 0.11)
	matte_mat.roughness = 0.7
	matte_mat.metallic = 0.2
	glow_mat = StandardMaterial3D.new()
	glow_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	glow_mat.emission_enabled = true
	glow2_mat = StandardMaterial3D.new()
	glow2_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	glow2_mat.emission_enabled = true
	glove_mat = StandardMaterial3D.new()
	glove_mat.roughness = 0.45
	glove_hi = StandardMaterial3D.new()
	glove_hi.roughness = 0.3
	glove_hi.metallic = 0.35
	skin_mat = StandardMaterial3D.new()
	skin_mat.albedo_color = Color(0.96, 0.82, 0.76)
	skin_mat.roughness = 0.6


func _apply_hero_colors() -> void:
	if body_mat == null:
		return
	var c: Color = base_primary_color
	var a: Color = base_glow_color
	body_mat.albedo_color = Color(c.r * 0.42 + 0.04, c.g * 0.42 + 0.04, c.b * 0.42 + 0.06)
	body_hi.albedo_color = Color(c.r * 0.62 + 0.14, c.g * 0.62 + 0.14, c.b * 0.62 + 0.16)
	glow_mat.albedo_color = a
	glow_mat.emission = a
	glow_mat.emission_energy_multiplier = 2.2 if not ult_active else 3.6
	glow2_mat.albedo_color = c
	glow2_mat.emission = c
	glow2_mat.emission_energy_multiplier = 1.8 if not ult_active else 3.4
	glove_mat.albedo_color = Color(c.r * 0.85 + 0.05, c.g * 0.85 + 0.05, c.b * 0.85 + 0.05)
	glove_hi.albedo_color = a
	skin_mat.albedo_color = Color(0.96, 0.82, 0.76).lerp(c, 0.06)


func _build_if_needed() -> void:
	if built:
		return
	built = true
	gun = Node3D.new()
	gun.name = "Gun"
	gun.position = REST_POS
	gun.rotation_degrees = REST_ROT_DEG
	gun.scale = Vector3.ONE * GUN_SCALE
	add_child(gun)
	gun_body = Node3D.new()
	gun_body.name = "GunBody"
	gun.add_child(gun_body)

	# ---- chassis (shared by all heroes; colors follow hero)
	_add_box(gun_body, Vector3(0.0, 0.045, -0.02), Vector3(0.088, 0.085, 0.36), body_mat, "Slide")
	_add_box(gun_body, Vector3(0.0, 0.098, -0.03), Vector3(0.060, 0.026, 0.30), body_hi, "SlideTop")
	_add_box(gun_body, Vector3(0.0, 0.045, -0.255), Vector3(0.062, 0.060, 0.16), body_hi, "Shroud")
	_add_cyl(gun_body, Vector3(0.0, 0.050, -0.355), 0.026, 0.030, 0.07, matte_mat, "Muzzle", 18, Vector3(PI * 0.5, 0.0, 0.0))
	_add_torus(gun_body, Vector3(0.0, 0.050, -0.390), 0.026, 0.034, glow_mat, "MuzzleRing", Vector3(PI * 0.5, 0.0, 0.0), 24)
	_add_box(gun_body, Vector3(0.046, 0.060, -0.05), Vector3(0.012, 0.030, 0.24), glow_mat, "GlowStripR")
	_add_box(gun_body, Vector3(-0.046, 0.060, -0.05), Vector3(0.012, 0.030, 0.24), glow_mat, "GlowStripL")
	_add_box(gun_body, Vector3(0.0, 0.112, 0.02), Vector3(0.030, 0.012, 0.10), glow2_mat, "TopGlow")
	_add_box(gun_body, Vector3(0.0, 0.112, -0.20), Vector3(0.020, 0.016, 0.05), glow_mat, "SightFront")
	_add_box(gun_body, Vector3(0.0, 0.114, 0.135), Vector3(0.045, 0.018, 0.035), glow_mat, "SightRear")
	# grip
	var grip := _add_box(gun_body, Vector3(0.0, -0.085, 0.085), Vector3(0.074, 0.20, 0.095), matte_mat, "Grip")
	grip.rotation_degrees = Vector3(0.30, 0.0, 0.0)
	var grip_glow := _add_box(gun_body, Vector3(0.038, -0.085, 0.086), Vector3(0.010, 0.14, 0.05), glow2_mat, "GripGlow")
	grip_glow.rotation_degrees = Vector3(0.30, 0.0, 0.0)
	_add_box(gun_body, Vector3(0.0, -0.030, -0.015), Vector3(0.050, 0.022, 0.11), body_hi, "TriggerGuard")
	_add_box(gun_body, Vector3(0.0, -0.048, -0.005), Vector3(0.018, 0.05, 0.020), glow_mat, "Trigger")
	# slide (racks on reload)
	slide_node = Node3D.new()
	slide_node.name = "SlideRack"
	gun_body.add_child(slide_node)
	_add_box(slide_node, Vector3(0.0, 0.048, -0.03), Vector3(0.092, 0.070, 0.20), body_mat, "SlidePiece")
	_add_box(slide_node, Vector3(0.046, 0.060, -0.03), Vector3(0.012, 0.028, 0.16), glow_mat, "SlideGlowR")
	# magazine (slides out on reload)
	mag_node = Node3D.new()
	mag_node.name = "Magazine"
	gun_body.add_child(mag_node)
	_add_box(mag_node, Vector3(0.0, -0.115, 0.085), Vector3(0.052, 0.17, 0.062), matte_mat, "MagBody")
	_add_box(mag_node, Vector3(0.0, -0.192, 0.085), Vector3(0.060, 0.022, 0.070), glow2_mat, "MagBase")
	_add_box(mag_node, Vector3(0.032, -0.12, 0.085), Vector3(0.010, 0.10, 0.036), glow_mat, "MagStrip")
	mag_node.rotation_degrees = Vector3(0.30, 0.0, 0.0)

	decor_root = Node3D.new()
	decor_root.name = "Decor"
	gun_body.add_child(decor_root)

	muzzle = Node3D.new()
	muzzle.name = "MuzzlePoint"
	muzzle.position = Vector3(0.0, 0.050, -0.40)
	gun_body.add_child(muzzle)

	# ---- muzzle flash: additive star quad + point light
	flash_mat = StandardMaterial3D.new()
	flash_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	flash_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	flash_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	flash_mat.albedo_color = Color(1.0, 0.86, 0.55, 1.0)
	flash_mat.albedo_texture = _star_tex()
	flash_mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	flash_mat.billboard_keep_scale = true
	flash_mat.no_depth_test = true
	muzzle_flash = MeshInstance3D.new()
	muzzle_flash.name = "MuzzleFlash"
	var q := QuadMesh.new()
	q.size = Vector2(0.30, 0.30)
	muzzle_flash.mesh = q
	muzzle_flash.material_override = flash_mat
	muzzle_flash.position = Vector3(0.0, 0.052, -0.44)
	muzzle_flash.visible = false
	gun_body.add_child(muzzle_flash)
	muzzle_light = OmniLight3D.new()
	muzzle_light.name = "MuzzleLight"
	muzzle_light.position = Vector3(0.0, 0.05, -0.50)
	muzzle_light.light_color = Color(1.0, 0.78, 0.48)
	muzzle_light.light_energy = 0.0
	muzzle_light.omni_range = 6.0
	muzzle_light.shadow_enabled = false
	gun_body.add_child(muzzle_light)

	# ---- hit ring (pulse on flash_hit)
	ring_mat = StandardMaterial3D.new()
	ring_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	ring_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	ring_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	ring_mat.albedo_color = Color(1.0, 1.0, 1.0, 1.0)
	ring_mat.albedo_texture = _ring_tex()
	ring_mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	ring_mat.billboard_keep_scale = true
	ring_mat.no_depth_test = true
	hit_ring = MeshInstance3D.new()
	hit_ring.name = "HitRing"
	var rq := QuadMesh.new()
	rq.size = Vector2(0.26, 0.26)
	hit_ring.mesh = rq
	hit_ring.material_override = ring_mat
	hit_ring.position = Vector3(0.0, 0.055, -0.42)
	hit_ring.visible = false
	gun_body.add_child(hit_ring)

	# ---- arms: right forearm + glove on the grip, left forearm + glove under the barrel
	arm_r = Node3D.new()
	arm_r.name = "ArmRight"
	add_child(arm_r)
	_build_arm(arm_r, Vector3(0.42, -0.62, 0.10), Vector3(0.30, -0.27, -0.48), false)
	arm_l = Node3D.new()
	arm_l.name = "ArmLeft"
	add_child(arm_l)
	_build_arm(arm_l, Vector3(-0.18, -0.58, 0.02), Vector3(0.24, -0.30, -0.66), true)


func _build_arm(root: Node3D, from: Vector3, to: Vector3, is_left: bool) -> void:
	# Procedural forearm (sleeve) + cuff + glove from bottom-of-screen point `from` to `to`.
	var dir: Vector3 = to - from
	var length: float = dir.length()
	var mid: Vector3 = (from + to) * 0.5
	var up: Vector3 = Vector3(0.0, 1.0, 0.0)
	var basis: Basis = Basis()
	var z_axis: Vector3 = dir.normalized()
	var x_axis: Vector3 = up.cross(z_axis)
	if x_axis.length() < 0.01:
		x_axis = Vector3.RIGHT
	x_axis = x_axis.normalized()
	var y_axis: Vector3 = z_axis.cross(x_axis).normalized()
	basis = Basis(x_axis, y_axis, z_axis)
	# sleeve: tapered cylinder along the arm
	var sleeve := MeshInstance3D.new()
	sleeve.name = "Sleeve"
	var cm := CylinderMesh.new()
	cm.top_radius = 0.050 if not is_left else 0.048
	cm.bottom_radius = 0.068 if not is_left else 0.066
	cm.height = length * 0.62
	cm.radial_segments = 16
	sleeve.mesh = cm
	var sleeve_mat := StandardMaterial3D.new()
	sleeve_mat.albedo_color = Color(base_primary_color.r * 0.28 + 0.05, base_primary_color.g * 0.28 + 0.05, base_primary_color.b * 0.28 + 0.08)
	sleeve_mat.roughness = 0.55
	sleeve_mat.metallic = 0.25
	sleeve.material_override = sleeve_mat
	sleeve.transform = Transform3D(basis.rotated(z_axis, 0.0) * Basis(Vector3.RIGHT, PI * 0.5), from + dir * 0.31)
	sleeve.rotation = _basis_to_euler_for_cylinder(basis, z_axis)
	root.add_child(sleeve)
	# accent cuff ring near the wrist
	var cuff := MeshInstance3D.new()
	cuff.name = "Cuff"
	var tm := TorusMesh.new()
	tm.inner_radius = 0.048
	tm.outer_radius = 0.064
	tm.rings = 24
	tm.ring_segments = 10
	cuff.mesh = tm
	cuff.material_override = glove_hi
	cuff.transform = Transform3D(Basis(x_axis, y_axis, z_axis), from + dir * 0.62)
	root.add_child(cuff)
	# wrist skin band
	var wrist := MeshInstance3D.new()
	wrist.name = "Wrist"
	var wm := CylinderMesh.new()
	wm.top_radius = 0.040
	wm.bottom_radius = 0.044
	wm.height = 0.07
	wm.radial_segments = 14
	wrist.mesh = wm
	wrist.material_override = skin_mat
	wrist.transform = Transform3D(Basis(x_axis, y_axis, z_axis), from + dir * 0.72)
	root.add_child(wrist)
	# glove hand: palm block + thumb + finger wraps around grip/handguard
	var hand := Node3D.new()
	hand.name = "Glove"
	hand.transform = Transform3D(Basis(x_axis, y_axis, z_axis), to)
	root.add_child(hand)
	_add_box(hand, Vector3(0.0, 0.0, 0.0), Vector3(0.095, 0.075, 0.115), glove_mat, "Palm")
	_add_box(hand, Vector3(0.0, 0.040, -0.02), Vector3(0.085, 0.028, 0.085), glove_hi, "Back")
	_add_box(hand, Vector3(-0.045 if not is_left else 0.045, -0.02, -0.03), Vector3(0.030, 0.060, 0.070), glove_mat, "Thumb")
	for fi in 3:
		_add_box(hand, Vector3(-0.02 + float(fi) * 0.024, -0.035, -0.055), Vector3(0.022, 0.040, 0.030), glove_mat, "Finger%d" % fi)


func _basis_to_euler_for_cylinder(basis: Basis, z_axis: Vector3) -> Vector3:
	# CylinderMesh is Y-aligned; rotate its Y onto the arm direction.
	var q: Quaternion = Quaternion(Vector3.UP, z_axis)
	var e: Vector3 = q.get_euler()
	return e


func _rebuild_decor() -> void:
	if decor_root == null:
		return
	for ch in decor_root.get_children():
		decor_root.remove_child(ch)
		ch.queue_free()
	match hero_id:
		"nova":
			# orange + white + cyan energy pistol: twin energy rails + top fin + rear data chip
			_add_box(decor_root, Vector3(0.0, 0.128, -0.16), Vector3(0.030, 0.020, 0.16), glow_mat, "EnergyRailL")
			_add_box(decor_root, Vector3(0.0, 0.128, 0.06), Vector3(0.022, 0.018, 0.08), glow2_mat, "EnergyRailR")
			_add_torus(decor_root, Vector3(0.0, 0.050, -0.31), 0.040, 0.050, glow_mat, "EnergyCoil", Vector3(PI * 0.5, 0.0, 0.0), 28)
			_add_box(decor_root, Vector3(0.0, 0.142, 0.10), Vector3(0.018, 0.050, 0.030), glow2_mat, "TopFin")
			_add_box(decor_root, Vector3(0.056, 0.050, -0.05), Vector3(0.018, 0.050, 0.16), glove_hi, "WhitePanel")
			_add_box(decor_root, Vector3(-0.056, 0.050, -0.05), Vector3(0.018, 0.050, 0.16), glove_hi, "WhitePanelL")
			_add_box(decor_root, Vector3(0.0, 0.075, 0.15), Vector3(0.060, 0.020, 0.03), glow_mat, "DataChip")
		"mira":
			# mint cat-paw launcher: cat ears on the slide, paw pad on the side, pink-ish glow
			for sx in [-1.0, 1.0]:
				var ear := _add_box(decor_root, Vector3(float(sx) * 0.035, 0.150, 0.09), Vector3(0.040, 0.060, 0.045), glove_mat, "CatEar")
				ear.rotation_degrees = Vector3(0.0, 0.0, float(sx) * -14.0)
				_add_box(decor_root, Vector3(float(sx) * 0.035, 0.155, 0.068), Vector3(0.022, 0.032, 0.02), glow2_mat, "EarInner")
			_add_cyl(decor_root, Vector3(0.058, 0.050, -0.02), 0.030, 0.030, 0.012, glow_mat, "PawPad", 20, Vector3(0.0, 0.0, PI * 0.5))
			for k in 3:
				var a: float = -0.9 + float(k) * 0.9
				_add_cyl(decor_root, Vector3(0.060, 0.050 + sin(a) * 0.045, -0.02 + cos(a) * 0.045), 0.011, 0.011, 0.012, glow2_mat, "PawToe", 10, Vector3(0.0, 0.0, PI * 0.5))
			_add_box(decor_root, Vector3(0.0, 0.126, -0.20), Vector3(0.028, 0.022, 0.10), glove_hi, "Whisker")
			_add_torus(decor_root, Vector3(0.0, 0.050, -0.36), 0.036, 0.046, glow_mat, "PawRing", Vector3(PI * 0.5, 0.0, 0.0), 24)
		"blaze":
			# red flame blaster: three flame fins, wide muzzle flare, hot orange accents
			for k in 3:
				var fin := _add_box(decor_root, Vector3(0.0, 0.150 + float(k) * 0.004, 0.10 - float(k) * 0.055), Vector3(0.050 - float(k) * 0.008, 0.070 - float(k) * 0.010, 0.030), glow2_mat if k % 2 == 0 else glow_mat, "FlameFin%d" % k)
				fin.rotation_degrees = Vector3(-26.0 - float(k) * 8.0, 0.0, 0.0)
			_add_cyl(decor_root, Vector3(0.0, 0.050, -0.40), 0.045, 0.030, 0.07, body_hi, "FlareCone", 18, Vector3(PI * 0.5, 0.0, 0.0))
			_add_box(decor_root, Vector3(0.056, 0.045, -0.10), Vector3(0.020, 0.070, 0.20), glow_mat, "LavaStripR")
			_add_box(decor_root, Vector3(-0.056, 0.045, -0.10), Vector3(0.020, 0.070, 0.20), glow_mat, "LavaStripL")
			_add_box(decor_root, Vector3(0.0, -0.150, 0.10), Vector3(0.040, 0.020, 0.070), glow2_mat, "Vent")
		"luna":
			# purple/gold star-moon gun: crescent moon + star on the slide, gold rings
			var crescent := _add_torus(decor_root, Vector3(0.0, 0.148, 0.06), 0.030, 0.046, glow2_mat, "Crescent", Vector3(PI * 0.5, 0.0, 0.0), 28)
			crescent.scale = Vector3(1.0, 1.0, 0.55)
			for k in 3:
				var ang: float = float(k) * TAU / 3.0 + 0.4
				_add_box(decor_root, Vector3(sin(ang) * 0.03, 0.155, 0.06 + cos(ang) * 0.012), Vector3(0.014, 0.014, 0.014), glow_mat, "Star%d" % k)
			_add_torus(decor_root, Vector3(0.0, 0.050, -0.33), 0.034, 0.044, glow2_mat, "MoonRing", Vector3(PI * 0.5, 0.0, 0.0), 28)
			_add_box(decor_root, Vector3(0.054, 0.050, -0.05), Vector3(0.016, 0.040, 0.22), glow_mat, "StarDustR")
			_add_box(decor_root, Vector3(-0.054, 0.050, -0.05), Vector3(0.016, 0.040, 0.22), glow_mat, "StarDustL")
			_add_box(decor_root, Vector3(0.0, 0.114, 0.02), Vector3(0.020, 0.012, 0.20), glow2_mat, "SilverLine")
		"volt":
			# yellow/blue arc gun: three coil rings around the barrel + lightning bolt + battery pack
			for k in 3:
				_add_torus(decor_root, Vector3(0.0, 0.050, -0.20 - float(k) * 0.055), 0.040, 0.052, glow_mat if k % 2 == 0 else glow2_mat, "ArcCoil%d" % k, Vector3(PI * 0.5, 0.0, 0.0), 24)
			var b1 := _add_box(decor_root, Vector3(0.058, 0.060, -0.03), Vector3(0.014, 0.060, 0.030), glow_mat, "BoltA")
			b1.rotation_degrees = Vector3(24.0, 0.0, 0.0)
			var b2 := _add_box(decor_root, Vector3(0.058, 0.045, -0.07), Vector3(0.014, 0.070, 0.030), glow_mat, "BoltB")
			b2.rotation_degrees = Vector3(-24.0, 0.0, 0.0)
			_add_box(decor_root, Vector3(0.0, 0.120, 0.14), Vector3(0.060, 0.040, 0.080), body_hi, "BatteryPack")
			_add_box(decor_root, Vector3(0.0, 0.142, 0.14), Vector3(0.040, 0.008, 0.050), glow_mat, "BatteryBar")
		"echo":
			# green sonic gun: speaker cones (torus stack) + wave rings
			for k in 3:
				_add_torus(decor_root, Vector3(0.0, 0.126, 0.02 + float(k) * 0.045), 0.018 + float(k) * 0.010, 0.026 + float(k) * 0.012, glow_mat if k % 2 == 0 else glow2_mat, "Wave%d" % k, Vector3(PI * 0.5, 0.0, 0.0), 22)
			_add_cyl(decor_root, Vector3(0.0, 0.050, -0.38), 0.050, 0.030, 0.10, body_hi, "Horn", 20, Vector3(PI * 0.5, 0.0, 0.0))
			_add_torus(decor_root, Vector3(0.0, 0.050, -0.43), 0.040, 0.054, glow_mat, "HornRing", Vector3(PI * 0.5, 0.0, 0.0), 26)
			_add_box(decor_root, Vector3(0.0, 0.112, -0.10), Vector3(0.016, 0.020, 0.16), glow_mat, "MicGrill")
			_add_box(decor_root, Vector3(0.056, 0.050, -0.02), Vector3(0.016, 0.050, 0.12), glow2_mat, "NoteBar")


func _add_mi(parent: Node, mesh: Mesh, mat: Material, pos: Vector3, node_name: String) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = node_name
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	parent.add_child(mi)
	return mi


func _add_box(parent: Node, pos: Vector3, size: Vector3, mat: Material, node_name: String) -> MeshInstance3D:
	var bm := BoxMesh.new()
	bm.size = size
	return _add_mi(parent, bm, mat, pos, node_name)


func _add_cyl(parent: Node, pos: Vector3, r_top: float, r_bot: float, h: float, mat: Material, node_name: String, segs: int = 16, rot: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var cm := CylinderMesh.new()
	cm.top_radius = r_top
	cm.bottom_radius = r_bot
	cm.height = h
	cm.radial_segments = segs
	cm.rings = 1
	var mi := _add_mi(parent, cm, mat, pos, node_name)
	mi.rotation = rot
	return mi


func _add_torus(parent: Node, pos: Vector3, inner: float, outer: float, mat: Material, node_name: String, rot: Vector3 = Vector3.ZERO, segs: int = 32) -> MeshInstance3D:
	var tm := TorusMesh.new()
	tm.inner_radius = inner
	tm.outer_radius = outer
	tm.rings = segs
	tm.ring_segments = 10
	var mi := _add_mi(parent, tm, mat, pos, node_name)
	mi.rotation = rot
	return mi


func _star_tex() -> GradientTexture2D:
	var g := Gradient.new()
	g.offsets = PackedFloat32Array([0.0, 0.16, 0.30, 0.48, 0.60, 1.0])
	g.colors = PackedColorArray([Color(1, 1, 1, 1.0), Color(1, 0.97, 0.82, 0.95), Color(1, 0.82, 0.45, 0.35), Color(1, 0.70, 0.30, 0.62), Color(1, 0.60, 0.22, 0.10), Color(1, 0.5, 0.2, 0.0)])
	var t := GradientTexture2D.new()
	t.gradient = g
	t.width = 96
	t.height = 96
	t.fill = GradientTexture2D.FILL_RADIAL
	t.fill_from = Vector2(0.5, 0.5)
	t.fill_to = Vector2(1.0, 0.5)
	return t


func _ring_tex() -> GradientTexture2D:
	var g := Gradient.new()
	g.offsets = PackedFloat32Array([0.0, 0.55, 0.72, 0.85, 1.0])
	g.colors = PackedColorArray([Color(1, 1, 1, 0.0), Color(1, 1, 1, 0.0), Color(1, 1, 1, 0.9), Color(1, 1, 1, 0.30), Color(1, 1, 1, 0.0)])
	var t := GradientTexture2D.new()
	t.gradient = g
	t.width = 64
	t.height = 64
	t.fill = GradientTexture2D.FILL_RADIAL
	t.fill_from = Vector2(0.5, 0.5)
	t.fill_to = Vector2(1.0, 0.5)
	return t


# ============================================================ public hooks

func fire(recoil: float = 1.0) -> void:
	fire_count += 1
	recoil_vel += 1.9 * maxf(recoil, 0.1)
	recoil_offset = maxf(recoil_offset, 0.035 * recoil)
	flash_t = 0.085
	if muzzle_flash != null:
		muzzle_flash.visible = true
		muzzle_flash.rotation.z = _rng.randf_range(0.0, TAU)
		var sc: float = 0.75 + 0.5 * _rng.randf()
		muzzle_flash.scale = Vector3(sc, sc, sc)
	if muzzle_light != null:
		muzzle_light.light_energy = 4.5
	# smoke ring: expands and fades from the muzzle (world space so it stays behind as the gun kicks)
	_spawn_smoke()
	# shell casing
	_spawn_shell()


func reload(dur: float) -> void:
	reload_count += 1
	reload_dur = maxf(dur, 0.05)
	reload_t = reload_dur


func set_ult_active(on: bool) -> void:
	ult_active = on
	_apply_hero_colors()
	if flash_mat != null:
		var fc: Color = base_glow_color.lerp(Color(1.0, 0.85, 0.3), 0.35) if on else Color(1.0, 0.86, 0.55)
		flash_mat.albedo_color = Color(fc.r, fc.g, fc.b, 1.0)
	if muzzle_light != null:
		muzzle_light.light_color = base_glow_color if on else Color(1.0, 0.78, 0.48)


func show_ult_cast(h: Dictionary, dur: float) -> void:
	if h != null and not h.is_empty() and str(h.get("id", "")) != hero_id:
		set_hero(h)
	cast_count += 1
	cast_dur = maxf(dur, 0.1)
	cast_t = cast_dur


func flash_hit(kind: String = "hit") -> void:
	hit_count += 1
	hit_t = 0.14
	hit_kind = kind
	if ring_mat != null:
		var c: Color = base_glow_color
		if kind == "perfect":
			c = Color(1.0, 0.86, 0.36)
		elif kind == "wrong":
			c = Color(1.0, 0.30, 0.28)
		elif kind == "hit":
			c = Color(1.0, 0.25, 0.25)
		ring_mat.albedo_color = Color(c.r, c.g, c.b, 0.95)
	if hit_ring != null:
		hit_ring.visible = true
		hit_ring.scale = Vector3.ONE * 0.7
	if kind == "wrong" or kind == "hit":
		recoil_vel += 0.45


func muzzle_world_pos() -> Vector3:
	if muzzle != null and is_instance_valid(muzzle) and muzzle.is_inside_tree():
		return muzzle.global_position
	if gun != null and is_instance_valid(gun):
		return gun.global_position + Vector3(0.0, 0.05, -0.4)
	return global_position


func head_world_pos() -> Vector3:
	if camera != null and is_instance_valid(camera):
		return camera.global_position + (-camera.global_transform.basis.z) * 0.5
	return global_position


# ============================================================ animation

func update(dt: float, aim_yaw: float, aim_pitch: float, state_info: Dictionary = {}) -> void:
	anim_t += dt
	# --- timers
	flash_t = maxf(0.0, flash_t - dt)
	hit_t = maxf(0.0, hit_t - dt)
	if reload_t > 0.0:
		reload_t = maxf(0.0, reload_t - dt)
	if cast_t > 0.0:
		cast_t = maxf(0.0, cast_t - dt)
	if bool(state_info.get("ult_active", ult_active)) != ult_active:
		set_ult_active(bool(state_info.get("ult_active", ult_active)))
	# --- recoil spring (integrate to rest)
	recoil_vel += (-recoil_offset * 260.0 - recoil_vel * 22.0) * dt
	recoil_offset += recoil_vel * dt
	recoil_offset = clampf(recoil_offset, -0.01, 0.12)
	# --- aim sway lag
	var aim_now := Vector2(aim_yaw, aim_pitch)
	var aim_delta: Vector2 = (aim_now - last_aim) / maxf(dt, 0.001)
	last_aim = aim_now
	sway = sway.lerp(Vector2(-clampf(aim_now.x * 0.22, -0.035, 0.035) - clampf(aim_delta.x * 0.010, -0.02, 0.02),
		-clampf(aim_now.y * 0.20, -0.025, 0.025) + clampf(aim_delta.y * 0.010, -0.02, 0.02)), clampf(dt * 10.0, 0.0, 1.0))
	if gun == null:
		return
	# --- rest transform + breathing
	var breathe_y: float = sin(anim_t * 1.7) * 0.005
	var breathe_x: float = sin(anim_t * 1.1 + 0.7) * 0.004
	var pos: Vector3 = REST_POS + Vector3(breathe_x, breathe_y, 0.0) + Vector3(sway.x, sway.y, 0.0)
	var rot: Vector3 = REST_ROT_DEG
	# recoil: kick toward camera (+z), pitch up (-x rotation), slight roll
	pos += Vector3(0.0, 0.018, 0.075) * (recoil_offset * 12.0)
	rot += Vector3(-recoil_offset * 210.0, 0.0, recoil_offset * 55.0)
	# reload timeline (0..1): dip -> mag out -> mag in -> rack -> back
	var mag_drop: float = 0.0
	var rack_x: float = 0.0
	if reload_t > 0.0 and reload_dur > 0.0:
		var r: float = 1.0 - clampf(reload_t / reload_dur, 0.0, 1.0)
		var dip: float = sin(clampf(r, 0.0, 1.0) * PI)
		pos += Vector3(0.035 * dip, -0.17 * dip, 0.035 * dip)
		rot += Vector3(26.0 * dip, 10.0 * dip, 34.0 * dip)
		if r < 0.38:
			mag_drop = smoothstep(0.02, 0.38, r)
		elif r < 0.62:
			mag_drop = 1.0 - smoothstep(0.38, 0.62, r)
		else:
			mag_drop = 0.0
		if r >= 0.70 and r <= 0.90:
			var u: float = (r - 0.70) / 0.20
			rack_x = sin(u * PI) * 0.075
	# cast pose: raise + spin the gun in front of the camera
	if cast_t > 0.0 and cast_dur > 0.0:
		var cu: float = 1.0 - clampf(cast_t / cast_dur, 0.0, 1.0)
		var env: float = sin(clampf(cu, 0.0, 1.0) * PI)
		pos += Vector3(-0.14 * env, 0.16 * env, -0.06 * env)
		rot += Vector3(-28.0 * env, 0.0, -320.0 * env * cu)
	# hit feedback: brief downward/left jolt
	if hit_t > 0.0:
		var hu: float = hit_t / 0.14
		pos += Vector3(-0.015 * hu, -0.012 * hu, 0.012 * hu)
	gun.position = pos
	gun.rotation_degrees = rot
	# sub-part animation
	if mag_node != null:
		mag_node.position = Vector3(0.0, -0.34 * mag_drop, 0.02 * mag_drop)
		mag_node.rotation_degrees = Vector3(0.30 + 18.0 * mag_drop, 0.0, 0.0)
	if slide_node != null:
		slide_node.position = Vector3(0.0, 0.0, 0.075 * rack_x + 0.03 * clampf(recoil_offset * 40.0, 0.0, 1.0) + (0.03 if reload_t > 0.0 and (reload_t / maxf(reload_dur, 0.01)) > 0.62 and (reload_t / maxf(reload_dur, 0.01)) < 0.90 else 0.0))
	# muzzle flash / light
	if muzzle_flash != null:
		muzzle_flash.visible = flash_t > 0.0
		if flash_t > 0.0:
			var u: float = flash_t / 0.085
			muzzle_flash.scale = Vector3.ONE * (0.7 + 0.6 * u)
	if muzzle_light != null:
		muzzle_light.light_energy = (flash_t / 0.085) * 4.5 if flash_t > 0.0 else 0.0
	if hit_ring != null:
		hit_ring.visible = hit_t > 0.0
		if hit_t > 0.0:
			var hu2: float = 1.0 - hit_t / 0.14
			hit_ring.scale = Vector3.ONE * (0.6 + 1.4 * hu2)
			ring_mat.albedo_color = Color(ring_mat.albedo_color.r, ring_mat.albedo_color.g, ring_mat.albedo_color.b, 1.0 - hu2)
	# ult glow pulse
	if glow_mat != null:
		var pulse: float = 2.2 + 0.30 * sin(anim_t * 4.0)
		if ult_active:
			pulse = 3.9 + 0.8 * sin(anim_t * 9.0)
		glow_mat.emission_energy_multiplier = pulse
	# arms: slight follow of the gun (bottom of screen anchored); the left arm rises with the gun during cast
	if arm_r != null:
		arm_r.position = Vector3(0.0, 0.0, 0.0) + Vector3(sway.x * 0.6, breathe_y * 0.5 - recoil_offset * 0.05, recoil_offset * 0.06)
	if arm_l != null:
		var l_off: Vector3 = Vector3(sway.x * 0.5, breathe_y * 0.4 - recoil_offset * 0.04, recoil_offset * 0.05)
		if cast_t > 0.0 and cast_dur > 0.0:
			var env2: float = sin(clampf(1.0 - cast_t / cast_dur, 0.0, 1.0) * PI)
			l_off += Vector3(-0.06 * env2, 0.10 * env2, 0.0)
		arm_l.position = l_off
	_update_shells(dt)
	_update_smoke(dt)


func _spawn_shell() -> void:
	if gun == null or not is_inside_tree():
		return
	var mesh := CylinderMesh.new()
	mesh.top_radius = 0.008
	mesh.bottom_radius = 0.008
	mesh.height = 0.030
	mesh.radial_segments = 8
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(1.0, 0.78, 0.30)
	mat.metallic = 0.85
	mat.roughness = 0.25
	mat.emission_enabled = true
	mat.emission = Color(1.0, 0.65, 0.2)
	mat.emission_energy_multiplier = 0.6
	var mi := MeshInstance3D.new()
	mi.name = "Shell"
	mi.mesh = mesh
	mi.material_override = mat
	var start: Vector3 = gun.global_position + Vector3(0.05, 0.06, -0.05)
	if camera != null:
		# eject from the right side of the camera
		start = camera.global_position + camera.global_transform.basis.x * 0.32 + camera.global_transform.basis.y * (-0.16) + (-camera.global_transform.basis.z) * 0.55
	get_tree().current_scene.add_child(mi) if get_tree() != null and get_tree().current_scene != null else add_child(mi)
	mi.global_position = start
	var right: Vector3 = Vector3(1, 0, 0)
	var back: Vector3 = Vector3(0, 0, 1)
	if camera != null:
		right = camera.global_transform.basis.x
		back = camera.global_transform.basis.z
	var vel: Vector3 = right * _rng.randf_range(1.5, 2.4) + back * _rng.randf_range(0.6, 1.2) + Vector3(0, 1.6, 0)
	mi.scale = Vector3.ONE * 1.6
	shells.append({"node": mi, "vel": vel, "life": 0.95, "max": 0.95, "spin": Vector3(_rng.randf_range(8, 16), _rng.randf_range(5, 10), _rng.randf_range(4, 9))})
	max_shells_alive = maxi(max_shells_alive, shells.size())


func _spawn_smoke() -> void:
	if not is_inside_tree() or get_tree() == null or get_tree().current_scene == null:
		return
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mat.albedo_color = Color(base_glow_color.r * 0.5 + 0.5, base_glow_color.g * 0.5 + 0.5, base_glow_color.b * 0.5 + 0.5, 0.55)
	mat.albedo_texture = _ring_tex()
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	mat.billboard_keep_scale = true
	mat.no_depth_test = true
	var mi := MeshInstance3D.new()
	mi.name = "SmokeRing"
	var q := QuadMesh.new()
	q.size = Vector2(0.18, 0.18)
	mi.mesh = q
	mi.material_override = mat
	get_tree().current_scene.add_child(mi)
	var fwd: Vector3 = Vector3(0, 0, -1)
	if camera != null:
		fwd = -camera.global_transform.basis.z
	mi.global_position = muzzle_world_pos() + fwd * 0.12
	mi.scale = Vector3.ONE * 0.6
	smoke.append({"node": mi, "life": 0.32, "max": 0.32, "mat": mat, "vel": fwd * 2.2})


func _update_shells(dt: float) -> void:
	var keep: Array = []
	for s in shells:
		s["life"] = float(s["life"]) - dt
		var n: MeshInstance3D = s["node"]
		if float(s["life"]) <= 0.0 or n == null or not is_instance_valid(n):
			if n != null and is_instance_valid(n):
				if n.get_parent() != null:
					n.get_parent().remove_child(n)
				n.free()
			continue
		var v: Vector3 = s["vel"]
		v.y -= 9.8 * dt
		s["vel"] = v
		n.global_position += v * dt
		var sp: Vector3 = s["spin"]
		n.rotation += sp * dt
		keep.append(s)
	shells = keep


func _update_smoke(dt: float) -> void:
	var keep: Array = []
	for s in smoke:
		s["life"] = float(s["life"]) - dt
		var n: MeshInstance3D = s["node"]
		if float(s["life"]) <= 0.0 or n == null or not is_instance_valid(n):
			if n != null and is_instance_valid(n):
				if n.get_parent() != null:
					n.get_parent().remove_child(n)
				n.free()
			continue
		var u: float = 1.0 - float(s["life"]) / float(s["max"])
		n.global_position += (s["vel"] as Vector3) * dt
		n.scale = Vector3.ONE * (0.6 + 2.4 * u)
		var m: StandardMaterial3D = s["mat"]
		m.albedo_color.a = 0.55 * (1.0 - u)
		keep.append(s)
	smoke = keep


func clear_transient() -> void:
	# Remove any lingering shells / smoke (round transitions, restart, quit to title).
	for s in shells:
		var n = s["node"]
		if n != null and is_instance_valid(n):
			if n.get_parent() != null:
				n.get_parent().remove_child(n)
			n.free()
	shells = []
	for s2 in smoke:
		var n2 = s2["node"]
		if n2 != null and is_instance_valid(n2):
			if n2.get_parent() != null:
				n2.get_parent().remove_child(n2)
			n2.free()
	smoke = []
	recoil_offset = 0.0
	recoil_vel = 0.0
	flash_t = 0.0
	reload_t = 0.0
	cast_t = 0.0
	hit_t = 0.0
	if muzzle_flash != null:
		muzzle_flash.visible = false
	if muzzle_light != null:
		muzzle_light.light_energy = 0.0
	if hit_ring != null:
		hit_ring.visible = false
