extends Node3D
# WordShot muse rig: shows the chosen AI-moe girl in the scene — large live preview on
# the select stage, a left-foreground companion during play, and a title/result mascot.
# Falls back to a capsule placeholder if the GLB is missing, and never crashes.

const Cfg = preload("res://scripts/game_config.gd")

const BASE_SCALE_PLAY := 0.96
const BASE_SCALE_SELECT := 1.24
const BASE_SCALE_TITLE := 0.98
const M3_MODEL_SCALE := 1.36         # AI-parkour renders are 1.10 m tall; match prior 1.50 m stage presence
# GLB front is +Z and the camera sits at +Z looking toward -Z, so rotation.y = 0 faces the player.
const ROT_PLAY := 0.34              # slightly turned toward the centre of the stage
const ROT_SELECT := -0.34
const ROT_TITLE := -0.24

var model_root: Node3D
var pivot: Node3D
var muse: Node3D = null
var has_muse_asset := false
var ring: MeshInstance3D
var ring_mat: StandardMaterial3D
var ring2: MeshInstance3D
var halo: MeshInstance3D
var halo_mat: StandardMaterial3D
var glow_light: OmniLight3D
var aura: MeshInstance3D
var aura_mat: StandardMaterial3D
var mode: String = "title"
var base_scale: float = 1.0
var base_accent: Color = Color(0.10, 0.85, 1.0)
var base_color: Color = Color(1.0, 0.45, 0.08)
var cheer: bool = false
var _talk_pulse: float = 0.0
var _cheer_t: float = 0.0
var _pop_t: float = 0.0


func _ready() -> void:
	pivot = Node3D.new()
	pivot.name = "Pivot"
	add_child(pivot)
	model_root = Node3D.new()
	model_root.name = "ModelRoot"
	pivot.add_child(model_root)
	# neon floor ring under the muse
	ring_mat = StandardMaterial3D.new()
	ring_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	ring_mat.albedo_color = Color(0.3, 0.9, 1.0)
	ring_mat.albedo_texture = _ring_tex()
	ring_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	ring_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	ring_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	var q := QuadMesh.new()
	q.size = Vector2(2.6, 2.6)
	ring = MeshInstance3D.new()
	ring.name = "Ring"
	ring.mesh = q
	ring.material_override = ring_mat
	ring.rotation.x = -PI * 0.5
	ring.position = Vector3(0.0, 0.035, 0.0)
	add_child(ring)
	ring2 = MeshInstance3D.new()
	ring2.name = "Ring2"
	ring2.mesh = q
	ring2.material_override = ring_mat
	ring2.rotation.x = -PI * 0.5
	ring2.position = Vector3(0.0, 0.045, 0.0)
	ring2.scale = Vector3(0.62, 0.62, 0.62)
	add_child(ring2)
	# soft additive aura sprite behind the character
	aura_mat = StandardMaterial3D.new()
	aura_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	aura_mat.albedo_color = Color(0.3, 0.9, 1.0, 0.55)
	aura_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	aura_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	aura_mat.albedo_texture = _radial_tex()
	aura_mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	aura_mat.billboard_keep_scale = true
	aura_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	var aq := QuadMesh.new()
	aq.size = Vector2(3.4, 3.4)
	aura = MeshInstance3D.new()
	aura.name = "Aura"
	aura.mesh = aq
	aura.material_override = aura_mat
	aura.position = Vector3(0.0, 0.95, -0.35)
	add_child(aura)
	# key/fill lights so the muse reads clearly against the night sky
	glow_light = OmniLight3D.new()
	glow_light.name = "MuseLight"
	glow_light.position = Vector3(0.35, 2.45, 1.45)
	glow_light.light_color = Color(1.0, 0.96, 0.92)
	glow_light.light_energy = 2.6
	glow_light.omni_range = 6.0
	glow_light.omni_attenuation = 1.2
	glow_light.shadow_enabled = false
	add_child(glow_light)
	# rim light behind the muse with the hero accent
	halo_mat = StandardMaterial3D.new()
	halo_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	halo_mat.albedo_color = Color(0.3, 0.9, 1.0, 0.8)
	halo_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	halo_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	halo_mat.albedo_texture = _ring_tex()
	halo_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	var hq := QuadMesh.new()
	hq.size = Vector2(2.9, 2.9)
	halo = MeshInstance3D.new()
	halo.name = "Halo"
	halo.mesh = hq
	halo.material_override = halo_mat
	halo.position = Vector3(0.0, 1.05, -0.55)
	add_child(halo)


