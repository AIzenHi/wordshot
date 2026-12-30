extends RefCounted
# Headful screenshot driver (v2):
#   Godot --path . --rendering-driver vulkan --audio-driver Dummy --resolution 1280x720 -- --shots
# Poses the live scene at each required stage and saves 1280x720 PNGs into res://shots/.
# Optional `--shot-only=N` captures a single shot (1..22) for quick iteration.

const Cfg = preload("res://scripts/game_config.gd")
const Quotes = preload("res://scripts/quotes_data.gd")
const ST_PLAY := 1
const ST_RESULT := 3

const WANT := 34


static func run(g) -> void:
	var t0: int = Time.get_ticks_msec()
	g.shots_mode = true
	g.save_path = "user://word_shooter_shots_save.cfg"
	var only: int = -1
	for a in OS.get_cmdline_user_args():
		if str(a).begins_with("--shot-only="):
			only = int(str(a).split("=")[1])
	var out_dir: String = ProjectSettings.globalize_path("res://shots")
	DirAccess.make_dir_recursive_absolute(out_dir)
	# Force a 1280x720 drawing surface regardless of the remote desktop size.
	var win: Window = g.get_window()
	print("WINDOW before size=%s mode=%d screen=%s scale=%.2f viewport=%s" % [str(win.size), win.mode, str(DisplayServer.screen_get_size()), DisplayServer.screen_get_scale(), str(g.get_viewport().get_visible_rect().size)])
	win.borderless = true
	win.size = Vector2i(1280, 720)
	print("WINDOW after size=%s viewport=%s" % [str(win.size), str(g.get_viewport().get_visible_rect().size)])
	var vp: Viewport = g.get_viewport()
	vp.msaa_3d = Viewport.MSAA_DISABLED
	vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED
	vp.use_taa = false
	vp.use_debanding = false
	print("SHOTS BEGIN out_dir=%s only=%d uptime_ms=%d" % [out_dir, only, Time.get_ticks_msec()])

	# deterministic clean progress for the shot session (never touches the real save)
	g.apply_progress(g.default_progress())
	g.best_scores = {"easy": 1150, "normal": 1260, "hard": 0}
	g.best_combo = 6
	g.learned = []
	g.save_progress()
	var ok_count: int = 0

	# ------------------------------------------------------------ 01..12 (v1 shots, updated content)
	# 01 — title (nova, normal)
	if only < 0 or only == 1:
		g.debug_set_hero("nova", false)
		g.debug_set_difficulty("normal", false)
		g._enter_title(true)
		g.title_time = 1.25
		_step_visual(g, 0.6, false)
		ok_count += await _cap(g, out_dir.path_join("01_title.png"), 2, t0)

	# 02 — character select with mira previewed live, select voice subtitle + ult info
	if only < 0 or only == 2:
		g.debug_set_hero("nova", false)
		g.debug_set_difficulty("normal", false)
		g._enter_title(true)
		g.enter_select()
		g.select_step(1)
		g.title_time = 0.9
		_step_visual(g, 0.5, false)
		ok_count += await _cap(g, out_dir.path_join("02_select.png"), 2, t0)

	# 03 — INTRO: sentence with blank on top, first-person gun, word gate ahead
	if only < 0 or only == 3:
		_reset_pose(g, "nova", "normal")
		g.start_run(20261229)
		g._start_round(0)
		_force_quote(g, "star_wars_force")
		g.phase_t = 0.5
		_pose_words(g, [-14.0, -19.0, -12.5, -16.5])
		g.ui.tick(0.2)
		g.ui.hide_subtitle()
		g.tts_quiet_pose()
		g.ui.refresh_hud(g)
		_step_visual(g, 0.35, true)
		ok_count += await _cap(g, out_dir.path_join("03_play_intro.png"), 2, t0)

	# 04 — FLYING: words approaching, crosshair hovering an answer word, HUD, first-person gun
	if only < 0 or only == 4:
		_reset_pose(g, "nova", "normal")
		g.start_run(20261229)
		g._start_round(0)
		_force_quote(g, "star_wars_force")
		g.debug_set_phase(g.RoundPhase.FLYING, 1.2)
		g.score = 330
		g.combo = 2
		g.combo_max = 2
		g.mag = 4
		g.shots_fired = 3
		g.shots_hit = 2
		g.hp = 5
		g.ult_energy = 50
		_pose_words(g, [-11.5, -16.5, -7.6, -14.0])
		var ans: Dictionary = g.debug_find_answer_word()
		g.debug_aim_at_word(ans, true)
		g.aim_yaw *= 0.35
		g.aim_pitch *= 0.35
		g.cam_yaw = g.aim_yaw
		g.cam_pitch = g.aim_pitch
		g.ui.refresh_hud(g)
		g.ui.set_round_phase(g)
		g._update_hover()
		g.ui.tick(0.2)
		g.ui.hide_subtitle()
		g.tts_quiet_pose()
		_step_visual(g, 0.3, true)
		g._update_hover()
		ok_count += await _cap(g, out_dir.path_join("04_play_flying.png"), 2, t0)

	# 05 — PERFECT hit: POV impact-frame (hitmarker X, floating +score, shatter fragments, tracer, muzzle flash).
	# (The cinema still moment is shot 14; hide the still here so the gameplay impact frame stays readable.)
	if only < 0 or only == 5:
		_reset_pose(g, "nova", "normal")
		g.start_run(20261229)
		g._start_round(2)
		_force_quote(g, "casablanca_paris")
		g.debug_set_phase(g.RoundPhase.FLYING, 1.0)
		g.score = 540
		g.combo = 2
		g.combo_max = 2
		g.mag = 5
		g.shots_fired = 2
		g.shots_hit = 2
		g.ult_energy = 75
		_pose_words(g, [-11.0, -16.0, -14.0, -19.0])
		var ans2: Dictionary = g.debug_find_answer_word()
		g.debug_aim_at_word(ans2, true)
		g.cam_yaw = g.aim_yaw
		g.cam_pitch = g.aim_pitch
		g.fire_shot()
		g.hitstop_t = 0.0
		# advance a few logic frames into RESOLVED so the hit feedback (X marker, floaters, fragments) has settled
		for i in 4:
			g.advance(1.0 / 60.0)
		g.ui.tick_still(0.0)
		# cinema moment off for this frame: keep the POV gun + hit feedback visible
		g._clear_still()
		g.state = g.GameState.PLAY
		g.fp_rig.visible = true
		g.fp_rig.update(1.0 / 60.0, g.cam_yaw, g.cam_pitch, {"ult_active": false})
		g.refresh_visuals(0.0, true, false)
		ok_count += await _cap(g, out_dir.path_join("05_play_perfect_hit.png"), 2, t0)

	# 06 — wrong word hit: red shatter burst + toast, round continues
	if only < 0 or only == 6:
		_reset_pose(g, "nova", "normal")
		g.start_run(20261229)
		g._start_round(1)
		_force_quote(g, "titanic_world")
		g.debug_set_phase(g.RoundPhase.FLYING, 1.4)
		g.score = 210
		g.combo = 1
		g.mag = 4
		g.shots_fired = 3
		g.shots_hit = 2
		g.wrong_shots = 1
		g.ult_energy = 25
		g.tts_quiet_pose()
		_pose_words(g, [-9.0, -14.5, -12.0, -17.0])
		var ww: Dictionary = g.debug_find_wrong_word()
		ww["base_x"] = 0.9
		ww["base_y"] = 1.62
		g.debug_set_word_z(ww, -9.5)
		g.ui.clear_transient()
		g.debug_aim_at_word(ww, true)
		g.cam_yaw = g.aim_yaw
		g.cam_pitch = g.aim_pitch
		var rw: Dictionary = g.fire_shot()
		print("SHOT06 kind=%s word=%s" % [str(rw.get("kind", "")), str(rw.get("word", ""))])
		for i in 5:
			g.advance(1.0 / 60.0)
		g.tts_quiet_pose()
		g.restore_pose_visuals()
		g.ui.refresh_hud(g)
		ok_count += await _cap(g, out_dir.path_join("06_play_wrong.png"), 2, t0)

	# 07 — HIT: the answer word reached the danger plane (damage feedback, answer revealed)
	if only < 0 or only == 7:
		_reset_pose(g, "nova", "normal")
		g.start_run(20261229)
		g._start_round(3)
		_force_quote(g, "matrix_spoon")
		g.debug_set_phase(g.RoundPhase.FLYING, 2.0)
		g.score = 410
		g.combo = 1
		g.combo_max = 2
		g.mag = 5
		g.shots_fired = 3
		g.shots_hit = 2
		g.wrong_shots = 1
		g.hp = 5
		g.ult_energy = 50
		g.tts_quiet_pose()
		_pose_words(g, [-12.0, -15.0, -18.0, -21.0])
		var ans3: Dictionary = g.debug_find_answer_word()
		ans3["base_x"] = 1.9
		ans3["base_y"] = 1.55
		g.debug_set_word_z(ans3, -0.3)
		g.debug_step(1.0 / 60.0)
		for i in 5:
			g.advance(1.0 / 60.0)
		g.hit_flash_t = 0.30
		g.ui._hurt_t = 0.34
		g.ui._combo_break_t = 0.3
		g.ui.set_flash(0.58, 0.0)
		g.hitstop_t = 0.0
		g.restore_pose_visuals()
		g.ui.refresh_hud(g)
		ok_count += await _cap(g, out_dir.path_join("07_play_hit.png"), 2, t0)

	# 08 — pause overlay
	if only < 0 or only == 8:
		_reset_pose(g, "nova", "normal")
		g.start_run(20261229)
		g._start_round(2)
		_force_quote(g, "casablanca_paris")
		g.debug_set_phase(g.RoundPhase.FLYING, 1.3)
		g.score = 540
		g.combo = 2
		g.mag = 4
		g.ult_energy = 75
		g.tts_quiet_pose()
		_pose_words(g, [-12.0, -16.0, -9.0, -14.0])
		g.toggle_pause()
		g.ui._toast_t = 0.0
		g.ui._hud_toast.modulate.a = 0.0
		g.refresh_visuals(0.0, false, true)
		g.ui.tick(0.1)
		ok_count += await _cap(g, out_dir.path_join("08_pause.png"), 2, t0)

	# 09 — result screen
	if only < 0 or only == 9:
		_reset_pose(g, "nova", "normal")
		g.best_scores = {"easy": 1150, "normal": 1000, "hard": 0}
		g.save_progress()
		g.ui._title_best_labels["normal"].text = "1000"
		g.learned = []
		g.start_run(20261229)
		g.prev_best = 1000
		for i in 8:
			g.reload_t = 0.0
			g.mag = g.mag_max
			g._start_round(i)
			g.debug_set_phase(g.RoundPhase.FLYING, 1.0)
			_pose_words(g, [-12.0, -16.0, -14.0, -18.0])
			if i == 5:
				var ans4: Dictionary = g.debug_find_answer_word()
				g.debug_set_word_z(ans4, -0.2)
				for f in 12:
					g.advance(1.0 / 60.0)
			else:
				g.reload_t = 0.0
				g.mag = g.mag_max
				var w5: Dictionary = g.debug_find_answer_word()
				g.debug_set_word_z(w5, -12.5)
				g.debug_step(0.05)
				var got: String = ""
				for attempt in 3:
					g.debug_aim_at_word(g.debug_find_answer_word(), true)
					var rr: Dictionary = g.fire_shot()
					got = str(rr.get("kind", ""))
					if got == "correct":
						break
					g.reload_t = 0.0
					g.mag = g.mag_max
					var wa: Dictionary = g.debug_find_answer_word()
					if wa.is_empty():
						break
					g.debug_set_word_z(wa, -9.5)
					g.debug_step(1.0 / 60.0)
				if got != "correct":
					print("SHOT09 round=%d not correct (%s)" % [i, got])
			if g.state == ST_PLAY and g.round_phase == g.RoundPhase.RESOLVED:
				g.skip_feedback()
			g.hitstop_t = 0.0
		g.ui.clear_transient()
		g.ui._hud_toast.modulate.a = 0.0
		g.refresh_visuals(0.0, false, true)
		g.ui.tick(0.2)
		g.title_time = 0.5
		g.ui.hide_subtitle()
		g.muse_rig.visible = true
		g.muse_rig.position = g.MUSE_POS_TITLE
		g.muse_rig.set_mode("title")
		g.muse_rig.visible = false
		print("SHOT09 state=%d score=%d grade=%s correct=%d perfect=%d hit=%d newrec=%s" % [g.state, g.result_data.get("score", -1), str(g.result_data.get("grade", "?")), int(g.result_data.get("correct", -1)), int(g.result_data.get("perfect", -1)), int(g.result_data.get("hit_rounds", -1)), str(g.result_data.get("new_record", "?"))])
		ok_count += await _cap(g, out_dir.path_join("09_result.png"), 2, t0)

	# 10 — collection (台词图鉴) with learned cards + still thumbnails + locked ones
	if only < 0 or only == 10:
		_reset_pose(g, "nova", "normal")
		g._enter_title(true)
		g.learned = ["wizard_oz_kansas", "star_wars_force", "casablanca_paris", "titanic_world", "matrix_spoon", "godfather_refuse", "gump_chocolates", "terminator_back"]
		g.best_combo = 6
		g.open_collection()
		g.title_time = 0.4
		g.ui.hide_subtitle()
		_step_visual(g, 0.2, false)
		ok_count += await _cap(g, out_dir.path_join("10_collection.png"), 2, t0)

	# 11 — hard difficulty: 5 words in flight (volt, 9-round magazine)
	if only < 0 or only == 11:
		_reset_pose(g, "volt", "hard")
		g.start_run(7711)
		g._start_round(0)
		_force_quote(g, "godfather_refuse")
		g.debug_set_phase(g.RoundPhase.FLYING, 1.0)
		g.score = 250
		g.combo = 1
		g.mag = 7
		g.shots_fired = 2
		g.shots_hit = 1
		g.ult_energy = 25
		_pose_words(g, [-11.5, -15.5, -13.0, -17.5, -20.5])
		g.ui.clear_transient()
		g.ui._hud_toast.modulate.a = 0.0
		var ans6: Dictionary = g.debug_find_answer_word()
		var a6: Vector2 = Cfg.aim_at_point(Cfg.CAM_POS, g._world_head_pos(ans6))
		g.aim_yaw = a6.x * 0.5
		g.aim_pitch = a6.y * 0.5
		g.cam_yaw = g.aim_yaw
		g.cam_pitch = g.aim_pitch
		g.ui.refresh_hud(g)
		g.tts_quiet_pose()
		_step_visual(g, 0.3, true)
		ok_count += await _cap(g, out_dir.path_join("11_play_hard.png"), 2, t0)

	# 12 — Echo (shield HUD) playing, words approaching
	if only < 0 or only == 12:
		_reset_pose(g, "echo", "normal")
		g.start_run(7712)
		g._start_round(0)
		_force_quote(g, "cinderella_makes")
		g.debug_set_phase(g.RoundPhase.FLYING, 1.0)
		g.score = 180
		g.combo = 1
		g.mag = 5
		g.shots_fired = 1
		g.shots_hit = 1
		g.ult_energy = 25
		_pose_words(g, [-10.0, -14.5, -9.2, -12.5])
		g.ui.clear_transient()
		g.ui._hud_toast.modulate.a = 0.0
		var ans7: Dictionary = g.debug_find_answer_word()
		var a7: Vector2 = Cfg.aim_at_point(Cfg.CAM_POS, g._world_head_pos(ans7))
		g.aim_yaw = a7.x * 0.5
		g.aim_pitch = a7.y * 0.5
		g.cam_yaw = g.aim_yaw
		g.cam_pitch = g.aim_pitch
		g.ui.refresh_hud(g)
		g.tts_quiet_pose()
		_step_visual(g, 0.3, true)
		ok_count += await _cap(g, out_dir.path_join("12_play_echo.png"), 2, t0)

	# ------------------------------------------------------------ 13..21 (v2 new shots)
	# 13 — POV fire moment: first-person arms+gun firing, muzzle flash, tracer beam, hit marker + floating +pts
	if only < 0 or only == 13:
		_reset_pose(g, "nova", "normal")
		g.start_run(20261229)
		g._start_round(0)
		_force_quote(g, "star_wars_force")
		g.debug_set_phase(g.RoundPhase.FLYING, 1.0)
		g.score = 300
		g.combo = 1
		g.mag = 5
		g.ult_energy = 50
		_pose_words(g, [-11.5, -16.5, -9.5, -14.0])
		var ans13: Dictionary = g.debug_find_answer_word()
		g.debug_aim_at_word(ans13, true)
		g.fire_shot()
		g.hitstop_t = 0.0
		g.restore_pose_visuals()
		for i in 3:
			g.advance(1.0 / 60.0)
			g.hitstop_t = 0.0
		g.tts_quiet_pose()
		g.ui.hide_still()
		g.restore_pose_visuals()
		ok_count += await _cap(g, out_dir.path_join("13_pov_fire.png"), 2, t0)

	# 14 — cinema still moment after a correct hit (Star Wars, 16:9 still + English line + Chinese)
	if only < 0 or only == 14:
		_reset_pose(g, "nova", "normal")
		g.start_run(20261229)
		g._start_round(0)
		_force_quote(g, "star_wars_force")
		g.debug_set_phase(g.RoundPhase.FLYING, 1.0)
		g.score = 440
		g.combo = 2
		g.mag = 5
		g.ult_energy = 50
		_pose_words(g, [-11.5, -16.5, -9.5, -14.0])
		var ans14: Dictionary = g.debug_find_answer_word()
		g.debug_aim_at_word(ans14, true)
		g.fire_shot()
		g.hitstop_t = 0.0
		for i in 24:
			g.advance(1.0 / 60.0)
		g.ui.clear_floaters()
		g.floater_count = 0
		g.tts_quiet_pose()
		g.restore_pose_visuals()
		g.fp_rig.visible = false
		g.ui.tick(0.1)
		ok_count += await _cap(g, out_dir.path_join("14_pov_still_moment.png"), 2, t0)

	# 15 — NOVA ultimate cut-in
	if only < 0 or only == 15:
		_reset_pose(g, "nova", "normal")
		g.start_run(20261229)
		g._start_round(0)
		_force_quote(g, "star_wars_force")
		g.debug_set_phase(g.RoundPhase.FLYING, 1.0)
		g.score = 880
		g.combo = 3
		g.mag = 4
		g.ult_energy = 100
		_pose_words(g, [-13.5, -18.0, -11.0, -16.0])
		g.ui.clear_transient()
		var cast15: bool = g.use_ult()
		print("SHOT15 cast=%s active=%s" % [str(cast15), g.ult_active_id])
		# mid cut-in: let the slide-in settle (~0.35 s)
		g.ult_cutin_t = g.ult_cutin_dur - 0.36
		g.ui._ult_cutin_t = g.ui._ult_cutin_dur - 0.36
		g.restore_pose_visuals()
		g.ui.tick(0.03)
		g.restore_pose_visuals()
		ok_count += await _cap(g, out_dir.path_join("15_pov_ult_cutin.png"), 2, t0)

	# 16 — LUNA ultimate active state (starfield filter + remaining-time bar + slowed words)
	if only < 0 or only == 16:
		_reset_pose(g, "luna", "normal")
		g.start_run(20261229)
		g._start_round(0)
		_force_quote(g, "matrix_spoon")
		g.debug_set_phase(g.RoundPhase.FLYING, 1.0)
		g.score = 760
		g.combo = 2
		g.mag = 5
		g.ult_energy = 100
		_pose_words(g, [-13.0, -17.0, -10.0, -15.0])
		g.ui.clear_transient()
		g.use_ult()
		g.ult_cutin_t = 0.0
		g.ui._ult_cutin_t = 0.0
		g.ui._ult_cutin_active = false
		g.ui._ult_root.visible = false
		g.ult_time_left = 5.4
		g._clear_fx()
		g._clear_particles()
		g.ui.clear_floaters()
		g.ui.show_subtitle("露娜 LUNA", "LUNA", "星月时停，时间慢下来吧。", Color(0.66, 0.40, 1.0), 4.0)
		g.ui.set_ult_filter("luna", true, 5.4)
		g.ui._filter_t = 1.7
		g.ui.refresh_hud(g)
		g.restore_pose_visuals()
		g.ui.tick(0.05)
		g.ui._filter_t = 1.7
		g.restore_pose_visuals()
		ok_count += await _cap(g, out_dir.path_join("16_ult_active_luna.png"), 2, t0)

	# 17 — select screen focused on v2 nova + ult info
	if only < 0 or only == 17:
		g.debug_set_hero("nova", false)
		g.debug_set_difficulty("normal", false)
		g._enter_title(true)
		g.enter_select()
		g.select_hero_at("nova")
		print("SHOT17 hero=%s select_index=%d cn=%s ult=%s" % [g.hero_id, g.select_index, g.ui._sel_cn.text, g.ui._sel_ult.text.replace("\n", " ")])
		g.title_time = 0.8
		_step_visual(g, 0.5, false)
		ok_count += await _cap(g, out_dir.path_join("17_select_nova_v2.png"), 2, t0)

	# 18 — reload animation in progress (gun dips, mag slides, HUD reload bar + prompt)
	if only < 0 or only == 18:
		_reset_pose(g, "nova", "normal")
		g.start_run(20261229)
		g._start_round(0)
		_force_quote(g, "star_wars_force")
		g.debug_set_phase(g.RoundPhase.FLYING, 1.0)
		g.score = 180
		g.mag = 2
		g.ult_energy = 25
		_pose_words(g, [-11.0, -15.5, -9.0, -13.5])
		g.start_reload()
		for i in 30:
			g.advance(1.0 / 60.0)
		g.tts_quiet_pose()
		# let the FP rig settle at the reload pose (camera snap + reload dip)
		for k in 12:
			g.fp_rig.update(1.0 / 60.0, g.cam_yaw, g.cam_pitch, {"ult_active": false})
		g.ui.hide_still()
		g.ui.tick(0.05)
		g.ui.refresh_hud(g)
		g.ui.refresh_hud(g)
		ok_count += await _cap(g, out_dir.path_join("18_pov_reload.png"), 2, t0)

	# 19 — POV hit marker + floating +pts (X marker, word fragments flying)
	if only < 0 or only == 19:
		_reset_pose(g, "nova", "normal")
		g.start_run(20261229)
		g._start_round(0)
		_force_quote(g, "titanic_world")
		g.debug_set_phase(g.RoundPhase.FLYING, 1.0)
		g.score = 350
		g.combo = 2
		g.mag = 5
		g.ult_energy = 50
		_pose_words(g, [-11.5, -16.5, -9.5, -14.0])
		var ans19: Dictionary = g.debug_find_answer_word()
		g.debug_aim_at_word(ans19, true)
		g.fire_shot()
		g.hitstop_t = 0.0
		g.tts_quiet_pose()
		g.ui.hide_still()
		g.still_active = false
		if g.ui._still_root != null:
			g.ui._still_root.visible = false
		g.ui._top_marker.queue_redraw()
		g.ui._float_layer.visible = true
		g.restore_pose_visuals()
		g.ui._top_marker.queue_redraw()
		g.ui._crosshair.queue_redraw()
		ok_count += await _cap(g, out_dir.path_join("19_pov_hit_marker.png"), 2, t0)

	# 20 — collection with still thumbnails on learned cards
	if only < 0 or only == 20:
		_reset_pose(g, "nova", "normal")
		g._enter_title(true)
		g.learned = ["star_wars_force", "casablanca_paris", "titanic_world", "matrix_spoon", "godfather_refuse", "gump_chocolates", "wizard_oz_kansas", "terminator_back", "jaws_boat", "frozen_go", "et_home", "top_gun_speed"]
		g.best_combo = 6
		g.open_collection()
		g.title_time = 0.4
		g.ui.hide_subtitle()
		_step_visual(g, 0.2, false)
		ok_count += await _cap(g, out_dir.path_join("20_collection_stills.png"), 2, t0)

	# 21 — player hit: red vignette / crack, hurt shake, HP drop
	if only < 0 or only == 21:
		_reset_pose(g, "nova", "normal")
		g.start_run(20261229)
		g._start_round(0)
		_force_quote(g, "jaws_boat")
		g.debug_set_phase(g.RoundPhase.FLYING, 1.0)
		g.score = 240
		g.combo = 2
		g.mag = 4
		g.ult_energy = 25
		g.tts_quiet_pose()
		_pose_words(g, [-9.0, -13.0, -16.0, -19.0])
		var ans21: Dictionary = g.debug_find_answer_word()
		ans21["base_x"] = 0.4
		ans21["base_y"] = 1.65
		g.debug_set_word_z(ans21, -0.25)
		for i in 4:
			g.advance(1.0 / 60.0)
		g.hitstop_t = 0.0
		g.hit_flash_t = 0.30
		g.cam_shake = 6.0
		g.ui._hurt_t = 0.30
		g.ui.set_flash(0.45, 0.0)
		g.tts_quiet_pose()
		g.restore_pose_visuals()
		g.ui.refresh_hud(g)
		ok_count += await _cap(g, out_dir.path_join("21_pov_hit_impact.png"), 2, t0)

	# 22 — MIRA (new v2 hero) ultimate cut-in with her own cut-in portrait + mint ult filter
	if only < 0 or only == 22:
		_reset_pose(g, "mira", "normal")
		g.start_run(20261229)
		g._start_round(0)
		_force_quote(g, "cinderella_makes")
		g.debug_set_phase(g.RoundPhase.FLYING, 1.0)
		g.score = 520
		g.combo = 2
		g.mag = 2
		g.ult_energy = 100
		_pose_words(g, [-13.5, -18.0, -11.0, -16.0])
		g.ui.clear_transient()
		var cast22: bool = g.use_ult()
		print("SHOT22 cast=%s active=%s" % [str(cast22), g.ult_active_id])
		g.ult_cutin_t = g.ult_cutin_dur - 0.36
		g.ui._ult_cutin_t = g.ui._ult_cutin_dur - 0.36
		g.restore_pose_visuals()
		g.ui.tick(0.03)
		g.restore_pose_visuals()
		ok_count += await _cap(g, out_dir.path_join("22_ult_cutin_mira.png"), 2, t0)

	# ------------------------------------------------------------ M3: six final CG pages + six live models
	# 23..28 — every finished CG is posed through the real cast path, at the
	# same low-motion point used by the historic cut-in captures.
	for ci in Cfg.HERO_IDS.size():
		var shot_no: int = 23 + ci
		if only < 0 or only == shot_no:
			var cut_hero: String = Cfg.HERO_IDS[ci]
			_pose_m3_ult(g, cut_hero, 20261223 + ci)
			ok_count += await _cap(g, out_dir.path_join("%02d_m3_ult_cutin_%s.png" % [shot_no, cut_hero]), 2, t0)

	# 29..34 — one clean select-stage capture per model. These are the visual
	# counterparts to the world-space facing assertions in selftest.
	for mi in Cfg.HERO_IDS.size():
		var shot_no2: int = 29 + mi
		if only < 0 or only == shot_no2:
			var model_hero: String = Cfg.HERO_IDS[mi]
			_pose_m3_select(g, model_hero)
			ok_count += await _cap(g, out_dir.path_join("%02d_m3_model_%s.png" % [shot_no2, model_hero]), 2, t0)

	# cleanup shot-session save
	_cleanup(g)
	# Let queue_free()/rendered viewport resources settle before process exit.
	# Exiting in the same frame made ObjectDB accounting timing-dependent on
	# software Vulkan and could emit a four-instance leak warning.
	await g.get_tree().process_frame
	await g.get_tree().process_frame
	var elapsed: int = Time.get_ticks_msec() - t0
	var want_n: int = WANT if only < 0 else 1
	print("SHOTS SUMMARY: saved=%d/%d elapsed_ms=%d" % [ok_count, want_n, elapsed])
	print("SHOTS RESULT: %s" % ("PASS" if ok_count == want_n else "FAIL"))
	g.get_tree().quit(0 if ok_count == want_n else 1)


