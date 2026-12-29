extends RefCounted
# Headful screenshot driver:
#   Godot --path . --rendering-driver vulkan --audio-driver Dummy --resolution 1280x720 -- --shots
# Poses the live scene at each required stage and saves 1280x720 PNGs into res://shots/.
# Optional `--shot-only=N` captures a single shot (1..12) for quick iteration.

const Cfg = preload("res://scripts/game_config.gd")
const Quotes = preload("res://scripts/quotes_data.gd")
const ST_PLAY := 1
const ST_RESULT := 3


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
	var want: int = 12

	# 01 — title (nova, normal)
	if only < 0 or only == 1:
		g.debug_set_hero("nova", false)
		g.debug_set_difficulty("normal", false)
		g._enter_title(true)
		g.title_time = 1.25
		_step_visual(g, 0.6)
		if await _capture(g, out_dir.path_join("01_title.png"), 2, t0):
			ok_count += 1

	# 02 — character select with mira previewed live, select voice subtitle
	if only < 0 or only == 2:
		g.debug_set_hero("nova", false)
		g.debug_set_difficulty("normal", false)
		g._enter_title(true)
		g.enter_select()
		g.select_step(1)
		g.title_time = 0.9
		_step_visual(g, 0.5)
		if await _capture(g, out_dir.path_join("02_select.png"), 2, t0):
			ok_count += 1

	# 03 — INTRO: sentence with blank on top, muse on the left, word gate ahead with words emerging
	if only < 0 or only == 3:
		_reset_pose(g, "nova", "normal")
		g.start_run(20261229)
		g._start_round(0)
		_force_quote(g, "star_wars_force")
		g.phase_t = 0.5
		_pose_words(g, [-14.0, -19.0, -12.5, -16.5])
		_step_visual(g, 0.35)
		g.ui.tick(0.2)
		g.ui.hide_subtitle()
		g.tts_quiet_pose()
		g.ui.refresh_hud(g)
		if await _capture(g, out_dir.path_join("03_play_intro.png"), 2, t0):
			ok_count += 1

	# 04 — FLYING: words approaching, crosshair, ammo / combo / HP HUD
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
		_pose_words(g, [-11.5, -16.5, -7.6, -14.0])
		var ans: Dictionary = g.debug_find_answer_word()
		g.debug_aim_at_word(ans, true)
		g.aim_yaw *= 0.35
		g.aim_pitch *= 0.35
		g.cam_yaw = g.aim_yaw
		g.cam_pitch = g.aim_pitch
		g.ui.refresh_hud(g)
		g.ui.set_round_phase(g)
		_step_visual(g, 0.3)
		g.ui.hide_subtitle()
		g.tts_quiet_pose()
		if await _capture(g, out_dir.path_join("04_play_flying.png"), 2, t0):
			ok_count += 1

	# 05 — PERFECT hit: answer filled in, translation shown, burst particles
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
		_pose_words(g, [-11.0, -16.0, -14.0, -19.0])
		var ans2: Dictionary = g.debug_find_answer_word()
		g.debug_aim_at_word(ans2, true)
		g.cam_yaw = g.aim_yaw
		g.cam_pitch = g.aim_pitch
		g.fire_shot()
		g.shots_fired_fx = 0.06
		for i in 7:
			g.advance(1.0 / 60.0)
		g.refresh_visuals(0.0, false)
		if await _capture(g, out_dir.path_join("05_play_perfect_hit.png"), 2, t0):
			ok_count += 1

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
		g.shots_fired_fx = 0.07
		for i in 6:
			g.advance(1.0 / 60.0)
		g.tts_quiet_pose()
		g.refresh_visuals(0.0, false)
		g.ui.refresh_hud(g)
		if await _capture(g, out_dir.path_join("06_play_wrong.png"), 2, t0):
			ok_count += 1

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
		g.tts_quiet_pose()
		_pose_words(g, [-12.0, -15.0, -18.0, -21.0])
		var ans3: Dictionary = g.debug_find_answer_word()
		ans3["base_x"] = 1.9
		ans3["base_y"] = 1.55
		g.debug_set_word_z(ans3, -0.3)
		g.debug_step(1.0 / 60.0)
		for i in 5:
			g.advance(1.0 / 60.0)
		g.hit_flash_t = 0.26
		g.ui.set_flash(0.58, 0.0)
		g.refresh_visuals(0.0, false)
		g.ui.refresh_hud(g)
		if await _capture(g, out_dir.path_join("07_play_hit.png"), 2, t0):
			ok_count += 1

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
		g.tts_quiet_pose()
		_pose_words(g, [-12.0, -16.0, -9.0, -14.0])
		g.toggle_pause()
		g.ui._toast_t = 0.0
		g.ui._hud_toast.modulate.a = 0.0
		g.refresh_visuals(0.0, false)
		g.ui.tick(0.1)
		if await _capture(g, out_dir.path_join("08_pause.png"), 2, t0):
			ok_count += 1

	# 09 — result screen: review list with ✓ and ✗ rows (7 solved + 1 hit -> A/B grade, new record)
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
		g.ui.clear_transient()
		g.ui._hud_toast.modulate.a = 0.0
		g.refresh_visuals(0.0, false)
		g.ui.tick(0.2)
		g.title_time = 0.5
		g.ui.hide_subtitle()
		print("SHOT09 state=%d score=%d grade=%s correct=%d perfect=%d hit=%d newrec=%s" % [g.state, g.result_data.get("score", -1), str(g.result_data.get("grade", "?")), int(g.result_data.get("correct", -1)), int(g.result_data.get("perfect", -1)), int(g.result_data.get("hit_rounds", -1)), str(g.result_data.get("new_record", "?"))])
		if await _capture(g, out_dir.path_join("09_result.png"), 2, t0):
			ok_count += 1

	# 10 — collection (台词图鉴) with learned cards + locked ones
	if only < 0 or only == 10:
		_reset_pose(g, "nova", "normal")
		g._enter_title(true)
		g.learned = ["wizard_oz_kansas", "star_wars_force", "casablanca_paris", "titanic_world", "matrix_spoon", "godfather_refuse", "gump_chocolates", "terminator_back"]
		g.best_combo = 6
		g.open_collection()
		g.title_time = 0.4
		g.ui.hide_subtitle()
		_step_visual(g, 0.2)
		if await _capture(g, out_dir.path_join("10_collection.png"), 2, t0):
			ok_count += 1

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
		_step_visual(g, 0.3)
		if await _capture(g, out_dir.path_join("11_play_hard.png"), 2, t0):
			ok_count += 1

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
		_step_visual(g, 0.3)
		if await _capture(g, out_dir.path_join("12_play_echo.png"), 2, t0):
			ok_count += 1

	# cleanup shot-session save
	var da: DirAccess = DirAccess.open("user://")
	if da != null and da.file_exists("word_shooter_shots_save.cfg"):
		da.remove("word_shooter_shots_save.cfg")
	var elapsed: int = Time.get_ticks_msec() - t0
	var want_n: int = want if only < 0 else 1
	print("SHOTS SUMMARY: saved=%d/%d elapsed_ms=%d" % [ok_count, want_n, elapsed])
	print("SHOTS RESULT: %s" % ("PASS" if ok_count == want_n else "FAIL"))
	g.get_tree().quit(0 if ok_count == want_n else 1)