func _ring_tex() -> GradientTexture2D:
	var g := Gradient.new()
	g.offsets = PackedFloat32Array([0.0, 0.30, 0.52, 0.66, 0.78, 0.86, 0.93, 1.0])
	g.colors = PackedColorArray([
		Color(1, 1, 1, 0.0), Color(1, 1, 1, 0.0), Color(1, 1, 1, 0.30), Color(1, 1, 1, 0.0),
		Color(1, 1, 1, 0.0), Color(1, 1, 1, 0.95), Color(1, 1, 1, 0.35), Color(1, 1, 1, 0.0),
	])
	var t := GradientTexture2D.new()
	t.gradient = g
	t.width = 256
	t.height = 256
	t.fill = GradientTexture2D.FILL_RADIAL
	t.fill_from = Vector2(0.5, 0.5)
	t.fill_to = Vector2(1.0, 0.5)
	return t


func _radial_tex() -> GradientTexture2D:
	var g := Gradient.new()
	g.offsets = PackedFloat32Array([0.0, 0.30, 0.62, 1.0])
	g.colors = PackedColorArray([Color(1, 1, 1, 0.75), Color(1, 1, 1, 0.32), Color(1, 1, 1, 0.08), Color(1, 1, 1, 0.0)])
	var t := GradientTexture2D.new()
	t.gradient = g
	t.width = 128
	t.height = 128
	t.fill = GradientTexture2D.FILL_RADIAL
	t.fill_from = Vector2(0.5, 0.5)
	t.fill_to = Vector2(1.0, 0.5)
	return t


func _make_placeholder(accent: Color) -> Node3D:
	# Fallback so the game still runs when a hero GLB is missing.
	var root := Node3D.new()
	var mi := MeshInstance3D.new()
	var cap := CapsuleMesh.new()
	cap.radius = 0.30
	cap.height = 1.35
	mi.mesh = cap
	mi.position = Vector3(0.0, 0.675, 0.0)
	var pm := StandardMaterial3D.new()
	pm.albedo_color = Color(0.92, 0.94, 0.98)
	pm.emission_enabled = true
	pm.emission = accent
	pm.emission_energy_multiplier = 0.5
	mi.material_override = pm
	root.add_child(mi)
	var head := MeshInstance3D.new()
	var sph := SphereMesh.new()
	sph.radius = 0.36
	sph.height = 0.72
	head.mesh = sph
	head.position = Vector3(0.0, 1.42, 0.0)
	head.material_override = pm
	root.add_child(head)
	return root


func set_muse(muse_node: Node3D, accent: Color = Color(0.1, 0.85, 1.0), primary: Color = Color(1.0, 0.45, 0.08)) -> void:
	if muse != null and is_instance_valid(muse):
		if muse.get_parent() != null:
			muse.get_parent().remove_child(muse)
		muse.queue_free()
	if muse_node == null:
		muse = _make_placeholder(accent)
		has_muse_asset = false
	else:
		muse = muse_node
		has_muse_asset = true
	muse.name = "MuseModel"
	muse.rotation = Vector3.ZERO
	muse.position = Vector3.ZERO
	# The finished AI-parkour GLBs already use +Z as character-front, which is
	# the same convention as the old WordShot roster. A positive scale keeps
	# the model upright and facing the stage camera.
	muse.scale = Vector3.ONE * M3_MODEL_SCALE
	_apply_m3_materials(muse)
	model_root.add_child(muse)
	base_accent = accent
	base_color = primary
	_pop_t = 0.35
	_apply_colors()


func model_facing_world() -> Vector3:
	# M3 source renders use local +Z as the front. The basis column rotates that
	# identity-facing vector through every stage pose for repeatable checks.
	if muse == null or not is_instance_valid(muse):
		return Vector3.ZERO
	return (muse.global_transform.basis.z / maxf(muse.global_transform.basis.z.length(), 0.0001)).normalized()


func model_up_world() -> Vector3:
	if muse == null or not is_instance_valid(muse):
		return Vector3.ZERO
	return (muse.global_transform.basis.y / maxf(muse.global_transform.basis.y.length(), 0.0001)).normalized()


func _apply_m3_materials(node: Node) -> void:
	# The finished AI-parkour atlases already contain authored toon shading.
	# Render those exact colors unlit so WordShot's rotating magenta/cyan stage
	# fills cannot recolour orange cloth purple or change character identity.
	if node is MeshInstance3D:
		var mi := node as MeshInstance3D
		if mi.mesh != null:
			for surface in mi.mesh.get_surface_count():
				var source_mat: Material = mi.get_active_material(surface)
				if source_mat is BaseMaterial3D:
					var mat := source_mat as BaseMaterial3D
					mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
					# AI-parkour's authoring files carry auxiliary COLOR_0 data.
					# Godot's generic glTF import multiplies it into albedo, which
					# recolours Claude's orange cloth purple; the finished render
					# and intended identity are defined by the base-color atlas.
					mat.vertex_color_use_as_albedo = false
	for child in node.get_children():
		_apply_m3_materials(child)