static func _cleanup(g) -> void:
	# Keep shots_mode set until quit so the two settlement frames below do not
	# enter normal gameplay, start title BGM at shutdown, and create a
	# timing-dependent OGG playback leak.
	g._safe_reset_time()
	g._clear_ult_state()
	g._clear_still()
	g._clear_fx()
	g._clear_particles()
	g._stop_quote_voice()
	if g.fp_rig != null:
		g.fp_rig.clear_transient()
	g.ui.clear_floaters()
	var da: DirAccess = DirAccess.open("user://")
	if da != null and da.file_exists("word_shooter_shots_save.cfg"):
		da.remove("word_shooter_shots_save.cfg")


static func _reset_pose(g, hero_id_v: String, diff_id: String) -> void:
	# Clean slate for a posed play shot: no leftover subtitle/toast/still/ult/fx from earlier shots.
	g.shots_mode = true
	g._safe_reset_time()
	g._clear_ult_state()
	g._clear_still()
	g._clear_fx()
	g.ui.clear_floaters()
	g.ui.clear_transient()
	g.ui.set_hitmarker(0.0, "")
	g.ui._hurt_t = 0.0
	g.ui._shield_fx_t = 0.0
	if g.ui._hurt_vignette != null:
		g.ui._hurt_vignette.modulate = Color(1.0, 0.15, 0.10, 0.0)
	if g.ui._hurt_flash != null:
		g.ui._hurt_flash.color = Color(1.0, 0.1, 0.08, 0.0)
	g.debug_set_hero(hero_id_v, false)
	g.debug_set_difficulty(diff_id, false)
	g.ui.hide_subtitle()
	g.ui._hud_toast.modulate.a = 0.0
	g.ui._toast_t = 0.0
	g.ui._hud_banner.text = ""
	g.ui._hud_banner_sub.text = ""
	g.ui._combo_break_t = 0.0
	g.ui._combo_pop_t = 0.0
	g.ui._ult_ready_flash_t = 0.0
	g.ui._hud_ult_panel.modulate.a = 1.0
	g.shots_fired_fx = 0.0
	g.hit_flash_t = 0.0
	g.shield_flash_t = 0.0
	g.cam_kick = 0.0
	g.cam_shake = 0.0
	g.fov_pulse = 0.0
	g.gun_sway = Vector2.ZERO
	g.hitstop_t = 0.0
	g.bullet_t = 0.0
	g.time_scale_mul = 1.0
	g.ui.set_flash(0.0, 0.0)
	if g.gun_trail != null:
		g.gun_trail.visible = false
	if g.gun_trail2 != null:
		g.gun_trail2.visible = false
	if g.fp_rig != null:
		g.fp_rig.clear_transient()
		g.fp_rig.set_hero(g.hero)
		if g.fp_rig.gun != null:
			g.fp_rig.gun.position = g.fp_rig.REST_POS
			g.fp_rig.gun.rotation_degrees = g.fp_rig.REST_ROT_DEG
		g.fp_rig.visible = true


