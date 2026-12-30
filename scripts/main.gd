extends Node3D
# WORD SHOT (台词射击) — English movie-quote fill-in-the-blank 3D shooting gallery.
# Godot 4.8 (Forward+). Everything in the scene is built procedurally in GDScript;
# hero GLBs and all audio (WAV/OGG) are loaded at runtime with no editor import step.

const Cfg = preload("res://scripts/game_config.gd")
const Quotes = preload("res://scripts/quotes_data.gd")
const Fonts = preload("res://scripts/fonts.gd")
const MuseRigScript = preload("res://scripts/player_rig.gd")
const FirstPersonRigScript = preload("res://scripts/first_person_rig.gd")
const UIScript = preload("res://scripts/ui.gd")
const VoiceMgrScript = preload("res://scripts/voice_mgr.gd")
const SelfTestScript = preload("res://scripts/selftest.gd")
const ShotsScript = preload("res://scripts/shots.gd")

enum GameState { TITLE, PLAY, PAUSED, RESULT, SELECT, COLLECTION }
enum RoundPhase { INTRO, FLYING, RESOLVED }

const SAVE_DEFAULT := "user://word_shooter_save.cfg"
const SAVE_SELFTEST := "user://word_shooter_selftest_save.cfg"
const SAVE_SHOTS := "user://word_shooter_shots_save.cfg"
const SAVE_SECTION := "progress"

const GATE_Z := -30.0
const STAGE_HALF_W := 6.5
const STAGE_Z_NEAR := 3.0
const STAGE_Z_FAR := -44.0
const MUSE_POS_PLAY := Vector3(-2.42, 0.0, -2.9)
const MUSE_POS_TITLE := Vector3(1.92, 0.0, -3.0)
const MUSE_POS_SELECT := Vector3(1.78, 0.0, -3.3)

# ---- mode flags
var selftest_mode := false
var shots_mode := false
var debug_no_mouse_warp := false      # shots/selftest: never warp the OS mouse
var mouse_capture_enabled := true
var save_path: String = SAVE_DEFAULT

# ---- persistent progress
var hero_id: String = Cfg.HERO_DEFAULT
var hero: Dictionary = {}
var _saved_hero_id: String = Cfg.HERO_DEFAULT
var difficulty_id: String = Cfg.DIFFICULTY_DEFAULT
var difficulty: Dictionary = {}
var _saved_difficulty_id: String = Cfg.DIFFICULTY_DEFAULT
var best_scores: Dictionary = {"easy": 0, "normal": 0, "hard": 0}
var best_combo: int = 0
var learned: Array = []               # quote ids already answered correctly (persisted)

# ---- state machine
var state: int = GameState.TITLE
var round_phase: int = RoundPhase.INTRO
var title_time := 0.0
var anim_time := 0.0
var select_index: int = 0
var collection_page: int = 0
var collection_filter_learned: bool = false

# ---- run state
var rng := RandomNumberGenerator.new()
var run_seed: int = 0
var round_index: int = 0                # 0-based current round
var deck: Array = []                    # 8 quotes for this run
var quote: Dictionary = {}              # current quote
var round_history: Array = []           # [{quote, outcome: "success"|"perfect"|"hit", ...}]
var phase_t: float = 0.0
var phase_dur: float = 0.0
var words: Array = []                   # flying words: dicts (see _spawn_words)
var word_root: Node3D
var words_remaining: int = 0
var words_resolved: bool = false

var hp: int = 5
var hp_max: int = 5
var shield: int = 0
var shield_max: int = 0
var mag: int = 6
var mag_max: int = 6
var reload_t: float = 0.0               # remaining reload time (0 = not reloading)
var reload_total: float = 1.0
var reload_count: int = 0

var score: int = 0
var combo: int = 0
var combo_max: int = 0
var correct_rounds: int = 0
var perfect_rounds: int = 0
var hit_rounds: int = 0
var shots_fired: int = 0
var shots_hit: int = 0                  # shots that hit ANY word (correct or wrong)
var wrong_shots: int = 0
var missed_shots: int = 0
var shield_breaks: int = 0
var round_clean: bool = true            # no wrong shot and no miss this round
var round_outcome: String = ""          # "", "success", "perfect", "hit"
var round_points_last: int = 0
var paused_from_phase: int = RoundPhase.FLYING
var pause_time: float = 0.0
var result_data: Dictionary = {}
var new_record: bool = false
var prev_best: int = 0
var last_played_quote: Dictionary = {}

# ---- aim / camera
var aim_yaw: float = 0.0                # virtual aim (mouse-driven target)
var aim_pitch: float = 0.0
var cam_yaw: float = 0.0                # smoothed view angles applied to camera
var cam_pitch: float = 0.0
var shots_fired_fx: float = 0.0         # muzzle flash timer
var cam_kick: float = 0.0
var cam_shake: float = 0.0
var hit_flash_t: float = 0.0            # red/cyan screen flash on hit
var shield_flash_t: float = 0.0
var record_flash_t: float = 0.0
var mouse_delta_captured := false

# ---- audio
var bgm_a: AudioStreamPlayer
var bgm_b: AudioStreamPlayer
var bgm_key: String = ""
var bgm_fade: float = 1.0
var bgm_paused: bool = false
var _bgm_streams: Dictionary = {}
var bgm_streams_loaded: int = 0
var sfx: Dictionary = {}
var sfx_counts: Dictionary = {}
var sfx_missing: Array = []
var sfx_calls: Dictionary = {}          # every play_sfx attempt incl. missing files (logic tests)
var last_sfx: String = ""
var sfx_last_frame: int = -1
var sfx_last_usec: int = 0
var voice: VoiceMgrScript = null
# P1: full English line read by a clear narrator voice after a correct answer
var quote_player: AudioStreamPlayer
var quote_cache: Dictionary = {}
var _quote_play_counts: Dictionary = {}
var quote_path_used: String = ""         # last quote path resolved (hero or generic)
var quote_stream_path: String = ""       # AudioStream.resource_path of the loaded stream (selftest)
var quote_len: float = 0.0               # length of the current round's quote line (0 = none)
var quote_is_hero_voice: bool = false    # true when the hero-specific read was used
var _quote_stream_cache_hero: Dictionary = {}
var music_on := true
var sfx_on := true
var voice_on := true

# ---- nodes
var world_env: Environment
var camera: Camera3D
var stage_root: Node3D
var decor_root: Node3D
var gate_root: Node3D
var gate_ring_mat: StandardMaterial3D
var particles_root: Node3D
var dust: Array = []
var burst_pool: Array = []              # reusable CPUParticles3D one-shot emitters
var shock_ring_pool: Array = []         # reusable ring meshes + materials
var fragment_label_pool: Array = []     # reusable Label3D glyph fragments
var shard_pool: Array = []              # reusable additive shard quads
var muse_rig: Node3D
var gun_root: Node3D                     # == first_person_rig.gun (kept for convenience)
var fp_rig: Node3D                       # scripts/first_person_rig.gd
var gun_trail: MeshInstance3D
var gun_trail_mat: StandardMaterial3D
var gun_trail2: MeshInstance3D
var gun_trail2_mat: StandardMaterial3D
var gun_sway := Vector2.ZERO
# ---- v2 feel / juice state
var hitstop_t: float = 0.0              # seconds of logic freeze (real time)
var bullet_t: float = 0.0               # PERFECT bullet-time remaining (real time)
var time_scale_mul: float = 1.0         # gameplay speed multiplier (0.25 during bullet time, 1.0 otherwise)
var fov_pulse: float = 0.0              # extra FOV degrees, decays to 0
var hitmarker_t: float = 0.0
var hitmarker_kind: String = ""
var hitmarker_count: int = 0
var floater_count: int = 0
var fx_list: Array = []                 # FX nodes (letters, rings, fragments): self-reaped
var hover_word_idx: int = -1
var last_hit_pos: Vector3 = Vector3.ZERO
var last_shot_dir: Vector3 = Vector3(0, 0, -1)
var last_shot_origin: Vector3 = Vector3.ZERO
var last_tracer_dist: float = 0.0
var fire_buffer_t: float = 0.0          # F/LMB input memory across hitstop/reload
var ult_buffer_t: float = 0.0           # F/RMB input memory across hitstop/cast lock
# ---- still moment
var still_active: bool = false
var still_quote_id: String = ""
var still_has_image: bool = false
var still_t: float = 0.0
var still_dur: float = 1.8
var still_texture: Texture2D = null
var _still_cache: Dictionary = {}
var still_fallback_shown: bool = false
# ---- ultimate state
var ult_energy: int = 0
var ult_active_id: String = ""
var ult_time_left: float = 0.0
var ult_dur: float = 0.0
var ult_cast_lock: float = 0.0
var ult_cutin_t: float = 0.0
var ult_cutin_dur: float = 1.25
var ult_cast_count: int = 0
var ult_round_score_mul: float = 1.0    # blaze: 1.5 for the round in which the ult was cast
var ult_bolt_gold: bool = false         # volt: golden arc tracer flag
var ult_ready_announced: bool = false
var ult_hud_prompt: bool = false
var ult_trigger_log: Array = []          # audio/cut-in/frame evidence for M3 tests
# ---- reload sfx staging
var reload_sfx_in_done: bool = false
var reload_sfx_rack_done: bool = false
var _mira_cap_applied: bool = false
var _echo_cap_applied: bool = false
var last_energy_gain: int = 0
var _last_hit_kind: String = ""
var _rng := RandomNumberGenerator.new()
var ui: CanvasLayer
var _asset_cache: Dictionary = {}
var _theme_mats: Array = []


# ============================================================ lifecycle

func _ready() -> void:
	var args: PackedStringArray = OS.get_cmdline_user_args()
	for a in args:
		if a == "--selftest":
			selftest_mode = true
		elif a == "--shots":
			shots_mode = true
	if selftest_mode:
		save_path = SAVE_SELFTEST
		debug_no_mouse_warp = true
	elif shots_mode:
		save_path = SAVE_SHOTS
		debug_no_mouse_warp = true
	else:
		save_path = SAVE_DEFAULT
	if shots_mode:
		print("READY_BEGIN uptime_ms=%d" % Time.get_ticks_msec())
	load_progress()
	_build_world()
	_setup_audio()
	_setup_ui()
	if shots_mode:
		print("READY_END uptime_ms=%d" % Time.get_ticks_msec())
	_enter_title(true)
	_audio_selfcheck()
	mouse_capture_enabled = true
	_set_mouse_captured(false)
	if selftest_mode:
		call_deferred("_run_selftest_mode")
		return
	if shots_mode:
		call_deferred("_run_shots_mode")
		return
	_start_bgm("title")


func _run_selftest_mode() -> void:
	SelfTestScript.run(self)


func _run_shots_mode() -> void:
	ShotsScript.run(self)


func _process(delta: float) -> void:
	if selftest_mode or shots_mode:
		return
	var dt: float = min(delta, 0.05)
	anim_time += dt
	match state:
		GameState.TITLE:
			title_time += dt
			_tick_audio(dt)
			ui.tick(dt)
			refresh_visuals(dt, false)
			_start_bgm("title")
		GameState.SELECT:
			title_time += dt
			_tick_audio(dt)
			ui.tick(dt)
			refresh_visuals(dt, false)
			_start_bgm("title")
		GameState.COLLECTION:
			title_time += dt
			_tick_audio(dt)
			ui.tick(dt)
			refresh_visuals(dt, false)
			_start_bgm("title")
		GameState.PLAY:
			advance(dt, true)
		GameState.PAUSED:
			pause_time += dt
			_tick_audio(dt)
			ui.tick(dt)
			_apply_camera(0.0, true)
		GameState.RESULT:
			title_time += dt
			_tick_audio(dt)
			ui.tick(dt)
			refresh_visuals(dt, false)
			_start_bgm("result")


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		if state == GameState.PLAY and not selftest_mode and not shots_mode:
			toggle_pause()
	elif what == NOTIFICATION_WM_MOUSE_EXIT:
		pass


func _exit_tree() -> void:
	_shutdown_audio()
	mouse_capture_enabled = true
	_set_mouse_captured(false)
	if voice != null and voice.player != null and is_instance_valid(voice.player):
		voice.player.stop()
		voice.player.stream = null
	if quote_player != null and is_instance_valid(quote_player):
		quote_player.stop()
		quote_player.stream = null
	quote_cache.clear()
	if voice != null:
		voice.cache.clear()
		voice = null
	if muse_rig != null and muse_rig.muse != null and is_instance_valid(muse_rig.muse):
		if muse_rig.muse.get_parent() != null:
			muse_rig.muse.get_parent().remove_child(muse_rig.muse)
		muse_rig.muse.free()
		muse_rig.muse = null
	_clear_words()
	_clear_particles()
	_clear_fx()
	if fp_rig != null and is_instance_valid(fp_rig):
		fp_rig.clear_transient()
	_still_cache.clear()
	for k in _asset_cache.keys():
		var n = _asset_cache[k]
		if n != null and n is Node and is_instance_valid(n):
			(n as Node).free()
	_asset_cache.clear()


# ============================================================ persistence

func default_progress() -> Dictionary:
	return {
		"hero": Cfg.HERO_DEFAULT, "difficulty": Cfg.DIFFICULTY_DEFAULT,
		"best_easy": 0, "best_normal": 0, "best_hard": 0, "best_combo": 0, "learned": [],
	}


func load_progress() -> Dictionary:
	var cfg := ConfigFile.new()
	var err: int = cfg.load(save_path)
	var p: Dictionary = default_progress()
	if err == OK:
		var hid: String = str(cfg.get_value(SAVE_SECTION, "hero", Cfg.HERO_DEFAULT))
		if Cfg.ROSTER.has(hid):
			p["hero"] = hid
		var did: String = str(cfg.get_value(SAVE_SECTION, "difficulty", Cfg.DIFFICULTY_DEFAULT))
		if Cfg.DIFFICULTY.has(did):
			p["difficulty"] = did
		for k in ["best_easy", "best_normal", "best_hard", "best_combo"]:
			p[k] = maxi(0, int(cfg.get_value(SAVE_SECTION, k, 0)))
		var lr = cfg.get_value(SAVE_SECTION, "learned", "")
		var arr: Array = []
		var parts: PackedStringArray = str(lr).split(",", false)
		for s in parts:
			var qid: String = s.strip_edges()
			if qid != "" and Quotes.quote_index(qid) >= 0 and not arr.has(qid):
				arr.append(qid)
		p["learned"] = arr
	apply_progress(p)
	return p


func apply_progress(p: Dictionary) -> void:
	hero_id = str(p.get("hero", Cfg.HERO_DEFAULT))
	if not Cfg.ROSTER.has(hero_id):
		hero_id = Cfg.HERO_DEFAULT
	_saved_hero_id = hero_id
	hero = Cfg.get_hero(hero_id)
	difficulty_id = str(p.get("difficulty", Cfg.DIFFICULTY_DEFAULT))
	if not Cfg.DIFFICULTY.has(difficulty_id):
		difficulty_id = Cfg.DIFFICULTY_DEFAULT
	_saved_difficulty_id = difficulty_id
	difficulty = Cfg.get_difficulty(difficulty_id)
	best_scores = {
		"easy": int(p.get("best_easy", 0)), "normal": int(p.get("best_normal", 0)), "hard": int(p.get("best_hard", 0)),
	}
	best_combo = int(p.get("best_combo", 0))
	learned = []
	for qid in p.get("learned", []):
		if Quotes.quote_index(str(qid)) >= 0 and not learned.has(str(qid)):
			learned.append(str(qid))


func save_progress() -> int:
	var cfg := ConfigFile.new()
	cfg.set_value(SAVE_SECTION, "hero", hero_id)
	cfg.set_value(SAVE_SECTION, "difficulty", difficulty_id)
	cfg.set_value(SAVE_SECTION, "best_easy", int(best_scores.get("easy", 0)))
	cfg.set_value(SAVE_SECTION, "best_normal", int(best_scores.get("normal", 0)))
	cfg.set_value(SAVE_SECTION, "best_hard", int(best_scores.get("hard", 0)))
	cfg.set_value(SAVE_SECTION, "best_combo", best_combo)
	cfg.set_value(SAVE_SECTION, "learned", ",".join(PackedStringArray(learned)))
	return cfg.save(save_path)


func save_hero(id: String) -> int:
	hero_id = id if Cfg.ROSTER.has(id) else Cfg.HERO_DEFAULT
	hero = Cfg.get_hero(hero_id)
	_saved_hero_id = hero_id
	return save_progress()


func save_difficulty(id: String) -> int:
	difficulty_id = id if Cfg.DIFFICULTY.has(id) else Cfg.DIFFICULTY_DEFAULT
	difficulty = Cfg.get_difficulty(difficulty_id)
	_saved_difficulty_id = difficulty_id
	return save_progress()


func is_learned(quote_id: String) -> bool:
	return learned.has(quote_id)


func learned_count() -> int:
	return learned.size()


# ============================================================ world building

func _make_neon(col: Color, energy: float = 2.4) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(col.r * 0.35, col.g * 0.35, col.b * 0.35, 1.0)
	m.roughness = 0.32
	m.metallic = 0.0
	m.emission_enabled = true
	m.emission = col
	m.emission_energy_multiplier = energy
	return m


func _make_dark(col: Color, metallic: float = 0.45, rough: float = 0.42) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.metallic = metallic
	m.roughness = rough
	return m


func _make_additive(col: Color, energy: float = 1.6) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.albedo_color = Color(col.r, col.g, col.b, 0.9)
	m.emission_enabled = true
	m.emission = col
	m.emission_energy_multiplier = energy
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	return m