static func _reset_pose(g, hero_id_v: String, diff_id: String) -> void:
	# Clean slate for a posed play shot: no leftover subtitle/toast/feedback from earlier shots.
	g.debug_set_hero(hero_id_v, false)
	g.debug_set_difficulty(diff_id, false)
	g.ui.hide_subtitle()
	g.ui._hud_toast.modulate.a = 0.0
	g.ui._toast_t = 0.0
	g.shots_fired_fx = 0.0
	g.hit_flash_t = 0.0
	g.shield_flash_t = 0.0
	g.cam_kick = 0.0
	g.cam_shake = 0.0
	g.gun_sway = Vector2.ZERO
	if g.gun_flash != null:
		g.gun_flash.visible = false
	if g.gun_muzzle != null:
		g.gun_muzzle.light_energy = 0.0
	if g.gun_trail != null:
		g.gun_trail.visible = false
	g.ui.set_flash(0.0, 0.0)
	g.ui._hud_banner.text = ""
	g.ui._hud_banner_sub.text = ""
	g.hit_flash_t = 0.0
	g.cam_shake = 0.0
	g.cam_kick = 0.0
	g.gun_trail.visible = false
	g.shots_fired_fx = 0.0


static func _step_visual(g, dt: float) -> void:
	# Advance only ambient visuals (muse animation, dust, gate) without game logic.
	g.anim_time += dt
	g.refresh_visuals(dt, true)


static func _force_quote(g, qid: String) -> void:
	# Replace the current round's quote and respawn its words (keeps the rest of the posed state).
	var q: Dictionary = Quotes.quote_by_id(qid)
	if q.is_empty():
		return
	g.deck[g.round_index] = q
	g.quote = q
	g._clear_words()
	g._spawn_words()
	g.ui.set_round_intro(g)
	g.ui.set_round_phase(g)


static func _pose_words(g, zs: Array) -> void:
	# Spread the flying words over given z depths for a readable composition.
	for i in g.words.size():
		var z: float = float(zs[i % zs.size()])
		g.words[i]["z"] = z
		g._update_word_node(g.words[i], 1.0)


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