static func _step_visual(g, dt: float, play: bool) -> void:
	# Advance only ambient visuals (muse animation, dust, gate, FP rig) without game logic.
	g.anim_time += dt
	if play and g.fp_rig != null:
		g.fp_rig.visible = true
		g.fp_rig.update(dt, g.cam_yaw, g.cam_pitch, {"ult_active": g.ult_active_id != ""})
	g.refresh_visuals(dt, true, false)
	# refresh_visuals with snap re-applies camera; make sure the FP rig is visible during play poses
	if play and g.fp_rig != null:
		g.fp_rig.visible = true
		g.fp_rig.update(dt, g.cam_yaw, g.cam_pitch, {"ult_active": g.ult_active_id != ""})


static func _pose_m3_ult(g, hero_id_v: String, seed_v: int) -> void:
	_reset_pose(g, hero_id_v, "normal")
	g.start_run(seed_v)
	for i in 100:
		if g.round_phase == g.RoundPhase.FLYING:
			break
		g.advance(1.0 / 60.0)
	for w in g.words:
		g.debug_set_word_z(w, -34.0)
	g.mag = 2
	g.ult_energy = 100
	g.tts_quiet_pose()
	g.ui.clear_transient()
	var cast_ok: bool = g.use_ult()
	print("M3_SHOT_ULT hero=%s cast=%s" % [hero_id_v, str(cast_ok)])
	# Mid-page, after slide-in, with the full render and both caption lines settled.
	g.ult_cutin_t = g.ult_cutin_dur - 0.36
	g.ui._ult_cutin_t = g.ui._ult_cutin_dur - 0.36
	g.restore_pose_visuals()
	g.ui.tick(0.03)
	g.restore_pose_visuals()