func _radial_tex(stops: Array, size: int = 128) -> GradientTexture2D:
	var g := Gradient.new()
	var offs: PackedFloat32Array = PackedFloat32Array()
	var cols: PackedColorArray = PackedColorArray()
	for s in stops:
		offs.append(float(s[0]))
		cols.append(s[1])
	g.offsets = offs
	g.colors = cols
	var t := GradientTexture2D.new()
	t.gradient = g
	t.width = size
	t.height = size
	t.fill = GradientTexture2D.FILL_RADIAL
	t.fill_from = Vector2(0.5, 0.5)
	t.fill_to = Vector2(1.0, 0.5)
	return t


func _glow_tex(col: Color, hard: float = 0.0) -> GradientTexture2D:
	if hard > 0.0:
		return _radial_tex([[0.0, Color(1, 1, 1, 1)], [hard * 0.6, Color(1, 1, 1, 0.95)], [hard, Color(1, 1, 1, 0.0)], [1.0, Color(1, 1, 1, 0.0)]], 96)
	return _radial_tex([[0.0, Color(1, 1, 1, 1)], [0.25, Color(1, 1, 1, 0.62)], [0.55, Color(1, 1, 1, 0.20)], [1.0, Color(1, 1, 1, 0.0)]], 96)


func _add_mi(parent: Node, mesh: Mesh, mat: Material, pos: Vector3, node_name: String = "Mesh") -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = node_name
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	parent.add_child(mi)
	return mi


func _add_box(parent: Node, pos: Vector3, size: Vector3, mat: Material, node_name: String = "Box") -> MeshInstance3D:
	var bm := BoxMesh.new()
	bm.size = size
	return _add_mi(parent, bm, mat, pos, node_name)