func _apply_colors() -> void:
	var a: Color = base_accent
	ring_mat.albedo_color = Color(a.r, a.g, a.b, 0.95)
	halo_mat.albedo_color = Color(base_color.r, base_color.g, base_color.b, 0.75)
	aura_mat.albedo_color = Color(a.r * 0.7 + base_color.r * 0.3, a.g * 0.7 + base_color.g * 0.3, a.b * 0.7 + base_color.b * 0.3, 0.55)
	glow_light.light_color = Color(1.0, 0.96, 0.92).lerp(a, 0.25)


func set_mode(m: String) -> void:
	mode = m
	match mode:
		"select":
			base_scale = BASE_SCALE_SELECT
			pivot.rotation.y = ROT_SELECT
			ring.scale = Vector3(1.22, 1.22, 1.22)
			ring2.scale = Vector3(0.74, 0.74, 0.74)
			halo.position = Vector3(0.0, 1.25, -0.75)
			halo.scale = Vector3(1.25, 1.25, 1.25)
			aura.position = Vector3(0.0, 1.15, -0.40)
			aura.scale = Vector3(1.25, 1.25, 1.25)
			glow_light.position = Vector3(0.55, 2.7, 2.2)
			glow_light.light_energy = 1.15
			glow_light.omni_range = 7.0
		"play":
			base_scale = BASE_SCALE_PLAY
			pivot.rotation.y = ROT_PLAY
			ring.scale = Vector3(0.86, 0.86, 0.86)
			ring2.scale = Vector3(0.52, 0.52, 0.52)
			halo.position = Vector3(0.0, 1.05, -0.55)
			halo.scale = Vector3(0.9, 0.9, 0.9)
			aura.position = Vector3(0.0, 0.95, -0.35)
			aura.scale = Vector3(0.95, 0.95, 0.95)
			glow_light.position = Vector3(0.45, 2.5, 1.7)
			glow_light.light_energy = 0.85
			glow_light.omni_range = 6.5
		_:
			base_scale = BASE_SCALE_TITLE
			pivot.rotation.y = ROT_TITLE
			ring.scale = Vector3(1.0, 1.0, 1.0)
			ring2.scale = Vector3(0.6, 0.6, 0.6)
			halo.position = Vector3(0.0, 1.1, -0.6)
			halo.scale = Vector3(1.05, 1.05, 1.05)
			aura.position = Vector3(0.0, 1.0, -0.38)
			aura.scale = Vector3(1.05, 1.05, 1.05)
			glow_light.position = Vector3(0.45, 2.6, 1.9)
			glow_light.light_energy = 1.0
			glow_light.omni_range = 6.5
	_pop_t = 0.25


func set_cheer(on: bool) -> void:
	cheer = on
	_cheer_t = 0.0


func pulse_talk() -> void:
	_talk_pulse = 1.0


func animate(t: float, dt: float, flying: bool = false) -> void:
	if muse == null:
		return
	_pop_t = max(0.0, _pop_t - dt)
	_talk_pulse = max(0.0, _talk_pulse - dt * 1.5)
	_cheer_t += dt
	var pop: float = 1.0 + 0.10 * sin(clamp(_pop_t / 0.35, 0.0, 1.0) * PI)
	# gentle idle sway / breathing
	var breathe: float = 1.0 + 0.012 * sin(t * 1.8)
	var bob_y: float = sin(t * 1.8) * 0.015
	var tilt: float = sin(t * 0.9) * 0.05
	var hop: float = 0.0
	var cheer_rot: float = 0.0
	if cheer and mode == "play":
		hop = abs(sin(_cheer_t * 4.2)) * 0.11
		cheer_rot = sin(_cheer_t * 4.2) * 0.10
	pivot.position = Vector3(0.0, bob_y + hop, 0.0)
	pivot.scale = Vector3.ONE * base_scale * pop
	pivot.rotation.z = tilt
	pivot.rotation.x = cheer_rot
	# spin the floor rings and pulse the halo
	ring.rotation.z = t * 0.6
	ring2.rotation.z = -t * 0.9
	var pulse: float = 0.82 + 0.18 * sin(t * 2.4) + 0.25 * _talk_pulse
	ring_mat.albedo_color = Color(base_accent.r, base_accent.g, base_accent.b, min(1.0, 0.95 * pulse))
	halo.scale = Vector3(1.0, 1.0, 1.0) * (1.0 + 0.04 * sin(t * 2.0)) * (1.25 if mode == "select" else (0.9 if mode == "play" else 1.05))
	halo_mat.albedo_color = Color(base_color.r, base_color.g, base_color.b, 0.55 + 0.25 * _talk_pulse)
	aura_mat.albedo_color = Color(base_accent.r * 0.7 + base_color.r * 0.3, base_accent.g * 0.7 + base_color.g * 0.3, base_accent.b * 0.7 + base_color.b * 0.3, 0.42 + 0.22 * sin(t * 1.7) + 0.2 * _talk_pulse)