static func _pose_m3_select(g, hero_id_v: String) -> void:
	g.debug_set_hero(hero_id_v, false)
	g.debug_set_difficulty("normal", false)
	g._enter_title(true)
	g.enter_select()
	g.select_hero_at(hero_id_v)
	g.title_time = 0.8
	g.tts_quiet_pose()
	_step_visual(g, 0.5, false)


static func _force_quote(g, qid: String) -> void:
	# Replace the current round's quote and respawn its words (keeps the rest of the posed state).
	var q: Dictionary = Quotes.quote_by_id(qid)
	if q.is_empty():
		return
	g.deck[g.round_index] = q
	g.quote = q
	g._clear_words()
	g._spawn_words()
	for w in g.words:
		w["base_speed"] = float(w["speed"])
	g._apply_ult_speed()
	g.ui.set_round_intro(g)
	g.ui.set_round_phase(g)


static func _pose_words(g, zs: Array) -> void:
	# Spread the flying words over given z depths for a readable composition.
	for i in g.words.size():
		var z: float = float(zs[i % zs.size()])
		g.words[i]["z"] = z
		g._update_word_node(g.words[i], 1.0)


static func _cap(g, path: String, frames: int, t0: int) -> int:
	return 1 if await _capture(g, path, frames, t0) else 0


static func _capture(g, path: String, frames: int, t0: int) -> bool:
	var draw_t0: int = Time.get_ticks_msec()
	var stamps: Array = []
	for i in frames:
		await RenderingServer.frame_post_draw
		stamps.append(Time.get_ticks_msec() - draw_t0)
	var draw_ms: int = Time.get_ticks_msec() - draw_t0
	var tex: ViewportTexture = g.get_viewport().get_texture()
	var img: Image = tex.get_image()
	if img == null:
		print("SHOT_FAIL %s null image" % path)
		return false
	var err: int = img.save_png(path)
	print("SHOT %s %dx%d err=%d frames=%d draw_ms=%d elapsed_ms=%d" % [path.get_file(), img.get_width(), img.get_height(), err, frames, draw_ms, Time.get_ticks_msec() - t0])
	return err == OK