func _add_cyl(parent: Node, pos: Vector3, r_top: float, r_bot: float, h: float, mat: Material, node_name: String = "Cyl", segs: int = 24, rot: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var cm := CylinderMesh.new()
	cm.top_radius = r_top
	cm.bottom_radius = r_bot
	cm.height = h
	cm.radial_segments = segs
	cm.rings = 1
	var mi := _add_mi(parent, cm, mat, pos, node_name)
	mi.rotation = rot
	return mi


func _add_torus(parent: Node, pos: Vector3, inner: float, outer: float, mat: Material, node_name: String = "Torus", rot: Vector3 = Vector3.ZERO, segs: int = 64) -> MeshInstance3D:
	var tm := TorusMesh.new()
	tm.inner_radius = inner
	tm.outer_radius = outer
	tm.rings = segs
	tm.ring_segments = 14
	var mi := _add_mi(parent, tm, mat, pos, node_name)
	mi.rotation = rot
	return mi


func _add_quad(parent: Node, pos: Vector3, size: Vector2, mat: Material, node_name: String = "Quad", rot: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var qm := QuadMesh.new()
	qm.size = size
	var mi := _add_mi(parent, qm, mat, pos, node_name)
	mi.rotation = rot
	return mi


func _build_world() -> void:
	_setup_environment()
	_setup_lights()
	stage_root = Node3D.new()
	stage_root.name = "Stage"
	add_child(stage_root)
	_build_stage()
	decor_root = Node3D.new()
	decor_root.name = "Decor"
	stage_root.add_child(decor_root)
	_build_decor()
	_build_gate()
	_build_particles()
	word_root = Node3D.new()
	word_root.name = "Words"
	add_child(word_root)
	_build_muse()
	_build_camera()
	_build_fp_rig()


func _setup_environment() -> void:
	world_env = Environment.new()
	var sky := Sky.new()
	var sky_shader: Shader = load("res://shaders/sky.gdshader")
	if sky_shader != null:
		var sm := ShaderMaterial.new()
		sm.shader = sky_shader
		sky.sky_material = sm
	else:
		var psm := ProceduralSkyMaterial.new()
		psm.sky_top_color = Color(0.02, 0.02, 0.08)
		psm.sky_horizon_color = Color(0.20, 0.06, 0.30)
		sky.sky_material = psm
	sky.radiance_size = Sky.RADIANCE_SIZE_32
	sky.process_mode = Sky.PROCESS_MODE_QUALITY
	world_env.sky = sky
	world_env.background_mode = Environment.BG_SKY
	world_env.background_energy_multiplier = 1.0
	world_env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	world_env.ambient_light_color = Color(0.34, 0.38, 0.62)
	world_env.ambient_light_energy = 0.52
	world_env.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
	world_env.tonemap_mode = Environment.TONE_MAPPER_ACES
	world_env.tonemap_exposure = 0.98
	world_env.glow_enabled = true
	world_env.glow_intensity = 0.42
	world_env.glow_strength = 0.95
	world_env.glow_bloom = 0.015
	world_env.glow_hdr_threshold = 1.05
	world_env.glow_hdr_scale = 1.5
	world_env.glow_blend_mode = Environment.GLOW_BLEND_MODE_ADDITIVE
	world_env.set("glow_levels/1", 0.0)
	world_env.set("glow_levels/2", 0.0)
	world_env.set("glow_levels/3", 1.0)
	world_env.set("glow_levels/4", 0.0)
	world_env.set("glow_levels/5", 0.0)
	world_env.set("glow_levels/6", 0.0)
	world_env.set("glow_levels/7", 0.0)
	world_env.fog_enabled = true
	world_env.fog_mode = Environment.FOG_MODE_EXPONENTIAL
	world_env.fog_light_color = Color(0.070, 0.040, 0.165)
	world_env.fog_light_energy = 0.75
	world_env.fog_density = 0.0068
	world_env.fog_sky_affect = 0.25
	world_env.fog_aerial_perspective = 0.15
	world_env.adjustment_enabled = true
	world_env.adjustment_brightness = 1.0
	world_env.adjustment_contrast = 1.06
	world_env.adjustment_saturation = 1.12

	var we := WorldEnvironment.new()
	we.name = "WorldEnvironment"
	we.environment = world_env
	add_child(we)


func _setup_lights() -> void:
	var sun := DirectionalLight3D.new()
	sun.name = "KeyLight"
	sun.rotation_degrees = Vector3(-52.0, 24.0, 0.0)
	sun.light_color = Color(0.74, 0.82, 1.0)
	sun.light_energy = 0.95
	sun.shadow_enabled = false
	add_child(sun)
	var fill := DirectionalLight3D.new()
	fill.name = "FillLight"
	fill.rotation_degrees = Vector3(-30.0, -150.0, 0.0)
	fill.light_color = Color(1.0, 0.42, 0.82)
	fill.light_energy = 0.55
	fill.shadow_enabled = false
	add_child(fill)
	# Stage spot from the player toward the word gate (lights the incoming words)
	var spot := OmniLight3D.new()
	spot.name = "StageLight"
	spot.position = Vector3(0.0, 5.2, -8.0)
	spot.light_color = Color(0.72, 0.86, 1.0)
	spot.light_energy = 1.25
	spot.omni_range = 26.0
	spot.omni_attenuation = 1.2
	spot.shadow_enabled = false
	add_child(spot)


func _build_stage() -> void:
	# Floor: dark glossy stage with bright runway lines converging toward the gate.
	var floor_mat := _make_dark(Color(0.035, 0.045, 0.105), 0.55, 0.22)
	_add_box(stage_root, Vector3(0.0, -0.05, -20.5), Vector3(STAGE_HALF_W * 2.0, 0.1, 47.0), floor_mat, "StageFloor")
	# ceiling / upper dark canopy (simple dark plane; the sky shows around it)
	# lane lines (emissive strips)
	var cyan := _make_neon(Color(0.12, 0.82, 1.0), 2.6)
	var magenta := _make_neon(Color(1.0, 0.25, 0.85), 2.4)
	var orange := _make_neon(Color(1.0, 0.55, 0.12), 2.4)
	for gx in [-7.0, -3.5, 3.5, 7.0]:
		_add_box(stage_root, Vector3(gx, 0.012, -20.0), Vector3(0.045, 0.02, 46.0), cyan if gx < 0 else magenta, "LaneLine")
	# center dashed runway (orange)
	for k in 22:
		var z: float = 2.0 - float(k) * 2.1
		_add_box(stage_root, Vector3(0.0, 0.014, z), Vector3(0.10, 0.02, 0.9), orange, "CenterDash")
	# stage side rails: low dark barrier + neon top strip on both sides (keeps the sky visible)
	for side in [-1, 1]:
		var sx2: float = float(side) * STAGE_HALF_W
		_add_box(stage_root, Vector3(sx2, 0.36, -20.5), Vector3(0.22, 0.62, 47.0), _make_dark(Color(0.05, 0.06, 0.13), 0.5, 0.4), "SideRail")
		_add_box(stage_root, Vector3(sx2 - float(side) * 0.12, 0.69, -20.5), Vector3(0.06, 0.06, 47.0), cyan if side < 0 else magenta, "SideRailNeon")
	# cross bars on the floor every 6 m (depth cue)
	for k in 8:
		var zc: float = -4.0 - float(k) * 5.0
		_add_box(stage_root, Vector3(0.0, 0.008, zc), Vector3(STAGE_HALF_W * 2.0 - 0.4, 0.012, 0.06), _make_neon(Color(0.45, 0.35, 1.0), 1.2), "CrossBar")


func _build_decor() -> void:
	# Pillars along both sides with neon rings and light tubes
	var cyan := _make_neon(Color(0.12, 0.82, 1.0), 1.9)
	var magenta := _make_neon(Color(1.0, 0.25, 0.85), 1.8)
	var orange := _make_neon(Color(1.0, 0.55, 0.12), 1.7)
	var purple := _make_neon(Color(0.58, 0.32, 1.0), 1.7)
	var pillar_mat := _make_dark(Color(0.055, 0.065, 0.14), 0.5, 0.35)
	var pillar_z: Array = [-2.5, -9.0, -15.5, -22.0, -28.5, -35.0]
	for i in pillar_z.size():
		var z: float = float(pillar_z[i])
		for side in [-1, 1]:
			var x: float = float(side) * 8.2
			var h: float = 10.5
			_add_box(decor_root, Vector3(x, h * 0.5, z), Vector3(0.85, h, 0.85), pillar_mat, "Pillar")
			var tint: Material = cyan if (i + (0 if side < 0 else 1)) % 2 == 0 else magenta
			# vertical neon strip facing the stage
			_add_box(decor_root, Vector3(x - float(side) * 0.44, h * 0.5, z), Vector3(0.06, h - 1.4, 0.10), tint, "PillarStrip")
			# rings
			for ry in [1.5, 4.2, 6.9]:
				_add_torus(decor_root, Vector3(x, float(ry), z), 0.55, 0.66, tint, "PillarRing", Vector3(PI * 0.5, 0.0, 0.0), 28)
			# base glow disc
			_add_cyl(decor_root, Vector3(x, 0.03, z), 1.0, 1.0, 0.04, _make_neon(Color(0.4, 0.3, 1.0), 1.4), "PillarBase", 24)
	# overhead arches spanning the stage
	for a_i in 5:
		var az: float = -5.5 - float(a_i) * 6.5
		var amat: Material = [cyan, magenta, orange, cyan, purple][a_i]
		_add_box(decor_root, Vector3(0.0, 9.6, az), Vector3(17.0, 0.42, 0.5), _make_dark(Color(0.06, 0.07, 0.15), 0.5, 0.4), "ArchBeam")
		_add_box(decor_root, Vector3(0.0, 9.34, az), Vector3(15.0, 0.10, 0.12), amat, "ArchNeon")
		for side in [-1, 1]:
			_add_box(decor_root, Vector3(float(side) * 8.3, 5.0, az), Vector3(0.5, 9.4, 0.5), _make_dark(Color(0.06, 0.07, 0.15), 0.5, 0.4), "ArchPost")
			_add_box(decor_root, Vector3(float(side) * 8.04, 5.0, az), Vector3(0.08, 9.0, 0.12), amat, "ArchPostNeon")
		# hanging neon orbs from the arches
		for ox in [-5.0, 0.0, 5.0]:
			_add_cyl(decor_root, Vector3(float(ox), 8.9, az), 0.03, 0.03, 0.7, _make_dark(Color(0.08, 0.08, 0.14), 0.4, 0.5), "OrbWire", 8)
			_add_mi(decor_root, SphereMesh.new(), _make_neon(Color(1.0, 0.85, 0.55), 1.6), Vector3(float(ox), 8.45, az), "Orb")
	# distant building silhouettes behind the gate
	var bldg_z: float = -49.0
	for b_i in 11:
		var bx: float = -13.0 + float(b_i) * 2.6
		var bh: float = 7.0 + 5.5 * abs(sin(float(b_i) * 1.7 + 0.6))
		var bw: float = 1.9 + 0.5 * abs(cos(float(b_i) * 2.3))
		var bmat := _make_dark(Color(0.045, 0.05, 0.11), 0.35, 0.5)
		_add_box(decor_root, Vector3(bx, bh * 0.5 - 1.0, bldg_z - float(b_i % 3) * 1.6), Vector3(bw, bh + 2.0, 1.2), bmat, "Building")
		# window rows
		var wcount: int = 3 + (b_i % 3)
		for wr in wcount:
			var wm: Material = _make_neon(Color(0.25, 0.72, 1.0) if (b_i + wr) % 3 != 0 else Color(1.0, 0.45, 0.88), 1.4)
			_add_box(decor_root, Vector3(bx, 2.6 + float(wr) * (bh - 3.0) / float(max(wcount, 1)) + 0.6, bldg_z - float(b_i % 3) * 1.6 + 0.63),
				Vector3(bw * 0.62, 0.10, 0.05), wm, "Window")
			if wr == 0 and b_i % 2 == 0:
				_add_box(decor_root, Vector3(bx, bh + 0.6, bldg_z - float(b_i % 3) * 1.6), Vector3(0.08, 1.4, 0.08), _make_neon(Color(1.0, 0.3, 0.5), 2.5), "Antenna")


func _build_gate() -> void:
	# The word gate: giant glowing rings + vertical iris lines the words fly out of.
	gate_root = Node3D.new()
	gate_root.name = "WordGate"
	gate_root.position = Vector3(0.0, 2.1, GATE_Z - 1.5)
	stage_root.add_child(gate_root)
	gate_ring_mat = _make_neon(Color(0.25, 0.85, 1.0), 2.0)
	var rim_mat := _make_neon(Color(1.0, 0.30, 0.88), 2.0)
	var core_mat := _make_additive(Color(0.20, 0.42, 0.95), 0.30)
	# concentric rings facing +Z (TorusMesh default lies in XZ; rotate PI/2 on X to face the camera)
	_add_torus(gate_root, Vector3.ZERO, 3.25, 3.62, gate_ring_mat, "GateRingOuter", Vector3(PI * 0.5, 0.0, 0.0), 72)
	_add_torus(gate_root, Vector3.ZERO, 2.35, 2.55, rim_mat, "GateRingMid", Vector3(PI * 0.5, 0.0, 0.0), 64)
	_add_torus(gate_root, Vector3.ZERO, 1.55, 1.66, gate_ring_mat, "GateRingInner", Vector3(PI * 0.5, 0.0, 0.0), 56)
	# inner "portal membrane" glow quad + swirl spokes
	_add_quad(gate_root, Vector3(0.0, 0.0, -0.10), Vector2(7.2, 7.2), core_mat, "GateCore", Vector3.ZERO)
	var spoke_mat := _make_neon(Color(0.65, 0.55, 1.0), 2.2)
	for k in 12:
		var a: float = float(k) * PI * 2.0 / 12.0
		var r0: float = 1.70
		var r1: float = 2.30
		var mid: Vector3 = Vector3(cos(a) * (r0 + r1) * 0.5, sin(a) * (r0 + r1) * 0.5, 0.0)
		var spoke := _add_box(gate_root, mid, Vector3(r1 - r0, 0.06, 0.06), spoke_mat, "GateSpoke")
		spoke.rotation = Vector3(0.0, 0.0, a)
	# gate pedestal + two tall light pylons
	_add_box(gate_root, Vector3(0.0, -2.35, 0.0), Vector3(8.6, 0.5, 1.4), _make_dark(Color(0.06, 0.07, 0.16), 0.5, 0.35), "GateBase")
	_add_box(gate_root, Vector3(0.0, -2.08, 0.68), Vector3(8.0, 0.10, 0.08), _make_neon(Color(0.25, 0.85, 1.0), 2.8), "GateBaseNeon")
	for side in [-1, 1]:
		_add_box(gate_root, Vector3(float(side) * 3.85, 1.0, 0.0), Vector3(0.42, 6.6, 0.42), _make_dark(Color(0.07, 0.08, 0.17), 0.5, 0.35), "GatePylon")
		_add_box(gate_root, Vector3(float(side) * 3.62, 1.0, 0.05), Vector3(0.08, 6.0, 0.10), rim_mat, "GatePylonNeon")
	# floating chevrons around the gate
	for k in 6:
		var ca: float = float(k) * PI * 2.0 / 6.0 + 0.35
		var cm := _make_neon(Color(1.0, 0.82, 0.32), 2.4)
		var ch := _add_box(gate_root, Vector3(cos(ca) * 4.35, sin(ca) * 4.35, -0.2), Vector3(0.60, 0.14, 0.14), cm, "GateChevron")
		ch.rotation = Vector3(0.0, 0.0, ca + PI * 0.5)


func _build_particles() -> void:
	particles_root = Node3D.new()
	particles_root.name = "Particles"
	add_child(particles_root)
	# 44 star-dust motes drifting through the stage volume (shared additive billboard material)
	var rng_d := RandomNumberGenerator.new()
	rng_d.seed = 20261229
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mat.albedo_color = Color(0.78, 0.88, 1.0, 0.95)
	mat.albedo_texture = _glow_tex(Color(1, 1, 1))
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	mat.billboard_keep_scale = true
	var quad := QuadMesh.new()
	quad.size = Vector2(1, 1)
	dust = []
	for i in 44:
		var mi := MeshInstance3D.new()
		mi.name = "Dust_%d" % i
		mi.mesh = quad
		mi.material_override = mat
		var x: float = rng_d.randf_range(-7.5, 7.5)
		var y: float = rng_d.randf_range(0.3, 7.8)
		var z: float = rng_d.randf_range(-27.0, -0.8)
		mi.position = Vector3(x, y, z)
		var sz: float = rng_d.randf_range(0.07, 0.24)
		mi.scale = Vector3(sz, sz, sz)
		particles_root.add_child(mi)
		dust.append({"node": mi, "base": mi.position, "phase": rng_d.randf() * TAU, "speed": rng_d.randf_range(0.25, 0.9), "size": sz, "drift": rng_d.randf_range(0.5, 1.6)})
	_build_fx_pools()


func _build_fx_pools() -> void:
	# M3: warm every transient visual once. Gameplay only reconfigures these
	# nodes; rapid shots, wrong hits and ult casts no longer allocate material,
	# mesh or scene-node trees on the hot path.
	var burst_mat := StandardMaterial3D.new()
	burst_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	burst_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	burst_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	burst_mat.albedo_color = Color(1, 1, 1, 1)
	burst_mat.albedo_texture = _glow_tex(Color(1, 1, 1), 0.5)
	burst_mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	burst_mat.billboard_keep_scale = true
	burst_mat.no_depth_test = true
	burst_mat.vertex_color_use_as_albedo = true
	var burst_quad := QuadMesh.new()
	burst_quad.size = Vector2(0.46, 0.46)
	var shrink := Curve.new()
	shrink.add_point(Vector2(0.0, 1.0))
	shrink.add_point(Vector2(0.55, 0.85))
	shrink.add_point(Vector2(1.0, 0.05))
	burst_pool = []
	for i in 8:
		var p := CPUParticles3D.new()
		p.name = "BurstPool_%d" % i
		p.amount = 32
		p.lifetime = 0.7
		p.one_shot = true
		p.emitting = false
		p.explosiveness = 1.0
		p.randomness = 0.55
		p.local_coords = false
		p.mesh = burst_quad
		p.material_override = burst_mat
		p.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
		p.emission_sphere_radius = 0.08
		p.spread = 180.0
		p.gravity = Vector3(0.0, -3.5, 0.0)
		p.damping_min = 2.2
		p.damping_max = 3.5
		p.scale_amount_min = 0.45
		p.scale_amount_max = 1.0
		p.scale_amount_curve = shrink
		p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		p.visible = false
		particles_root.add_child(p)
		burst_pool.append(p)

	var ring_texture: GradientTexture2D = _ring_tex_shared()
	var ring_mesh := QuadMesh.new()
	ring_mesh.size = Vector2(1, 1)
	shock_ring_pool = []
	for i in 12:
		var mat := StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		mat.albedo_texture = ring_texture
		mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
		mat.billboard_keep_scale = true
		mat.no_depth_test = true
		var mi := MeshInstance3D.new()
		mi.name = "ShockRingPool_%d" % i
		mi.mesh = ring_mesh
		mi.material_override = mat
		mi.visible = false
		particles_root.add_child(mi)
		shock_ring_pool.append(mi)

	fragment_label_pool = []
	for i in 64:
		var lbl := Label3D.new()
		lbl.name = "FragmentPool_%d" % i
		lbl.font = Fonts.num()
		lbl.font_size = 96
		lbl.pixel_size = 0.0075
		lbl.outline_size = 12
		lbl.shaded = false
		lbl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		lbl.no_depth_test = true
		lbl.render_priority = 6
		lbl.visible = false
		particles_root.add_child(lbl)
		fragment_label_pool.append(lbl)

	var shard_mesh := QuadMesh.new()
	shard_mesh.size = Vector2(0.13, 0.13)
	shard_pool = []
	for i in 28:
		var mat2 := StandardMaterial3D.new()
		mat2.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat2.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat2.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		mat2.albedo_texture = _glow_tex(Color(1, 1, 1), 0.5)
		mat2.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
		mat2.billboard_keep_scale = true
		mat2.no_depth_test = true
		var shard := MeshInstance3D.new()
		shard.name = "ShardPool_%d" % i
		shard.mesh = shard_mesh
		shard.material_override = mat2
		shard.visible = false
		particles_root.add_child(shard)
		shard_pool.append(shard)


func _build_muse() -> void:
	muse_rig = MuseRigScript.new()
	muse_rig.name = "Muse"
	add_child(muse_rig)


func _build_camera() -> void:
	camera = Camera3D.new()
	camera.name = "PlayerCamera"
	camera.fov = Cfg.CAM_FOV
	camera.near = 0.05
	camera.far = 140.0
	camera.position = Cfg.CAM_POS
	camera.current = true
	add_child(camera)
	_apply_camera(0.0, true)


func _build_fp_rig() -> void:
	# First-person arms + gloves + hero-themed gun, child of the camera (v2).
	fp_rig = FirstPersonRigScript.new()
	camera.add_child(fp_rig)
	fp_rig.setup(camera, hero)
	fp_rig.position = Vector3(0, 0, 0)
	gun_root = fp_rig.gun
	# tracer beam (thick gradient ray) — lives in world space, re-aimed per shot
	var trail_mat := StandardMaterial3D.new()
	trail_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	trail_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	trail_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	trail_mat.albedo_color = Color(0.55, 0.90, 1.0, 0.85)
	trail_mat.albedo_texture = _glow_tex(Color(1, 1, 1))
	trail_mat.no_depth_test = true
	gun_trail_mat = trail_mat
	var tm := BoxMesh.new()
	tm.size = Vector3(0.045, 0.045, 1.0)
	gun_trail = MeshInstance3D.new()
	gun_trail.name = "ShotTracer"
	gun_trail.mesh = tm
	gun_trail.material_override = trail_mat
	gun_trail.visible = false
	add_child(gun_trail)
	var trail2_mat := StandardMaterial3D.new()
	trail2_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	trail2_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	trail2_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	trail2_mat.albedo_color = Color(1.0, 1.0, 1.0, 1.0)
	trail2_mat.albedo_texture = _glow_tex(Color(1, 1, 1))
	trail2_mat.no_depth_test = true
	gun_trail2_mat = trail2_mat
	var tm2 := BoxMesh.new()
	tm2.size = Vector3(0.14, 0.14, 1.0)
	gun_trail2 = MeshInstance3D.new()
	gun_trail2.name = "ShotTracerGlow"
	gun_trail2.mesh = tm2
	gun_trail2.material_override = trail2_mat
	gun_trail2.visible = false
	add_child(gun_trail2)


func quad_mesh(w: float, h: float) -> QuadMesh:
	var q := QuadMesh.new()
	q.size = Vector2(w, h)
	return q


# ============================================================ asset loading

func _load_glb(path: String) -> Node:
	if _asset_cache.has(path):
		return _asset_cache[path]
	if not FileAccess.file_exists(path) and not FileAccess.file_exists(ProjectSettings.globalize_path(path)):
		_asset_cache[path] = null
		return null
	var doc := GLTFDocument.new()
	var st := GLTFState.new()
	var err: int = doc.append_from_file(path, st)
	if err != OK:
		push_error("WordShot: failed to load GLB %s (err=%d)" % [path, err])
		_asset_cache[path] = null
		return null
	var scene: Node = doc.generate_scene(st)
	if scene == null:
		push_error("WordShot: failed to generate scene for %s" % path)
		_asset_cache[path] = null
		return null
	_asset_cache[path] = scene
	return scene


func _spawn_glb(path: String, parent: Node = null) -> Node3D:
	var base: Node = _load_glb(path)
	if base == null:
		return null
	var inst: Node = base.duplicate()
	if parent == null:
		parent = self
	parent.add_child(inst)
	return inst as Node3D


func _apply_hero(id: String) -> void:
	hero_id = id if Cfg.ROSTER.has(id) else Cfg.HERO_DEFAULT
	hero = Cfg.get_hero(hero_id)
	if muse_rig != null:
		var path: String = Cfg.hero_glb_path(hero_id)
		var node: Node3D = _spawn_glb(path)
		if node != null and node.get_parent() != null:
			node.get_parent().remove_child(node)
		muse_rig.set_muse(node, hero.get("accent", Color(0.1, 0.85, 1.0)), hero.get("color", Color(1.0, 0.5, 0.1)))
	if fp_rig != null:
		fp_rig.set_hero(hero)
	if ui != null:
		ui.apply_hero(hero)


func _apply_difficulty(id: String) -> void:
	difficulty_id = id if Cfg.DIFFICULTY.has(id) else Cfg.DIFFICULTY_DEFAULT
	difficulty = Cfg.get_difficulty(difficulty_id)
	if ui != null:
		ui.apply_difficulty(difficulty)


# ============================================================ audio

func _ensure_audio_buses() -> void:
	for bname in Cfg.AUDIO_BUS_NAMES:
		if AudioServer.get_bus_index(bname) >= 0:
			continue
		AudioServer.add_bus()
		var idx: int = AudioServer.bus_count - 1
		AudioServer.set_bus_name(idx, bname)
		AudioServer.set_bus_send(idx, "Master")
		AudioServer.set_bus_volume_db(idx, 0.0)
		AudioServer.set_bus_mute(idx, false)
	var master_i: int = AudioServer.get_bus_index("Master")
	var has_lim: bool = false
	for ei in AudioServer.get_bus_effect_count(master_i):
		if AudioServer.get_bus_effect(master_i, ei) is AudioEffectLimiter:
			has_lim = true
	if not has_lim:
		var lim := AudioEffectLimiter.new()
		lim.threshold_db = -3.0
		lim.ceiling_db = -0.5
		AudioServer.add_bus_effect(master_i, lim)


func _setup_audio() -> void:
	_ensure_audio_buses()
	bgm_a = AudioStreamPlayer.new()
	bgm_a.name = "BGM_A"
	bgm_a.bus = "Music"
	add_child(bgm_a)
	bgm_b = AudioStreamPlayer.new()
	bgm_b.name = "BGM_B"
	bgm_b.bus = "Music"
	add_child(bgm_b)
	_bgm_streams = {}
	bgm_streams_loaded = 0
	for pair in [["title", "res://audio/music/bgm_title.ogg"], ["play", "res://audio/music/bgm_play.ogg"], ["result", "res://audio/music/bgm_result.ogg"]]:
		var st: AudioStreamOggVorbis = AudioStreamOggVorbis.load_from_file(str(pair[1]))
		if st != null:
			st.loop = true
			_bgm_streams[str(pair[0])] = st
			bgm_streams_loaded += 1
		else:
			print("AUDIO_MISSING bgm=%s" % str(pair[1]))
	sfx = {}
	sfx_missing = []
	for n in Cfg.SFX_BASE_VOLUME_DB.keys():
		var p := AudioStreamPlayer.new()
		p.name = "SFX_" + str(n)
		p.bus = "Sfx"
		var wav: AudioStreamWAV = AudioStreamWAV.load_from_file("res://audio/sfx/%s.wav" % str(n))
		if wav != null:
			p.stream = wav
			p.volume_db = float(Cfg.SFX_BASE_VOLUME_DB[n])
		else:
			sfx_missing.append(str(n))
		add_child(p)
		sfx[str(n)] = p
	voice = VoiceMgrScript.new()
	voice.setup(self)
	voice.on_cue_started = _on_voice_cue_started
	# M3: decode every recurring hero cue once during startup. Ult SFX and its
	# protected voiceline must enter their players in the same frame; first-use
	# WAV decoding here previously delayed the voice by several hundred ms.
	for h0 in Cfg.HERO_IDS:
		for ev0 in Cfg.VOICE_EVENTS:
			voice.load_stream(h0, ev0)
	quote_player = AudioStreamPlayer.new()
	quote_player.name = "QuoteVoice"
	quote_player.bus = "Voice"
	quote_player.volume_db = -1.0
	add_child(quote_player)
	_apply_audio_volumes()


func _on_voice_cue_started(hero_id_v: String, event: String) -> void:
	if muse_rig != null and hero_id_v == hero_id:
		muse_rig.pulse_talk()
	if event == "ult" and ui != null:
		ui.show_ult_subtitle(Cfg.voice_line(hero_id_v, "ult"))


func _audio_selfcheck() -> void:
	var sfx_loaded: int = 0
	for k in sfx.keys():
		if sfx[k] != null and sfx[k].stream != null:
			sfx_loaded += 1
	print("AUDIO_SELFCHECK driver=%s bgm_streams=%d sfx=%d/%d voices_ready=%d quote_voices=%d hero_quote_voices=%d cutins=%d stills=%d bus=%d missing_sfx=%s" % [AudioServer.get_driver_name(), bgm_streams_loaded, sfx_loaded, sfx.size(), _count_voice_files(), _count_quote_files(), _count_hero_quote_files(), _count_cutin_files(), _count_still_files(), AudioServer.bus_count, str(sfx_missing)])


func _count_voice_files() -> int:
	var n: int = 0
	for h in Cfg.HERO_IDS:
		for e in Cfg.VOICE_EVENTS:
			if FileAccess.file_exists(Cfg.voice_rel_path(h, e)):
				n += 1
	return n


func quote_voice_path(quote_id: String) -> String:
	return Cfg.quote_voice_generic_path(quote_id)


func _count_quote_files() -> int:
	var n: int = 0
	for q in Quotes.QUOTES:
		if FileAccess.file_exists(quote_voice_path(str(q["id"]))):
			n += 1
	return n


func _count_hero_quote_files() -> int:
	var n: int = 0
	for h in Cfg.HERO_IDS:
		for q in Quotes.QUOTES:
			if FileAccess.file_exists(Cfg.quote_voice_hero_path(h, str(q["id"]))):
				n += 1
	return n


func _count_cutin_files() -> int:
	var n: int = 0
	for h in Cfg.HERO_IDS:
		if FileAccess.file_exists("res://ui/cutins/%s.png" % h):
			n += 1
	return n


func _count_still_files() -> int:
	var n: int = 0
	for q in Quotes.QUOTES:
		if FileAccess.file_exists(still_path_for(str(q["id"]))):
			n += 1
	return n


func resolve_quote_voice_path(hero_id_v: String, quote_id: String) -> String:
	# Hero-specific read wins, unless that hero is marked as fallback or his file is missing.
	# Generic narrator read is the fallback (always present in v1).
	var hero_ok: bool = not bool(Cfg.QUOTE_VOICE_FALLBACK.get(hero_id_v, false))
	if hero_ok:
		var hp: String = Cfg.quote_voice_hero_path(hero_id_v, quote_id)
		if FileAccess.file_exists(hp):
			return hp
	return Cfg.quote_voice_generic_path(quote_id)


func _load_quote_stream(quote_id: String, hero_id_v: String = "") -> AudioStreamWAV:
	var hid: String = hero_id_v if hero_id_v != "" else hero_id
	var path: String = resolve_quote_voice_path(hid, quote_id)
	var key: String = path
	if quote_cache.has(key):
		return quote_cache[key]
	var st: AudioStreamWAV = null
	if FileAccess.file_exists(path):
		st = AudioStreamWAV.load_from_file(path)
	if st == null and path != Cfg.quote_voice_generic_path(quote_id):
		# hero file failed to decode -> generic fallback
		var gp: String = Cfg.quote_voice_generic_path(quote_id)
		if quote_cache.has(gp):
			st = quote_cache[gp]
		elif FileAccess.file_exists(gp):
			st = AudioStreamWAV.load_from_file(gp)
	quote_cache[key] = st
	return st


func _play_quote_voice_now(qid: String, q: Dictionary) -> float:
	# v2: called the instant a correct answer resolves (no 0.55 s delay, no "once per session").
	# The whole English line plays on the Voice bus (BGM ducked) and nothing may cut it.
	if q.is_empty():
		return 0.0
	var st: AudioStreamWAV = _load_quote_stream(qid, hero_id)
	if st == null or quote_player == null:
		quote_len = 0.0
		return 0.0
	var dur: float = st.get_length()
	if dur <= 0.0:
		dur = 1.2
	quote_len = dur
	quote_path_used = resolve_quote_voice_path(hero_id, qid)
	quote_is_hero_voice = quote_path_used == Cfg.quote_voice_hero_path(hero_id, qid)
	quote_stream_path = str(st.resource_path) if st.resource_path != "" else quote_path_used
	quote_player.stop()
	quote_player.stream = st
	# If an ultimate voice is still completing, give it audio priority while
	# the English quote starts in its independent player.
	var ult_voice_live: bool = voice != null and voice.current_event == "ult" and voice.is_playing()
	quote_player.volume_db = -4.0 if ult_voice_live else -1.0
	quote_player.stream_paused = false
	quote_player.play()
	_quote_play_counts[qid] = int(_quote_play_counts.get(qid, 0)) + 1
	# The quote owns the mic: every hero cue (correct/perfect/wrong/...) is dropped until it ends.
	if voice != null:
		voice.set_quote_hold(dur + 0.1)
	var line: String = Quotes.answer_in_line(q)
	if ui != null:
		ui.show_subtitle(_quote_speaker_label(), "QUOTE", line, hero.get("accent", Color(1.0, 0.84, 0.36)), dur)
		ui.show_quote_line(line, str(q.get("translation", "")), dur)
	return dur


func _quote_speaker_label() -> String:
	# "原声台词 QUOTE" kept as the canonical label for selftest/subtitles.
	return "原声台词"


func _stop_quote_voice() -> void:
	if quote_player != null:
		quote_player.stop()
		quote_player.stream = null
		quote_player.stream_paused = false
	if voice != null:
		voice.clear_quote_hold()
	quote_len = 0.0


func _apply_audio_volumes() -> void:
	var music_i: int = AudioServer.get_bus_index("Music")
	if music_i >= 0:
		var duck: float = voice.duck_db if voice != null else 0.0
		AudioServer.set_bus_mute(music_i, not music_on)
		AudioServer.set_bus_volume_db(music_i, duck if music_on else -80.0)
	var sfx_i: int = AudioServer.get_bus_index("Sfx")
	if sfx_i >= 0:
		AudioServer.set_bus_volume_db(sfx_i, 0.0 if sfx_on else -80.0)
	var voice_i: int = AudioServer.get_bus_index("Voice")
	if voice_i >= 0:
		AudioServer.set_bus_mute(voice_i, not voice_on)
		AudioServer.set_bus_volume_db(voice_i, 0.0 if voice_on else -80.0)


func set_voice_on(on: bool) -> void:
	# Voice channel switch (speaker): disables hero cues and the quote narrator, keeps subtitles.
	voice_on = on
	if voice != null:
		voice.set_voice_enabled(on)
		if not on:
			voice.reset_session()
	if not on:
		_stop_quote_voice()
	_apply_audio_volumes()


func set_music_on(on: bool) -> void:
	music_on = on
	_apply_audio_volumes()


func set_sfx_on(on: bool) -> void:
	sfx_on = on
	_apply_audio_volumes()


func _start_bgm(key: String) -> void:
	if not _bgm_streams.has(key):
		return
	if bgm_key == key:
		# Same track: never leave a paused player behind (e.g. new run after a paused shot).
		if bgm_paused or (bgm_a != null and bgm_a.stream_paused):
			bgm_paused = false
			if bgm_a != null:
				bgm_a.stream_paused = false
		return
	# Leaving a paused state onto a new track must never leave a stream_paused player behind.
	bgm_paused = false
	bgm_key = key
	bgm_fade = 0.0
	var st: AudioStream = _bgm_streams[key]
	# swap players for a quick crossfade
	var old: AudioStreamPlayer = bgm_a
	bgm_a = bgm_b
	bgm_b = old
	bgm_b.stream_paused = false
	if bgm_b.playing:
		bgm_b.stop()
	bgm_a.stream = st
	bgm_a.volume_db = -30.0
	bgm_a.stream_paused = false
	bgm_paused = false
	if not selftest_mode and not shots_mode:
		bgm_a.play()


func _tick_audio(dt: float) -> void:
	_tick_voice(dt)


func _tick_voice(dt: float) -> void:
	if voice != null:
		voice.tick(dt)
		_apply_audio_volumes()
	if quote_player != null and quote_player.playing and not quote_player.stream_paused and voice != null:
		# keep the music ducked while the narrator speaks too
		pass
	# BGM fade
	if bgm_a != null and bgm_a.playing:
		bgm_fade = min(1.0, bgm_fade + dt / 0.6)
		bgm_a.volume_db = lerpf(-30.0, Cfg.MUSIC_BASE_DB, bgm_fade)
	if record_flash_t > 0.0:
		record_flash_t = max(0.0, record_flash_t - dt)


func play_sfx(n: String) -> void:
	sfx_calls[n] = int(sfx_calls.get(n, 0)) + 1
	last_sfx = n
	sfx_last_frame = Engine.get_process_frames()
	sfx_last_usec = Time.get_ticks_usec()
	var p: AudioStreamPlayer = sfx.get(n)
	if p == null or p.stream == null:
		return
	if not sfx_on:
		return
	sfx_counts[n] = int(sfx_counts.get(n, 0)) + 1
	p.volume_db = float(Cfg.SFX_BASE_VOLUME_DB.get(n, -4.0))
	p.play()


func play_voice_cue(hero_id_v: String, event: String, force: bool = false) -> float:
	if voice == null:
		return 0.0
	var dur: float = voice.play_cue(hero_id_v, event, force)
	if dur > 0.0:
		var sub: Dictionary = voice.last_subtitle()
		if ui != null:
			ui.show_subtitle(str(hero.get("cn", "")), str(hero.get("en", "")), str(sub.get("line", "")), hero.get("accent", Color(0.1, 0.85, 1.0)), dur)
	return dur


func _shutdown_audio() -> void:
	# Stop every player and drop its stream so no playback objects linger at shutdown.
	if voice != null:
		voice.stop()
		if voice.player != null and is_instance_valid(voice.player):
			voice.player.stream = null
		voice.cache.clear()
	for bp in [bgm_a, bgm_b]:
		if bp != null and is_instance_valid(bp):
			# Unpause before stop(): stopping a stream_paused player can leave an OGG playback alive at exit.
			bp.stream_paused = false
			bp.stop()
			bp.stream = null
	for k in sfx.keys():
		var p: AudioStreamPlayer = sfx[k]
		if p != null and is_instance_valid(p):
			p.stop()
			p.stream = null
	for k2 in _bgm_streams.keys():
		_bgm_streams[k2] = null
	_bgm_streams.clear()


# ============================================================ ui setup / callbacks

func _setup_ui() -> void:
	ui = UIScript.new()
	ui.name = "UI"
	add_child(ui)
	ui.build(self)
	ui.start_requested.connect(_on_ui_start)
	ui.resume_requested.connect(_on_ui_resume)
	ui.restart_requested.connect(_on_ui_restart)
	ui.quit_requested.connect(_on_ui_quit)
	ui.select_open_requested.connect(_on_ui_select_open)
	ui.select_confirmed.connect(_on_ui_select_confirm)
	ui.select_cancelled.connect(_on_ui_select_cancel)
	ui.hero_preview_requested.connect(_on_ui_hero_preview)
	ui.diff_cycle_requested.connect(_on_ui_diff_cycle)
	ui.diff_set_requested.connect(_on_ui_diff_set)
	ui.collection_open_requested.connect(_on_ui_collection_open)
	ui.collection_close_requested.connect(_on_ui_collection_close)
	ui.collection_page_requested.connect(_on_ui_collection_page)
	ui.collection_filter_requested.connect(_on_ui_collection_filter)
	ui.skip_requested.connect(_on_ui_skip)
	ui.result_again_requested.connect(_on_ui_result_again)
	ui.result_title_requested.connect(_on_ui_result_title)
	ui.apply_hero(hero)
	ui.apply_difficulty(difficulty)


func _on_ui_start() -> void:
	start_run()


func _on_ui_resume() -> void:
	resume_game()


func _on_ui_restart() -> void:
	restart_run()


func _on_ui_quit() -> void:
	quit_to_title()


func _on_ui_title() -> void:
	quit_to_title()


func _on_ui_select_open() -> void:
	enter_select()


func _on_ui_select_cancel() -> void:
	cancel_select()


func _on_ui_select_confirm() -> void:
	confirm_select()


func _on_ui_hero_preview(id: String) -> void:
	select_hero_at(id)


func _on_ui_diff_cycle() -> void:
	cycle_difficulty(1)


func _on_ui_diff_set(id: String) -> void:
	set_difficulty(id)


func _on_ui_collection_open() -> void:
	open_collection()


func _on_ui_collection_close() -> void:
	close_collection()


func _on_ui_collection_page(dir: int) -> void:
	collection_page_turn(dir)


func _on_ui_collection_filter() -> void:
	collection_filter_learned = not collection_filter_learned
	collection_page = 0
	_refresh_collection()


func _on_ui_result_again() -> void:
	restart_run()


func _on_ui_result_title() -> void:
	quit_to_title()


func _on_ui_skip() -> void:
	skip_feedback()


# ============================================================ state transitions

func _enter_title(first: bool = false) -> void:
	state = GameState.TITLE
	_clear_words()
	_clear_particles()
	_reset_run_state()
	ult_energy = 0
	_stop_quote_voice()
	title_time = 0.0
	_apply_hero(hero_id)
	_apply_difficulty(difficulty_id)
	if fp_rig != null:
		fp_rig.visible = false
	muse_rig.visible = true
	muse_rig.set_mode("title")
	muse_rig.position = MUSE_POS_TITLE
	ui.show_screen("title")
	ui.refresh_title(hero, difficulty, best_scores, learned_count())
	_set_mouse_captured(false)
	if not first and not selftest_mode:
		bgm_paused = false


func enter_select() -> void:
	if state != GameState.TITLE:
		return
	state = GameState.SELECT
	select_index = Cfg.hero_index(hero_id)
	_saved_hero_id = hero_id
	title_time = 0.0
	muse_rig.visible = true
	muse_rig.set_mode("select")
	muse_rig.position = MUSE_POS_SELECT
	ui.show_screen("select")
	ui.set_select_hero(select_index, hero)
	_preview_hero(Cfg.hero_id_at(select_index))
	play_sfx("ui_move")


func _preview_hero(id: String) -> void:
	_apply_hero(id)
	if ui != null:
		ui.set_select_hero(select_index, hero)
	play_voice_cue(id, "select", true)


func select_step(dir: int) -> void:
	if state != GameState.SELECT:
		return
	select_index = Cfg.hero_index(Cfg.hero_id_at(select_index + dir))
	_preview_hero(Cfg.hero_id_at(select_index))
	play_sfx("ui_move")


func select_hero_at(id: String) -> void:
	if state != GameState.SELECT:
		return
	select_index = Cfg.hero_index(id)
	_preview_hero(Cfg.hero_id_at(select_index))
	play_sfx("ui_move")


func confirm_select() -> void:
	if state != GameState.SELECT:
		return
	var id: String = Cfg.hero_id_at(select_index)
	_apply_hero(id)
	save_hero(id)
	play_sfx("ui_confirm")
	_enter_title(false)


func cancel_select() -> void:
	if state != GameState.SELECT:
		return
	_apply_hero(_saved_hero_id)
	_enter_title(false)


func set_difficulty(id: String) -> void:
	_apply_difficulty(id)
	save_difficulty(id)
	if ui != null:
		ui.refresh_title(hero, difficulty, best_scores, learned_count())


func cycle_difficulty(step: int = 1) -> void:
	set_difficulty(Cfg.next_difficulty(difficulty_id, step))
	play_sfx("ui_move")


func open_collection() -> void:
	if state != GameState.TITLE:
		return
	state = GameState.COLLECTION
	collection_page = 0
	collection_filter_learned = false
	title_time = 0.0
	ui.show_screen("collection")
	_refresh_collection()
	play_sfx("ui_move")


func close_collection() -> void:
	if state != GameState.COLLECTION:
		return
	play_sfx("ui_move")
	_enter_title(false)


func collection_page_count() -> int:
	var n: int = Quotes.count()
	return int(ceil(float(n) / 6.0)) if collection_filter_learned else int(ceil(float(n) / 12.0))


func collection_page_turn(dir: int) -> void:
	var pc: int = maxi(1, collection_page_count())
	collection_page = clampi(collection_page + dir, 0, pc - 1)
	_refresh_collection()
	play_sfx("ui_move")


func _refresh_collection() -> void:
	ui.refresh_collection(Quotes.QUOTES, learned, collection_page, collection_filter_learned, collection_page_count())


func toggle_pause() -> void:
	if state == GameState.PLAY:
		paused_from_phase = round_phase
		state = GameState.PAUSED
		pause_time = 0.0
		bgm_paused = true
		if bgm_a != null:
			bgm_a.stream_paused = true
		if voice != null:
			voice.pause()
		if quote_player != null and quote_player.playing:
			quote_player.stream_paused = true
		ui.show_pause(true)
		ui.refresh_pause(self)
		_set_mouse_captured(false)
		play_sfx("ui_move")
	elif state == GameState.PAUSED:
		resume_game()


func resume_game() -> void:
	if state != GameState.PAUSED:
		return
	state = GameState.PLAY
	bgm_paused = false
	if bgm_a != null:
		bgm_a.stream_paused = false
	if voice != null:
		voice.unpause()
	if quote_player != null and quote_player.stream_paused:
		quote_player.stream_paused = false
	ui.show_pause(false)
	_set_mouse_captured(true)
	play_sfx("ui_confirm")


func quit_to_title() -> void:
	if state == GameState.PAUSED:
		ui.show_pause(false)
	_safe_reset_time()
	_clear_ult_state()
	_clear_still()
	_clear_fx()
	_stop_quote_voice()
	if fp_rig != null:
		fp_rig.clear_transient()
	_enter_title(false)
	play_sfx("ui_confirm")


func _safe_reset_time() -> void:
	hitstop_t = 0.0
	bullet_t = 0.0
	time_scale_mul = 1.0
	fov_pulse = 0.0
	Engine.time_scale = 1.0


func restart_run() -> void:
	if state == GameState.PAUSED:
		ui.show_pause(false)
	_safe_reset_time()
	start_run()


func _set_mouse_captured(on: bool) -> void:
	if not mouse_capture_enabled:
		return
	if selftest_mode or shots_mode:
		if not on:
			mouse_delta_captured = false
		return
	if on:
		Input.set_mouse_mode(Input.MOUSE_MODE_CAPTURED)
		mouse_delta_captured = true
	else:
		Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
		mouse_delta_captured = false


# ============================================================ run lifecycle

func _reset_run_state() -> void:
	fire_buffer_t = 0.0
	ult_buffer_t = 0.0
	for w in words:
		_free_word(w)
	words = []
	if word_root != null:
		for c in word_root.get_children():
			word_root.remove_child(c)
			c.free()
	round_index = 0
	deck = []
	quote = {}
	round_history = []
	phase_t = 0.0
	phase_dur = 0.0
	hp = 5
	hp_max = 5
	shield = 0
	shield_max = 0
	mag = 6
	mag_max = 6
	reload_t = 0.0
	reload_count = 0
	score = 0
	combo = 0
	combo_max = 0
	correct_rounds = 0
	perfect_rounds = 0
	hit_rounds = 0
	shots_fired = 0
	shots_hit = 0
	wrong_shots = 0
	missed_shots = 0
	shield_breaks = 0
	round_clean = true
	round_outcome = ""
	round_points_last = 0
	result_data = {}
	new_record = false
	prev_best = 0
	last_played_quote = {}
	aim_yaw = 0.0
	aim_pitch = 0.0
	cam_yaw = 0.0
	cam_pitch = 0.0
	shots_fired_fx = 0.0
	cam_kick = 0.0
	cam_shake = 0.0
	hit_flash_t = 0.0
	shield_flash_t = 0.0
	words_resolved = false
	hitstop_t = 0.0
	bullet_t = 0.0
	time_scale_mul = 1.0
	fov_pulse = 0.0
	hitmarker_t = 0.0
	hitmarker_kind = ""
	_last_hit_kind = ""
	hover_word_idx = -1
	last_shot_dir = Vector3(0, 0, -1)
	last_tracer_dist = 0.0
	_clear_ult_state()
	_clear_still()
	_clear_fx()
	quote_len = 0.0
	ult_round_score_mul = 1.0
	ult_bolt_gold = false
	ult_ready_announced = false
	reload_sfx_in_done = false
	reload_sfx_rack_done = false
	_mira_cap_applied = false
	_echo_cap_applied = false
	last_energy_gain = 0


func _clear_ult_state() -> void:
	ult_active_id = ""
	ult_time_left = 0.0
	ult_dur = 0.0
	ult_cast_lock = 0.0
	ult_cutin_t = 0.0
	ult_hud_prompt = false
	if fp_rig != null:
		fp_rig.set_ult_active(false)
		fp_rig.clear_transient()
	if ui != null:
		ui.set_ult_filter("", false)
		ui.set_ult_cutin("", 0.0)


func start_run(seed_override: int = 0) -> void:
	state = GameState.PLAY
	_reset_run_state()
	ult_trigger_log.clear()
	ult_energy = 0
	ult_cast_lock = 0.0
	_stop_quote_voice()
	if fp_rig != null:
		fp_rig.visible = true
		fp_rig.clear_transient()
	if seed_override != 0:
		rng.seed = seed_override
	else:
		rng.randomize()
	run_seed = int(rng.seed)
	hero = Cfg.get_hero(hero_id)
	hp_max = Cfg.hero_hp(hero)
	hp = hp_max
	shield_max = Cfg.hero_shield(hero)
	shield = shield_max
	mag_max = Cfg.hero_mag(hero)
	mag = mag_max
	reload_t = 0.0
	deck = Quotes.build_round_deck(rng, difficulty_id, Cfg.TOTAL_ROUNDS)
	prev_best = int(best_scores.get(difficulty_id, 0))
	# v2 first-person: the full-body muse is hidden during play (title/select/result still show it)
	muse_rig.visible = false
	muse_rig.set_mode("play")
	ui.show_screen("play")
	ui.clear_transient()
	ui.show_pause(false)
	ui.refresh_hud(self)
	_set_mouse_captured(true)
	if not selftest_mode:
		if bgm_paused:
			bgm_paused = false
			if bgm_a != null:
				bgm_a.stream_paused = false
		_start_bgm("play")
	_start_round(0)


func _start_round(idx: int) -> void:
	_stop_quote_voice()
	_clear_still()
	_clear_fx()
	ult_round_score_mul = 1.0
	reload_sfx_in_done = false
	reload_sfx_rack_done = false
	if fp_rig != null:
		fp_rig.clear_transient()
	round_index = idx
	quote = deck[idx] if idx < deck.size() else {}
	round_phase = RoundPhase.INTRO
	hitstop_t = 0.0
	fov_pulse = 0.0
	phase_t = 0.0
	phase_dur = Cfg.INTRO_TIME
	round_clean = true
	round_outcome = ""
	round_points_last = 0
	words_resolved = false
	_clear_words()
	words_remaining = 0
	aim_yaw = 0.0
	aim_pitch = 0.0
	ui.set_round_intro(self)
	play_sfx("round_start")
	play_voice_cue(hero_id, "round_start")
	_spawn_words()
	for w in words:
		w["base_speed"] = float(w["speed"])
	_apply_ult_speed()
	# keep the spawned panels visible but frozen at the gate during the INTRO beat
	ui.refresh_hud(self)
	refresh_visuals(0.0, true)


func _spawn_words() -> void:
	# Build word entries now (position at the gate), so the INTRO shot already shows them.
	var wc: int = Cfg.round_word_count(difficulty)
	var list: Array = Quotes.build_words(quote, rng, wc)
	var names: Array = []
	for e in list:
		names.append(str(e["word"]))
	var slots: Array = Quotes.build_spawn_slots(names, rng)
	var sp: float = Cfg.round_speed(round_index, difficulty, hero)
	words = []
	var scroll: float = 0.0
	for i in list.size():
		var w: Dictionary = _make_word(str(list[i]["word"]), bool(list[i]["is_answer"]), float(slots[i]["x"]), float(slots[i]["y"]), Cfg.SPAWN_Z)
		w["speed"] = sp
		w["scroll"] = scroll
		w["phase"] = float(i) * 0.9 + float(round_index) * 0.37
		scroll += 0.012
		words.append(w)
	words_remaining = words.size()
	words_resolved = false


func _make_word(text: String, is_answer: bool, x: float, y: float, z: float) -> Dictionary:
	var root := Node3D.new()
	root.name = "Word_%s" % text
	root.position = Vector3(x, y, z)
	word_root.add_child(root)
	var half_w: float = Cfg.word_half_w(text)
	var half_h: float = Cfg.HIT_HALF_H
	var len_w: float = half_w * 2.0
	var len_h: float = half_h * 2.0
	# neon frame: 4 thin emissive bars around the panel. The hit box stays the spec
	# half-width (0.35 + 0.11*len); the visual panel may be up to 0.30 m wider so long
	# words still get large, readable lettering.
	var fnt: Font = Fonts.num()
	var text_px: float = fnt.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, Cfg.WORLD_FONT_PX).x
	var ps: float = minf(0.50 / float(Cfg.WORLD_FONT_PX), (len_w + 0.30 - 0.12) / maxf(text_px, 1.0))
	var text_w: float = text_px * ps
	var vis_half_w: float = maxf(half_w, text_w * 0.5 + 0.08)
	var vis_w: float = vis_half_w * 2.0
	var frame_mat := _make_neon(Color(0.30, 0.86, 1.0), 2.0)
	var glow_mat := _make_additive(Color(0.14, 0.38, 0.85), 0.40)
	var back_mat := StandardMaterial3D.new()
	back_mat.albedo_color = Color(0.03, 0.05, 0.12, 0.94)
	back_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	back_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	back_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	# soft glow behind the panel
	var glow_quad := _add_quad(root, Vector3(0.0, 0.0, -0.04), Vector2(vis_w + 0.55, len_h + 0.45), glow_mat, "Glow")
	# panel body (slightly emissive dark glass)
	var panel := _add_quad(root, Vector3(0.0, 0.0, 0.0), Vector2(vis_w, len_h), back_mat, "Panel")
	var ft: float = 0.05
	var bars: Array = []
	bars.append(_add_box(root, Vector3(0.0, half_h + ft * 0.5, 0.02), Vector3(vis_w + ft * 2.0, ft, ft), frame_mat, "FrameTop"))
	bars.append(_add_box(root, Vector3(0.0, -half_h - ft * 0.5, 0.02), Vector3(vis_w + ft * 2.0, ft, ft), frame_mat, "FrameBottom"))
	bars.append(_add_box(root, Vector3(-vis_half_w - ft * 0.5, 0.0, 0.02), Vector3(ft, len_h, ft), frame_mat, "FrameLeft"))
	bars.append(_add_box(root, Vector3(vis_half_w + ft * 0.5, 0.0, 0.02), Vector3(ft, len_h, ft), frame_mat, "FrameRight"))
	# corner accents
	for cx in [-1.0, 1.0]:
		for cy in [-1.0, 1.0]:
			var c := _add_box(root, Vector3(float(cx) * (vis_half_w + 0.02), float(cy) * (half_h + 0.02), 0.03), Vector3(0.11, 0.11, 0.075), frame_mat, "Corner")
			c.rotation.z = PI * 0.25
	# Label3D word text: crisp white bold with a dark outline, fitted to the panel.
	var lbl := Label3D.new()
	lbl.name = "Text"
	lbl.text = text
	lbl.font = fnt
	lbl.font_size = Cfg.WORLD_FONT_PX
	lbl.pixel_size = ps
	lbl.width = 1800.0
	lbl.autowrap_mode = TextServer.AUTOWRAP_OFF
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	lbl.modulate = Color(1.0, 1.0, 1.0, 1.0)
	lbl.outline_modulate = Color(0.02, 0.07, 0.22, 1.0)
	lbl.outline_size = 16
	lbl.shaded = false
	lbl.double_sided = false
	lbl.no_depth_test = false
	lbl.billboard = BaseMaterial3D.BILLBOARD_DISABLED
	lbl.fixed_size = false
	lbl.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	lbl.position = Vector3(0.0, 0.0, 0.045)
	lbl.outline_render_priority = 2
	lbl.render_priority = 3
	root.add_child(lbl)
	# subtle top highlight line inside the panel
	_add_box(root, Vector3(0.0, half_h - 0.05, 0.03), Vector3(vis_w - 0.14, 0.012, 0.02), _make_neon(Color(1.0, 1.0, 1.0), 1.0), "HiLine")
	return {
		"word": text, "is_answer": is_answer, "x": x, "y": y, "z": z, "base_x": x, "base_y": y,
		"half_w": half_w, "half_h": half_h, "vis_half_w": vis_half_w, "vis_h": len_h, "node": root, "label": lbl, "frame_mat": frame_mat,
		"alive": true, "hit": false, "phase": 0.0, "scroll": 0.0, "speed": 0.0, "seen": false, "locked": false, "hover": false,
		"bar_mat": frame_mat, "glow_mat": glow_mat, "back_mat": back_mat, "t": 0.0,
	}


func _free_word(w: Dictionary) -> void:
	var n = w.get("node", null)
	if n != null and is_instance_valid(n):
		if n.get_parent() != null:
			n.get_parent().remove_child(n)
		n.queue_free()


func _clear_words() -> void:
	for w in words:
		_free_word(w)
	words = []
	words_remaining = 0
	if word_root != null:
		for c in word_root.get_children():
			word_root.remove_child(c)
			c.queue_free()


func _spawn_burst(pos: Vector3, col: Color, count: int = 18, speed: float = 5.0, life: float = 0.7, big: bool = false) -> void:
	# M3: a resident one-shot emitter replaces dozens of new quads, materials
	# and nodes for every shot. The pool bounds peak particle work to 8 bursts.
	var emitter: CPUParticles3D = null
	for e in burst_pool:
		if not bool(e.emitting):
			emitter = e
			break
	if emitter == null and not burst_pool.is_empty():
		emitter = burst_pool[0]
	if emitter == null:
		return
	emitter.emitting = false
	emitter.visible = true
	emitter.global_position = pos
	emitter.amount = clampi(count, 1, 32)
	emitter.lifetime = maxf(life, 0.08)
	emitter.color = col
	emitter.initial_velocity_min = speed * 0.55
	emitter.initial_velocity_max = speed * 1.25
	emitter.scale_amount_min = 0.55 if not big else 0.85
	emitter.scale_amount_max = 1.15 if not big else 1.65
	emitter.restart()
	emitter.emitting = true


func _clear_particles() -> void:
	var keep: Array = []
	for d in dust:
		if bool(d.get("fx", false)):
			var n = d.get("node", null)
			if n != null and is_instance_valid(n):
				if n.get_parent() != null:
					n.get_parent().remove_child(n)
				n.queue_free()
		else:
			keep.append(d)
	dust = keep
	for e in burst_pool:
		if e != null and is_instance_valid(e):
			e.emitting = false
			e.visible = false


func _update_dust(dt: float, t: float) -> void:
	var alive: Array = []
	for d in dust:
		if bool(d.get("fx", false)):
			d["life"] = float(d["life"]) - dt
			var n: MeshInstance3D = d["node"]
			if float(d["life"]) <= 0.0 or n == null or not is_instance_valid(n):
				if n != null and is_instance_valid(n):
					if n.get_parent() != null:
						n.get_parent().remove_child(n)
					n.queue_free()
				continue
			var vel: Vector3 = d["vel"]
			n.position += vel * dt
			vel *= max(0.0, 1.0 - 2.2 * dt)
			vel.y -= 3.5 * dt
			d["vel"] = vel
			var u: float = clamp(float(d["life"]) / float(d["max"]), 0.0, 1.0)
			n.scale = Vector3.ONE * float(d["size"]) * (0.35 + 0.9 * u)
			alive.append(d)
		else:
			var node: MeshInstance3D = d["node"]
			if node == null or not is_instance_valid(node):
				continue
			var base: Vector3 = d["base"]
			var ph: float = float(d["phase"])
			var drift: float = float(d["drift"])
			node.position = base + Vector3(sin(t * drift + ph) * 0.45, sin(t * float(d["speed"]) + ph * 1.3) * 0.35, cos(t * drift * 0.7 + ph) * 0.5)
			var tw: float = 0.62 + 0.38 * sin(t * 2.2 + ph * 3.0)
			var sz: float = float(d["size"]) * tw
			node.scale = Vector3(sz, sz, sz)
			alive.append(d)
	dust = alive


# ============================================================ gameplay tick

func advance(dt: float, real_time: bool = false) -> void:
	# Single deterministic gameplay step (called from _process and directly by selftest).
	# v2: `dt` is gameplay time; hitstop (real-time, 70 ms) freezes ALL logic advances
	# (word positions, phase timers, round transitions) while FX keep animating.
	# PERFECT hits run in bullet time (time_scale_mul = 0.25) driven by real time.
	if state != GameState.PLAY:
		return
	# hitstop: freeze ALL gameplay logic (word flight, phase timers, round advance); only cosmetics run
	if hitstop_t > 0.0:
		hitstop_t = maxf(0.0, hitstop_t - dt)
		cam_kick = maxf(0.0, cam_kick - dt * 5.0)
		_tick_fx(dt)
		refresh_visuals(dt, false, true)
		return
	if real_time:
		# bullet-time clock (real seconds)
		if bullet_t > 0.0:
			bullet_t = maxf(0.0, bullet_t - dt)
			time_scale_mul = Cfg.BULLET_TIME_SCALE if bullet_t > 0.0 else 1.0
			if bullet_t <= 0.0:
				time_scale_mul = 1.0
				play_sfx("freeze_out")
		else:
			time_scale_mul = 1.0
		dt = dt * time_scale_mul
	anim_time += dt
	_tick_audio(dt)
	_tick_ult(dt)
	ui.tick(dt)
	match round_phase:
		RoundPhase.INTRO:
			phase_t += dt
			_tick_words_intro(dt)
			if phase_t >= phase_dur:
				round_phase = RoundPhase.FLYING
				phase_t = 0.0
				ui.set_round_phase(self)
				_auto_reload_if_empty()
		RoundPhase.FLYING:
			phase_t += dt
			_tick_reload(dt)
			_tick_input_buffer(dt)
			if round_phase == RoundPhase.FLYING:
				_tick_words_flying(dt)
		RoundPhase.RESOLVED:
			phase_t += dt
			_tick_reload(dt)
			_tick_words_resolved(dt)
			if phase_t >= phase_dur:
				_after_resolve()
	_tick_fx(dt)
	refresh_visuals(dt, false)


func _tick_words_intro(dt: float) -> void:
	# Words bob at the gate, charging up (no +Z travel until FLYING starts).
	var u: float = clamp(phase_t / max(phase_dur, 0.01), 0.0, 1.0)
	for w in words:
		w["t"] = float(w.get("t", 0.0)) + dt
		_update_word_node(w, u)


func _tick_words_flying(dt: float) -> void:
	var u: float = 1.0
	for w in words:
		if not bool(w["alive"]):
			continue
		w["t"] = float(w.get("t", 0.0)) + dt
		var sp: float = float(w["speed"])
		w["z"] = float(w["z"]) + sp * dt
		var z: float = float(w["z"])
		if z >= Cfg.DANGER_Z:
			# Reached the danger plane
			if bool(w["is_answer"]):
				_handle_word_reached_player(w)
				return
			else:
				# wrong words fly past / dissolve harmlessly
				w["alive"] = false
				_dissolve_word(w, Color(0.55, 0.55, 0.75), 10, 3.2, false)
		elif z > Cfg.BIN_Z:
			w["alive"] = false
			_dissolve_word(w, Color(0.55, 0.55, 0.75), 6, 2.5, false)
		else:
			_update_word_node(w, u)


func _tick_words_resolved(dt: float) -> void:
	for w in words:
		w["t"] = float(w.get("t", 0.0)) + dt
		if bool(w["alive"]):
			_update_word_node(w, 1.0)


func _update_word_node(w: Dictionary, u: float) -> void:
	var root: Node3D = w["node"]
	if root == null or not is_instance_valid(root):
		return
	var t: float = float(w.get("t", 0.0))
	var ph: float = float(w.get("phase", 0.0))
	var bob: float = sin(t * 2.4 + ph) * 0.04
	var ang: float = float(w.get("scroll", 0.0))
	var x: float = float(w["base_x"]) + sin(t * 1.1 + ph) * 0.06 * u
	root.position = Vector3(x, float(w["base_y"]) + bob, float(w["z"]))
	# face the camera (label + panel): yaw so the panel turns slightly toward the camera as it approaches
	root.rotation = Vector3(0.0, clamp(ang, -0.30, 0.30), 0.0)
	# v2 states: hover (aimed at) and locked (nova ult / answer highlight)
	var locked: bool = bool(w.get("locked", false))
	var hover: bool = bool(w.get("hover", false)) and state == GameState.PLAY and round_phase == RoundPhase.FLYING
	var fm: StandardMaterial3D = w.get("frame_mat", null)
	if fm != null:
		if locked:
			fm.emission = Color(1.0, 0.80, 0.22)
			fm.emission_energy_multiplier = 3.4 + 0.8 * sin(anim_time * 8.0)
			fm.albedo_color = Color(0.45, 0.32, 0.08)
		elif hover:
			fm.emission = Color(0.55, 1.0, 0.95)
			fm.emission_energy_multiplier = 3.2
			fm.albedo_color = Color(0.2, 0.4, 0.4)
		else:
			fm.emission = Color(0.30, 0.86, 1.0)
			fm.emission_energy_multiplier = 2.0
			fm.albedo_color = Color(0.14, 0.40, 0.48)
	var gm: StandardMaterial3D = w.get("glow_mat", null)
	if gm != null:
		if locked:
			gm.albedo_color = Color(0.55, 0.40, 0.10, 0.5)
		elif hover:
			gm.albedo_color = Color(0.20, 0.65, 0.60, 0.55)
		else:
			gm.albedo_color = Color(0.14, 0.38, 0.85, 0.40)
	var scale_pulse: float = 1.08 if hover else (1.04 if locked else 1.0)
	if not w.has("scale_cur"):
		w["scale_cur"] = 1.0
	w["scale_cur"] = lerpf(float(w["scale_cur"]), scale_pulse, 0.25)


func _word_center(w: Dictionary) -> Vector3:
	var root: Node3D = w["node"]
	var p: Vector3 = root.position if root != null and is_instance_valid(root) else Vector3(float(w["x"]), float(w["y"]), float(w["z"]))
	return Vector3(p.x, float(w["base_y"]) + (p.y - float(w["base_y"])), float(w["z"]))


func _world_head_pos(w: Dictionary) -> Vector3:
	# Position used for hit tests and aiming (z is authoritative; x includes the sway).
	var root: Node3D = w["node"]
	var px: float = root.position.x if root != null and is_instance_valid(root) else float(w["base_x"])
	var py: float = root.position.y if root != null and is_instance_valid(root) else float(w["base_y"])
	return Vector3(px, py, float(w["z"]))


func _dissolve_word(w: Dictionary, col: Color, count: int = 14, speed: float = 4.5, burst: bool = true) -> void:
	var root: Node3D = w["node"]
	var pos: Vector3 = _world_head_pos(w)
	if root != null and is_instance_valid(root):
		root.visible = false
	if burst:
		_spawn_burst(pos, col, count, speed, 0.55)
		_spawn_fragments(w, pos, col, count, speed)


# ============================================================ aim / firing

func _unhandled_input(event: InputEvent) -> void:
	if selftest_mode or shots_mode:
		return
	if event is InputEventKey:
		var ke := event as InputEventKey
		if ke.pressed and not ke.echo:
			var k: int = ke.keycode
			if k == 0:
				k = ke.physical_keycode
			_input_key(k)
			get_viewport().set_input_as_handled()
	elif event is InputEventMouseButton:
		var me := event as InputEventMouseButton
		if me.pressed and me.button_index == MOUSE_BUTTON_LEFT:
			if state == GameState.TITLE:
				start_run()
				get_viewport().set_input_as_handled()
			elif state == GameState.PLAY:
				# v2: mouse click NEVER skips the RESOLVED feedback (the quote must play out);
				# only Enter / Space skip. Left click only fires.
				if round_phase == RoundPhase.FLYING:
					_request_fire_input()
					get_viewport().set_input_as_handled()
		elif me.pressed and me.button_index == MOUSE_BUTTON_RIGHT:
			if state == GameState.PLAY:
				_request_ult_input()
				get_viewport().set_input_as_handled()
	elif event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		if (state == GameState.PLAY or (state == GameState.PAUSED and paused_from_phase == RoundPhase.FLYING)) and mouse_delta_captured:
			aim_move(mm.relative)
		elif state == GameState.PLAY:
			aim_move(mm.relative)


func _request_fire_input() -> Dictionary:
	var r: Dictionary = fire_shot()
	if not bool(r.get("fired", false)):
		var why: String = str(r.get("reason", ""))
		if why == "reloading" or why == "empty" or why == "hitstop":
			fire_buffer_t = Cfg.FIRE_INPUT_BUFFER
	return r


func _request_ult_input() -> bool:
	if use_ult():
		ult_buffer_t = 0.0
		return true
	if ult_energy >= Cfg.ULT_ENERGY_MAX and ult_active_id == "" and (ult_cast_lock > 0.0 or hitstop_t > 0.0):
		ult_buffer_t = Cfg.ULT_INPUT_BUFFER
	return false


func _tick_input_buffer(dt: float) -> void:
	fire_buffer_t = maxf(0.0, fire_buffer_t - dt)
	ult_buffer_t = maxf(0.0, ult_buffer_t - dt)
	if state != GameState.PLAY or round_phase != RoundPhase.FLYING or hitstop_t > 0.0:
		return
	if fire_buffer_t > 0.0 and reload_t <= 0.0:
		fire_buffer_t = 0.0
		var shot := _request_fire_input()
		if bool(shot.get("fired", false)) and round_phase != RoundPhase.FLYING:
			ult_buffer_t = 0.0
			return
	if ult_buffer_t > 0.0 and ult_energy >= Cfg.ULT_ENERGY_MAX and ult_active_id == "" and ult_cast_lock <= 0.0:
		ult_buffer_t = 0.0
		use_ult()


func aim_move(rel: Vector2) -> void:
	# Add a relative mouse motion (in pixels) to the virtual aim, clamped to the aim cone.
	# +x mouse → aim_yaw up → Cfg.aim_dir points right (+X). Gameplay time only: frozen during hitstop.
	if hitstop_t > 0.0:
		return
	aim_yaw += rel.x * Cfg.MOUSE_SENS
	aim_pitch -= rel.y * Cfg.MOUSE_SENS
	var a: Vector2 = Cfg.aim_angles(aim_yaw, aim_pitch)
	aim_yaw = a.x
	aim_pitch = a.y


func aim_set(yaw: float, pitch: float) -> void:
	var a: Vector2 = Cfg.aim_angles(yaw, pitch)
	aim_yaw = a.x
	aim_pitch = a.y


func aim_reset() -> void:
	aim_yaw = 0.0
	aim_pitch = 0.0
	cam_yaw = 0.0
	cam_pitch = 0.0


func aim_dir_current() -> Vector3:
	return Cfg.aim_dir(cam_yaw, cam_pitch)


func camera_forward() -> Vector3:
	# The TRUE forward of the camera node (-Z basis). This is what shots trace along.
	if camera == null or not is_instance_valid(camera):
		return Cfg.aim_dir(cam_yaw, cam_pitch)
	return (-camera.global_transform.basis.z).normalized()


func _apply_camera(dt: float, snap: bool = false) -> void:
	if camera == null:
		return
	if snap:
		cam_yaw = aim_yaw
		cam_pitch = aim_pitch
	else:
		var k: float = 1.0 - exp(-Cfg.AIM_SMOOTH * dt)
		cam_yaw = lerp(cam_yaw, aim_yaw, k)
		cam_pitch = lerp(cam_pitch, aim_pitch, k)
		# Exponential smoothing is asymptotic. Snap the sub-pixel tail so a
		# stationary mouse produces zero camera drift instead of turning forever.
		if absf(aim_yaw - cam_yaw) < 0.00002:
			cam_yaw = aim_yaw
		if absf(aim_pitch - cam_pitch) < 0.00002:
			cam_pitch = aim_pitch
	# camera kick (recoil) decays quickly
	var kick: float = cam_kick
	if not snap:
		cam_kick = maxf(0.0, cam_kick - dt * 5.0)
	var shake := Vector3.ZERO
	var roll: float = 0.0
	if cam_shake > 0.0:
		if not snap:
			cam_shake = maxf(0.0, cam_shake - dt)
		var a: float = cam_shake * 22.0 + anim_time * 8.0
		shake = Vector3(sin(a) * 0.035, cos(a * 1.3) * 0.03, 0.0) * cam_shake
		roll = sin(a * 0.8) * 0.012 * cam_shake
	var shake_t: float = 0.0
	if state == GameState.PLAY:
		shake_t = anim_time * 1.6
	var pos: Vector3 = Cfg.CAM_POS + shake + Vector3(sin(shake_t) * 0.012, sin(shake_t * 1.7 + 0.5) * 0.010, 0.0)
	camera.position = pos
	# v2 FIX: Godot's camera rotates LEFT for positive Y — aim_dir(+yaw) points RIGHT, so negate yaw.
	camera.rotation = Vector3(cam_pitch + kick * 0.035, -cam_yaw, roll)
	camera.fov = Cfg.CAM_FOV + fov_pulse


func _input_key(k: int) -> void:
	match state:
		GameState.TITLE:
			if k == KEY_ENTER or k == KEY_KP_ENTER or k == KEY_SPACE:
				start_run()
			elif k == KEY_C:
				enter_select()
			elif k == KEY_D:
				cycle_difficulty(1)
			elif k == KEY_G:
				open_collection()
			elif k == KEY_A or k == KEY_LEFT:
				cycle_difficulty(-1)
		GameState.SELECT:
			if k == KEY_A or k == KEY_LEFT:
				select_step(-1)
			elif k == KEY_D or k == KEY_RIGHT:
				select_step(1)
			elif k == KEY_ENTER or k == KEY_KP_ENTER or k == KEY_SPACE:
				confirm_select()
			elif k == KEY_ESCAPE:
				cancel_select()
		GameState.COLLECTION:
			if k == KEY_ESCAPE or k == KEY_G:
				close_collection()
			elif k == KEY_A or k == KEY_LEFT or k == KEY_PAGEUP:
				collection_page_turn(-1)
			elif k == KEY_D or k == KEY_RIGHT or k == KEY_PAGEDOWN:
				collection_page_turn(1)
			elif k == KEY_F:
				_on_ui_collection_filter()
		GameState.PLAY:
			if k == KEY_ESCAPE:
				toggle_pause()
			elif k == KEY_R:
				start_reload()
			elif k == KEY_F:
				_request_ult_input()
			elif k == KEY_ENTER or k == KEY_KP_ENTER or k == KEY_SPACE:
				if round_phase == RoundPhase.RESOLVED:
					skip_feedback()
		GameState.PAUSED:
			if k == KEY_ESCAPE or k == KEY_ENTER or k == KEY_KP_ENTER or k == KEY_SPACE:
				resume_game()
			elif k == KEY_R:
				restart_run()
			elif k == KEY_Q:
				quit_to_title()
		GameState.RESULT:
			if k == KEY_ENTER or k == KEY_KP_ENTER or k == KEY_SPACE:
				restart_run()
			elif k == KEY_ESCAPE:
				quit_to_title()


func _tick_fx(dt: float) -> void:
	# dt here is game time (0 when hitstop / bullet time scales it); purely cosmetic timers use it.
	_apply_camera(dt, false)
	shots_fired_fx = maxf(0.0, shots_fired_fx - maxf(dt, 0.0001))
	fov_pulse = maxf(0.0, fov_pulse - maxf(dt, 0.001) * 38.0)
	hit_flash_t = maxf(0.0, hit_flash_t - maxf(dt, 0.0001))
	shield_flash_t = maxf(0.0, shield_flash_t - maxf(dt, 0.0001))
	if hitmarker_t > 0.0:
		hitmarker_t = maxf(0.0, hitmarker_t - maxf(dt, 0.0001))
		if hitmarker_t <= 0.0:
			hitmarker_kind = ""
	if gun_trail != null and gun_trail.visible:
		if shots_fired_fx <= 0.0:
			gun_trail.visible = false
			if gun_trail2 != null:
				gun_trail2.visible = false
	_tick_fx_list(maxf(dt, 0.0001))
	# hover detection (aimed word highlight)
	_update_hover()
	# still moment timer
	if still_active:
		still_t += maxf(dt, 0.0001)
		if ui != null:
			ui.tick_still(maxf(dt, 0.0001))
	if ui != null:
		ui.set_flash(hit_flash_t / 0.45, shield_flash_t / 0.45)
		ui.set_hitmarker(hitmarker_t, hitmarker_kind)


func _update_hover() -> void:
	hover_word_idx = -1
	if state != GameState.PLAY or round_phase != RoundPhase.FLYING:
		for i in words.size():
			words[i]["hover"] = false
		return
	var origin: Vector3 = camera.global_position if camera != null else Cfg.CAM_POS
	var dir: Vector3 = camera_forward()
	var best_i: int = -1
	var best_t: float = 1.0e9
	for i in words.size():
		var w: Dictionary = words[i]
		w["hover"] = false
		if not bool(w["alive"]):
			continue
		var hp_pos: Vector3 = _world_head_pos(w)
		if hp_pos.z >= Cfg.DANGER_Z - 0.02:
			continue
		if not Cfg.ray_hits_word(origin, dir, hp_pos.z, hp_pos.x, hp_pos.y, float(w["half_w"]) + HIT_TOLERANCE, float(w["half_h"]) + HIT_TOLERANCE):
			continue
		var th: float = Cfg.ray_word_hit_distance(origin, dir, hp_pos.z)
		if th > 0.0 and th < best_t:
			best_t = th
			best_i = i
	hover_word_idx = best_i
	for i in words.size():
		words[i]["hover"] = i == hover_word_idx


const HIT_TOLERANCE := 0.06


func start_reload() -> bool:
	# Manual reload (R). Fails when already full, already reloading, or not in PLAY/FLYING-RESOLVED.
	if state != GameState.PLAY:
		return false
	if _volt_free_fire():
		return false
	if reload_t > 0.0 or mag >= mag_max:
		return false
	if round_phase == RoundPhase.INTRO:
		return false
	reload_t = reload_time_current()
	reload_total = reload_t
	reload_count += 1
	reload_sfx_in_done = false
	reload_sfx_rack_done = false
	play_sfx_alt("reload_out", "reload")
	if fp_rig != null:
		fp_rig.reload(reload_total)
	ui.refresh_hud(self)
	return true


func reload_time_current() -> float:
	# mira ult: reload time ×0.25 while active (0.6 s -> 0.15 s, 1.0 s -> 0.25 s)
	var base: float = Cfg.hero_reload_time(hero)
	if ult_active_id == "mira" and ult_time_left > 0.0:
		return base * Cfg.ULT_MIRA_RELOAD_MUL
	return base


func _auto_reload_if_empty() -> void:
	# Empty magazine always starts an automatic reload (also right after a round-winning
	# shot, so the next round begins with a loaded gun).
	if _volt_free_fire():
		return
	if mag <= 0 and reload_t <= 0.0 and state == GameState.PLAY and round_phase != RoundPhase.INTRO:
		reload_t = reload_time_current()
		reload_total = reload_t
		reload_count += 1
		reload_sfx_in_done = false
		reload_sfx_rack_done = false
		play_sfx_alt("reload_out", "reload")
		if fp_rig != null:
			fp_rig.reload(reload_total)
		ui.refresh_hud(self)


func _tick_reload(dt: float) -> void:
	if reload_t > 0.0:
		var r: float = 1.0 - clampf(reload_t / maxf(reload_total, 0.01), 0.0, 1.0)
		if not reload_sfx_in_done and r >= 0.55:
			reload_sfx_in_done = true
			play_sfx_alt("reload_in", "reload")
		if not reload_sfx_rack_done and r >= 0.86:
			reload_sfx_rack_done = true
			play_sfx_alt("reload_rack", "reload")
		reload_t = maxf(0.0, reload_t - dt)
		if reload_t <= 0.0:
			reload_t = 0.0
			mag = mag_max
			ui.refresh_hud(self)
			if reload_sfx_rack_done:
				play_sfx("ui_confirm")
			else:
				play_sfx_alt("reload_rack", "reload")


func _has_sfx(n: String) -> bool:
	# True when the SFX file is actually loaded; when false, call sites play a v1 fallback name
	# via play_sfx_alt(primary, fallback) so logic/selftest stays uniform whether or not the
	# v2 sfx files are present yet.
	var p: AudioStreamPlayer = sfx.get(n)
	return p != null and p.stream != null


func play_sfx_alt(primary: String, fallback: String) -> void:
	# Always records the primary name in sfx_calls (what the design intends to play); actually
	# plays the primary file when present, otherwise the v1 fallback file when present.
	sfx_calls[primary] = int(sfx_calls.get(primary, 0)) + 1
	last_sfx = primary
	sfx_last_frame = Engine.get_process_frames()
	sfx_last_usec = Time.get_ticks_usec()
	var p: AudioStreamPlayer = sfx.get(primary)
	if p != null and p.stream != null:
		if sfx_on:
			sfx_counts[primary] = int(sfx_counts.get(primary, 0)) + 1
			p.volume_db = float(Cfg.SFX_BASE_VOLUME_DB.get(primary, -4.0))
			p.play()
		return
	var pf: AudioStreamPlayer = sfx.get(fallback)
	if pf != null and pf.stream != null and sfx_on:
		sfx_counts[fallback] = int(sfx_counts.get(fallback, 0)) + 1
		pf.volume_db = float(Cfg.SFX_BASE_VOLUME_DB.get(fallback, -4.0))
		pf.play()


func _play_hero_sfx(base: String, suffix: String = "") -> void:
	# shot_{hero} with fallback to shot
	play_sfx_alt(base + suffix, base)


func fire_shot() -> Dictionary:
	# Fire one ray from the camera along its TRUE forward direction. Returns a result dict:
	# {fired, reason, hit, kind ("correct"|"wrong"|"miss"), word}
	var out: Dictionary = {"fired": false, "reason": "", "hit": false, "kind": "none", "word": ""}
	if state != GameState.PLAY:
		out["reason"] = "not_playing"
		return out
	if round_phase == RoundPhase.RESOLVED:
		out["reason"] = "resolved"
		return out
	if round_phase == RoundPhase.INTRO:
		out["reason"] = "intro"
		return out
	if hitstop_t > 0.0:
		out["reason"] = "hitstop"
		return out
	if reload_t > 0.0:
		out["reason"] = "reloading"
		return out
	var free_fire: bool = _volt_free_fire()
	if mag <= 0 and not free_fire:
		_auto_reload_if_empty()
		out["reason"] = "empty"
		return out
	out["fired"] = true
	if not free_fire:
		mag -= 1
	shots_fired += 1
	shots_fired_fx = 0.09
	cam_kick = 1.0
	fov_pulse = maxf(fov_pulse, Cfg.FOV_PULSE)
	cam_shake = maxf(cam_shake, 0.12)
	gun_sway.x += 0.5
	ult_bolt_gold = free_fire
	_play_hero_sfx("shot", "_" + hero_id)
	if fp_rig != null:
		fp_rig.fire(1.0)
	ui.hud_kick_mag()
	ui.hitmarker_spacing(0.0)
	# ray from the camera's real transform (never the virtual aim)
	var origin: Vector3 = camera.global_position if camera != null else Cfg.CAM_POS
	var dir: Vector3 = camera_forward()
	last_shot_origin = origin
	last_shot_dir = dir
	# find the nearest alive word intersecting the ray
	var best: Dictionary = {}
	var best_t: float = 1.0e9
	for w in words:
		if not bool(w["alive"]):
			continue
		var hp_pos: Vector3 = _world_head_pos(w)
		var wz: float = hp_pos.z
		if wz >= Cfg.DANGER_Z - 0.02:
			continue
		if not Cfg.ray_hits_word(origin, dir, wz, hp_pos.x, hp_pos.y, float(w["half_w"]) + HIT_TOLERANCE, float(w["half_h"]) + HIT_TOLERANCE):
			continue
		var t_hit: float = Cfg.ray_word_hit_distance(origin, dir, wz)
		if t_hit > 0.0 and t_hit < best_t:
			best_t = t_hit
			best = w
	var hit_pos: Vector3 = origin + dir * minf(best_t, 28.0) if not best.is_empty() else origin + dir * 28.0
	_show_tracer(origin, dir, hit_pos)
	if best.is_empty():
		out["kind"] = "miss"
		missed_shots += 1
		round_clean = false
		if mag <= 0 and not free_fire:
			_auto_reload_if_empty()
		ui.refresh_hud(self)
		return out
	# hit a word
	shots_hit += 1
	out["hit"] = true
	out["word"] = str(best["word"])
	if bool(best["is_answer"]):
		out["kind"] = "correct"
		best["hit"] = true
		_handle_correct_hit(best, hit_pos)
	else:
		out["kind"] = "wrong"
		best["hit"] = true
		_handle_wrong_hit(best, hit_pos)
	if mag <= 0 and not free_fire:
		_auto_reload_if_empty()
	return out


func _show_tracer(origin: Vector3, dir: Vector3, hit_pos: Vector3) -> void:
	if gun_trail == null:
		return
	# Thick additive gradient beam from the muzzle toward the hit point (near camera, world space).
	var dist: float = origin.distance_to(hit_pos)
	last_tracer_dist = dist
	var start_global: Vector3 = origin + dir * 0.55
	if fp_rig != null:
		var mw: Vector3 = fp_rig.muzzle_world_pos()
		# start slightly toward the hit so the beam reads as leaving the muzzle
		start_global = origin + dir * 0.45 + (mw - origin) * 0.25
	var length: float = start_global.distance_to(hit_pos)
	var mid: Vector3 = (start_global + hit_pos) * 0.5
	var col: Color = hero.get("accent", Color(0.55, 0.90, 1.0))
	if ult_bolt_gold:
		col = Color(1.0, 0.84, 0.25)
	gun_trail_mat.albedo_color = Color(col.r, col.g, col.b, 0.92)
	gun_trail2_mat.albedo_color = Color(col.r * 0.7 + 0.3, col.g * 0.7 + 0.3, col.b * 0.7 + 0.3, 0.35)
	for tr in [gun_trail, gun_trail2]:
		if tr == null:
			continue
		tr.visible = true
		tr.global_position = mid
		var z_axis: Vector3 = (hit_pos - start_global).normalized()
		if z_axis.length() > 0.5:
			var up: Vector3 = Vector3.UP if absf(z_axis.y) < 0.95 else Vector3.RIGHT
			var x_axis: Vector3 = up.cross(z_axis).normalized()
			var y_axis: Vector3 = z_axis.cross(x_axis).normalized()
			tr.global_transform = Transform3D(Basis(x_axis, y_axis, z_axis).scaled(Vector3(1.0, 1.0, maxf(0.1, length))), mid)


# ============================================================ hit / resolve handling

func _handle_correct_hit(w: Dictionary, hit_pos: Vector3) -> void:
	var pos: Vector3 = hit_pos if hit_pos.length() > 0.1 else _world_head_pos(w)
	last_hit_pos = pos
	var wpos: Vector3 = _world_head_pos(w)
	w["alive"] = false
	w["locked"] = false
	var was_perfect: bool = round_clean
	var kind: String = "perfect" if was_perfect else "success"
	# ---- feedback: freeze frame, FOV punch, micro shake/roll, hitmarker, 3D fragments, shock ring
	hitstop_t = Cfg.HITSTOP_TIME
	fov_pulse = maxf(fov_pulse, Cfg.FOV_PULSE * 1.6)
	cam_shake = maxf(cam_shake, 0.55)
	cam_kick = maxf(cam_kick, 0.6)
	hitmarker_t = Cfg.HITMARKER_TIME
	hitmarker_kind = kind
	hitmarker_count += 1
	_last_hit_kind = kind
	if ui != null:
		ui.set_hitmarker(hitmarker_t, hitmarker_kind)
	_play_hero_sfx("hitmarker_crit" if was_perfect else "hitmarker", "")
	play_sfx_alt("hit_impact", "")
	if was_perfect:
		play_sfx("perfect")
		_start_bullet_time()
	else:
		play_sfx("hit_correct")
	# dissolve all words; the hit one explodes into glyph fragments
	_dissolve_word(w, Color(0.35, 0.95, 1.0), 30, 7.5, true)
	_spawn_hit_fragments(w, wpos, pos, was_perfect)
	_spawn_shock_ring(pos, Color(0.5, 0.95, 1.0) if not was_perfect else Color(1.0, 0.84, 0.30), 2.6)
	_spawn_burst(pos, Color(0.35, 0.95, 1.0) if not was_perfect else Color(1.0, 0.85, 0.35), 26, 8.0, 0.6, was_perfect)
	for o in words:
		if o != w and bool(o["alive"]):
			o["alive"] = false
			_dissolve_word(o, Color(0.60, 0.50, 0.95), 8, 3.0, true)
	if fp_rig != null:
		fp_rig.flash_hit(kind)
	# ---- scoring: base × hero.score_mul × blaze ult (1.5), round() half-up then int()
	var combo_before: int = combo
	var pts: int = Cfg.round_points(was_perfect, combo_before, Cfg.hero_score_mul(hero), ult_round_score_mul)
	score += pts
	round_points_last = pts
	combo = combo_before + 1
	combo_max = maxi(combo_max, combo)
	correct_rounds += 1
	round_outcome = "perfect" if was_perfect else "success"
	if was_perfect:
		perfect_rounds += 1
	if combo_before > 0:
		play_sfx_alt("combo_up", "combo")
	# ---- floating text (screen-space, anchored at the hit point)
	var bonus_txt: String = "+%d" % pts
	_spawn_floater(pos + Vector3(0, 0.72, 0), bonus_txt, Color(1.0, 0.86, 0.32) if was_perfect else Color(0.55, 1.0, 0.72), 34 if was_perfect else 28)
	if was_perfect:
		_spawn_floater(pos + Vector3(0, 1.12, 0), "PERFECT!", Color(1.0, 0.84, 0.30), 24)
	if combo >= 2:
		_spawn_floater(pos + Vector3(0, 0.28, 0), "COMBO ×%d" % combo, Color(0.55, 0.95, 1.0), 20)
	if combo_before > 0:
		ui.combo_pop()
	# ---- energy +25 per correct hit (capped at 100)
	last_energy_gain = 0
	if ult_energy < Cfg.ULT_ENERGY_MAX:
		var before_e: int = ult_energy
		ult_energy = mini(Cfg.ULT_ENERGY_MAX, ult_energy + Cfg.ULT_ENERGY_PER_HIT)
		last_energy_gain = ult_energy - before_e
	if ult_energy >= Cfg.ULT_ENERGY_MAX and not ult_ready_announced:
		ult_ready_announced = true
		ult_hud_prompt = true
		play_sfx_alt("ult_ready", "combo")
		ui.flash_ult_ready()
	# ---- the English line starts NOW (hero voice → generic fallback); never blocked by Chinese cue
	_enter_resolved(round_outcome, wpos, true)
	round_history.append({"quote": quote, "outcome": round_outcome, "points": pts, "combo": combo, "answer": str(quote.get("answer", ""))})
	last_played_quote = quote


func _handle_wrong_hit(w: Dictionary, hit_pos: Vector3) -> void:
	var pos: Vector3 = hit_pos if hit_pos.length() > 0.1 else _world_head_pos(w)
	w["alive"] = false
	w["hover"] = false
	if w["node"] != null and is_instance_valid(w["node"]):
		w["node"].visible = false
	_spawn_burst(pos, Color(1.0, 0.35, 0.35), 22, 6.0, 0.6)
	_spawn_fragments(w, pos, Color(1.0, 0.32, 0.30), 10, 4.5)
	_spawn_shock_ring(pos, Color(1.0, 0.30, 0.30), 1.4)
	words_remaining = maxi(0, words_remaining - 1)
	wrong_shots += 1
	round_clean = false
	score = Cfg.apply_wrong(score)
	var had_combo: int = combo
	combo = 0
	hitmarker_t = Cfg.HITMARKER_TIME
	hitmarker_kind = "wrong"
	_last_hit_kind = "wrong"
	hitmarker_count += 1
	if ui != null:
		ui.set_hitmarker(hitmarker_t, hitmarker_kind)
	fov_pulse = maxf(fov_pulse, -Cfg.FOV_PULSE * 0.6)
	cam_shake = maxf(cam_shake, 0.25)
	hit_flash_t = maxf(hit_flash_t, 0.18)
	play_sfx_alt("wrong_buzz", "wrong")
	if fp_rig != null:
		fp_rig.flash_hit("wrong")
	ui.combo_break(had_combo)
	ui.hud_toast("✗ 打错了：%s  −25" % str(w["word"]), Color(1.0, 0.45, 0.42))
	ui.refresh_hud(self)
	refresh_visuals(0.0, false)
	# round continues; the correct word is still flying


func _handle_word_reached_player(w: Dictionary) -> void:
	var pos: Vector3 = _world_head_pos(w)
	w["alive"] = false
	if w["node"] != null and is_instance_valid(w["node"]):
		w["node"].visible = false
	_spawn_burst(Vector3(pos.x * 0.6, 1.25, -0.25), Color(1.0, 0.30, 0.35), 26, 6.0, 0.6, true)
	for o in words:
		if o != w and bool(o["alive"]):
			o["alive"] = false
			if o["node"] != null and is_instance_valid(o["node"]):
				o["node"].visible = false
	round_clean = false
	score = Cfg.apply_hit(score)
	var had_combo: int = combo
	combo = 0
	hit_rounds += 1
	cam_shake = 14.0
	hitstop_t = maxf(hitstop_t, 0.06)
	hitmarker_t = Cfg.HITMARKER_TIME
	hitmarker_kind = "hit"
	_last_hit_kind = "hit"
	hitmarker_count += 1
	if ui != null:
		ui.set_hitmarker(hitmarker_t, hitmarker_kind)
	ui.combo_break(had_combo)
	if shield > 0:
		shield -= 1
		shield_breaks += 1
		shield_flash_t = 0.45
		play_sfx("shield_break")
		_spawn_shock_ring(Vector3(0.0, 1.4, -0.6), Color(0.35, 0.85, 1.0), 2.2)
		ui.hud_toast("护盾吸收了撞击！", Color(0.45, 0.92, 1.0))
		ui.shield_break_fx()
	else:
		hp = maxi(0, hp - 1)
		hit_flash_t = 0.45
		play_sfx_alt("hit_impact", "")
		play_sfx("damage")
		ui.hurt_crack()
		ui.hud_toast("被 %s 撞到了！ −100" % str(quote.get("answer", "")), Color(1.0, 0.40, 0.40))
	if fp_rig != null:
		fp_rig.flash_hit("hit")
	round_outcome = "hit"
	round_points_last = Cfg.SCORE_HIT
	round_history.append({"quote": quote, "outcome": "hit", "points": Cfg.SCORE_HIT, "combo": 0, "answer": str(quote.get("answer", ""))})
	last_played_quote = quote
	_enter_resolved("hit", pos, false)


func _enter_resolved(outcome: String, pos: Vector3, correct: bool) -> void:
	fire_buffer_t = 0.0
	ult_buffer_t = 0.0
	round_phase = RoundPhase.RESOLVED
	phase_t = 0.0
	phase_dur = clamp(Cfg.RESOLVE_TIME, Cfg.RESOLVE_TIME_MIN, Cfg.RESOLVE_TIME_MAX)
	words_resolved = true
	# Learn the correct answer in the archive.
	if outcome != "hit":
		var qid: String = str(quote.get("id", ""))
		if qid != "" and not learned.has(qid):
			learned.append(qid)
	ui.set_round_phase(self)
	# ---- English quote line: starts on the SAME frame the round resolves, full length preserved.
	if correct:
		var qid2: String = str(quote.get("id", ""))
		var qdur: float = _play_quote_voice_now(qid2, quote)
		if qdur > 0.0:
			phase_dur = maxf(phase_dur, qdur + Cfg.QUOTE_PAD)
		# cinematic still moment (correct / perfect)
		_start_still(quote, phase_dur)
	else:
		_stop_quote_voice()
		_clear_still()
	ui.set_feedback(self, outcome)
	ui.refresh_hud(self)
	refresh_visuals(0.0, false)


func skip_feedback() -> void:
	if state != GameState.PLAY or round_phase != RoundPhase.RESOLVED:
		return
	_stop_quote_voice()
	_clear_still()
	_after_resolve()


func _after_resolve() -> void:
	_stop_quote_voice()
	_clear_still()
	if bullet_t > 0.0:
		bullet_t = 0.0
		time_scale_mul = 1.0
	if hp <= 0:
		_finish_run()
		return
	if round_index + 1 >= Cfg.TOTAL_ROUNDS:
		_finish_run()
		return
	_start_round(round_index + 1)


func _finish_run() -> void:
	_stop_quote_voice()
	_clear_still()
	_clear_fx()
	_clear_ult_state()
	ult_energy = 0
	ult_cast_lock = 0.0
	hitstop_t = 0.0
	bullet_t = 0.0
	time_scale_mul = 1.0
	fov_pulse = 0.0
	ult_round_score_mul = 1.0
	ult_bolt_gold = false
	_clear_words()
	var grade: String = Cfg.grade_for(score, perfect_rounds, correct_rounds, hero)
	var accuracy: float = (float(shots_hit) / float(shots_fired)) if shots_fired > 0 else 0.0
	var cleared: bool = round_index + 1 >= Cfg.TOTAL_ROUNDS and hp > 0
	new_record = score > prev_best
	if new_record:
		best_scores[difficulty_id] = score
		record_flash_t = 0.5
	var combo_record := false
	if combo_max > best_combo:
		best_combo = combo_max
		combo_record = true
	save_progress()
	result_data = {
		"score": score, "grade": grade, "correct": correct_rounds, "perfect": perfect_rounds,
		"hit_rounds": hit_rounds, "rounds_played": round_history.size(), "total": Cfg.TOTAL_ROUNDS,
		"shots_fired": shots_fired, "shots_hit": shots_hit, "accuracy": accuracy,
		"wrong_shots": wrong_shots, "missed_shots": missed_shots, "combo_max": combo_max,
		"shield_breaks": shield_breaks, "hp": hp, "hp_max": hp_max, "cleared": cleared,
		"difficulty": difficulty_id, "difficulty_cn": str(difficulty.get("cn", "")),
		"hero": hero_id, "hero_cn": str(hero.get("cn", "")), "hero_en": str(hero.get("en", "")),
		"new_record": new_record, "prev_best": prev_best, "best": int(best_scores.get(difficulty_id, 0)),
		"combo_record": combo_record, "history": round_history.duplicate(true),
	}
	state = GameState.RESULT
	title_time = 0.0
	_clear_particles()
	_set_mouse_captured(false)
	play_sfx("game_over" if hit_rounds > 0 or not cleared else "record")
	if new_record:
		play_sfx("record")
	play_voice_cue(hero_id, "finish_win" if (cleared and hit_rounds == 0) else "finish_lose")
	muse_rig.set_cheer(cleared and hit_rounds == 0)
	muse_rig.visible = false
	if fp_rig != null:
		fp_rig.visible = false
	ui.show_result(self)
	if not selftest_mode:
		_start_bgm("result")
	# if the win/lose cue was blocked by a just-finished cue, force it
	if voice != null and voice.current_event != "finish_win" and voice.current_event != "finish_lose":
		play_voice_cue(hero_id, "finish_win" if (cleared and hit_rounds == 0) else "finish_lose", true)


# ============================================================ ultimate abilities (v2)

func _volt_free_fire() -> bool:
	return ult_active_id == "volt" and ult_time_left > 0.0


func ult_slow_mul() -> float:
	if ult_time_left <= 0.0:
		return 1.0
	match ult_active_id:
		"nova":
			return Cfg.ULT_NOVA_SPEED
		"luna":
			return Cfg.ULT_LUNA_SPEED
		"echo":
			return Cfg.ULT_ECHO_SPEED
	return 1.0


func _apply_ult_speed() -> void:
	var m: float = ult_slow_mul()
	for w in words:
		if w.has("base_speed"):
			w["speed"] = float(w["base_speed"]) * m


func use_ult() -> bool:
	# Cast the active hero's ultimate: requires PLAY + FLYING, full energy, not casting, not active.
	if state != GameState.PLAY:
		return false
	if round_phase != RoundPhase.FLYING:
		return false
	if hitstop_t > 0.0:
		return false
	if ult_cast_lock > 0.0:
		return false
	if ult_active_id != "":
		return false
	if ult_energy < Cfg.ULT_ENERGY_MAX:
		return false
	var hid: String = hero_id
	ult_active_id = hid
	ult_dur = Cfg.hero_ult_dur(hero)
	ult_time_left = ult_dur
	ult_energy = 0
	ult_ready_announced = false
	ult_hud_prompt = false
	ult_cast_lock = Cfg.ULT_CAST_LOCK
	ult_cast_count += 1
	ult_cutin_t = ult_cutin_dur
	# --- shared cast: cut-in, sfx, voice (ult cue), gun cast pose + glow
	if fp_rig != null:
		fp_rig.show_ult_cast(hero, 0.9)
		fp_rig.set_ult_active(true)
	play_sfx("ult_" + hid)
	play_voice_cue(hid, "ult", true)
	_spawn_cast_particles(hid)
	ui.show_ult_cutin(hid, hero, ult_cutin_dur)
	ui.set_ult_filter(hid, true, ult_dur)
	var ult_player: AudioStreamPlayer = sfx.get("ult_" + hid)
	var vhist: Array = voice.history if voice != null else []
	var vrec: Dictionary = vhist[vhist.size() - 1] if not vhist.is_empty() else {}
	ult_trigger_log.append({
		"hero": hid,
		"frame": Engine.get_process_frames(),
		"sfx_frame": sfx_last_frame,
		"voice_frame": int(vrec.get("frame", -1)),
		"sfx_usec": sfx_last_usec,
		"voice_usec": int(vrec.get("usec", 0)),
		"sfx_playing": ult_player != null and ult_player.playing,
		"sfx_dur": ult_player.stream.get_length() if ult_player != null and ult_player.stream != null else 0.0,
		"voice_event": str(vrec.get("event", "")),
		"voice_hero": str(vrec.get("hero", "")),
		"voice_playing": voice != null and voice.is_playing(),
		"voice_dur": voice.current_dur if voice != null else 0.0,
		"cutin_active": ui.is_ult_cutin_active(),
		"cutin_id": ui._ult_cutin_id,
		"cutin_dur": ult_cutin_dur,
	})
	if ult_trigger_log.size() > 64:
		ult_trigger_log.pop_front()
	ult_bolt_gold = hid == "volt"
	# --- hero-specific effects
	match hid:
		"nova":
			for w in words:
				if bool(w["alive"]) and bool(w["is_answer"]):
					w["locked"] = true
			mag = mag_max
			reload_t = 0.0
			_apply_ult_speed()
		"mira":
			if not _mira_cap_applied:
				_mira_cap_applied = true
				shield_max += Cfg.ULT_MIRA_SHIELD
			shield = mini(shield + Cfg.ULT_MIRA_SHIELD, shield_max)
			mag = mag_max
			reload_t = 0.0
			if fp_rig != null:
				fp_rig.clear_transient()
		"blaze":
			for w in words:
				if bool(w["alive"]) and not bool(w["is_answer"]):
					w["alive"] = false
					_dissolve_word(w, Color(1.0, 0.45, 0.10), 16, 6.0, true)
			ult_round_score_mul = Cfg.ULT_BLAZE_SCORE_MUL
			ult_time_left = 0.0   # instant effect (score buff applies until the round resolves)
		"luna":
			_apply_ult_speed()
		"volt":
			reload_t = 0.0
			mag = mag_max
			if fp_rig != null:
				fp_rig.clear_transient()
		"echo":
			for w in words:
				if bool(w["alive"]):
					var nz: float = maxf(float(w["z"]) - Cfg.ULT_ECHO_PUSH, Cfg.SPAWN_Z)
					w["z"] = nz
			hp = mini(hp + Cfg.ULT_ECHO_HP, hp_max)
			if not _echo_cap_applied:
				_echo_cap_applied = true
				shield_max += Cfg.ULT_ECHO_SHIELD
			shield = mini(shield + Cfg.ULT_ECHO_SHIELD, shield_max)
			_apply_ult_speed()
	ult_time_left = maxf(ult_time_left, 0.0)
	ui.refresh_hud(self)
	refresh_visuals(0.0, false)
	print("ULT_CAST hero=%s dur=%.1f" % [hid, ult_dur])
	return true


func _tick_ult(dt: float) -> void:
	if ult_cast_lock > 0.0:
		ult_cast_lock = maxf(0.0, ult_cast_lock - dt)
	if ult_cutin_t > 0.0:
		ult_cutin_t = maxf(0.0, ult_cutin_t - dt)
	if ult_active_id != "":
		ult_time_left = maxf(0.0, ult_time_left - dt)
		if ult_time_left <= 0.0:
			var ended: String = ult_active_id
			ult_active_id = ""
			ult_bolt_gold = false
			for w in words:
				w["locked"] = false
			if fp_rig != null:
				fp_rig.set_ult_active(false)
			ui.set_ult_filter("", false)
			_apply_ult_speed()
			ui.refresh_hud(self)
			print("ULT_END hero=%s" % ended)


func _spawn_cast_particles(hid: String) -> void:
	# Hero-colored particles bursting around the player at cast time.
	var col: Color = hero.get("color", Color(1.0, 0.6, 0.2))
	var acc: Color = hero.get("accent", Color(0.2, 0.85, 1.0))
	for i in 3:
		var p: Vector3 = Vector3(-2.2 + float(i) * 2.2, 1.1 + float(i % 2) * 0.7, -2.4)
		_spawn_burst(p, col if i % 2 == 0 else acc, 12, 4.5, 0.7, false)


# ============================================================ still moment (cinema still)

func still_path_for(quote_id: String) -> String:
	return "res://assets/stills/%s.jpg" % quote_id


func _load_still_tex(quote_id: String) -> Texture2D:
	if _still_cache.has(quote_id):
		return _still_cache[quote_id]
	var tex: Texture2D = null
	var path: String = still_path_for(quote_id)
	if FileAccess.file_exists(path):
		var abs_p: String = ProjectSettings.globalize_path(path)
		var img: Image = null
		if FileAccess.file_exists(abs_p):
			img = Image.load_from_file(abs_p)
		if img == null or img.is_empty():
			img = Image.load_from_file(path)
		if img != null and not img.is_empty():
			tex = ImageTexture.create_from_image(img)
	_still_cache[quote_id] = tex
	return tex


func _start_still(q: Dictionary, dur: float) -> void:
	# Show the 16:9 still frame ("电影时刻") for a correct/perfect hit. Falls back gracefully.
	still_active = false
	still_has_image = false
	still_texture = null
	still_fallback_shown = false
	still_quote_id = ""
	still_t = 0.0
	still_dur = maxf(dur, 1.2)
	if q.is_empty():
		return
	var qid: String = str(q.get("id", ""))
	still_quote_id = qid
	var use_img: bool = Cfg.STILL_MODE and qid != ""
	if use_img:
		var tex: Texture2D = _load_still_tex(qid)
		if tex != null:
			still_has_image = true
			still_texture = tex
	still_active = true
	still_fallback_shown = not still_has_image
	if still_has_image:
		play_sfx_alt("still_pop", "ui_confirm")
	if fp_rig != null:
		# "cinema moment": the first-person gun steps out of frame so it never covers the captions
		fp_rig.visible = false
	if ui != null:
		ui.show_still(q, still_texture, still_has_image, still_dur, hero)


func _clear_still() -> void:
	var was: bool = still_active
	still_active = false
	still_t = 0.0
	still_quote_id = ""
	still_texture = null
	still_has_image = false
	still_fallback_shown = false
	if ui != null:
		ui.hide_still()
	if fp_rig != null and (state == GameState.PLAY or state == GameState.PAUSED):
		fp_rig.visible = true


# ============================================================ juice FX (fragments / rings / floaters)

func _tick_fx_list(dt: float) -> void:
	var keep: Array = []
	for f in fx_list:
		f["t"] = float(f["t"]) + dt
		var life: float = float(f["life"])
		var u: float = clampf(float(f["t"]) / maxf(life, 0.001), 0.0, 1.0)
		var n = f.get("node", null)
		if float(f["t"]) >= life or n == null or not is_instance_valid(n):
			if n != null and is_instance_valid(n):
				n.visible = false
				if n is Label3D:
					n.text = ""
			continue
		match str(f["kind"]):
			"fragment":
				var vel: Vector3 = f["vel"]
				vel.y -= 5.5 * dt
				f["vel"] = vel
				n.position += vel * dt
				n.rotation += (f["spin"] as Vector3) * dt
				var sc: float = float(f["scale"]) * (1.0 - u * u)
				n.scale = Vector3.ONE * maxf(0.001, sc)
				if n is Label3D:
					var m: Color = f["col"]
					n.modulate = Color(m.r, m.g, m.b, 1.0 - u)
			"ring":
				var rsc: float = float(f["scale0"]) + (float(f["scale1"]) - float(f["scale0"])) * (1.0 - pow(1.0 - u, 2.0))
				n.scale = Vector3.ONE * rsc
				var mm: StandardMaterial3D = f["mat"]
				var c: Color = f["col"]
				mm.albedo_color = Color(c.r, c.g, c.b, (1.0 - u) * float(f.get("alpha", 0.9)))
			"burst":
				var bv: Vector3 = f["vel"]
				bv *= maxf(0.0, 1.0 - 2.2 * dt)
				bv.y -= 3.5 * dt
				f["vel"] = bv
				n.position += bv * dt
				n.scale = Vector3.ONE * float(f["scale"]) * (0.35 + 0.9 * (1.0 - u))
		keep.append(f)
	fx_list = keep


func _clear_fx() -> void:
	for f in fx_list:
		var n = f.get("node", null)
		if n != null and is_instance_valid(n):
			n.visible = false
			if n is Label3D:
				n.text = ""
	fx_list = []


func _fx_count() -> int:
	return fx_list.size()


func _spawn_fragments(w: Dictionary, pos: Vector3, col: Color, count: int, speed: float) -> void:
	# Break a word into letter fragments that fly apart, spin and shrink.
	var text: String = str(w.get("word", ""))
	if text == "":
		return
	for i in count:
		var ch: String = text.substr(i % text.length(), 1)
		if ch == " ":
			ch = "•"
		var lbl: Label3D = _take_visible_pool_node(fragment_label_pool) as Label3D
		if lbl == null:
			break
		lbl.text = ch
		lbl.modulate = Color(1, 1, 1, 1)
		lbl.outline_modulate = Color(col.r * 0.4, col.g * 0.4, col.b * 0.4, 1.0)
		lbl.visible = true
		lbl.global_position = pos + Vector3(_rng.randf_range(-0.35, 0.35), _rng.randf_range(-0.25, 0.25), 0.1)
		var a: float = TAU * float(i) / float(count) + _rng.randf_range(-0.3, 0.3)
		var el: float = _rng.randf_range(-0.7, 0.9)
		var dir := Vector3(cos(a) * cos(el), sin(el), 0.5 * absf(cos(a))).normalized()
		var sp: float = speed * _rng.randf_range(0.55, 1.25)
		fx_list.append({
			"kind": "fragment", "node": lbl, "t": 0.0, "life": _rng.randf_range(0.42, 0.72),
			"vel": dir * sp, "spin": Vector3(_rng.randf_range(-8, 8), _rng.randf_range(-8, 8), _rng.randf_range(-10, 10)),
			"scale": _rng.randf_range(0.75, 1.25), "col": col.lightened(0.25),
		})


func _spawn_hit_fragments(w: Dictionary, wpos: Vector3, hit_pos: Vector3, perfect: bool) -> void:
	var col: Color = Color(1.0, 0.84, 0.32) if perfect else Color(0.45, 0.95, 1.0)
	_spawn_fragments(w, wpos, col, 12, 6.5)
	# extra neon shards come from the same warmed ShardPool as every other hit.
	for i in 8:
		var shard: MeshInstance3D = _mk_burst_quad(col, 0.13)
		if shard == null:
			break
		fx_list.append({
			"kind": "burst", "node": shard, "t": 0.0, "life": 0.42,
			"vel": Vector3(_rng.randf_range(-3.5, 3.5), _rng.randf_range(-2.0, 3.6), _rng.randf_range(0.5, 2.5)),
			"scale": _rng.randf_range(0.5, 1.0),
		})
		shard.position = wpos + Vector3(_rng.randf_range(-0.3, 0.3), _rng.randf_range(-0.2, 0.2), 0.1)


func _mk_burst_quad(col: Color, _size: float) -> MeshInstance3D:
	var mi: MeshInstance3D = _take_visible_pool_node(shard_pool) as MeshInstance3D
	if mi == null:
		return null
	var mat: StandardMaterial3D = mi.material_override as StandardMaterial3D
	mat.albedo_color = Color(col.r, col.g, col.b, 0.95)
	mi.visible = true
	return mi


func _take_visible_pool_node(pool: Array):
	for item in pool:
		if item != null and is_instance_valid(item) and not bool((item as Node3D).visible):
			return item
	return null


func _spawn_shock_ring(pos: Vector3, col: Color, size: float) -> void:
	# M3: expand a warmed ring instead of allocating mesh + material per hit.
	var mi: MeshInstance3D = _take_visible_pool_node(shock_ring_pool) as MeshInstance3D
	if mi == null:
		return
	var mat: StandardMaterial3D = mi.material_override as StandardMaterial3D
	mat.albedo_color = Color(col.r, col.g, col.b, 0.9)
	mi.visible = true
	mi.global_position = pos
	mi.scale = Vector3.ONE * size * 0.35
	fx_list.append({"kind": "ring", "node": mi, "mat": mat, "col": col, "t": 0.0, "life": 0.38, "scale0": size * 0.35, "scale1": size, "alpha": 0.9})


func _ring_tex_shared() -> GradientTexture2D:
	var g := Gradient.new()
	g.offsets = PackedFloat32Array([0.0, 0.62, 0.80, 0.90, 1.0])
	g.colors = PackedColorArray([Color(1, 1, 1, 0.0), Color(1, 1, 1, 0.0), Color(1, 1, 1, 1.0), Color(1, 1, 1, 0.35), Color(1, 1, 1, 0.0)])
	var t := GradientTexture2D.new()
	t.gradient = g
	t.width = 64
	t.height = 64
	t.fill = GradientTexture2D.FILL_RADIAL
	t.fill_from = Vector2(0.5, 0.5)
	t.fill_to = Vector2(1.0, 0.5)
	return t


func _spawn_floater(world_pos: Vector3, text: String, col: Color, font_size: int = 28) -> void:
	if ui == null or camera == null:
		return
	if camera.is_position_behind(world_pos):
		return
	var sp: Vector2 = camera.unproject_position(world_pos)
	ui.add_floater(sp, text, col, font_size)
	floater_count += 1


func _start_bullet_time() -> void:
	bullet_t = Cfg.BULLET_TIME_DUR
	time_scale_mul = Cfg.BULLET_TIME_SCALE
	play_sfx_alt("freeze_in", "combo")
	ui.bullet_time_fx(true)


func debug_force_resolve_skip() -> void:
	# selftest helper: jump straight past the feedback beat
	if round_phase == RoundPhase.RESOLVED:
		_stop_quote_voice()
		_clear_still()
		_after_resolve()


# ============================================================ visuals refresh

func refresh_visuals(dt: float, snap: bool = false, hitstop_only: bool = false) -> void:
	_update_dust(dt, anim_time)
	# gate rotation & pulsing
	if gate_root != null:
		gate_root.rotation.z += dt * 0.35
		var pl: float = 0.82 + 0.18 * sin(anim_time * 2.6)
		if gate_ring_mat != null:
			gate_ring_mat.emission_energy_multiplier = 1.8 + 0.8 * pl
	# words
	if word_root != null:
		for w in words:
			if bool(w["alive"]):
				_update_word_node(w, 1.0 if (state == GameState.PLAY or state == GameState.PAUSED) else 0.0)
	# muse rig (only visible on title / select / result)
	if muse_rig != null:
		muse_rig.animate(anim_time, dt, false)
	if hitstop_only:
		return
	# camera
	if snap:
		_apply_camera(0.0, true)
	elif state != GameState.PAUSED and state != GameState.PLAY:
		_apply_camera(dt, false)
	# first-person rig: idle / aim sway / recoil spring / reload / cast / ult glow
	if fp_rig != null:
		var show_fp: bool = (state == GameState.PLAY or state == GameState.PAUSED) and not hitstop_only and not still_active
		fp_rig.visible = show_fp
		var st_info: Dictionary = {
			"ult_active": ult_active_id != "",
			"reloading": reload_t > 0.0,
			"phase": round_phase,
			"speed": time_scale_mul,
		}
		fp_rig.update(dt, cam_yaw, cam_pitch, st_info)
	# small recoil sway decay
	gun_sway = gun_sway.lerp(Vector2.ZERO, clampf(dt * 9.0, 0.0, 1.0))
	# hover flag refresh (also when paused to clear)
	if state != GameState.PLAY and ui != null:
		ui.set_hitmarker(0.0, "")


# ============================================================ debug helpers (used by shots & selftest)

func tts_quiet_pose() -> void:
	# shots only: stop any cue and clear the subtitle strip so posed frames stay clean.
	if voice != null:
		voice.reset_session()
	_stop_quote_voice()
	if ui != null:
		ui.hide_subtitle()


func debug_set_hero(id: String, persist: bool = false) -> void:
	hero_id = id if Cfg.ROSTER.has(id) else Cfg.HERO_DEFAULT
	hero = Cfg.get_hero(hero_id)
	if persist:
		save_hero(hero_id)
	_apply_hero(hero_id)


func debug_set_difficulty(id: String, persist: bool = false) -> void:
	difficulty_id = id if Cfg.DIFFICULTY.has(id) else Cfg.DIFFICULTY_DEFAULT
	difficulty = Cfg.get_difficulty(difficulty_id)
	if persist:
		save_difficulty(difficulty_id)
	_apply_difficulty(difficulty_id)


func debug_find_answer_word() -> Dictionary:
	for w in words:
		if bool(w["is_answer"]) and bool(w["alive"]):
			return w
	return {}


func debug_find_wrong_word() -> Dictionary:
	for w in words:
		if not bool(w["is_answer"]) and bool(w["alive"]):
			return w
	return {}


func debug_aim_at_word(w: Dictionary, snap: bool = true) -> void:
	if w.is_empty():
		return
	var target: Vector3 = _world_head_pos(w)
	var origin: Vector3 = camera.global_position if camera != null else Cfg.CAM_POS
	var angs: Vector2 = Cfg.aim_at_point(origin, target)
	aim_set(angs.x, angs.y)
	if snap:
		cam_yaw = aim_yaw
		cam_pitch = aim_pitch
		_apply_camera(0.0, true)


func debug_set_word_z(w: Dictionary, z: float) -> void:
	if w.is_empty():
		return
	w["z"] = z
	_update_word_node(w, 1.0)


func debug_set_phase(phase: int, t: float = 0.0) -> void:
	round_phase = phase
	phase_t = t
	ui.set_round_phase(self)


func debug_step(seconds: float, step: float = 1.0 / 60.0) -> void:
	var n: int = int(round(seconds / step))
	for i in n:
		advance(step)


func restore_pose_visuals() -> void:
	# shots helper: re-apply the camera + first-person rig pose after direct state edits.
	if state == GameState.PLAY or state == GameState.PAUSED:
		if fp_rig != null:
			fp_rig.visible = true
			fp_rig.update(1.0 / 60.0, cam_yaw, cam_pitch, {"ult_active": ult_active_id != ""})
	refresh_visuals(0.0, true, false)


func debug_real_tick(dt: float) -> void:
	# Selftest hook: one real-time frame (bullet-time / hitstop clocks are driven by real time).
	advance(dt, true)


func _simulate_left_click() -> void:
	# Selftest hook: feed a real left mouse button press through _unhandled_input.
	var ev := InputEventMouseButton.new()
	ev.button_index = MOUSE_BUTTON_LEFT
	ev.pressed = true
	ev.position = Vector2(640, 360)
	_unhandled_input(ev)


func _simulate_right_click() -> void:
	var ev := InputEventMouseButton.new()
	ev.button_index = MOUSE_BUTTON_RIGHT
	ev.pressed = true
	ev.position = Vector2(640, 360)
	_unhandled_input(ev)


func debug_force_ult(energy: int = 100) -> void:
	ult_energy = clampi(energy, 0, Cfg.ULT_ENERGY_MAX)


func debug_state_name(st: int) -> String:
	match st:
		GameState.TITLE:
			return "TITLE"
		GameState.PLAY:
			return "PLAY"
		GameState.PAUSED:
			return "PAUSED"
		GameState.RESULT:
			return "RESULT"
		GameState.SELECT:
			return "SELECT"
		GameState.COLLECTION:
			return "COLLECTION"
	return "?"
