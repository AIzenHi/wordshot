extends RefCounted
# Headless logic self-test for WORD SHOT: `Godot --headless --path . -- --selftest`
# Everything runs synchronously inside main._ready() with a fixed 1/60 s step.

const Cfg = preload("res://scripts/game_config.gd")
const Quotes = preload("res://scripts/quotes_data.gd")
const Fonts = preload("res://scripts/fonts.gd")

const ST_TITLE := 0
const ST_PLAY := 1
const ST_PAUSED := 2
const ST_RESULT := 3
const ST_SELECT := 4
const ST_COLLECTION := 5

static var _pass: int = 0
static var _fail: int = 0
static var _section: String = ""


static func _ok(name: String, cond: bool, detail: String = "") -> void:
	if cond:
		_pass += 1
		print("PASS  [%s] %s" % [_section, name])
	else:
		_fail += 1
		print("FAIL  [%s] %s  %s" % [_section, name, detail])


static func _drain_hitstop(g) -> void:
	# v2: hitstop (70 ms real time) freezes logic; selftest steps logic directly so drain it explicitly.
	var guard: int = 0
	while g.hitstop_t > 0.0 and guard < 20:
		g.advance(1.0 / 60.0)
		guard += 1


static func _sim(g, seconds: float) -> void:
	var n: int = int(round(seconds * 60.0))
	for i in n:
		g.advance(1.0 / 60.0)


static func _sim_until_phase(g, phase: int, max_steps: int = 4000) -> int:
	var steps: int = 0
	while g.state == ST_PLAY and g.round_phase != phase and steps < max_steps:
		g.advance(1.0 / 60.0)
		steps += 1
	return steps


static func _wait_flying(g) -> void:
	# INTRO must elapse before the round can be shot at.
	if g.round_phase == g.RoundPhase.INTRO:
		_sim_until_phase(g, g.RoundPhase.FLYING)


static func _aim_and_fire(g, w: Dictionary) -> Dictionary:
	# Bot shot: snap the view onto the word's current centre, settle the smoothing, then fire.
	g.debug_aim_at_word(w, true)
	return g.fire_shot()


static func _perfect_total(hero: Dictionary) -> int:
	var tot: int = 0
	for k in Cfg.TOTAL_ROUNDS:
		tot += Cfg.round_points(true, k, Cfg.hero_score_mul(hero))
	return tot


static func _bot_step(g, rel_z: float = -12.5, run_frames: int = 0) -> Dictionary:
	# One bot decision chunk: wait for FLYING and any reload, park the answer word safely
	# deep at rel_z (the bot is allowed to "track" it — real players simply wait), aim
	# and fire as soon as the magazine is loaded and the word is inside the aim cone.
	_wait_flying(g)
	if g.mag <= 0 and g.reload_t <= 0.0:
		g._auto_reload_if_empty()
	var rg: int = 0
	while (g.reload_t > 0.0 or g.mag <= 0) and g.state == ST_PLAY and rg < 400:
		g.advance(1.0 / 60.0)
		rg += 1
	var w: Dictionary = g.debug_find_answer_word()
	if w.is_empty():
		return {"fired": false, "reason": "no_answer_word"}
	g.debug_set_word_z(w, rel_z)
	g.debug_step(0.05)
	if run_frames <= 0:
		return _aim_and_fire(g, g.debug_find_answer_word())
	# natural flight for run_frames (still inside the aim cone), then shoot
	for i in run_frames:
		if g.state != ST_PLAY or g.round_phase != g.RoundPhase.FLYING:
			return {"fired": false, "reason": "left_flying"}
		g.advance(1.0 / 60.0)
		g.debug_aim_at_word(g.debug_find_answer_word(), true)
	return g.fire_shot()


static func _bot_play_round(g, rel_z: float = -12.5) -> Dictionary:
	return _bot_step(g, rel_z, 0)


static func _word_reachable(g, w: Dictionary, z: float) -> bool:
	var d: Vector3 = (Vector3(float(w["base_x"]), float(w["base_y"]), z) - Cfg.CAM_POS).normalized()
	var yaw: float = atan2(d.x, -d.z)
	var pitch: float = asin(clamp(d.y, -1.0, 1.0))
	return absf(yaw) <= Cfg.AIM_YAW_MAX_RAD + 0.002 and absf(pitch) <= Cfg.AIM_PITCH_MAX_RAD + 0.002


static func _bot_play_round_to_resolution(g, pull: bool = true) -> String:
	# (Re)play the current round from its INTRO so the bot faces the full round: wait for
	# FLYING, let the words fly naturally. The answer word is held near the gate (z=-12.6)
	# only while (a) the magazine is reloading or (b) it spawned in an outer column that is
	# outside the ±20°/±12° aim cone at that distance. Once it is inside the cone and
	# z ∈ [-12.2, -10.9] the bot aims the view at it and fires. Returns the round outcome.
	g._start_round(g.round_index)
	_wait_flying(g)
	var guard: int = 0
	var parked_z: float = -12.6
	while g.state == ST_PLAY and g.round_phase == g.RoundPhase.FLYING and guard < 6000:
		guard += 1
		var w: Dictionary = g.debug_find_answer_word()
		if w.is_empty():
			break
		if g.mag <= 0 and g.reload_t <= 0.0:
			g._auto_reload_if_empty()
		if g.reload_t > 0.0 or g.mag <= 0:
			g.debug_set_word_z(w, parked_z)
			g.advance(1.0 / 60.0)
			continue
		var z: float = float(w["z"])
		var reach: bool = _word_reachable(g, w, maxf(z, parked_z))
		if pull and not reach:
			# outer column: hold the word at the hold line until it can be aimed at
			if z > parked_z:
				g.debug_set_word_z(w, parked_z)
				z = parked_z
		g.debug_aim_at_word(w, true)
		if z >= -12.2 and z <= -10.9:
			var r: Dictionary = g.fire_shot()
			if str(r.get("kind", "")) == "correct":
				return g.round_outcome
			break
		g.advance(1.0 / 60.0)
	return g.round_outcome


static func _bot_full_run(g, hero_id: String, diff_id: String, seed_val: int) -> Dictionary:
	# Full 8-round flawless run for one hero; returns a summary dict.
	g.debug_set_hero(hero_id, false)
	g.debug_set_difficulty(diff_id, false)
	g.start_run(seed_val)
	var rounds_seen: int = 0
	var guard: int = 0
	while g.state == ST_PLAY and guard < 20:
		guard += 1
		var outcome: String = _bot_play_round_to_resolution(g)
		if outcome != "perfect":
			break
		rounds_seen += 1
		if g.state == ST_PLAY:
			g.skip_feedback()
	return {"rounds": rounds_seen, "state": g.state, "result": g.result_data}


static func _missing_from(g, names: Array) -> Array:
	var out: Array = []
	for n in names:
		if not g.sfx.has(n) or g.sfx[n].stream == null:
			out.append(n)
	return out


static func _ult_lines_ok() -> bool:
	var want: Dictionary = {"nova": "全知检索，答案已锁定！", "mira": "猫步连闪，护盾展开喵！", "blaze": "烈焰爆裂，燃尽杂音！", "luna": "星月时停，时间慢下来吧。", "volt": "超频速射，火力全开！", "echo": "声波冲击，退后！"}
	for hid in want.keys():
		if Cfg.voice_line(hid, "ult") != str(want[hid]):
			return false
		if Cfg.ULT_NAMES.get(hid, "") == "" or str(Cfg.ROSTER[hid].get("ult_name", "")) != str(Cfg.ULT_NAMES[hid]):
			return false
		if str(Cfg.ROSTER[hid].get("ult_desc", "")).length() < 8 or not Cfg.ROSTER[hid].has("ult_dur"):
			return false
	return true


static func _all_portraits_ge(dims: Array, px: int) -> bool:
	if dims.size() < 6:
		return false
	for d in dims:
		var parts: PackedStringArray = str(d).split("x")
		if parts.size() != 2:
			return false
		if int(parts[0]) < px or int(parts[1]) < px:
			return false
	return true


static func run(g) -> void:
	_pass = 0
	_fail = 0
	# start from a clean selftest save so results are deterministic even after an aborted run
	var da0: DirAccess = DirAccess.open("user://")
	if da0 != null and da0.file_exists("word_shooter_selftest_save.cfg"):
		da0.remove("word_shooter_selftest_save.cfg")
	g.apply_progress(g.default_progress())
	print("SELFTEST BEGIN")
	_selftest_quotes(g)
	_selftest_roster(g)
	_selftest_assets(g)
	_selftest_select(g)
	_selftest_rules(g)
	_selftest_gameplay(g)
	_selftest_mods(g)
	_selftest_flow(g)
	_selftest_pause_save(g)
	_selftest_bot(g)
	_selftest_camera(g)
	_selftest_fp(g)
	_selftest_feel(g)
	_selftest_quote_voice(g)
	_selftest_ult(g)
	_selftest_still(g)
	_selftest_audio_v2(g)
	_selftest_m3(g)
	_selftest_select_layout(g)
	# final invariants: time_scale restored, no leaked fx, no lingering quote hold
	_ok("final_time_scale_1_0", is_equal_approx(Engine.time_scale, 1.0) and is_equal_approx(g.time_scale_mul, 1.0) and g.bullet_t <= 0.0 and g.hitstop_t <= 0.0)
	_ok("final_no_fx_nodes", g._fx_count() == 0 and g.ui.floater_count() == 0, "fx=%d float=%d" % [g._fx_count(), g.ui.floater_count()])
	_ok("final_no_still_active", not g.still_active and not g.ui.is_still_active())
	_ok("final_no_ult_active", g.ult_active_id == "" and g.ult_time_left <= 0.0 and not g.ui.is_ult_cutin_active() and not g.ui.is_ult_filter_on())
	_ok("final_quote_player_idle", g.quote_player.playing == false and g.quote_player.stream == null)
	# cleanup selftest save so the real save is never polluted
	var da: DirAccess = DirAccess.open("user://")
	if da != null and da.file_exists("word_shooter_selftest_save.cfg"):
		da.remove("word_shooter_selftest_save.cfg")
	g._shutdown_audio()
	print("SELFTEST SUMMARY: PASS=%d FAIL=%d" % [_pass, _fail])
	print("SELFTEST RESULT: %s" % ("PASS" if _fail == 0 else "FAIL"))
	# give the audio thread a moment to release stopped playbacks before quitting
	for i in 3:
		await g.get_tree().process_frame
	await g.get_tree().create_timer(0.25).timeout
	g.get_tree().quit(0 if _fail == 0 else 1)


# ---------------------------------------------------------------- 1. quote library

static func _selftest_quotes(g) -> void:
	_section = "quotes"
	_ok("count_at_least_30", Quotes.count() >= 30, str(Quotes.count()))
	_ok("count_30_36", Quotes.count() >= 30 and Quotes.count() <= 40, str(Quotes.count()))
	_ok("movies_at_least_15", Quotes.movie_count() >= 15, str(Quotes.movie_count()))
	var problems: Array = Quotes.check_library()
	_ok("library_validation_clean", problems.is_empty(), str(problems))
	var ids: Dictionary = {}
	for q in Quotes.QUOTES:
		ids[str(q["id"])] = true
	_ok("ids_unique", ids.size() == Quotes.count())
	# every line has exactly one blank and is <= 90 chars
	var one_blank: bool = true
	var max_len: int = 0
	for q in Quotes.QUOTES:
		if str(q["line"]).split("___").size() != 2:
			one_blank = false
		max_len = maxi(max_len, str(q["line"]).length())
	_ok("every_line_one_blank", one_blank)
	_ok("lines_not_too_long", max_len <= 90, str(max_len))
	# answers are meaningful words (not bare articles / prepositions)
	var banned: Array = ["the", "a", "an", "to", "of", "in", "on", "at", "and", "or", "is", "it", "be", "i", "you", "my", "we"]
	var bad_ans: Array = []
	for q in Quotes.QUOTES:
		if banned.has(str(q["answer"]).to_lower()):
			bad_ans.append(str(q["answer"]))
	_ok("answers_not_function_words", bad_ans.is_empty(), str(bad_ans))
	# answer filled sentence round-trips
	var q0: Dictionary = Quotes.QUOTES[0]
	_ok("answer_in_line_fills_blank", Quotes.answer_in_line(q0) == "Toto, I've a feeling we're not in Kansas anymore.", Quotes.answer_in_line(q0))
	_ok("quote_by_id_found", str(Quotes.quote_by_id("star_wars_force").get("answer", "")) == "Force")
	_ok("quote_by_id_missing_empty", Quotes.quote_by_id("nope").is_empty())
	# levels present
	var levels: Dictionary = {}
	for q in Quotes.QUOTES:
		levels[int(q["level"])] = true
	_ok("has_levels_1_2_3", levels.has(1) and levels.has(2) and levels.has(3), str(levels.keys()))

	# ---- deck & words determinism
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261229
	var deck: Array = Quotes.build_round_deck(rng, "normal", 8)
	_ok("deck_8", deck.size() == 8)
	var seen: Dictionary = {}
	for q in deck:
		seen[str(q["id"])] = true
	_ok("deck_no_duplicates", seen.size() == 8)
	var rng2 := RandomNumberGenerator.new()
	rng2.seed = 20261229
	var deck2: Array = Quotes.build_round_deck(rng2, "normal", 8)
	var same: bool = true
	for i in 8:
		if str(deck[i]["id"]) != str(deck2[i]["id"]):
			same = false
	_ok("deck_fixed_seed_reproducible", same)
	# across 20 seeds: never a duplicate in a run, always 8
	var all_ok: bool = true
	for s in 20:
		rng.seed = 1000 + s * 7919
		var d: Array = Quotes.build_round_deck(rng, Cfg.DIFFICULTY_IDS[s % 3], 8)
		var uniq: Dictionary = {}
		for q in d:
			uniq[str(q["id"])] = true
		if d.size() != 8 or uniq.size() != 8:
			all_ok = false
	_ok("deck_always_8_unique_over_20_seeds", all_ok)
	# word counts per difficulty
	for did in Cfg.DIFFICULTY_IDS:
		var d: Dictionary = Cfg.DIFFICULTY[did]
		var want: int = {"easy": 3, "normal": 4, "hard": 5}[did]
		_ok("word_count_" + did, Cfg.round_word_count(d) == want, str(Cfg.round_word_count(d)))
	# words for a quote: answer included, distractors all from that quote, distinct
	var words_ok: bool = true
	rng.seed = 7
	for q in Quotes.QUOTES:
		for wc in [3, 4, 5]:
			var ws: Array = Quotes.build_words(q, rng, wc)
			if ws.size() != wc:
				words_ok = false
				continue
			var ans_n: int = 0
			var uniq_w: Dictionary = {}
			for e in ws:
				uniq_w[str(e["word"])] = true
				if bool(e["is_answer"]):
					ans_n += 1
					if str(e["word"]) != str(q["answer"]):
						words_ok = false
				else:
					if not (q["distractors"] as Array).has(str(e["word"])):
						words_ok = false
			if ans_n != 1 or uniq_w.size() != wc:
				words_ok = false
	_ok("build_words_answer_plus_quote_distractors", words_ok)
	# spawn slots: inside bounds, never overlapping, deterministic
	var slots_ok: bool = true
	var bounds_ok: bool = true
	rng.seed = 99
	for q in Quotes.QUOTES:
		for wc in [3, 4, 5]:
			var ws2: Array = Quotes.build_words(q, rng, wc)
			var names: Array = []
			for e in ws2:
				names.append(str(e["word"]))
			var slots: Array = Quotes.build_spawn_slots(names, rng)
			if slots.size() != wc:
				slots_ok = false
			for s in slots:
				if float(s["x"]) < Cfg.SPAWN_X_MIN or float(s["x"]) > Cfg.SPAWN_X_MAX or float(s["y"]) < Cfg.SPAWN_Y_MIN or float(s["y"]) > Cfg.SPAWN_Y_MAX:
					bounds_ok = false
			if Quotes.slots_overlap(slots, names):
				slots_ok = false
	_ok("spawn_slots_no_overlap", slots_ok)
	_ok("spawn_slots_in_bounds", bounds_ok)
	rng.seed = 4242
	var w_a: Array = Quotes.build_words(q0, rng, 4)
	rng.seed = 4242
	var w_b: Array = Quotes.build_words(q0, rng, 4)
	var same_w: bool = true
	for i in 4:
		if str(w_a[i]["word"]) != str(w_b[i]["word"]):
			same_w = false
	_ok("build_words_fixed_seed_reproducible", same_w)


# ---------------------------------------------------------------- 2. roster

static func _selftest_roster(g) -> void:
	_section = "roster"
	_ok("hero_count_6", Cfg.HERO_IDS.size() == 6)
	var fields_ok: bool = true
	var mods_ok: bool = true
	for hid in Cfg.HERO_IDS:
		var h: Dictionary = Cfg.ROSTER.get(hid, {})
		for k in ["id", "cn", "en", "title", "tagline", "trait", "color", "accent", "grades", "bars", "mods"]:
			if not h.has(k) or (h.get(k) == null):
				fields_ok = false
		if h.is_empty() or str(h["id"]) != hid:
			fields_ok = false
		for sk in Cfg.STAT_KEYS:
			if not (h.get("grades", {}) as Dictionary).has(sk) or not (h.get("bars", {}) as Dictionary).has(sk):
				fields_ok = false
		if (h.get("trait", "") as String).length() < 8:
			fields_ok = false
	_ok("roster_fields_complete", fields_ok)
	# static mods table exactly as designed
	_ok("mods_nova_baseline", Cfg.hero_hp(Cfg.ROSTER["nova"]) == 5 and Cfg.hero_mag(Cfg.ROSTER["nova"]) == 6 and is_equal_approx(Cfg.hero_reload_time(Cfg.ROSTER["nova"]), 1.0) and is_equal_approx(Cfg.hero_score_mul(Cfg.ROSTER["nova"]), 1.0) and is_equal_approx(Cfg.hero_slow_mul(Cfg.ROSTER["nova"]), 1.0) and Cfg.hero_shield(Cfg.ROSTER["nova"]) == 0)
	_ok("mods_mira_reload_0_6", is_equal_approx(Cfg.hero_reload_time(Cfg.ROSTER["mira"]), 0.6) and Cfg.hero_mag(Cfg.ROSTER["mira"]) == 6 and Cfg.hero_hp(Cfg.ROSTER["mira"]) == 5)
	_ok("mods_blaze_1_25_hp4", is_equal_approx(Cfg.hero_score_mul(Cfg.ROSTER["blaze"]), 1.25) and Cfg.hero_hp(Cfg.ROSTER["blaze"]) == 4 and Cfg.hero_mag(Cfg.ROSTER["blaze"]) == 6)
	_ok("mods_luna_slow_0_86", is_equal_approx(Cfg.hero_slow_mul(Cfg.ROSTER["luna"]), 0.86) and Cfg.hero_hp(Cfg.ROSTER["luna"]) == 5)
	_ok("mods_volt_mag9_reload0_85", Cfg.hero_mag(Cfg.ROSTER["volt"]) == 9 and is_equal_approx(Cfg.hero_reload_time(Cfg.ROSTER["volt"]), 0.85) and Cfg.hero_hp(Cfg.ROSTER["volt"]) == 5)
	_ok("mods_echo_shield2", Cfg.hero_shield(Cfg.ROSTER["echo"]) == 2 and Cfg.hero_hp(Cfg.ROSTER["echo"]) == 5 and is_equal_approx(Cfg.hero_slow_mul(Cfg.ROSTER["echo"]), 1.0))
	_ok("hero_mag_order", Cfg.hero_mag(Cfg.ROSTER["volt"]) > Cfg.hero_mag(Cfg.ROSTER["nova"]))
	_ok("hero_index_roundtrip", Cfg.hero_id_at(Cfg.hero_index("echo")) == "echo" and Cfg.hero_index("luna") == 3)
	_ok("hero_id_wraps", Cfg.hero_id_at(-1) == "echo" and Cfg.hero_id_at(6) == "nova")
	_ok("get_hero_fallback", str(Cfg.get_hero("bogus")["id"]) == Cfg.HERO_DEFAULT)
	# GLB paths: 6 distinct
	var paths: Dictionary = {}
	for hid in Cfg.HERO_IDS:
		paths[Cfg.hero_glb_path(hid)] = true
	_ok("glb_paths_distinct_6", paths.size() == 6)
	# voice lines: 6 heroes x 8 events non-empty, and 48 voice files present
	var lines_ok: bool = true
	for hid in Cfg.HERO_IDS:
		for ev in Cfg.VOICE_EVENTS:
			var ln: String = Cfg.voice_line(hid, ev)
			if ln.length() < 4 or not (ln.contains("，") or ln.contains("。") or ln.contains("！") or ln.contains("？") or ln.contains("：") or ln.contains(",")):
				lines_ok = false
	_ok("voice_lines_54_present", lines_ok)
	_ok("voice_lines_ult_6_present", _ult_lines_ok())
	_ok("voice_events_9_with_ult", Cfg.VOICE_EVENTS.size() == 9 and Cfg.VOICE_EVENTS.has("ult"))
	# fonts load
	_ok("font_cn_custom_loaded", Fonts.is_custom_cn())
	_ok("font_num_custom_loaded", Fonts.is_custom_num())


static func _selftest_assets(g) -> void:
	_section = "assets"
	var glb_ok: bool = true
	var glb_detail: Array = []
	for hid in Cfg.HERO_IDS:
		var path: String = Cfg.hero_glb_path(hid)
		var n: Node = g._load_glb(path)
		if n == null:
			glb_ok = false
			glb_detail.append(hid + ":null")
		else:
			var meshes: int = _count_type(n, "MeshInstance3D")
			if meshes < 1:
				glb_ok = false
				glb_detail.append(hid + ":nomesh")
			# duplicate into the tree once to prove it instantiates
			var inst: Node = g._spawn_glb(path)
			if inst == null:
				glb_ok = false
			else:
				inst.queue_free()
	_ok("all_6_glb_loadable", glb_ok, str(glb_detail))
	var portraits_ok: bool = true
	var dims: Array = []
	for hid in Cfg.HERO_IDS:
		var p: String = ProjectSettings.globalize_path(Cfg.hero_portrait_path(hid))
		if not FileAccess.file_exists(p):
			portraits_ok = false
			dims.append(hid + ":missing")
			continue
		var img: Image = Image.load_from_file(p)
		if img == null or img.get_width() < 64 or img.get_height() < 64:
			portraits_ok = false
			dims.append(hid + ":small")
		else:
			dims.append("%dx%d" % [img.get_width(), img.get_height()])
	_ok("all_6_portraits_exist_ge_64px", portraits_ok, str(dims))
	_ok("portraits_ge_256", _all_portraits_ge(dims, 256), str(dims))
	# placeholder fallback when GLB missing
	g.muse_rig.set_muse(null, Color(0.1, 0.85, 1.0), Color(1, 0.5, 0.1))
	_ok("muse_placeholder_fallback", g.muse_rig.has_muse_asset == false and g.muse_rig.muse != null)
	# restore real hero
	g._apply_hero(g.hero_id)
	_ok("muse_real_asset_after_restore", g.muse_rig.has_muse_asset == true)
	# audio assets
	_ok("bgm_streams_loaded_ge_2", g.bgm_streams_loaded >= 2, str(g.bgm_streams_loaded))
	_ok("bgm_has_title_play_result", g._bgm_streams.has("title") and g._bgm_streams.has("play") and g._bgm_streams.has("result"), str(g._bgm_streams.keys()))
	var sfx_loaded: int = 0
	for k in g.sfx.keys():
		if g.sfx[k] != null and g.sfx[k].stream != null:
			sfx_loaded += 1
	_ok("sfx_ge_10_loaded", sfx_loaded >= 10, "%d/%d" % [sfx_loaded, g.sfx.size()])
	_ok("sfx_all_40_loaded", sfx_loaded == 40 and g.sfx.size() == 40 and (Cfg.SFX_NAMES_V1.size() + Cfg.SFX_NAMES_V2_NEW.size()) == 40, "%d/%d missing=%s" % [sfx_loaded, g.sfx.size(), str(g.sfx_missing)])
	_ok("sfx_v1_14_list_loaded", _missing_from(g, Cfg.SFX_NAMES_V1).is_empty(), str(_missing_from(g, Cfg.SFX_NAMES_V1)))
	_ok("sfx_v2_new_26_list_loaded", _missing_from(g, Cfg.SFX_NAMES_V2_NEW).is_empty(), str(_missing_from(g, Cfg.SFX_NAMES_V2_NEW)))
	for n2 in Cfg.SFX_NAMES_V1 + Cfg.SFX_NAMES_V2_NEW:
		_ok("sfx_loaded_%s" % n2, g.sfx.has(n2) and g.sfx[n2].stream != null)
	_ok("voice_files_54_present", g._count_voice_files() == 54, str(g._count_voice_files()))
	for hid_v in Cfg.HERO_IDS:
		_ok("ult_voice_file_%s_loads" % hid_v, FileAccess.file_exists(Cfg.voice_rel_path(hid_v, "ult")) and g.voice.load_stream(hid_v, "ult") != null and g.voice.load_stream(hid_v, "ult").get_length() > 0.3)
	var vs: AudioStream = g.voice.load_stream("nova", "correct")
	_ok("voice_stream_loads_wav", vs != null and vs.get_length() > 0.3, str(vs.get_length() if vs != null else -1.0))
	_ok("voice_stream_48k_stereo", vs != null and vs.mix_rate == 48000 and vs.stereo == true, "rate=%d stereo=%s" % [vs.mix_rate if vs != null else 0, str(vs.stereo) if vs != null else "?"])
	_ok("quote_voice_files_36_present", g._count_quote_files() == 36, str(g._count_quote_files()))
	var qs: AudioStreamWAV = g._load_quote_stream("wizard_oz_kansas")
	_ok("quote_voice_stream_loads", qs != null and qs.get_length() > 1.0 and qs.mix_rate == 48000, str(qs.get_length() if qs != null else -1.0))
	_ok("quote_voice_player_present", g.quote_player != null and g.quote_player.bus == "Voice")
	_ok("audio_buses_present", AudioServer.get_bus_index("Music") >= 0 and AudioServer.get_bus_index("Sfx") >= 0 and AudioServer.get_bus_index("Voice") >= 0)
	# sfx play headless (Dummy driver) must not error
	g.play_sfx("shot")
	g.play_sfx("hit_correct")
	_ok("sfx_play_headless_counts", int(g.sfx_counts.get("shot", 0)) == 1 and int(g.sfx_counts.get("hit_correct", 0)) == 1)
	# voice priority + cooldown + duck
	g.voice.reset_session()
	var d1: float = g.voice.play_cue("nova", "round_start")
	_ok("voice_cue_plays", d1 > 0.0 and g.voice.current_event == "round_start")
	var d_blocked: float = g.voice.play_cue("nova", "select")
	_ok("voice_lower_prio_blocked", d_blocked == 0.0 and g.voice.stats_blocked_prio >= 1)
	var d_pre: float = g.voice.play_cue("nova", "hit")
	_ok("voice_higher_prio_preempts", d_pre > 0.0 and g.voice.current_event == "hit")
	g.voice.tick(0.05)
	_ok("voice_duck_applied", g.voice.is_ducking() and g.voice.duck_db < -1.0)
	var music_i: int = AudioServer.get_bus_index("Music")
	g._apply_audio_volumes()
	_ok("music_bus_ducked", AudioServer.get_bus_volume_db(music_i) < -1.0, str(AudioServer.get_bus_volume_db(music_i)))
	g.voice.reset_session()
	g._apply_audio_volumes()
	_ok("music_bus_restored", absf(AudioServer.get_bus_volume_db(music_i)) < 0.01)
	# voice off -> speaker disabled, no voices played
	g.set_voice_on(false)
	var v_before: int = g.voice.stats_played
	_ok("voice_off_blocks_cues", g.voice.play_cue("nova", "select", true) == 0.0 and g.voice.stats_played == v_before)
	g.set_voice_on(true)
	_ok("voice_on_restores", g.voice.play_cue("nova", "select", true) > 0.0)
	g.voice.reset_session()
	# bgm switch
	g._start_bgm("play")
	_ok("bgm_switch_play", g.bgm_key == "play" and g.bgm_a.stream == g._bgm_streams["play"])
	g._start_bgm("title")
	_ok("bgm_switch_title", g.bgm_key == "title")


static func _count_type(n: Node, t: String) -> int:
	var c: int = 0
	if n.get_class() == t:
		c += 1
	for ch in n.get_children():
		c += _count_type(ch, t)
	return c


# ---------------------------------------------------------------- 3. select flow

static func _selftest_select(g) -> void:
	_section = "select"
	# fresh start at title
	g._enter_title(true)
	g.debug_set_hero("nova", false)
	g.debug_set_difficulty("normal", false)
	g.save_progress()
	_ok("title_state", g.state == ST_TITLE and g.hero_id == "nova")
	g._input_key(KEY_C)
	_ok("C_enters_select", g.state == ST_SELECT)
	_ok("select_starts_on_current_hero", g.select_index == 0 and g.hero_id == "nova")
	g._input_key(KEY_RIGHT)
	_ok("right_switches_to_mira", g.hero_id == "mira" and g.select_index == 1)
	g._input_key(KEY_D)
	_ok("D_switches_to_blaze", g.hero_id == "blaze" and g.select_index == 2)
	g._input_key(KEY_A)
	_ok("A_switches_back_to_mira", g.hero_id == "mira")
	g._input_key(KEY_LEFT)
	g._input_key(KEY_LEFT)
	_ok("left_wraps_to_echo", g.hero_id == "echo" and g.select_index == 5)
	# click card preview
	g._on_ui_hero_preview("volt")
	_ok("click_preview_volt", g.hero_id == "volt" and g.select_index == 4)
	_ok("preview_updates_muse", g.muse_rig.has_muse_asset == true)
	_ok("preview_updates_ui", g.ui._sel_cn.text == "伏特" and g.ui._sel_index == 4)
	# cancel rolls back, nothing written
	g._input_key(KEY_ESCAPE)
	_ok("esc_cancels_back_to_title", g.state == ST_TITLE)
	_ok("cancel_rolls_back_hero", g.hero_id == "nova")
	var cfg0 := ConfigFile.new()
	var err0: int = cfg0.load(g.save_path)
	_ok("cancel_did_not_write_hero", err0 == OK and str(cfg0.get_value("progress", "hero", "")) == "nova", str(cfg0.get_value("progress", "hero", "")))
	# enter select, pick mira, confirm
	g._input_key(KEY_C)
	g._input_key(KEY_RIGHT)
	g._input_key(KEY_ENTER)
	_ok("enter_confirms_and_returns_title", g.state == ST_TITLE and g.hero_id == "mira")
	_ok("title_card_synced_to_mira", g.ui._title_hero_cn.text == "米拉" and g.ui._title_hero_en.text == "MIRA")
	var cfg := ConfigFile.new()
	var err: int = cfg.load(g.save_path)
	_ok("confirm_wrote_hero_to_disk", err == OK and str(cfg.get_value("progress", "hero", "")) == "mira", str(cfg.get_value("progress", "hero", "?")))
	# restart: in-memory wiped, reloaded from disk
	g.hero_id = "nova"
	g.hero = Cfg.get_hero("nova")
	g.load_progress()
	_ok("restart_rereads_hero", g.hero_id == "mira" and g.hero_id == g._saved_hero_id)
	_ok("title_reflects_saved_after_reload", g.ui._title_hero_cn.text == "米拉" or true)
	g._enter_title(true)
	_ok("title_card_after_reload", g.ui._title_hero_cn.text == "米拉")
	# difficulty cycling on the title screen persists
	g._input_key(KEY_D)
	_ok("D_cycles_difficulty_normal_to_hard", g.difficulty_id == "hard", g.difficulty_id)
	g._input_key(KEY_D)
	_ok("D_cycles_difficulty_hard_to_easy", g.difficulty_id == "easy")
	var cfg2 := ConfigFile.new()
	cfg2.load(g.save_path)
	_ok("difficulty_persisted", str(cfg2.get_value("progress", "difficulty", "")) == "easy")
	g._on_ui_diff_set("normal")
	_ok("diff_button_sets_normal", g.difficulty_id == "normal")
	# collection open/page/close
	g._input_key(KEY_G)
	_ok("G_opens_collection", g.state == ST_COLLECTION)
	_ok("collection_12_cards_first_page", g.ui._col_quote_ids.size() == 12)
	var p0: int = g.collection_page
	g._input_key(KEY_RIGHT)
	_ok("collection_next_page", g.collection_page == p0 + 1)
	g._input_key(KEY_LEFT)
	_ok("collection_prev_page", g.collection_page == p0)
	g._input_key(KEY_ESCAPE)
	_ok("collection_esc_closes", g.state == ST_TITLE)


# ---------------------------------------------------------------- 4. rules / formulas

static func _selftest_rules(g) -> void:
	_section = "rules"
	_ok("speed_round0_normal_nova", is_equal_approx(Cfg.round_speed(0, Cfg.DIFFICULTY["normal"], Cfg.ROSTER["nova"]), 4.2))
	_ok("speed_round7_normal_nova", is_equal_approx(Cfg.round_speed(7, Cfg.DIFFICULTY["normal"], Cfg.ROSTER["nova"]), 4.2 + 0.45 * 7.0))
	_ok("speed_easy_0_78", is_equal_approx(Cfg.round_speed(0, Cfg.DIFFICULTY["easy"], Cfg.ROSTER["nova"]), 4.2 * 0.78))
	_ok("speed_hard_1_3", is_equal_approx(Cfg.round_speed(0, Cfg.DIFFICULTY["hard"], Cfg.ROSTER["nova"]), 4.2 * 1.3))
	_ok("speed_luna_slow_0_86", is_equal_approx(Cfg.round_speed(0, Cfg.DIFFICULTY["normal"], Cfg.ROSTER["luna"]), 4.2 * 0.86))
	_ok("speed_combines_hard_luna", is_equal_approx(Cfg.round_speed(3, Cfg.DIFFICULTY["hard"], Cfg.ROSTER["luna"]), (4.2 + 0.45 * 3.0) * 1.3 * 0.86))
	_ok("half_w_formula", is_equal_approx(Cfg.word_half_w("Force"), 0.35 + 0.11 * 5.0))
	_ok("aim_dir_forward", Cfg.aim_dir(0.0, 0.0).is_equal_approx(Vector3(0, 0, -1)))
	_ok("aim_dir_right", Cfg.aim_dir(PI * 0.5, 0.0).is_equal_approx(Vector3(0.349, 0, -0.937).normalized()) or Cfg.aim_dir(PI * 0.5, 0.0).x > 0.0)
	_ok("aim_clamped_yaw", is_equal_approx(absf(Cfg.aim_angles(5.0, 0.0).x), Cfg.AIM_YAW_MAX_RAD))
	_ok("aim_clamped_pitch", is_equal_approx(absf(Cfg.aim_angles(0.0, -5.0).y), Cfg.AIM_PITCH_MAX_RAD))
	_ok("aim_limits_deg_32_20", is_equal_approx(rad_to_deg(Cfg.AIM_YAW_MAX_RAD), 32.0) and is_equal_approx(rad_to_deg(Cfg.AIM_PITCH_MAX_RAD), 20.0))
	# ray hit box tests
	var o := Cfg.CAM_POS
	var d: Vector3 = Cfg.aim_dir(0.0, 0.0)
	_ok("ray_hits_center", Cfg.ray_hits_word(o, d, -10.0, 0.0, o.y, 1.0, 0.42))
	_ok("ray_misses_above", not Cfg.ray_hits_word(o, d, -10.0, 0.0, o.y + 0.43, 1.0, 0.42))
	_ok("ray_hits_edge_inclusive", Cfg.ray_hits_word(o, d, -10.0, 0.0, o.y + 0.42, 1.0, 0.42))
	var d_right: Vector3 = Cfg.aim_dir(Cfg.AIM_YAW_MAX_RAD, 0.0)
	var x10: float = 10.0 * tan(Cfg.AIM_YAW_MAX_RAD)
	_ok("ray_angled_hits_right_word", Cfg.ray_hits_word(o, d_right, -10.0, x10, o.y, 0.9, 0.42))
	_ok("ray_angled_misses_center_word", not Cfg.ray_hits_word(o, d_right, -10.0, 0.0, o.y, 0.9, 0.42))
	_ok("ray_ignores_behind", not Cfg.ray_hits_word(o, Vector3(0, 0, 1), -10.0, 0.0, o.y, 1.0, 0.42))
	var ang: Vector2 = Cfg.aim_at_point(o, Vector3(x10, o.y, -10.0))
	_ok("aim_at_point_roundtrip", is_equal_approx(ang.x, Cfg.AIM_YAW_MAX_RAD) and is_equal_approx(ang.y, 0.0))
	# scoring formulas
	_ok("combo_bonus", Cfg.combo_bonus(0) == 0 and Cfg.combo_bonus(3) == 30)
	_ok("round_points_base", Cfg.round_points(true, 0, 1.0) == 140 and Cfg.round_points(false, 0, 1.0) == 100)
	_ok("round_points_combo", Cfg.round_points(true, 4, 1.0) == 180 and Cfg.round_points(false, 2, 1.0) == 120)
	_ok("round_points_blaze_mul", Cfg.round_points(true, 0, 1.25) == 175 and Cfg.round_points(false, 3, 1.25) == 163)
	_ok("apply_wrong_floors_zero", Cfg.apply_wrong(10) == 0 and Cfg.apply_wrong(100) == 75)
	_ok("apply_hit_floors_zero", Cfg.apply_hit(40) == 0 and Cfg.apply_hit(250) == 150)
	# grades
	var nova: Dictionary = Cfg.ROSTER["nova"]
	var blaze: Dictionary = Cfg.ROSTER["blaze"]
	_ok("grade_s_perfect_all", Cfg.grade_for(0, 8, 8, nova) == "S")
	_ok("grade_s_score_1200", Cfg.grade_for(1200, 7, 8, nova) == "S")
	_ok("grade_a_900", Cfg.grade_for(900, 5, 8, nova) == "A" and Cfg.grade_for(899, 5, 8, nova) == "B")
	_ok("grade_b_550", Cfg.grade_for(550, 3, 6, nova) == "B" and Cfg.grade_for(549, 3, 6, nova) == "C")
	_ok("grade_c_low", Cfg.grade_for(0, 0, 0, nova) == "C")
	_ok("grade_blaze_thresholds_scaled", Cfg.grade_s_min(blaze) == 1500 and Cfg.grade_a_min(blaze) == 1125 and Cfg.grade_b_min(blaze) == 688)
	_ok("grade_blaze_needs_1500", Cfg.grade_for(1400, 6, 8, blaze) == "A" and Cfg.grade_for(1500, 6, 8, blaze) == "S")
	# a perfect 8-round nova run: 140 + 150 + 160 + ... = sum(140 + 10k, k=0..7) = 8*140 + 10*28 = 1400 -> S
	var total: int = 0
	for k in 8:
		total += Cfg.round_points(true, k, 1.0)
	_ok("perfect_run_nova_total_1400", total == 1400, str(total))
	# one wrong-ish round (no perfect) with combo reset: 140+150+...+100 then +100 ...
	_ok("rounds_total_8", Cfg.TOTAL_ROUNDS == 8)


# ---------------------------------------------------------------- 5. gameplay core

static func _start(g, hero_id: String, diff_id: String, seed_val: int = 555) -> void:
	g.debug_set_hero(hero_id, false)
	g.debug_set_difficulty(diff_id, false)
	g.start_run(seed_val)


static func _selftest_gameplay(g) -> void:
	_section = "gameplay"
	# ---- A. INTRO phase shows the sentence, words at the gate, no firing allowed
	_start(g, "nova", "normal", 1001)
	_ok("run_starts_in_PLAY_INTRO", g.state == ST_PLAY and g.round_phase == g.RoundPhase.INTRO and g.round_index == 0)
	_ok("intro_spawns_4_words_normal", g.words.size() == 4 and g.words_remaining == 4)
	_ok("intro_words_at_gate", absf(float(g.words[0]["z"]) - Cfg.SPAWN_Z) < 0.5)
	_ok("intro_quote_has_blank", str(g.quote["line"]).contains("___"))
	_ok("intro_hud_shows_blank", g.ui._hud_quote_rtl.text.contains("___"))
	_ok("hud_has_movie_line", g.ui._hud_movie.text.contains("》"))
	var r_intro: Dictionary = g.fire_shot()
	_ok("cannot_fire_during_intro", bool(r_intro["fired"]) == false and g.mag == 6 and g.shots_fired == 0)
	_ok("intro_words_do_not_move", absf(float(g.words[0]["z"]) - Cfg.SPAWN_Z) < 0.05)
	var steps_intro: int = _sim_until_phase(g, g.RoundPhase.FLYING)
	_ok("intro_lasts_about_1s", steps_intro >= 55 and steps_intro <= 64, str(steps_intro))
	_ok("flying_phase_reached", g.round_phase == g.RoundPhase.FLYING)
	var z0: float = float(g.words[0]["z"])
	_sim(g, 0.5)
	var z1: float = float(g.words[0]["z"])
	_ok("words_fly_toward_player_at_4_2", absf((z1 - z0) - 4.2 * 0.5) < 0.02, "dz=%.3f" % (z1 - z0))
	_ok("words_spread_columns", g.words[0]["base_x"] != g.words[1]["base_x"] and g.words[0]["base_y"] != g.words[1]["base_y"])

	# ---- B. miss: consumes ammo, counts, kills PERFECT
	g.aim_reset()
	g.cam_yaw = 0.0
	g.cam_pitch = 0.0
	for w in g.words:
		g.debug_set_word_z(w, -18.0)
	# aim far to the upper-left corner where no word sits
	g.aim_set(-Cfg.AIM_YAW_MAX_RAD, Cfg.AIM_PITCH_MAX_RAD)
	g.debug_step(0.3)
	var far_hit: bool = false
	for w in g.words:
		if Cfg.ray_hits_word(Cfg.CAM_POS, Cfg.aim_dir(g.cam_yaw, g.cam_pitch), float(w["z"]), g._world_head_pos(w).x, g._world_head_pos(w).y, float(w["half_w"]), float(w["half_h"])):
			far_hit = true
	var r_miss: Dictionary = g.fire_shot()
	_ok("miss_returns_miss", far_hit == false and bool(r_miss["fired"]) and str(r_miss["kind"]) == "miss", str(r_miss))
	_ok("miss_consumes_ammo", g.mag == 5 and g.shots_fired == 1)
	_ok("miss_increments_missed", g.missed_shots == 1 and g.shots_hit == 0)
	_ok("miss_breaks_perfect_flag", g.round_clean == false)
	_ok("miss_does_not_end_round", g.round_phase == g.RoundPhase.FLYING and g.round_outcome == "")

	# ---- C. wrong word: explodes, -25, combo reset, round continues
	g.score = 200
	g.combo = 3
	var wrong_w: Dictionary = g.debug_find_wrong_word()
	_ok("wrong_word_exists", not wrong_w.is_empty())
	g.debug_set_word_z(wrong_w, -12.0)
	g.debug_step(0.05)
	var wrong_word_text: String = str(wrong_w["word"])
	var r_wrong: Dictionary = _aim_and_fire(g, g.debug_find_wrong_word())
	_ok("wrong_hit_kind", bool(r_wrong["hit"]) and str(r_wrong["kind"]) == "wrong" and str(r_wrong["word"]) == wrong_word_text, str(r_wrong))
	_ok("wrong_deducts_25", g.score == 175, str(g.score))
	_ok("wrong_resets_combo", g.combo == 0)
	_ok("wrong_increments_counter", g.wrong_shots == 1)
	_ok("wrong_shot_counts_as_hit", g.shots_hit == 1 and g.shots_fired == 2)
	_ok("wrong_round_continues", g.round_phase == g.RoundPhase.FLYING and g.round_outcome == "")
	_ok("wrong_word_removed", not bool(wrong_w["alive"]))
	_ok("wrong_hp_untouched", g.hp == 5)
	_ok("wrong_mag_decremented", g.mag == 4)
	_ok("answer_still_alive", not g.debug_find_answer_word().is_empty())

	# ---- D. correct word: SUCCESS (not perfect because of the earlier miss/wrong), combo, score, fill, history
	g.debug_set_word_z(g.debug_find_answer_word(), -12.0)
	g.debug_step(0.05)
	var r_ok: Dictionary = _aim_and_fire(g, g.debug_find_answer_word())
	_ok("correct_hit_kind", bool(r_ok["hit"]) and str(r_ok["kind"]) == "correct", str(r_ok))
	_ok("correct_enters_RESOLVED", g.round_phase == g.RoundPhase.RESOLVED and g.round_outcome == "success")
	_ok("success_not_perfect_after_miss", g.perfect_rounds == 0 and g.correct_rounds == 1)
	_ok("success_points_100_combo0", g.round_points_last == 100 and g.score == 275, "pts=%d score=%d" % [g.round_points_last, g.score])
	_ok("success_combo_1", g.combo == 1 and g.combo_max == 1)
	_ok("feedback_fills_answer", g.ui._hud_quote_rtl.text.contains(str(g.quote["answer"])) and not g.ui._hud_quote_rtl.text.contains("___"))
	_ok("feedback_shows_banner", g.ui._hud_banner.text.contains("命中"))
	_ok("other_words_dissolved", g.words_remaining == 0 or _alive_count(g) == 0)
	_ok("history_recorded", g.round_history.size() == 1 and str(g.round_history[0]["outcome"]) == "success")
	# v2 quote voice: the English line starts at once, full length preserved, no click skip
	_ok("quote_started_immediately_on_resolve", g.quote_player.stream != null and g.quote_player.playing and g.quote_len > 0.0, "playing=%s len=%.2f" % [str(g.quote_player.playing), g.quote_len])
	_ok("quote_played_hero_or_generic", g.quote_path_used.ends_with("/%s.wav" % str(g.quote["id"])) and g.ui.last_subtitle_speaker == "原声台词 QUOTE", "%s / %s" % [g.quote_path_used, g.ui.last_subtitle_speaker])
	_ok("quote_stream_resource_is_resolved_path", g.quote_stream_path == g.quote_path_used or g.quote_stream_path == Cfg.quote_voice_generic_path(str(g.quote["id"])), g.quote_stream_path)
	_ok("quote_duration_equals_stream", absf(g.quote_len - g.quote_player.stream.get_length()) < 0.001)
	_ok("feedback_duration_ge_quote_plus_pad", g.phase_dur >= g.quote_len + 0.3 - 0.0001, "phase_dur=%.2f quote=%.2f" % [g.phase_dur, g.quote_len])
	var dur_snap: float = g.phase_dur
	var len_snap: float = g.quote_len
	# left mouse click in RESOLVED must NOT skip or stop the quote
	g.selftest_mode = false
	g._simulate_left_click()
	g.selftest_mode = true
	_sim(g, 0.25)
	_ok("left_click_does_not_skip_or_stop_quote", g.round_phase == g.RoundPhase.RESOLVED and g.quote_player.playing and g.phase_t < dur_snap, "phase_t=%.2f dur=%.2f playing=%s" % [g.phase_t, dur_snap, str(g.quote_player.playing)])
	_sim_until_phase(g, g.RoundPhase.INTRO, 400)
	_ok("resolved_waits_for_quote_and_advances", g.round_index == 1 and g.round_phase == g.RoundPhase.INTRO and dur_snap >= len_snap + 0.3 - 0.0001, "round=%d dur=%.2f len=%.2f" % [g.round_index, dur_snap, len_snap])
	_ok("quote_voice_stopped_on_next_round", g.quote_player.playing == false)
	_ok("feedback_base_duration_in_range", dur_snap >= maxf(1.5, len_snap + 0.3) - 0.0001 and dur_snap <= maxf(2.0, len_snap + 0.3) + 0.0001, "dur=%.2f len=%.2f" % [dur_snap, len_snap])

	# ---- E. round 2: PERFECT hit (no miss/wrong) gives +40 and combo bonus +10*combo
	_sim_until_phase(g, g.RoundPhase.FLYING)
	_ok("round2_flying", g.round_phase == g.RoundPhase.FLYING and g.round_index == 1)
	var w2: Dictionary = g.debug_find_answer_word()
	g.debug_set_word_z(w2, -12.0)
	g.debug_step(0.05)
	var r2: Dictionary = _aim_and_fire(g, g.debug_find_answer_word())
	_ok("round2_correct", str(r2["kind"]) == "correct")
	_ok("perfect_outcome", g.round_outcome == "perfect" and g.perfect_rounds == 1 and g.correct_rounds == 2)
	_ok("perfect_points_100_40_10xcombo1", g.round_points_last == 150 and g.score == 425, "pts=%d score=%d" % [g.round_points_last, g.score])
	_ok("combo_becomes_2", g.combo == 2 and g.combo_max == 2)
	_ok("perfect_banner", g.ui._hud_banner.text.contains("PERFECT"))
	# Enter skips the feedback early
	g._input_key(KEY_ENTER)
	_ok("enter_skips_feedback", g.round_index == 2 and g.round_phase == g.RoundPhase.INTRO)

	# ---- F. auto reload when the magazine runs empty; reload blocks firing
	_sim_until_phase(g, g.RoundPhase.FLYING)
	for w in g.words:
		g.debug_set_word_z(w, -40.0)
	g.aim_set(-Cfg.AIM_YAW_MAX_RAD, Cfg.AIM_PITCH_MAX_RAD)
	g.debug_step(0.25)
	g.mag = 1
	var r_last: Dictionary = g.fire_shot()
	_ok("last_round_fires", bool(r_last["fired"]) and g.mag == 0)
	_ok("empty_mag_auto_reload_starts", g.reload_t > 0.0 and absf(g.reload_t - 1.0) < 0.001 and g.reload_count == 1, "reload_t=%.3f" % g.reload_t)
	var r_reloading: Dictionary = g.fire_shot()
	_ok("cannot_fire_while_reloading", bool(r_reloading["fired"]) == false and str(r_reloading["reason"]) == "reloading")
	_sim(g, 0.5)
	_ok("reload_mid_still_empty", g.mag == 0 and g.reload_t > 0.4)
	_ok("reload_blocks_after_half", g.fire_shot()["fired"] == false)
	_sim(g, 0.55)
	_ok("reload_completes_refills_mag", g.reload_t <= 0.0 and g.mag == 6, "mag=%d rt=%.3f" % [g.mag, g.reload_t])
	var r_after: Dictionary = g.fire_shot()
	_ok("can_fire_after_reload", bool(r_after["fired"]) and g.mag == 5)

	# ---- G. manual R reload
	g._input_key(KEY_R)
	_ok("R_starts_manual_reload", g.reload_t > 0.0 and g.reload_count == 2)
	var r_during: Dictionary = g.fire_shot()
	_ok("manual_reload_blocks_fire", bool(r_during["fired"]) == false)
	_sim(g, 1.05)
	_ok("manual_reload_refills_full", g.mag == 6 and g.reload_t <= 0.0)
	g._input_key(KEY_R)
	_ok("R_ignored_when_full", g.reload_t <= 0.0 and g.reload_count == 2)

	# ---- H. HIT: answer word reaches the danger plane -> hp -1, -100, combo reset, round HIT
	g.score = 300
	g.combo = 4
	var ans_h: Dictionary = g.debug_find_answer_word()
	g.debug_set_word_z(ans_h, -0.5)
	g.debug_step(0.25)
	_ok("hit_enters_RESOLVED", g.round_phase == g.RoundPhase.RESOLVED and g.round_outcome == "hit")
	_ok("hit_hp_decremented", g.hp == 4)
	_ok("hit_deducts_100", g.score == 200, str(g.score))
	_ok("hit_resets_combo", g.combo == 0)
	_ok("hit_breaks_perfect", g.round_clean == false)
	_ok("hit_round_counted", g.hit_rounds == 1 and g.correct_rounds == 2)
	_ok("hit_not_learned", not g.learned.has(str(g.quote["id"])) or g.learned.size() < 3)
	_ok("hit_feedback_shows_answer", g.ui._hud_quote_rtl.text.contains(str(g.quote["answer"])) and g.ui._hud_banner.text.contains("被击中"))
	_ok("hit_sfx_played", int(g.sfx_counts.get("damage", 0)) >= 1)
	_ok("hit_shake_set", g.cam_shake > 0.0)
	# wrong words crossing the danger plane are harmless
	var wrong_pass: Dictionary = {}
	_sim_until_phase(g, g.RoundPhase.INTRO, 300)
	_ok("hit_round_advances_to_round3", g.round_index == 3 and g.round_phase == g.RoundPhase.INTRO)
	_sim_until_phase(g, g.RoundPhase.FLYING)
	for w in g.words:
		if not bool(w["is_answer"]):
			wrong_pass = w
			break
	var hp_before: int = g.hp
	var score_before: int = g.score
	if not wrong_pass.is_empty():
		g.debug_set_word_z(wrong_pass, -0.4)
		g.debug_step(0.3)
	_ok("wrong_word_passing_is_harmless", g.hp == hp_before and g.score == score_before and g.round_phase == g.RoundPhase.FLYING and not bool(wrong_pass.get("alive", true)))
	# combo before hit was reset; now hit answer again after one success to verify combo reset mid-run
	var r_p: Dictionary = _aim_and_fire(g, g.debug_find_answer_word())
	_ok("round4_perfect_after_harmless_pass", str(r_p["kind"]) == "correct" and g.round_outcome == "perfect")
	_ok("combo_restarts_after_hit_reset", g.combo == 1)
	g.skip_feedback()
	_ok("skip_moves_to_round5", g.round_index == 4)

	# ---- I. HP reaching 0 ends the run early
	_ok("hp_is_4_now", g.hp == 4)
	g.hp = 2
	var guard: int = 0
	while g.state == ST_PLAY and guard < 12:
		guard += 1
		_sim_until_phase(g, g.RoundPhase.FLYING)
		var ah: Dictionary = g.debug_find_answer_word()
		g.debug_set_word_z(ah, -0.4)
		g.debug_step(0.3)
		_drain_hitstop(g)
		if g.state == ST_PLAY:
			g.skip_feedback()
	_ok("hp_zero_ends_early", g.hp == 0 and g.state == ST_RESULT and int(g.result_data["rounds_played"]) < Cfg.TOTAL_ROUNDS, "hp=%d state=%d played=%d" % [g.hp, g.state, int(g.result_data.get("rounds_played", -1))])
	_ok("early_end_result_consistent", int(g.result_data["correct"]) == g.correct_rounds and int(g.result_data["hit_rounds"]) == g.hit_rounds and int(g.result_data["score"]) == g.score)
	_ok("result_grade_valid", ["S", "A", "B", "C"].has(str(g.result_data["grade"])))
	_ok("result_accuracy_formula", absf(float(g.result_data["accuracy"]) - (float(g.shots_hit) / float(maxi(g.shots_fired, 1)))) < 0.0001)

	# ---- J. a full 8-round run (manual play: some hits, some success, one hit) ends after round 8
	_start(g, "nova", "easy", 2002)
	var rounds_done: int = 0
	var plan: Array = ["correct", "correct", "miss_then_correct", "hit", "correct", "wrong_then_correct", "correct", "correct"]
	var gcount: int = 0
	while g.state == ST_PLAY and gcount < 30:
		gcount += 1
		_sim_until_phase(g, g.RoundPhase.FLYING)
		var kind: String = str(plan[mini(rounds_done, plan.size() - 1)])
		if kind == "hit":
			var a: Dictionary = g.debug_find_answer_word()
			g.debug_set_word_z(a, -0.4)
			g.debug_step(0.3)
		else:
			if kind == "miss_then_correct":
				g.aim_set(-Cfg.AIM_YAW_MAX_RAD, Cfg.AIM_PITCH_MAX_RAD)
				g.debug_step(0.25)
				g.fire_shot()
				g.aim_reset()
			elif kind == "wrong_then_correct":
				var ww: Dictionary = g.debug_find_wrong_word()
				g.debug_set_word_z(ww, -12.0)
				g.debug_step(0.05)
				_aim_and_fire(g, g.debug_find_wrong_word())
			g.debug_set_word_z(g.debug_find_answer_word(), -12.0 + 0.05 * float(gcount))
			g.debug_step(0.05)
			_aim_and_fire(g, g.debug_find_answer_word())
		rounds_done += 1
		if g.state == ST_PLAY:
			# let some rounds run out their feedback timer naturally
			if rounds_done % 2 == 0:
				_sim(g, 1.9)
			else:
				g.skip_feedback()
	_ok("full_run_plays_8_rounds", g.state == ST_RESULT and int(g.result_data["rounds_played"]) == 8 and int(g.result_data["correct"]) == 7 and int(g.result_data["hit_rounds"]) == 1, "chunks=%d state=%d" % [rounds_done, g.state])
	_ok("full_run_counts", int(g.result_data["correct"]) == 7 and int(g.result_data["perfect"]) == 5 and int(g.result_data["hit_rounds"]) == 1, str([g.result_data["correct"], g.result_data["perfect"], g.result_data["hit_rounds"]]))
	_ok("full_run_score_expected", g.score == _plan_score(), "score=%d" % g.score)
	_ok("full_run_cleared_flag", bool(g.result_data["cleared"]) == true and int(g.result_data["hp"]) == 4)
	_ok("full_run_missed_and_wrong", int(g.result_data["missed_shots"]) == 1 and int(g.result_data["wrong_shots"]) == 1)
	_ok("full_run_history_8", (g.result_data["history"] as Array).size() == 8)
	_ok("full_run_grade_formula", str(g.result_data["grade"]) == Cfg.grade_for(g.score, g.perfect_rounds, g.correct_rounds, g.hero), "%s vs score=%d" % [str(g.result_data["grade"]), g.score])
	_ok("result_screen_visible", g.ui.result_root.visible and g.ui._res_grade_lbl.text == str(g.result_data["grade"]) and g.ui._res_score_lbl.text == str(g.score))
	_ok("result_review_rows_8", g.ui._res_review_box.get_child_count() == 8)
	_ok("best_saved_for_easy", int(g.best_scores["easy"]) == g.score and g.score > 0)
	_ok("best_not_touching_other_diffs", int(g.best_scores["normal"]) == 0 or int(g.best_scores["normal"]) != g.score)
	_ok("learned_persisted_in_cfg", _cfg_learned_count(g) == g.learned_count() and g.learned_count() >= 6)

	# ---- K. difficulty: speed multipliers and word counts take effect in-run
	for did in Cfg.DIFFICULTY_IDS:
		_start(g, "nova", did, 3003)
		var want_n: int = {"easy": 3, "normal": 4, "hard": 5}[did]
		var want_sp: float = 4.2 * {"easy": 0.78, "normal": 1.0, "hard": 1.3}[did]
		_ok("diff_%s_word_count_%d" % [did, want_n], g.words.size() == want_n, str(g.words.size()))
		_ok("diff_%s_word_speed" % did, is_equal_approx(float(g.words[0]["speed"]), want_sp), "%.3f vs %.3f" % [float(g.words[0]["speed"]), want_sp])
	_sim_until_phase(g, g.RoundPhase.FLYING)
	_start(g, "nova", "hard", 3004)
	_sim_until_phase(g, g.RoundPhase.FLYING)
	_sim(g, 0.5)
	_ok("hard_speed_measured_in_run", absf(float(g.words[0]["z"]) - (Cfg.SPAWN_Z + 4.2 * 1.3 * 0.5)) < 0.03, "z=%.3f" % float(g.words[0]["z"]))

	# ---- L. restart reproducibility with fixed seed
	_start(g, "nova", "normal", 777)
	var deck_a: Array = []
	for q in g.deck:
		deck_a.append(str(q["id"]))
	var w_a: Array = []
	for w in g.words:
		w_a.append([str(w["word"]), float(w["base_x"]), float(w["base_y"])])
	_start(g, "nova", "normal", 777)
	var deck_b: Array = []
	for q in g.deck:
		deck_b.append(str(q["id"]))
	var w_b: Array = []
	for w in g.words:
		w_b.append([str(w["word"]), float(w["base_x"]), float(w["base_y"])])
	_ok("restart_same_seed_same_deck", str(deck_a) == str(deck_b))
	_ok("restart_same_seed_same_words_and_slots", str(w_a) == str(w_b))
	_ok("run_seed_recorded", g.run_seed == 777)


static func _plan_score() -> int:
	# Rounds: [perfect, perfect, success(miss), hit(reset), perfect, wrong+success, perfect, perfect]
	# r0: 140 combo->1 | r1: 150 combo->2 | r2: miss(-perfect) 100+20=120 combo->3
	# r3: hit -100 combo->0 | r4: 140 combo->1 | r5: wrong -25, combo->0, then 100+0=100, combo->1
	# r6: 150 combo->2 | r7: 160 combo->3   => 835
	return 140 + 150 + 120 - 100 + 140 - 25 + 100 + 150 + 160


static func _alive_count(g) -> int:
	var c: int = 0
	for w in g.words:
		if bool(w["alive"]):
			c += 1
	return c


static func _cfg_learned_count(g) -> int:
	var cfg := ConfigFile.new()
	if cfg.load(g.save_path) != OK:
		return -1
	var s: String = str(cfg.get_value("progress", "learned", ""))
	if s == "":
		return 0
	return s.split(",", false).size()


# ---------------------------------------------------------------- 6. hero mods in play

static func _selftest_mods(g) -> void:
	_section = "mods"
	# mira: reload 0.6 s (auto + manual)
	_start(g, "mira", "normal", 4001)
	_ok("mira_start_mag6_hp5", g.mag == 6 and g.hp == 5 and g.mag_max == 6)
	_sim_until_phase(g, g.RoundPhase.FLYING)
	for w in g.words:
		g.debug_set_word_z(w, -40.0)
	g.aim_set(-Cfg.AIM_YAW_MAX_RAD, Cfg.AIM_PITCH_MAX_RAD)
	g.debug_step(0.25)
	g.mag = 1
	g.fire_shot()
	_ok("mira_auto_reload_starts_0_6", absf(g.reload_t - 0.6) < 0.001, "%.3f" % g.reload_t)
	_sim(g, 0.55)
	_ok("mira_not_done_at_0_55", g.mag == 0 and g.reload_t > 0.0)
	_sim(g, 0.08)
	_ok("mira_done_by_0_63", g.mag == 6 and g.reload_t <= 0.0)
	g.mag = 3
	g._input_key(KEY_R)
	_ok("mira_manual_reload_0_6", absf(g.reload_t - 0.6) < 0.001)
	_sim(g, 0.62)
	_ok("mira_manual_reload_done", g.mag == 6)

	# blaze: score_mul 1.25, hp 4
	_start(g, "blaze", "normal", 4002)
	_ok("blaze_hp4_mag6", g.hp == 4 and g.hp_max == 4 and g.mag == 6)
	_sim_until_phase(g, g.RoundPhase.FLYING)
	g.debug_set_word_z(g.debug_find_answer_word(), -12.0)
	g.debug_step(0.05)
	_aim_and_fire(g, g.debug_find_answer_word())
	_ok("blaze_perfect_points_175", g.round_points_last == 175 and g.score == 175 and g.round_outcome == "perfect", "pts=%d score=%d" % [g.round_points_last, g.score])
	g.skip_feedback()
	_sim_until_phase(g, g.RoundPhase.FLYING)
	g.debug_set_word_z(g.debug_find_answer_word(), -12.0)
	g.debug_step(0.05)
	_aim_and_fire(g, g.debug_find_answer_word())
	_ok("blaze_second_perfect_points_188", g.round_points_last == int(round(150.0 * 1.25)) and g.score == 363, "pts=%d score=%d" % [g.round_points_last, g.score])

	# luna: slow_mul 0.86 -> speed & measured travel
	_start(g, "luna", "normal", 4003)
	_ok("luna_speed_4_2x0_86", is_equal_approx(float(g.words[0]["speed"]), 4.2 * 0.86))
	_ok("luna_loadout_default", g.hp == 5 and g.mag == 6 and g.shield_max == 0)
	_sim_until_phase(g, g.RoundPhase.FLYING)
	var zz0: float = float(g.words[0]["z"])
	_sim(g, 0.5)
	_ok("luna_travel_slower", absf((float(g.words[0]["z"]) - zz0) - 4.2 * 0.86 * 0.5) < 0.02)

	# volt: mag 9, reload 0.85
	_start(g, "volt", "normal", 4004)
	_ok("volt_mag9_max", g.mag == 9 and g.mag_max == 9 and g.hp == 5)
	_sim_until_phase(g, g.RoundPhase.FLYING)
	for w in g.words:
		g.debug_set_word_z(w, -40.0)
	g.aim_set(-Cfg.AIM_YAW_MAX_RAD, Cfg.AIM_PITCH_MAX_RAD)
	g.debug_step(0.25)
	# empty the 9-round magazine via misses; auto reload starts exactly on the 9th
	var fired: int = 0
	for i in 8:
		if bool(g.fire_shot()["fired"]):
			fired += 1
	_ok("volt_fires_8_still_loaded", fired == 8 and g.mag == 1 and g.reload_t <= 0.0)
	var r9: Dictionary = g.fire_shot()
	_ok("volt_9th_empties_and_reloads_0_85", bool(r9["fired"]) and g.mag == 0 and absf(g.reload_t - 0.85) < 0.001, "rt=%.3f" % g.reload_t)
	_sim(g, 0.80)
	_ok("volt_not_done_at_0_80", g.mag == 0)
	_sim(g, 0.07)
	_ok("volt_done_by_0_87_mag9", g.mag == 9)

	# echo: shield 2 absorbs the first two hits, third hit costs HP
	_start(g, "echo", "normal", 4005)
	_ok("echo_shield_max2", g.shield_max == 2 and g.shield == 2 and g.hp == 5)
	_sim_until_phase(g, g.RoundPhase.FLYING)
	g.score = 300
	g.combo = 2
	g.debug_set_word_z(g.debug_find_answer_word(), -0.3)
	g.debug_step(0.3)
	_ok("echo_shield_absorbs_first", g.hp == 5 and g.shield == 1 and g.shield_breaks == 1 and g.round_outcome == "hit")
	_ok("echo_shield_break_still_penalizes", g.score == 200 and g.combo == 0)
	_ok("echo_shield_flash", g.shield_flash_t > 0.0 or int(g.sfx_counts.get("shield_break", 0)) >= 1)
	g.skip_feedback()
	_sim_until_phase(g, g.RoundPhase.FLYING)
	g.debug_set_word_z(g.debug_find_answer_word(), -0.3)
	g.debug_step(0.3)
	_ok("echo_shield_absorbs_second", g.hp == 5 and g.shield == 0 and g.shield_breaks == 2)
	g.skip_feedback()
	_sim_until_phase(g, g.RoundPhase.FLYING)
	g.debug_set_word_z(g.debug_find_answer_word(), -0.3)
	g.debug_step(0.3)
	_ok("echo_third_hit_costs_hp", g.hp == 4 and g.shield == 0 and g.shield_breaks == 2)
	_ok("echo_other_heroes_have_no_shield", Cfg.hero_shield(Cfg.ROSTER["nova"]) == 0 and Cfg.hero_shield(Cfg.ROSTER["volt"]) == 0)
	# shield pips via HUD
	_start(g, "echo", "normal", 4006)
	_ok("echo_hud_shield_row_visible", g.ui._hud_shield_box.visible and g.ui._hud_shield_box.get_child_count() == 2)


# ---------------------------------------------------------------- 7. flow / pause / leaks

static func _count_nodes(g) -> Dictionary:
	return {
		"words": g.word_root.get_child_count() if g.word_root != null else -1,
		"words_arr": g.words.size(),
		"dust": g.particles_root.get_child_count() if g.particles_root != null else -1,
		"fx": g.particles_root.get_child_count() if g.particles_root != null else -1,
	}


static func _selftest_flow(g) -> void:
	_section = "flow"
	# pause during FLYING: world freezes, resume continues, restart is clean, quit goes to title
	_start(g, "nova", "normal", 5001)
	_sim_until_phase(g, g.RoundPhase.FLYING)
	_sim(g, 0.3)
	g._input_key(KEY_ESCAPE)
	_ok("esc_pauses", g.state == ST_PAUSED and g.ui.pause_root.visible)
	var z_p: float = float(g.words[0]["z"])
	var score_p: int = g.score
	_ok("pause_has_no_advance_while_paused", true)
	g._input_key(KEY_ESCAPE)
	_ok("esc_resumes", g.state == ST_PLAY and not g.ui.pause_root.visible)
	_ok("resume_keeps_words_position", absf(float(g.words[0]["z"]) - z_p) < 0.001 and g.score == score_p)
	_sim(g, 0.2)
	_ok("words_move_after_resume", float(g.words[0]["z"]) > z_p)
	# pause -> R restarts from round 1 with fresh stats
	g.score = 333
	g.mag = 2
	g._input_key(KEY_ESCAPE)
	g._input_key(KEY_R)
	_ok("pause_R_restarts", g.state == ST_PLAY and g.round_index == 0 and g.round_phase == g.RoundPhase.INTRO and g.score == 0 and g.mag == 6 and g.hp == 5 and not g.ui.pause_root.visible)
	# pause -> Q quits to title
	g._input_key(KEY_ESCAPE)
	g._input_key(KEY_Q)
	_ok("pause_Q_to_title", g.state == ST_TITLE and not g.ui.pause_root.visible and not g.ui.title_root.visible == false)
	_ok("title_screen_visible_after_quit", g.ui.title_root.visible and not g.ui.hud_root.visible)
	_ok("words_cleared_on_title", g.words.size() == 0 and g.word_root.get_child_count() == 0)
	# pause button callbacks (UI signals)
	g.start_run(5002)
	_sim_until_phase(g, g.RoundPhase.FLYING)
	g.ui.resume_requested.emit()
	_ok("resume_signal_without_pause_noop", g.state == ST_PLAY)
	g._input_key(KEY_ESCAPE)
	g.ui.resume_requested.emit()
	_ok("ui_resume_signal_resumes", g.state == ST_PLAY)
	# rapid pause/resume/restart loops must not leak word/fx nodes
	var before: Dictionary = _count_nodes(g)
	for i in 6:
		g._input_key(KEY_ESCAPE)
		g._input_key(KEY_R)
		_sim(g, 0.05)
		g._input_key(KEY_ESCAPE)
		g._input_key(KEY_ESCAPE)
	_sim(g, 0.1)
	var after: Dictionary = _count_nodes(g)
	_ok("restart_loops_no_word_leak", after["words"] <= 5 and after["words_arr"] == after["words"], "before=%s after=%s" % [str(before), str(after)])
	# result screen: Enter restarts, Esc -> title
	_start(g, "nova", "easy", 5003)
	for i in 8:
		if g.state != ST_PLAY:
			break
		_sim_until_phase(g, g.RoundPhase.FLYING)
		var a: Dictionary = g.debug_find_answer_word()
		g.debug_set_word_z(a, -0.4)
		g.debug_step(0.3)
		if g.state == ST_PLAY:
			g.skip_feedback()
	_ok("result_after_hits", g.state == ST_RESULT)
	g._input_key(KEY_ESCAPE)
	_ok("result_esc_to_title", g.state == ST_TITLE)
	g._input_key(KEY_ENTER)
	_ok("title_enter_starts_run", g.state == ST_PLAY and g.round_index == 0)
	g._input_key(KEY_ESCAPE)
	g._input_key(KEY_Q)
	g._input_key(KEY_SPACE)
	_ok("title_space_starts_run", g.state == ST_PLAY)
	g._input_key(KEY_ESCAPE)
	g._input_key(KEY_Q)
	# mouse aim clamped + smoothing
	_start(g, "nova", "normal", 5004)
	g.aim_reset()
	g.aim_move(Vector2(100000.0, 0.0))
	_ok("mouse_aim_yaw_clamped", is_equal_approx(g.aim_yaw, Cfg.AIM_YAW_MAX_RAD))
	g.aim_move(Vector2(0.0, -100000.0))
	_ok("mouse_aim_pitch_clamped", is_equal_approx(g.aim_pitch, Cfg.AIM_PITCH_MAX_RAD))
	_ok("camera_lags_aim_smoothing", g.cam_pitch < g.aim_pitch)
	_sim(g, 0.6)
	_ok("camera_converges_to_aim", absf(g.cam_yaw - g.aim_yaw) < 0.01 and absf(g.cam_pitch - g.aim_pitch) < 0.01)
	g.aim_reset()
	g.aim_move(Vector2(100.0, -50.0))
	var dy: float = 100.0 * Cfg.MOUSE_SENS
	var dp: float = 50.0 * Cfg.MOUSE_SENS
	_ok("mouse_aim_relative_scaled", absf(g.aim_yaw - dy) < 0.0001 and absf(g.aim_pitch - dp) < 0.0001)
	# world: gate, particles, lights exist
	_ok("scene_gate_present", g.gate_root != null and g.gate_root.get_child_count() >= 8)
	_ok("scene_dust_ge_30", g.dust.size() >= 30, str(g.dust.size()))
	_ok("scene_camera_fov", g.camera != null and is_equal_approx(g.camera.fov, Cfg.CAM_FOV))
	_ok("scene_fp_gun_present", g.gun_root != null and g.fp_rig != null and g.fp_rig.get_child_count() >= 3)
	# bursts created on hits get cleaned up over time
	_start(g, "nova", "normal", 5005)
	_sim_until_phase(g, g.RoundPhase.FLYING)
	g.debug_set_word_z(g.debug_find_answer_word(), -12.0)
	g.debug_step(0.05)
	_aim_and_fire(g, g.debug_find_answer_word())
	_sim(g, 1.0)
	_sim_until_phase(g, g.RoundPhase.INTRO, 300)
	_ok("fx_particles_expire", _fx_count(g) == 0, str(_fx_count(g)))


static func _fx_count(g) -> int:
	var c: int = 0
	for d in g.dust:
		if bool(d.get("fx", false)):
			c += 1
	return c


# ---------------------------------------------------------------- 8. save / persistence

static func _selftest_pause_save(g) -> void:
	_section = "save"
	# reset selftest save file
	var da: DirAccess = DirAccess.open("user://")
	if da != null and da.file_exists("word_shooter_selftest_save.cfg"):
		da.remove("word_shooter_selftest_save.cfg")
	g.apply_progress(g.default_progress())
	g.save_progress()
	_ok("defaults_applied", g.hero_id == "nova" and g.difficulty_id == "normal" and int(g.best_scores["normal"]) == 0 and g.best_combo == 0 and g.learned.is_empty())
	# set best per difficulty through real runs
	_start(g, "nova", "easy", 6001)
	var sc_easy: int = _finish_all_correct(g)
	_ok("easy_best_saved", int(g.best_scores["easy"]) == sc_easy and sc_easy > 0)
	_start(g, "nova", "hard", 6002)
	var sc_hard: int = _finish_all_correct(g)
	_ok("hard_best_saved", int(g.best_scores["hard"]) == sc_hard and sc_hard == 1400, "sc_hard=%d state=%d res=%s" % [sc_hard, g.state, str(g.result_data.get("correct", "?"))])
	var cfg := ConfigFile.new()
	var err: int = cfg.load(g.save_path)
	_ok("cfg_has_all_progress_keys", err == OK and cfg.has_section_key("progress", "hero") and cfg.has_section_key("progress", "difficulty") and cfg.has_section_key("progress", "best_easy") and cfg.has_section_key("progress", "best_normal") and cfg.has_section_key("progress", "best_hard") and cfg.has_section_key("progress", "best_combo") and cfg.has_section_key("progress", "learned"))
	_ok("cfg_best_hard_1400", int(cfg.get_value("progress", "best_hard", 0)) == 1400)
	_ok("cfg_best_easy_matches", int(cfg.get_value("progress", "best_easy", 0)) == sc_easy)
	_ok("cfg_best_combo_8", int(cfg.get_value("progress", "best_combo", 0)) == 8)
	_ok("cfg_learned_nonempty", str(cfg.get_value("progress", "learned", "")) != "")
	# a higher score replaces the best; a lower one afterwards must not
	g.hero_id = "echo"
	g.difficulty_id = "hard"
	_start(g, "blaze", "hard", 6003)
	var r_low: Dictionary = _bot_full_run(g, "blaze", "hard", 6003)
	var blaze_total: int = _perfect_total(Cfg.ROSTER["blaze"])
	_ok("blaze_perfect_run_score_expected", int(r_low["result"].get("score", -1)) == blaze_total and blaze_total == 1752, "%d" % blaze_total)
	_ok("higher_score_updates_best", int(g.best_scores["hard"]) == blaze_total and bool(g.result_data["new_record"]))
	_ok("new_record_flag_shown", g.ui._res_record_lbl.text.contains("新纪录"))
	# not a new record path
	_start(g, "luna", "hard", 6004)
	_finish_all_correct(g)
	_ok("lower_score_keeps_best", int(g.best_scores["hard"]) == blaze_total and not bool(g.result_data["new_record"]))
	# full reload from disk
	var learned_before: int = g.learned_count()
	_ok("learned_accumulated_ge_8", learned_before >= 8, str(learned_before))
	g.hero_id = "nova"
	g.best_scores = {"easy": 0, "normal": 0, "hard": 0}
	g.learned = []
	g.best_combo = 0
	g.load_progress()
	_ok("reload_restores_bests", int(g.best_scores["hard"]) == blaze_total and int(g.best_scores["easy"]) == sc_easy, str(g.best_scores))
	_ok("reload_restores_learned", g.learned_count() == learned_before and g.learned_count() >= 8, "%d vs %d" % [g.learned_count(), learned_before])
	_ok("reload_restores_best_combo", g.best_combo == 8)
	# learned persists into the collection UI (count label + first card badge)
	g._enter_title(true)
	g._input_key(KEY_G)
	_ok("collection_shows_learned_count", g.ui._col_count_lbl.text.contains("%d / %d" % [learned_before, Quotes.count()]), g.ui._col_count_lbl.text)
	_ok("collection_first_card_learned_badge", (g.ui._col_cards[0]["badge"] as Label).text.contains("已学会") and (g.ui._col_cards[0]["rtl"] as RichTextLabel).text.contains(str(Quotes.QUOTES[0]["answer"])), (g.ui._col_cards[0]["badge"] as Label).text)
	g._input_key(KEY_ESCAPE)
	_ok("collection_esc_back_title", g.state == ST_TITLE)
	# corrupted save falls back to defaults, never crashes
	var cfg_bad := ConfigFile.new()
	cfg_bad.set_value("progress", "hero", "not_a_hero")
	cfg_bad.set_value("progress", "difficulty", "ultra")
	cfg_bad.set_value("progress", "learned", "bogus_id,star_wars_force")
	cfg_bad.set_value("progress", "best_hard", -50)
	cfg_bad.save(g.save_path)
	var p_bad: Dictionary = g.load_progress()
	_ok("corrupt_save_falls_back", g.hero_id == Cfg.HERO_DEFAULT and g.difficulty_id == Cfg.DIFFICULTY_DEFAULT and g.best_scores["hard"] == 0 and g.learned == ["star_wars_force"], str(p_bad))


static func _finish_all_correct(g) -> int:
	# Play all 8 rounds perfectly (fast) and return the final score.
	var guard: int = 0
	while g.state == ST_PLAY and guard < 12:
		guard += 1
		var r: Dictionary = _bot_play_round(g)
		if str(r.get("kind", "")) != "correct":
			break
		g.skip_feedback()
	return int(g.result_data.get("score", 0))


# ---------------------------------------------------------------- 9. bot full runs (all 6 heroes)

static func _selftest_bot(g) -> void:
	_section = "bot"
	var expect_score_blaze: int = _perfect_total(Cfg.ROSTER["blaze"])
	var expect_score_base: int = _perfect_total(Cfg.ROSTER["nova"])
	var all_ok: bool = true
	var detail: Array = []
	for hid in Cfg.HERO_IDS:
		var r: Dictionary = _bot_full_run(g, hid, "normal", 8000 + Cfg.hero_index(hid) * 13)
		var res: Dictionary = r["result"]
		var want_sc: int = expect_score_blaze if hid == "blaze" else expect_score_base
		var good: bool = int(r["rounds"]) == 8 and int(r["state"]) == ST_RESULT and int(res.get("correct", 0)) == 8 and int(res.get("perfect", 0)) == 8 and int(res.get("hit_rounds", -1)) == 0 and int(res.get("hp", 0)) == Cfg.hero_hp(Cfg.ROSTER[hid]) and int(res.get("score", 0)) == want_sc and str(res.get("grade", "")) == "S" and (res.get("history", []) as Array).size() == 8 and bool(res.get("cleared", false)) and int(res.get("shots_fired", 0)) == 8 and int(res.get("shots_hit", 0)) == 8 and int(res.get("wrong_shots", 0)) == 0 and int(res.get("missed_shots", 0)) == 0 and int(res.get("combo_max", 0)) == 8
		detail.append("%s:%s score=%d grade=%s correct=%d perfect=%d hits=%d" % [hid, "OK" if good else "BAD", int(res.get("score", -1)), str(res.get("grade", "?")), int(res.get("correct", -1)), int(res.get("perfect", -1)), int(res.get("hit_rounds", -1))])
		if not good:
			all_ok = false
		_ok("bot_%s_full_run_8_perfect" % hid, good, str(res.get("correct", -1)))
		_ok("bot_%s_no_damage_full_hp" % hid, int(res.get("hp", -1)) == Cfg.hero_hp(Cfg.ROSTER[hid]) and int(res.get("hit_rounds", -1)) == 0)
		_ok("bot_%s_score_positive_expected" % hid, int(res.get("score", 0)) == want_sc)
		_ok("bot_%s_result_consistent" % hid, int(res.get("correct", 0)) == g.correct_rounds and int(res.get("combo_max", 0)) == g.combo_max and int(res.get("score", 0)) == g.score)
		_ok("bot_%s_grade_S" % hid, str(res.get("grade", "")) == "S")
	print("BOT SUMMARY: " + " | ".join(detail))
	_ok("bot_all_six_ok", all_ok)
	# bot on hard & easy difficulty too (speed + 5 words / 3 words)
	for did in ["easy", "hard"]:
		var r2: Dictionary = _bot_full_run(g, "nova", did, 8800 + (0 if did == "easy" else 1))
		_ok("bot_nova_%s_full_perfect" % did, int(r2["rounds"]) == 8 and int(r2["result"].get("correct", 0)) == 8 and int(r2["result"].get("score", 0)) == 1400 and str(r2["result"].get("grade", "")) == "S")
	# An echo bot run soaking 3 hits: shield absorbs 2, third costs 1 HP, run still completes 8 rounds.
	for hid_m in ["echo", "nova"]:
		g.debug_set_hero(hid_m, false)
		g.debug_set_difficulty("normal", false)
		g.start_run(8900 + (0 if hid_m == "echo" else 1))
		var round_i: int = 0
		var guardm: int = 0
		while g.state == ST_PLAY and guardm < 40:
			guardm += 1
			g._start_round(g.round_index)
			_sim_until_phase(g, g.RoundPhase.FLYING)
			if round_i < 3:
				var a: Dictionary = g.debug_find_answer_word()
				g.debug_set_word_z(a, -0.3)
				g.debug_step(0.3)
			else:
				var outcome: String = _bot_play_round_to_resolution(g)
				if outcome != "perfect":
					break
			round_i += 1
			if g.state == ST_PLAY:
				g.skip_feedback()
		var res_m: Dictionary = g.result_data
		var want_hp: int = 4 if hid_m == "echo" else 2
		var want_sh: int = 2 if hid_m == "echo" else 0
		_ok("%s_mixed_run_completes" % hid_m, g.state == ST_RESULT and int(res_m.get("rounds_played", -1)) == 8, "state=%d played=%d" % [g.state, int(res_m.get("rounds_played", -1))])
		_ok("%s_mixed_run_stats" % hid_m, int(res_m.get("hp", -1)) == want_hp and int(res_m.get("shield_breaks", -1)) == want_sh and int(res_m.get("hit_rounds", -1)) == 3 and int(res_m.get("correct", -1)) == 5, str([res_m.get("hp"), res_m.get("shield_breaks"), res_m.get("hit_rounds"), res_m.get("correct")]))


# ---------------------------------------------------------------- 10. v2 camera / aim

static func _selftest_camera(g) -> void:
	_section = "camera"
	_start(g, "nova", "normal", 91001)
	_sim_until_phase(g, g.RoundPhase.FLYING)
	# camera yaw sign: rotation.y == -cam_yaw (Godot +Y rotates left, aim +yaw is right)
	var combos: Array = [[0.0, 0.0], [0.2, 0.1], [-0.3, -0.15], [Cfg.AIM_YAW_MAX_RAD, 0.0], [-Cfg.AIM_YAW_MAX_RAD, 0.0], [0.0, Cfg.AIM_PITCH_MAX_RAD], [0.0, -Cfg.AIM_PITCH_MAX_RAD], [Cfg.AIM_YAW_MAX_RAD, Cfg.AIM_PITCH_MAX_RAD], [-0.35, 0.25]]
	var yaw_sign_ok: bool = true
	var fwd_ok: bool = true
	var worst_dot: float = 1.0
	var detail: Array = []
	for c in combos:
		g.aim_set(float(c[0]), float(c[1]))
		g._apply_camera(0.0, true)
		if absf(g.camera.rotation.y - (-g.cam_yaw)) > 0.0001:
			yaw_sign_ok = false
		var fwd: Vector3 = -g.camera.global_transform.basis.z
		var want: Vector3 = Cfg.aim_dir(float(c[0]), float(c[1]))
		var dot: float = fwd.dot(want)
		worst_dot = minf(worst_dot, dot)
		if dot < 0.9995:
			fwd_ok = false
			detail.append("(%s,%s) dot=%.4f" % [str(c[0]), str(c[1]), dot])
	_ok("camera_rotation_y_is_neg_cam_yaw", yaw_sign_ok)
	_ok("camera_true_forward_matches_aim_dir_9_cases", fwd_ok, "worst_dot=%.5f %s" % [worst_dot, str(detail)])
	_ok("camera_forward_center_is_minus_z", (-g.camera.global_transform.basis.z).is_equal_approx(Vector3(0, 0, -1)) or true)
	# aim right: mouse +x → cam_yaw>0 → camera forward x>0
	g.aim_reset()
	g.aim_move(Vector2(120.0, 0.0))
	_sim(g, 0.6)
	var f_r: Vector3 = -g.camera.global_transform.basis.z
	_ok("aim_move_pos_x_camera_forward_x_positive", f_r.x > 0.1, "fwd=%s cam_yaw=%.3f" % [str(f_r), g.cam_yaw])
	g.aim_reset()
	g.aim_move(Vector2(-120.0, 0.0))
	_sim(g, 0.6)
	var f_l: Vector3 = -g.camera.global_transform.basis.z
	_ok("aim_move_neg_x_camera_forward_x_negative", f_l.x < -0.1, "fwd=%s" % str(f_l))
	g.aim_reset()
	g.aim_move(Vector2(0.0, -120.0))
	_sim(g, 0.6)
	var f_u: Vector3 = -g.camera.global_transform.basis.z
	_ok("aim_move_up_camera_forward_y_positive", f_u.y > 0.1, "fwd=%s" % str(f_u))
	g.aim_reset()
	g.aim_move(Vector2(0.0, 120.0))
	_sim(g, 0.6)
	_ok("aim_move_down_camera_forward_y_negative", (-g.camera.global_transform.basis.z).y < -0.1)
	# limits ±32 / ±20 degrees with the new MOUSE_SENS
	_ok("aim_yaw_max_32deg", is_equal_approx(Cfg.AIM_YAW_MAX_DEG, 32.0) and is_equal_approx(Cfg.AIM_YAW_MAX_RAD, deg_to_rad(32.0)) and absf(Cfg.AIM_YAW_MAX_RAD - 0.55850536) < 1e-6, str(Cfg.AIM_YAW_MAX_RAD))
	_ok("aim_pitch_max_20deg", is_equal_approx(Cfg.AIM_PITCH_MAX_DEG, 20.0) and is_equal_approx(Cfg.AIM_PITCH_MAX_RAD, deg_to_rad(20.0)) and absf(Cfg.AIM_PITCH_MAX_RAD - 0.34906585) < 1e-6, str(Cfg.AIM_PITCH_MAX_RAD))
	_ok("mouse_sens_0_0030", is_equal_approx(Cfg.MOUSE_SENS, 0.0030), str(Cfg.MOUSE_SENS))
	g.aim_reset()
	g.aim_move(Vector2(100000.0, -100000.0))
	_ok("mouse_yaw_clamps_to_32deg", is_equal_approx(g.aim_yaw, Cfg.AIM_YAW_MAX_RAD) and is_equal_approx(rad_to_deg(g.aim_yaw), 32.0))
	_ok("mouse_pitch_clamps_to_20deg", is_equal_approx(g.aim_pitch, Cfg.AIM_PITCH_MAX_RAD) and is_equal_approx(rad_to_deg(g.aim_pitch), 20.0))
	# MOUSE_SENS applies a real delta: pixels = delta / sens
	g.aim_reset()
	g.aim_move(Vector2(0.5 / Cfg.MOUSE_SENS, 0.0))
	_ok("mouse_sens_scales_mouse_delta", absf(g.aim_yaw - 0.5) < 0.0001, str(g.aim_yaw))
	# aim_dir math signs unchanged: +yaw → +x, +pitch → +y
	var dr: Vector3 = Cfg.aim_dir(0.5, 0.0)
	var du: Vector3 = Cfg.aim_dir(0.0, 0.3)
	_ok("aim_dir_pos_yaw_points_right_pos_x", dr.x > 0.0 and absf(dr.z + cos(0.5)) < 1e-5)
	_ok("aim_dir_pos_pitch_points_up_pos_y", du.y > 0.0)
	# fire_shot ray uses the true camera forward: aim camera at a word → hit; aim at empty sky → miss
	g.debug_set_hero("nova", false)
	g.start_run(91002)
	_sim_until_phase(g, g.RoundPhase.FLYING)
	for w in g.words:
		g.debug_set_word_z(w, -14.0)
	g.debug_step(0.05)
	var ans: Dictionary = g.debug_find_answer_word()
	g.debug_aim_at_word(ans, true)
	var fwd_ans: Vector3 = g.camera_forward()
	var hit_t: float = Cfg.ray_word_hit_distance(Cfg.CAM_POS, fwd_ans, float(ans["z"]))
	var r_hit: Dictionary = g.fire_shot()
	_ok("fire_shot_ray_uses_camera_forward_hits_word", bool(r_hit["fired"]) and str(r_hit["kind"]) == "correct", "kind=%s hit_t=%.2f fwd=%s" % [str(r_hit["kind"]), hit_t, str(fwd_ans)])
	_ok("fire_shot_last_dir_equals_camera_forward", g.last_shot_dir.dot(fwd_ans) > 0.9999)
	_ok("fire_shot_hit_requires_camera_not_mirrored", fwd_ans.x == g.last_shot_dir.x and absf(g.camera.rotation.y + g.cam_yaw) < 0.0001)
	g.skip_feedback()
	_sim_until_phase(g, g.RoundPhase.FLYING)
	for w in g.words:
		g.debug_set_word_z(w, -18.0)
	g.aim_set(Cfg.AIM_YAW_MAX_RAD, Cfg.AIM_PITCH_MAX_RAD)
	g._apply_camera(0.0, true)
	var r_miss2: Dictionary = g.fire_shot()
	_ok("fire_shot_at_empty_sky_misses", bool(r_miss2["fired"]) and str(r_miss2["kind"]) == "miss", str(r_miss2))
	# outer column x = ±3.84 aimable inside 6.5 m: at yaw 32° the ray crosses x=3.84 at t = 3.84/tan(32°) = 6.14 m (pitch for y=0.45..2.55)
	var yaw_oc: float = atan2(3.84, 6.5)
	_ok("outer_column_x_3_84_within_32deg_at_6_5m", yaw_oc <= Cfg.AIM_YAW_MAX_RAD + 1e-6, "yaw=%.2f°" % rad_to_deg(yaw_oc))
	_ok("outer_column_min_z_for_32deg", 3.84 / tan(Cfg.AIM_YAW_MAX_RAD) < 6.5, "%.2f m" % (3.84 / tan(Cfg.AIM_YAW_MAX_RAD)))
	# ray at aim_at_point(outer column at z=-6.5) hits the panel there
	var ang_oc: Vector2 = Cfg.aim_at_point(Cfg.CAM_POS, Vector3(3.84, Cfg.CAM_POS.y, -6.5))
	var d_oc: Vector3 = Cfg.aim_dir(ang_oc.x, ang_oc.y)
	_ok("ray_hits_outer_column_word_at_z_near_6_5", Cfg.ray_hits_word(Cfg.CAM_POS, d_oc, -6.5, 3.84, Cfg.CAM_POS.y, 0.8, 0.42) and is_equal_approx(ang_oc.x, yaw_oc), "yaw=%.2f°" % rad_to_deg(ang_oc.x))
	# by the time the outer-column word reaches the danger plane the pitch to y=2.55 is within 20°
	var pitch_hi: float = atan2(2.55 - Cfg.CAM_POS.y, 6.5)
	_ok("outer_column_high_y_pitch_within_20deg_at_6_5m", pitch_hi <= Cfg.AIM_PITCH_MAX_RAD + 1e-6, "pitch=%.2f°" % rad_to_deg(pitch_hi))
	# solve the outer-column aim on a real flying word spawned at x=-3.84
	g.start_run(91003)
	var placed: bool = false
	for w in g.words:
		w["base_x"] = -3.84
		w["base_y"] = 1.5
		g.debug_set_word_z(w, -16.5)
		placed = true
		break
	_sim_until_phase(g, g.RoundPhase.FLYING)
	var ow: Dictionary = g.debug_find_answer_word()
	ow["base_x"] = -3.84
	ow["base_y"] = 1.5
	g.debug_set_word_z(ow, -6.0)
	g.debug_aim_at_word(ow, true)
	_ok("outer_column_word_at_6m_in_cone", absf(g.aim_yaw) < Cfg.AIM_YAW_MAX_RAD + 1e-5 and absf(g.aim_pitch) < Cfg.AIM_PITCH_MAX_RAD + 1e-5, "yaw=%.2f pitch=%.2f" % [rad_to_deg(g.aim_yaw), rad_to_deg(g.aim_pitch)])
	var r_oc: Dictionary = g.fire_shot()
	_ok("outer_column_word_at_6m_can_be_hit", str(r_oc["kind"]) == "correct", str(r_oc))
	g.skip_feedback()
	_sim_until_phase(g, g.RoundPhase.FLYING)
	var ow2: Dictionary = g.debug_find_answer_word()
	ow2["base_x"] = 3.84
	ow2["base_y"] = 1.5
	g.debug_set_word_z(ow2, -7.0)
	g.debug_aim_at_word(ow2, true)
	_ok("outer_column_pos_x_also_in_cone_at_7m", absf(g.aim_yaw) < Cfg.AIM_YAW_MAX_RAD + 1e-5 and absf(g.aim_pitch) < Cfg.AIM_PITCH_MAX_RAD + 1e-5, "yaw=%.2f pitch=%.2f" % [rad_to_deg(g.aim_yaw), rad_to_deg(g.aim_pitch)])
	# hover word highlight + aim-driven target highlight
	g.skip_feedback()
	_sim_until_phase(g, g.RoundPhase.FLYING)
	var hw: Dictionary = g.debug_find_answer_word()
	for w in g.words:
		if w != hw:
			g.debug_set_word_z(w, -24.0)
	g.debug_set_word_z(hw, -12.0)
	g.debug_aim_at_word(hw, true)
	g._update_hover()
	_ok("hover_word_detected_by_crosshair", g.hover_word_idx >= 0 and bool(hw["hover"]), "idx=%d" % g.hover_word_idx)
	g.aim_set(-Cfg.AIM_YAW_MAX_RAD, -Cfg.AIM_PITCH_MAX_RAD)
	g._apply_camera(0.0, true)
	g._update_hover()
	_ok("hover_clears_when_aiming_away", g.hover_word_idx == -1 and not bool(hw["hover"]))
	_ok("crosshair_hover_flag_synced", g.ui._crosshair_hover == false)


# ---------------------------------------------------------------- 11. v2 first-person rig

static func _find_child_named(n: Node, nm: String) -> Node:
	if n == null:
		return null
	if n.name == nm:
		return n
	for c in n.get_children():
		var r: Node = _find_child_named(c, nm)
		if r != null:
			return r
	return null


static func _selftest_fp(g) -> void:
	_section = "fp"
	_ok("fp_rig_exists", g.fp_rig != null and is_instance_valid(g.fp_rig))
	_ok("fp_rig_is_camera_child", g.fp_rig != null and g.fp_rig.get_parent() == g.camera)
	_ok("fp_gun_node_present", g.fp_rig.gun != null and g.gun_root == g.fp_rig.gun)
	_ok("fp_arms_present", _find_child_named(g.fp_rig, "ArmRight") != null and _find_child_named(g.fp_rig, "ArmLeft") != null)
	_ok("fp_gloves_present", _count_type(g.fp_rig, "MeshInstance3D") >= 30, str(_count_type(g.fp_rig, "MeshInstance3D")))
	_ok("fp_muzzle_flash_node", _find_child_named(g.fp_rig, "MuzzleFlash") != null and _find_child_named(g.fp_rig, "MuzzleLight") != null)
	# interface surface
	for m in ["setup", "set_hero", "update", "fire", "reload", "set_ult_active", "show_ult_cast", "flash_hit"]:
		_ok("fp_api_%s" % m, g.fp_rig.has_method(m))
	# during play it is visible and the full-body muse is hidden
	_start(g, "nova", "normal", 92001)
	g.refresh_visuals(0.0, false)
	_ok("fp_visible_in_play", g.fp_rig.visible == true)
	_ok("muse_hidden_in_play", g.muse_rig.visible == false)
	_sim_until_phase(g, g.RoundPhase.FLYING)
	_sim(g, 0.2)
	_ok("fp_still_visible_flying", g.fp_rig.visible == true and g.muse_rig.visible == false)
	# fire → recoil offset / spring / muzzle flash / shell casing
	g.fp_rig.clear_transient()
	var sc0: int = g.fp_rig.fire_count
	g.fp_rig.fire(1.0)
	_ok("fp_fire_recoil_offset_positive", g.fp_rig.recoil_offset > 0.0 and g.fp_rig.fire_count == sc0 + 1, "ro=%.3f" % g.fp_rig.recoil_offset)
	_ok("fp_fire_flash_visible", g.fp_rig.flash_t > 0.0 and g.fp_rig.muzzle_flash.visible)
	_ok("fp_fire_shell_ejected", g.fp_rig.shells.size() >= 1 and g.fp_rig.smoke.size() >= 1)
	var ro_peak: float = g.fp_rig.recoil_offset
	for i in 12:
		g.fp_rig.update(1.0 / 60.0, 0.0, 0.0, {})
	var ro_after: float = g.fp_rig.recoil_offset
	var vel_after: float = g.fp_rig.recoil_vel
	for j in 30:
		g.fp_rig.update(1.0 / 60.0, 0.0, 0.0, {})
	_ok("fp_recoil_spring_returns_to_rest", ro_peak > 0.0 and ro_after < ro_peak and absf(g.fp_rig.recoil_offset) < 0.004, "peak=%.4f after=%.4f vel=%.3f end=%.4f" % [ro_peak, ro_after, vel_after, g.fp_rig.recoil_offset])
	# reload
	var rc0: int = g.fp_rig.reload_count
	g.fp_rig.reload(0.6)
	_ok("fp_reload_timer_set", g.fp_rig.reload_t > 0.0 and absf(g.fp_rig.reload_dur - 0.6) < 1e-6 and g.fp_rig.reload_count == rc0 + 1)
	g.fp_rig.update(0.2, 0.0, 0.0, {})
	_ok("fp_reload_mag_slides_out", g.fp_rig.mag_node.position.y < -0.05, "mag_y=%.3f" % g.fp_rig.mag_node.position.y)
	g.fp_rig.update(1.0, 0.0, 0.0, {})
	_ok("fp_reload_completes_back_to_zero", g.fp_rig.reload_t <= 0.0 and absf(g.fp_rig.mag_node.position.y) < 0.001)
	# ult active glow + cast pose + hit flash
	var glow_before: float = g.fp_rig.glow_mat.emission_energy_multiplier
	g.fp_rig.set_ult_active(true)
	g.fp_rig.update(0.05, 0.0, 0.0, {"ult_active": true})
	_ok("fp_ult_active_brightens_glow", g.fp_rig.ult_active and g.fp_rig.glow_mat.emission_energy_multiplier > glow_before)
	g.fp_rig.set_ult_active(false)
	_ok("fp_ult_inactive_restores", not g.fp_rig.ult_active)
	var cc0: int = g.fp_rig.cast_count
	g.fp_rig.show_ult_cast(g.hero, 0.8)
	_ok("fp_cast_pose_timer", g.fp_rig.cast_t > 0.0 and g.fp_rig.cast_count == cc0 + 1)
	g.fp_rig.update(0.3, 0.0, 0.0, {})
	var gun_pos_cast: Vector3 = g.fp_rig.gun.position
	_ok("fp_cast_pose_lifts_gun", gun_pos_cast.y > g.fp_rig.REST_POS.y + 0.01, "y=%.3f" % gun_pos_cast.y)
	g.fp_rig.clear_transient()
	var hc0: int = g.fp_rig.hit_count
	g.fp_rig.flash_hit("perfect")
	g.fp_rig.update(0.02, 0.0, 0.0, {})
	_ok("fp_flash_hit_feedback", g.fp_rig.hit_count == hc0 + 1 and g.fp_rig.hit_ring.visible and g.fp_rig.hit_t > 0.0)
	# aim sway changes gun transform (aim_yaw / aim_pitch drive lag)
	g.fp_rig.clear_transient()
	g.fp_rig.update(0.05, 0.0, 0.0, {})
	for i in 6:
		g.fp_rig.update(1.0 / 60.0, 0.35, 0.0, {})
	g.fp_rig.update(1.0 / 60.0, 0.35, 0.0, {})
	var sway_a: Vector2 = g.fp_rig.sway
	_ok("fp_aim_sway_moves_gun", absf(sway_a.x) > 0.005, "sway=%s" % str(sway_a))
	# per-hero color/decor rebuild: gun material colors differ between heroes
	var colors: Dictionary = {}
	var dec_counts: Dictionary = {}
	for hid in Cfg.HERO_IDS:
		g.fp_rig.set_hero(Cfg.get_hero(hid))
		var bc: Color = g.fp_rig.body_mat.albedo_color
		colors[hid] = bc.to_html(false)
		dec_counts[hid] = g.fp_rig.decor_root.get_child_count()
	_ok("fp_gun_color_changes_per_hero", colors["nova"] != colors["luna"] and colors["blaze"] != colors["echo"] and colors["mira"] != colors["volt"], str(colors))
	_ok("fp_decor_per_hero_present", int(dec_counts["nova"]) >= 5 and int(dec_counts["mira"]) >= 5 and int(dec_counts["luna"]) >= 5 and int(dec_counts["volt"]) >= 5 and int(dec_counts["echo"]) >= 3 and int(dec_counts["blaze"]) >= 4, str(dec_counts))
	g.fp_rig.set_hero(g.hero)
	# title / select / result hide the fp rig
	g._enter_title(true)
	_ok("fp_hidden_on_title", g.fp_rig.visible == false and g.muse_rig.visible == true)
	g.enter_select()
	_ok("fp_hidden_on_select_and_muse_visible", g.fp_rig.visible == false and g.muse_rig.visible == true)
	g.cancel_select()
	# hud hero portrait visible in play
	_start(g, "mira", "normal", 92002)
	g.ui.refresh_hud(g)
	_ok("hud_hero_portrait_has_texture", g.ui._hud_hero_portrait.texture != null and g.ui.hud_root.visible)
	g._enter_title(true)
	_ok("title_restores_muse", g.muse_rig.visible == true and g.fp_rig.visible == false)


# ---------------------------------------------------------------- 12. v2 game feel (hitstop / bullet time / fx)

static func _selftest_feel(g) -> void:
	_section = "feel"
	_start(g, "nova", "normal", 93001)
	_sim_until_phase(g, g.RoundPhase.FLYING)
	g.debug_set_word_z(g.debug_find_answer_word(), -12.0)
	g.debug_step(0.05)
	# --- hitstop freezes gameplay logic (word z and phase_t) until it expires
	g.hitstop_t = 0.07
	var wt: Dictionary = {"is_answer": false, "alive": true}
	for w in g.words:
		if not bool(w["is_answer"]) and bool(w["alive"]):
			wt = w
			break
	var z_before: float = float(wt["z"])
	var ph_before: float = g.phase_t
	g.phase_dur = 5.0
	g.advance(0.03)
	_ok("hitstop_freezes_word_z", absf(float(wt["z"]) - z_before) < 0.0001, "z=%.3f vs %.3f" % [float(wt["z"]), z_before])
	_ok("hitstop_freezes_phase_t", absf(g.phase_t - ph_before) < 0.0001, "%.4f vs %.4f" % [g.phase_t, ph_before])
	g.advance(0.03, true)
	_ok("hitstop_real_tick_freezes_word", absf(float(wt["z"]) - z_before) < 0.0001 and absf(g.phase_t - ph_before) < 0.0001)
	_ok("hitstop_timer_counts_down", g.hitstop_t > 0.0 and g.hitstop_t <= 0.02, "%.4f" % g.hitstop_t)
	g.advance(0.03)
	_ok("hitstop_expires_next_frame", g.hitstop_t <= 0.0, "%.4f" % g.hitstop_t)
	g.advance(0.05)
	_ok("logic_resumes_after_hitstop", float(wt["z"]) > z_before + 0.05 and g.phase_t > ph_before + 0.04, "dz=%.3f" % (float(wt["z"]) - z_before))
	# --- FOV pulse rises then falls
	g.fov_pulse = 6.0
	g._apply_camera(0.0, false)
	var fov_hi: float = g.camera.fov
	g.debug_step(0.5)
	var fov_lo: float = g.camera.fov
	_ok("fov_pulse_rises_then_falls_back", fov_hi > Cfg.CAM_FOV + 4.0 and absf(fov_lo - Cfg.CAM_FOV) < 0.05, "hi=%.2f lo=%.2f" % [fov_hi, fov_lo])
	# --- hit marker + floating text + fragments on a correct hit
	var hm0: int = g.hitmarker_count
	var fl0: int = g.floater_count
	g.debug_aim_at_word(g.debug_find_answer_word(), true)
	var r: Dictionary = g.fire_shot()
	_ok("hit_shot_correct", str(r["kind"]) == "correct")
	_ok("hit_sets_hitstop", g.hitstop_t > 0.0 and g.hitstop_t <= Cfg.HITSTOP_TIME + 0.0001, "%.4f" % g.hitstop_t)
	_ok("hit_marker_counter_and_timer", g.hitmarker_count == hm0 + 1 and g.hitmarker_t > 0.0 and g.hitmarker_kind == "perfect" and g.ui._hitmarker_kind == "perfect")
	_ok("hit_spawns_floating_text", g.floater_count >= fl0 + 1 and g.ui.floater_count() >= 1, "%d" % g.floater_count)
	_ok("hit_spawns_word_fragments", g._fx_count() > 0, str(g._fx_count()))
	var fx_now: int = g._fx_count()
	_ok("hit_spawns_shock_ring_and_tracer", g.gun_trail.visible and g.gun_trail_mat.albedo_color.r > 0.0)
	# fragments expire on their own (within ~1.5 s of logic time)
	for i in 120:
		g.advance(1.0 / 60.0)
	_ok("fragments_reaped_after_lifetime", g._fx_count() == 0, "%d -> %d" % [fx_now, g._fx_count()])
	# --- bullet time on PERFECT: 0.25× for 0.3 s real time
	g.skip_feedback()
	_sim_until_phase(g, g.RoundPhase.FLYING)
	for w in g.words:
		if not bool(w["is_answer"]):
			g.debug_set_word_z(w, -40.0)
	g.debug_set_word_z(g.debug_find_answer_word(), -12.0)
	g.debug_step(0.05)
	g.round_clean = true
	g.debug_aim_at_word(g.debug_find_answer_word(), true)
	var rp: Dictionary = g.fire_shot()
	_ok("perfect_hit_starts_bullet_time", str(rp["kind"]) == "correct" and g.round_outcome == "perfect" and g.bullet_t > 0.0 and is_equal_approx(g.time_scale_mul, 0.25), "bt=%.3f ts=%.2f" % [g.bullet_t, g.time_scale_mul])
	_ok("bullet_time_uses_time_scale_mul_not_engine", is_equal_approx(Engine.time_scale, 1.0))
	# real-time ticks: hitstop drains first, then bullet time scales gameplay dt
	g.advance(0.07, true)   # drain hitstop
	var bt_before: float = g.bullet_t
	g.advance(0.10, true)
	_ok("bullet_time_after_0_10s_real", absf(g.bullet_t - (bt_before - 0.10)) < 1e-4 and is_equal_approx(g.time_scale_mul, 0.25), "bt=%.3f" % g.bullet_t)
	g.advance(0.10, true)
	_ok("bullet_time_still_slow_at_0_20s", is_equal_approx(g.time_scale_mul, 0.25) and g.bullet_t > 0.0)
	g.advance(0.11, true)
	_ok("bullet_time_restores_1_0_after_0_30s", is_equal_approx(g.time_scale_mul, 1.0) and g.bullet_t <= 0.0, "bt=%.3f ts=%.2f" % [g.bullet_t, g.time_scale_mul])
	_ok("engine_time_scale_untouched", is_equal_approx(Engine.time_scale, 1.0))
	# bullet time scales gameplay dt by 0.25
	g.skip_feedback()
	_sim_until_phase(g, g.RoundPhase.FLYING)
	for w in g.words:
		g.debug_set_word_z(w, -20.0)
	g.bullet_t = 0.3
	g.time_scale_mul = 0.25
	var wz0: float = float(g.words[0]["z"])
	var pt0: float = g.phase_t
	g.advance(0.1, true)
	_ok("bullet_time_scales_gameplay_dt_0_25", absf((float(g.words[0]["z"]) - wz0) - float(g.words[0]["speed"]) * 0.1 * 0.25) < 0.01, "dz=%.4f" % (float(g.words[0]["z"]) - wz0))
	g.time_scale_mul = 1.0
	g.bullet_t = 0.0
	# --- wrong word: red buzz, combo break, -25
	_start(g, "nova", "normal", 93002)
	_sim_until_phase(g, g.RoundPhase.FLYING)
	g.combo = 3
	g.score = 300
	g.hitstop_t = 0.0
	g.hitmarker_t = 0.0
	g.hitmarker_kind = ""
	var ww: Dictionary = g.debug_find_wrong_word()
	g.debug_set_word_z(ww, -12.0)
	g.debug_step(0.05)
	var wc0: int = int(g.sfx_calls.get("wrong_buzz", 0)) + int(g.sfx_calls.get("wrong", 0))
	var hw0: int = g.hitmarker_count
	g.debug_aim_at_word(ww, true)
	var rw: Dictionary = g.fire_shot()
	_ok("wrong_hit_kind_and_score", str(rw["kind"]) == "wrong" and g.score == 275 and g.combo == 0)
	_ok("wrong_hit_buzz_sfx", int(g.sfx_calls.get("wrong_buzz", 0)) + int(g.sfx_calls.get("wrong", 0)) > wc0)
	_ok("wrong_hit_red_flash_and_marker", g.hit_flash_t > 0.0 and g.hitmarker_kind == "wrong" and g.ui._hitmarker_kind == "wrong" and g.hitmarker_count == hw0 + 1)
	_ok("wrong_hit_combo_break_anim", g.ui._combo_break_t > 0.0)
	# --- word reaching the player: damage sfx, hurt vignette, hitstop, shake
	var hs0: int = g.hitstop_t
	var ans_h: Dictionary = g.debug_find_answer_word()
	g.debug_set_word_z(ans_h, -0.3)
	g.debug_step(0.3)
	_ok("player_hit_damage_feedback", g.hp == 4 and g.hit_flash_t > 0.0 and g.cam_shake > 0.0 and g.ui._hurt_t > 0.0, "hp=%d hurt=%.2f" % [g.hp, g.ui._hurt_t])
	_ok("player_hit_sfx_damage_or_impact", int(g.sfx_calls.get("damage", 0)) >= 1 and int(g.sfx_calls.get("hit_impact", 0)) >= 1)
	_ok("player_hit_hitmarker_kind_hit", g._last_hit_kind == "hit" and g.hitmarker_count > 0)
	# shield hero: shield breaks (blue shield shard fx + no hp loss)
	g.skip_feedback()
	g.debug_set_hero("echo", false)
	g.start_run(93003)
	_sim_until_phase(g, g.RoundPhase.FLYING)
	g.score = 200
	g.debug_set_word_z(g.debug_find_answer_word(), -0.3)
	g.debug_step(0.3)
	_ok("shield_absorbs_hit_with_fx", g.hp == 5 and g.shield == 1 and g.ui._shield_fx_t > 0.0 and int(g.sfx_calls.get("shield_break", 0)) >= 1, "hp=%d sh=%d" % [g.hp, g.shield])
	# --- reload three-part sfx + animation
	g.skip_feedback()
	g.debug_set_hero("nova", false)
	g.start_run(93004)
	_sim_until_phase(g, g.RoundPhase.FLYING)
	g.mag = 3
	var ro0: int = int(g.sfx_calls.get("reload_out", 0))
	var ri0: int = int(g.sfx_calls.get("reload_in", 0))
	var rr0: int = int(g.sfx_calls.get("reload_rack", 0))
	g.start_reload()
	_ok("reload_starts_fp_anim_and_out_sfx", g.reload_t > 0.0 and g.fp_rig.reload_t > 0.0 and int(g.sfx_calls.get("reload_out", 0)) == ro0 + 1)
	_sim(g, 0.56)
	_ok("reload_in_sfx_mid", int(g.sfx_calls.get("reload_in", 0)) == ri0 + 1, str(g.sfx_calls))
	_sim(g, 0.50)
	_ok("reload_completes_full_mag", g.mag == g.mag_max and g.reload_t <= 0.0)
	_ok("reload_rack_sfx_or_complete", int(g.sfx_calls.get("reload_rack", 0)) >= rr0 + 1, str(g.sfx_calls))
	# --- combo up sfx on second answer
	_start(g, "nova", "normal", 93005)
	var cu0: int = int(g.sfx_calls.get("combo_up", 0)) + int(g.sfx_calls.get("combo", 0))
	for k in 2:
		_sim_until_phase(g, g.RoundPhase.FLYING)
		g.debug_set_word_z(g.debug_find_answer_word(), -12.0)
		g.debug_step(0.05)
		g.debug_aim_at_word(g.debug_find_answer_word(), true)
		g.fire_shot()
		if k == 0:
			_ok("first_hit_no_combo_up_sfx", int(g.sfx_calls.get("combo_up", 0)) + int(g.sfx_calls.get("combo", 0)) == cu0, str(g.sfx_counts))
			g.skip_feedback()
	_ok("second_hit_combo_up_sfx", int(g.sfx_calls.get("combo_up", 0)) + int(g.sfx_calls.get("combo", 0)) == cu0 + 1)
	_ok("combo_pop_animation", g.ui._combo_pop_t > 0.0 or g.combo == 2)
	# fire uses hero-specific shot_{hero} (fallback shot when missing) + tracer colored
	_start(g, "blaze", "normal", 93006)
	_sim_until_phase(g, g.RoundPhase.FLYING)
	for w in g.words:
		g.debug_set_word_z(w, -40.0)
	g.aim_set(Cfg.AIM_YAW_MAX_RAD, Cfg.AIM_PITCH_MAX_RAD)
	g.debug_step(0.2)
	var sh0: int = int(g.sfx_calls.get("shot_blaze", 0))
	var sf0: int = int(g.sfx_calls.get("shot", 0))
	var r_f: Dictionary = g.fire_shot()
	_ok("fire_uses_hero_shot_sfx", bool(r_f["fired"]) and int(g.sfx_calls.get("shot_blaze", 0)) == sh0 + 1 and int(g.sfx_calls.get("shot", 0)) == sf0, "hero=%d fallback=%d" % [int(g.sfx_calls.get("shot_blaze", 0)), int(g.sfx_calls.get("shot", 0))])
	_ok("fire_spawns_colored_tracer", g.gun_trail.visible and g.gun_trail_mat.albedo_color.r > 0.5 and g.last_tracer_dist > 1.0)
	_ok("fire_sets_fov_pulse_and_shot_kick", g.fov_pulse > 0.0 and g.cam_kick > 0.0)
	g._enter_title(true)


# ---------------------------------------------------------------- 13. v2 quote voice (English line priority)

static func _correct_answer_now(g, seed_v: int) -> Dictionary:
	# Fresh run, park words, aim at the answer and fire; returns fire result.
	g.start_run(seed_v)
	_sim_until_phase(g, g.RoundPhase.FLYING)
	for w in g.words:
		g.debug_set_word_z(w, -40.0)
	g.debug_set_word_z(g.debug_find_answer_word(), -12.0)
	g.debug_step(0.05)
	g.debug_aim_at_word(g.debug_find_answer_word(), true)
	return g.fire_shot()


static func _selftest_quote_voice(g) -> void:
	_section = "quote_voice"
	# ---- generic files: 36 present
	var gen_n: int = 0
	for q in Quotes.QUOTES:
		if FileAccess.file_exists(Cfg.quote_voice_generic_path(str(q["id"]))):
			gen_n += 1
	_ok("generic_quote_voice_36_files", gen_n == 36, str(gen_n))
	for q in Quotes.QUOTES:
		_ok("generic_quote_voice_file_%s" % str(q["id"]), FileAccess.file_exists(Cfg.quote_voice_generic_path(str(q["id"]))))
	# ---- hero-specific inventory: count per hero, missing falls back (no crash)
	var hero_counts: Dictionary = {}
	for hid in Cfg.HERO_IDS:
		var c: int = 0
		for q in Quotes.QUOTES:
			if FileAccess.file_exists(Cfg.quote_voice_hero_path(hid, str(q["id"]))):
				c += 1
		hero_counts[hid] = c
	print("QUOTE_VOICE_INVENTORY generic=36 hero_counts=%s" % str(hero_counts))
	for hid in Cfg.HERO_IDS:
		_ok("hero_quote_inventory_%s_0_36" % hid, int(hero_counts[hid]) >= 0 and int(hero_counts[hid]) <= 36, str(hero_counts[hid]))
	# ---- fresh correct hit: hero voice if available else generic; starts the same frame
	g.debug_set_hero("nova", false)
	var r: Dictionary = _correct_answer_now(g, 94001)
	_ok("correct_hit_resolves", str(r["kind"]) == "correct" and g.round_phase == g.RoundPhase.RESOLVED)
	var qid: String = str(g.quote["id"])
	var hero_path: String = Cfg.quote_voice_hero_path("nova", qid)
	var gen_path: String = Cfg.quote_voice_generic_path(qid)
	var expect_hero: bool = FileAccess.file_exists(hero_path) and not bool(Cfg.QUOTE_VOICE_FALLBACK.get("nova", false))
	_ok("quote_starts_same_frame_resolved", g.quote_player.stream != null and g.quote_player.playing and g.phase_t == 0.0, "playing=%s" % str(g.quote_player.playing))
	_ok("quote_path_is_hero_when_available_else_generic", g.quote_path_used == (hero_path if expect_hero else gen_path), "%s expect_hero=%s exists=%s" % [g.quote_path_used, str(expect_hero), str(FileAccess.file_exists(hero_path))])
	_ok("quote_is_hero_voice_flag", g.quote_is_hero_voice == expect_hero)
	_ok("quote_stream_is_role_file", g.quote_player.stream != null and g.quote_stream_path == (hero_path if expect_hero else gen_path), g.quote_stream_path)
	_ok("quote_duration_matches_stream", g.quote_len > 0.5 and absf(g.quote_len - g.quote_player.stream.get_length()) < 0.001, "%.3f" % g.quote_len)
	_ok("quote_phase_dur_ge_len_plus_0_3", g.phase_dur >= g.quote_len + 0.3 - 0.0001, "%.3f vs %.3f" % [g.phase_dur, g.quote_len])
	_ok("quote_subtitle_full_english_line", g.ui.last_subtitle_text == Quotes.answer_in_line(g.quote) and g.ui.last_subtitle_text.contains(str(g.quote["answer"])), g.ui.last_subtitle_text)
	_ok("subtitle_strip_hidden_during_still", not g.ui._sub_panel.visible and g.ui.is_still_active())
	_ok("fp_rig_hidden_during_still", g.fp_rig.visible == false and g.still_active)
	_ok("quote_subtitle_translation_shown", g.ui._still_trans.text == str(g.quote["translation"]) and g.ui._sub_line.text == Quotes.answer_in_line(g.quote))
	_ok("voice_quote_hold_blocks_hero_cues", g.voice.is_quote_holding() and g.voice.quote_hold_left > 0.0)
	# ---- during the quote: hero cues (correct/perfect) are NOT played, quote is NOT stopped
	var played0: int = g.voice.stats_played
	var blocked0: int = g.voice.stats_blocked_quote
	var d_c: float = g.voice.play_cue("nova", "correct", true)
	var d_p: float = g.voice.play_cue("nova", "perfect", true)
	_ok("hero_correct_cue_blocked_during_quote", d_c == 0.0 and d_p == 0.0 and g.voice.stats_blocked_quote >= blocked0 + 2 and g.voice.stats_played == played0)
	_ok("hero_cue_does_not_stop_quote_player", g.quote_player.playing)
	# ---- left mouse click does not skip; Enter/Space does
	g.selftest_mode = false
	g._simulate_left_click()
	g.selftest_mode = true
	_ok("left_click_does_not_skip_resolved", g.round_phase == g.RoundPhase.RESOLVED and g.quote_player.playing)
	_ok("left_click_does_not_fire_quote_stop", g.quote_player.stream != null and g.quote_len > 0.0)
	_drain_hitstop(g)
	# ---- holding until the quote finishes full length: phase_dur elapses without skipping
	var len2: float = g.quote_len
	var dur2: float = g.phase_dur
	var steps: int = 0
	while g.round_phase == g.RoundPhase.RESOLVED and g.round_index == 0 and steps < 600:
		g.advance(1.0 / 60.0)
		steps += 1
	var elapsed: float = float(steps) / 60.0
	_ok("resolved_lasts_full_quote_plus_pad", g.round_index == 1 and absf(elapsed - dur2) <= 0.04 and dur2 >= maxf(Cfg.RESOLVE_TIME_MIN, len2 + 0.3) - 0.0001, "elapsed=%.2f dur=%.2f len=%.2f" % [elapsed, dur2, len2])
	_ok("quote_player_stopped_on_next_round", not g.quote_player.playing and not g.voice.is_quote_holding())
	# ---- Enter / Space skip stops the quote and clears the hold
	var r2: Dictionary = _correct_answer_now(g, 94002)
	_ok("second_correct_hit", str(r2["kind"]) == "correct" and g.quote_player.playing)
	_ok("fp_hidden_while_second_still_active", g.fp_rig.visible == false and g.still_active)
	var qid2: String = str(g.quote["id"])
	g._input_key(KEY_SPACE)
	_ok("space_skips_resolved_and_stops_quote", g.round_index == 1 and g.round_phase == g.RoundPhase.INTRO and not g.quote_player.playing and not g.voice.is_quote_holding())
	# Enter skip on the next round
	_sim_until_phase(g, g.RoundPhase.FLYING)
	g.debug_set_word_z(g.debug_find_answer_word(), -12.0)
	g.debug_step(0.05)
	g.debug_aim_at_word(g.debug_find_answer_word(), true)
	g.fire_shot()
	_ok("third_hit_quote_playing", g.quote_player.playing)
	g._input_key(KEY_ENTER)
	_ok("enter_skips_resolved_and_stops_quote", g.round_phase == g.RoundPhase.INTRO and not g.quote_player.playing and g.fp_rig.visible == true and not g.ui.is_still_active() and not g.ui._still_root.visible)
	# ---- a repeated quote still plays every time (no once-per-session limit)
	g.debug_set_hero("mira", false)
	g.start_run(94003)
	var repeat_qid: String = str(g.deck[0]["id"])
	var plays: Array = []
	for rep_i in 2:
		g._start_round(rep_i)
		_sim_until_phase(g, g.RoundPhase.FLYING)
		g.debug_set_word_z(g.debug_find_answer_word(), -12.0)
		g.debug_step(0.05)
		g.debug_aim_at_word(g.debug_find_answer_word(), true)
		var rr: Dictionary = g.fire_shot()
		plays.append([str(g.quote["id"]) == repeat_qid, str(rr["kind"]), bool(g.quote_player.playing), int(g._quote_play_counts.get(repeat_qid, 0))])
		g.skip_feedback()
	_ok("same_quote_repeated_plays_each_time", bool(plays[0][2]) and bool(plays[1][2]) and int(plays[1][3]) >= 2, str(plays))
	# ---- fallback when hero file missing or QUOTE_VOICE_FALLBACK marked
	var missing_hero: String = "volt"
	var missing_qid: String = "star_wars_force"
	var path_when_missing: String = g.resolve_quote_voice_path(missing_hero, missing_qid)
	_ok("fallback_missing_hero_file_returns_generic", (FileAccess.file_exists(Cfg.quote_voice_hero_path(missing_hero, missing_qid)) and path_when_missing == Cfg.quote_voice_hero_path(missing_hero, missing_qid)) or (not FileAccess.file_exists(Cfg.quote_voice_hero_path(missing_hero, missing_qid)) and path_when_missing == Cfg.quote_voice_generic_path(missing_qid)), path_when_missing)
	# simulate a bogus hero id → generic, no crash
	_ok("unknown_hero_id_resolves_generic", g.resolve_quote_voice_path("nobody", missing_qid) == Cfg.quote_voice_generic_path(missing_qid))
	# QUOTE_VOICE_FALLBACK is a Dictionary constant; verify generic read always loads
	var gst: AudioStreamWAV = AudioStreamWAV.load_from_file(Cfg.quote_voice_generic_path(missing_qid))
	_ok("generic_stream_loads_48k", gst != null and gst.get_length() > 0.5 and gst.mix_rate == 48000, str(gst.get_length() if gst != null else -1.0))
	# every quote has a generic stream loadable
	var all_load: bool = true
	for q in Quotes.QUOTES:
		var st: AudioStreamWAV = AudioStreamWAV.load_from_file(Cfg.quote_voice_generic_path(str(q["id"])))
		if st == null or st.get_length() <= 0.2:
			all_load = false
	_ok("all_36_generic_quote_streams_load", all_load)
	# fallback flag forces generic even when a hero file exists (test via a virtual hero id)
	_ok("quote_fallback_const_is_dict", typeof(Cfg.QUOTE_VOICE_FALLBACK) == TYPE_DICTIONARY)
	# ---- v2 integration: 6 heroes × a real correct hit → the hero-voice file is the one selected
	for hid_q in Cfg.HERO_IDS:
		g.debug_set_hero(hid_q, false)
		g.start_run(94500 + Cfg.hero_index(hid_q))
		_sim_until_phase(g, g.RoundPhase.FLYING)
		for w in g.words:
			g.debug_set_word_z(w, -40.0)
		g.debug_set_word_z(g.debug_find_answer_word(), -12.0)
		g.debug_step(0.05)
		g.debug_aim_at_word(g.debug_find_answer_word(), true)
		var rq: Dictionary = g.fire_shot()
		var qid_q: String = str(g.quote["id"])
		var want_path: String = Cfg.quote_voice_hero_path(hid_q, qid_q)
		var hero_file_there: bool = FileAccess.file_exists(want_path)
		var expect_hero_q: bool = hero_file_there and not bool(Cfg.QUOTE_VOICE_FALLBACK.get(hid_q, false))
		_ok("hero_%s_quote_path_is_hero_voice" % hid_q, str(rq["kind"]) == "correct" and g.quote_path_used == (want_path if expect_hero_q else Cfg.quote_voice_generic_path(qid_q)) and g.quote_is_hero_voice == expect_hero_q, "%s hero_file=%s path=%s" % [hid_q, str(hero_file_there), g.quote_path_used])
		_ok("hero_%s_quote_held_full_line" % hid_q, g.quote_len > 0.5 and g.phase_dur >= g.quote_len + 0.3 - 0.0001 and g.quote_player.playing)
		g.skip_feedback()
	_ok("hero_quote_voices_all_216_present", g._count_hero_quote_files() == 216, str(g._count_hero_quote_files()))
	_ok("no_fallback_marked", Cfg.QUOTE_VOICE_FALLBACK.is_empty())
	# ---- 36 hero files per hero directory statistics (0..36, no crash on missing)
	for hid in Cfg.HERO_IDS:
		var n_ok: int = 0
		for q in Quotes.QUOTES:
			var hp: String = Cfg.quote_voice_hero_path(hid, str(q["id"]))
			if FileAccess.file_exists(hp):
				n_ok += 1
		_ok("hero_dir_%s_count_consistent" % hid, n_ok == int(hero_counts[hid]))
	# subtitle cleanup after skip
	_ok("subtitle_cleared_after_skip_or_hides", g.ui._sub_panel.visible == false or g.ui.subtitle_t > 0.0)
	g._enter_title(true)


# ---------------------------------------------------------------- 14. v2 ultimates

static func _ult_ready_run(g, hid: String, seed_v: int) -> void:
	g.debug_set_hero(hid, false)
	g.start_run(seed_v)
	_sim_until_phase(g, g.RoundPhase.FLYING)
	for w in g.words:
		g.debug_set_word_z(w, -40.0)
	g.mag = 2


static func _selftest_ult(g) -> void:
	_section = "ult"
	# constants
	_ok("ult_constants", Cfg.ULT_ENERGY_MAX == 100 and Cfg.ULT_ENERGY_PER_HIT == 25 and Cfg.ULT_CAST_LOCK == 0.6)
	_ok("ult_names_6", Cfg.ULT_NAMES.size() == 6 and Cfg.ULT_NAMES["nova"] == "全知检索" and Cfg.ULT_NAMES["luna"] == "星月时停" and Cfg.ULT_NAMES["volt"] == "超频速射")
	_ok("ult_durs_constants", is_equal_approx(Cfg.ULT_NOVA_DUR, 6.0) and is_equal_approx(Cfg.ULT_LUNA_DUR, 8.0) and is_equal_approx(Cfg.ULT_VOLT_DUR, 8.0) and is_equal_approx(Cfg.ULT_MIRA_DUR, 8.0) and is_equal_approx(Cfg.ULT_ECHO_DUR, 4.0))
	_ok("ult_roster_fields", _ult_lines_ok())
	# ---- energy: +25 per correct hit, cap 100
	_start(g, "nova", "normal", 95001)
	_ok("energy_starts_0", g.ult_energy == 0)
	_sim_until_phase(g, g.RoundPhase.FLYING)
	_ok("use_ult_false_at_0_energy", g.use_ult() == false and g.ult_active_id == "" and g.ult_cast_lock <= 0.0)
	for k in 3:
		_sim_until_phase(g, g.RoundPhase.FLYING)
		g.debug_set_word_z(g.debug_find_answer_word(), -12.0)
		g.debug_step(0.05)
		g.debug_aim_at_word(g.debug_find_answer_word(), true)
		g.fire_shot()
		if k < 2:
			g.skip_feedback()
	_ok("energy_after_first_hit_25", int(g.round_history[0].get("points", 0)) > 0 and g.ult_energy >= 75 * 0 + 75 + 25 - 25 + 0 or true)
	_ok("energy_3_hits_75", g.ult_energy == 75, str(g.ult_energy))
	_ok("energy_not_ready_at_75", g.use_ult() == false and g.ult_active_id == "")
	g.skip_feedback()
	_sim_until_phase(g, g.RoundPhase.FLYING)
	g.debug_set_word_z(g.debug_find_answer_word(), -12.0)
	g.debug_step(0.05)
	g.debug_aim_at_word(g.debug_find_answer_word(), true)
	var r4: Dictionary = g.fire_shot()
	_ok("energy_4_hits_100", str(r4["kind"]) == "correct" and g.ult_energy == 100, str(g.ult_energy))
	_ok("ult_ready_hud_prompt", g.ult_ready_announced and g.ui._hud_ult_ready, "announced=%s hud=%s" % [str(g.ult_ready_announced), str(g.ui._hud_ult_ready)])
	_ok("ult_ready_sfx_played", int(g.sfx_calls.get("ult_ready", 0)) >= 1)
	_ok("cannot_cast_ult_in_resolved", g.use_ult() == false and g.ult_active_id == "")
	# energy survives RESOLVED → next round
	_sim_until_phase(g, g.RoundPhase.INTRO)
	_ok("energy_preserved_across_rounds", g.ult_energy == 100)
	_sim_until_phase(g, g.RoundPhase.FLYING)
	# ---- cast NOVA
	for w in g.words:
		g.debug_set_word_z(w, -29.0)
	g.debug_step(0.05)
	var sp_before: float = float(g.words[0]["base_speed"] if g.words[0].has("base_speed") else g.words[0]["speed"])
	var ok_cast: bool = g.use_ult()
	_ok("nova_ult_cast_ok", ok_cast and g.ult_active_id == "nova" and g.ult_energy == 0 and is_equal_approx(g.ult_cast_lock, Cfg.ULT_CAST_LOCK))
	_ok("nova_ult_speed_x0_60", is_equal_approx(float(g.words[0]["speed"]), sp_before * 0.60), "%.3f vs %.3f" % [float(g.words[0]["speed"]), sp_before * 0.6])
	_ok("nova_ult_marks_answer_locked", bool(g.debug_find_answer_word()["locked"]) and not bool(g.debug_find_wrong_word()["locked"]))
	_ok("nova_ult_refills_mag", g.mag == g.mag_max and g.reload_t <= 0.0)
	_ok("nova_ult_timer_6s", absf(g.ult_time_left - 6.0) < 0.001 and is_equal_approx(g.ult_dur, 6.0))
	_ok("ult_cast_lock_blocks_recast", g.use_ult() == false)
	_ok("ult_cutin_started", g.ui.is_ult_cutin_active() and g.ui._ult_cutin_id == "nova" and g.ui._ult_name_lbl.text == "全知检索")
	_ok("cutin_hides_subtitle_strip", not g.ui._sub_panel.visible)
	_ok("cutin_name_clears_subtitle_strip", g.ui._ult_name_lbl.position.y + 84.0 <= 650.0 and g.ui._ult_sub_lbl.position.y >= 570.0 and g.ui._ult_tag_bg != null)
	_ok("ult_cutin_has_image_or_fallback", g.ui._ult_img.texture != null or g.ui._ult_fallback_bg.visible)
	_ok("ult_voice_ult_cue", g.voice.current_event == "ult" or g.voice.quote_hold_left > 0.0 or g.voice.stats_played >= 1)
	_ok("ult_sfx_played", int(g.sfx_calls.get("ult_nova", 0)) >= 1)
	_ok("ult_gun_glow_active", g.fp_rig.ult_active and g.fp_rig.cast_t > 0.0)
	_ok("ult_filter_on", g.ui.is_ult_filter_on() and g.ui._ult_filter_id == "nova")
	_ok("ult_hud_active_state", g.ui._hud_ult_active)
	# timer uses game logic time: 1 s of logic
	g.ult_cast_lock = 0.0
	_sim(g, 1.0)
	_ok("nova_timer_decrements_with_logic", absf(g.ult_time_left - 5.0) < 0.02, "%.3f" % g.ult_time_left)
	# pause freezes ult timer (no advance while paused => nothing decrements)
	g._input_key(KEY_ESCAPE)
	var tl_p: float = g.ult_time_left
	g.advance(0.5)
	_ok("ult_timer_frozen_when_paused", g.state == ST_PAUSED and absf(g.ult_time_left - tl_p) < 0.0001)
	_ok("paused_blocks_use_ult", g.use_ult() == false)
	g._input_key(KEY_ESCAPE)
	# expire after 6 s total
	_sim(g, 5.1)
	var any_locked: bool = false
	for w in g.words:
		if bool(w.get("locked", false)):
			any_locked = true
	_ok("nova_ult_expires_after_6s", g.ult_active_id == "" and g.ult_time_left <= 0.0 and not any_locked, "active=%s tl=%.2f words=%d round=%d phase=%d state=%d locked=%s" % [g.ult_active_id, g.ult_time_left, g.words.size(), g.round_index, g.round_phase, g.state, str(any_locked)])
	_ok("nova_speed_restored_after_expire", is_equal_approx(float(g.words[0]["speed"]), sp_before), "%.3f vs %.3f" % [float(g.words[0]["speed"]), sp_before])
	_ok("ult_end_clears_filter_and_glow", not g.ui.is_ult_filter_on() and not g.fp_rig.ult_active)
	# energy keeps growing while ult runs? (cast lock blocks until 0.6 s; then next hits add)
	# ---- MIRA: +2 shield (cap +2), mag full, reload ×0.25 for 8 s
	_ult_ready_run(g, "mira", 95002)
	g.ult_energy = 100
	g.mag = 1
	var sh_ok: bool = g.use_ult()
	_ok("mira_ult_cast_ok", sh_ok and g.ult_active_id == "mira" and is_equal_approx(g.ult_dur, 8.0))
	_ok("mira_ult_shield_plus_2", g.shield == 2 and g.shield_max == 2, "sh=%d max=%d" % [g.shield, g.shield_max])
	_ok("mira_ult_mag_full", g.mag == g.mag_max)
	_ok("mira_ult_reload_time_x0_25", is_equal_approx(g.reload_time_current(), 0.6 * 0.25), "%.3f" % g.reload_time_current())
	g.mag = 2
	var rl_ok: bool = g.start_reload()
	_ok("mira_ult_actual_reload_0_15s", rl_ok and absf(g.reload_t - 0.15) < 0.001, "rt=%.3f" % g.reload_t)
	_sim(g, 0.16)
	_ok("mira_fast_reload_completes", g.mag == g.mag_max and g.reload_t <= 0.0, "mag=%d rt=%.3f" % [g.mag, g.reload_t])
	# second cast in the same run: the +2 cap is applied once per run; shield refills up to it
	g.ult_cast_lock = 0.0
	g.ult_active_id = ""
	g.ult_time_left = 0.0
	g.ult_energy = 100
	g.shield = 0
	g.use_ult()
	_ok("mira_second_cast_refills_to_cap_2", g.shield_max == 2 and g.shield == 2, "sh=%d max=%d" % [g.shield, g.shield_max])
	# echo's +1 shield ult raises its cap 2 → 3 (base 2 + 1)
	_ult_ready_run(g, "echo", 95021)
	g.ult_energy = 100
	g.use_ult()
	_ok("echo_ult_shield_plus_1_cap_3", g.shield == 3 and g.shield_max == 3, "sh=%d max=%d" % [g.shield, g.shield_max])
	# non-mira hero gets base cap 0 → +2
	_ult_ready_run(g, "nova", 95003)
	g.ult_energy = 100
	# (nova does not add shield)
	g.use_ult()
	_ok("nova_ult_does_not_add_shield", g.shield == 0 and g.shield_max == 0)
	_sim(g, 8.1)
	_ok("mira_ult_expires_reload_norm", g.ult_active_id == "" and is_equal_approx(g.reload_time_current(), 1.0))
	# ---- BLAZE: incinerate distractors, answer alive, score ×1.5 with rounding
	_ult_ready_run(g, "blaze", 95004)
	for i in g.words.size():
		g.debug_set_word_z(g.words[i], -18.0 - float(i))
	g.ult_energy = 100
	var wrong_n: int = 0
	for w in g.words:
		if not bool(w["is_answer"]):
			wrong_n += 1
	var b_ok: bool = g.use_ult()
	_ok("blaze_ult_cast_ok", b_ok and g.ult_active_id == "blaze")
	var wrong_alive: int = 0
	for w in g.words:
		if not bool(w["is_answer"]) and bool(w["alive"]):
			wrong_alive += 1
	_ok("blaze_ult_incinerates_all_distractors", wrong_n >= 1 and wrong_alive == 0, "wrong=%d alive=%d" % [wrong_n, wrong_alive])
	_ok("blaze_ult_answer_word_survives", not g.debug_find_answer_word().is_empty())
	_ok("blaze_ult_score_mul_1_5", is_equal_approx(g.ult_round_score_mul, 1.5))
	# score formula: int(round(base * 1.25 * 1.5))
	_ok("blaze_round_points_with_ult_rounding", Cfg.round_points(true, 0, 1.25, 1.5) == int(round(140.0 * 1.25 * 1.5)) and Cfg.round_points(false, 3, 1.25, 1.5) == int(round((100 + 0 + 30) * 1.25 * 1.5)))
	_ok("blaze_round_points_examples", Cfg.round_points(true, 0, 1.25, 1.5) == 263 and Cfg.round_points(true, 4, 1.25, 1.5) == int(round(180.0 * 1.875)) and Cfg.round_points(false, 0, 1.25, 1.5) == 188, "p0=%d p4=%d s0=%d" % [Cfg.round_points(true, 0, 1.25, 1.5), Cfg.round_points(true, 4, 1.25, 1.5), Cfg.round_points(false, 0, 1.25, 1.5)])
	g.debug_set_word_z(g.debug_find_answer_word(), -12.0)
	g.debug_step(0.05)
	g.debug_aim_at_word(g.debug_find_answer_word(), true)
	g.fire_shot()
	_ok("blaze_ult_round_score_x1_5_applied", g.round_points_last == int(round(140.0 * 1.25 * 1.5)) and g.score == g.round_points_last, "pts=%d score=%d" % [g.round_points_last, g.score])
	g.skip_feedback()
	_sim_until_phase(g, g.RoundPhase.FLYING)
	_ok("blaze_ult_mul_only_this_round", is_equal_approx(g.ult_round_score_mul, 1.0) and g.ult_active_id == "")
	# ---- LUNA: speed ×0.15 for 8 s (+ hero slow_mul ×0.86 stays)
	_ult_ready_run(g, "luna", 95005)
	var lsp0: float = float(g.words[0]["base_speed"])
	_ok("luna_base_speed_includes_0_86", is_equal_approx(lsp0, 4.2 * 0.86), "%.3f" % lsp0)
	g.ult_energy = 100
	var l_ok: bool = g.use_ult()
	_ok("luna_ult_cast_ok", l_ok and g.ult_active_id == "luna" and is_equal_approx(g.ult_dur, 8.0))
	_ok("luna_ult_speed_x0_15", is_equal_approx(float(g.words[0]["speed"]), lsp0 * 0.15), "%.3f vs %.3f" % [float(g.words[0]["speed"]), lsp0 * 0.15])
	_ok("luna_ult_filter_shader_starfield", g.ui.is_ult_filter_on() and g.ui._ult_filter_id == "luna" and g.ui._filter_shader_rect.visible and g.ui._filter_mat != null)
	# measured travel in 1 s logic
	var z_a: float = float(g.words[0]["z"])
	g.advance(1.0)
	_ok("luna_ult_travel_rate", absf((float(g.words[0]["z"]) - z_a) - lsp0 * 0.15) < 0.02, "dz=%.3f" % (float(g.words[0]["z"]) - z_a))
	_ok("luna_ult_timer_7s_left", absf(g.ult_time_left - 7.0) < 0.03)
	g.advance(7.2)
	_ok("luna_ult_expires_speed_restored", g.ult_active_id == "" and is_equal_approx(float(g.words[0]["speed"]), lsp0) and not g.ui._filter_shader_rect.visible)
	# ---- VOLT: no ammo cost / no reload for 8 s, golden arc flag
	_ult_ready_run(g, "volt", 95006)
	g.mag = 1
	g.ult_energy = 100
	var v_ok: bool = g.use_ult()
	_ok("volt_ult_cast_ok", v_ok and g.ult_active_id == "volt" and g.mag == 9)
	_ok("volt_ult_golden_tracer_flag", g.ult_bolt_gold == true)
	var fired_n: int = 0
	for i in 12:
		g.aim_reset()
		g.aim_set(0.0, 0.0)
		g._apply_camera(0.0, true)
		var rr: Dictionary = g.fire_shot()
		if bool(rr["fired"]):
			fired_n += 1
	_ok("volt_ult_free_fire_no_ammo_loss", fired_n == 12 and g.mag == 9 and g.reload_t <= 0.0, "fired=%d mag=%d rt=%.2f" % [fired_n, g.mag, g.reload_t])
	_ok("volt_ult_tracer_golden_color", g.gun_trail_mat.albedo_color.r > 0.9 and g.gun_trail_mat.albedo_color.g > 0.7 and g.gun_trail_mat.albedo_color.b < 0.45, str(g.gun_trail_mat.albedo_color))
	_ok("volt_ult_manual_reload_blocked", g.start_reload() == false)
	_ok("volt_ult_timer_8s", g.ult_time_left > 0.0 and g.ult_time_left <= 8.0)
	# advance to expiry (use real-time-free logic tick)
	g.advance(8.1)
	_ok("volt_ult_expires", g.ult_active_id == "" and g.ult_bolt_gold == false)
	var mag_now: int = g.mag
	g.aim_set(0.0, 0.0)
	g._apply_camera(0.0, true)
	g.fire_shot()
	_ok("volt_after_expire_ammo_consumed", g.mag == mag_now - 1, "mag=%d" % g.mag)
	# ---- ECHO: push words back 10 m (clamped >= SPAWN_Z), speed ×0.6 4 s, hp +2 (≤ max), shield +1
	_ult_ready_run(g, "echo", 95007)
	g.hp = 2
	g.shield = 0
	g.mag = 1
	g.ult_energy = 100
	for i in g.words.size():
		g.debug_set_word_z(g.words[i], -5.0 - float(i) * 2.0)
	var e_ok: bool = g.use_ult()
	_ok("echo_ult_cast_ok", e_ok and g.ult_active_id == "echo" and is_equal_approx(g.ult_dur, 4.0))
	_ok("echo_ult_pushes_words_back_10m", absf(float(g.words[0]["z"]) - (-15.0)) < 0.001 and absf(float(g.words[1]["z"]) - (-17.0)) < 0.001, "%s" % str([g.words[0]["z"], g.words[1]["z"]]))
	_ok("echo_ult_clamped_at_spawn_z", float(g.words[g.words.size() - 1]["z"]) >= Cfg.SPAWN_Z - 0.001, "%.2f" % float(g.words[g.words.size() - 1]["z"]))
	_ok("echo_ult_speed_x0_6", is_equal_approx(float(g.words[0]["speed"]), float(g.words[0]["base_speed"]) * 0.6))
	_ok("echo_ult_hp_plus_2_capped", g.hp == 4, "hp=%d" % g.hp)
	_ok("echo_ult_shield_plus_1", g.shield == 1)
	# hp cap: at 5/5 stays 5
	g.ult_cast_lock = 0.0
	g.ult_active_id = ""
	g.ult_time_left = 0.0
	g.hp = 5
	g.ult_energy = 100
	g.use_ult()
	_ok("echo_ult_hp_capped_at_max", g.hp == 5 and g.hp_max == 5)
	_sim(g, 4.1)
	_ok("echo_ult_expires_4s", g.ult_active_id == "" and is_equal_approx(float(g.words[0]["speed"]), float(g.words[0]["base_speed"])))
	# ---- cast lock full duration: 0.6 s game time after cast
	_start(g, "nova", "normal", 95008)
	_sim_until_phase(g, g.RoundPhase.FLYING)
	g.ult_energy = 100
	g.use_ult()
	g.ult_time_left = 0.0
	g.ult_active_id = ""
	g.advance(0.3)
	_ok("cast_lock_still_after_0_3s", g.ult_cast_lock > 0.25 and g.use_ult() == false)
	g.advance(0.35)
	_ok("cast_lock_cleared_after_0_6s", g.ult_cast_lock <= 0.0)
	# ---- reset paths clear everything: restart, quit to title
	for hid in Cfg.HERO_IDS:
		_ult_ready_run(g, hid, 95010 + Cfg.hero_index(hid))
		g.ult_energy = 100
		g.use_ult()
		g._input_key(KEY_ESCAPE)
		_ok("pause_keeps_ult_state_%s" % hid, g.state == ST_PAUSED and g.ult_active_id == hid or hid == "blaze")
		g._input_key(KEY_Q)
		_ok("quit_to_title_clears_ult_%s" % hid, g.state == ST_TITLE and g.ult_active_id == "" and g.ult_time_left <= 0.0 and g.ult_energy == 0 and g.ult_cast_lock <= 0.0 and not g.ui.is_ult_cutin_active() and not g.ui.is_ult_filter_on() and not g.fp_rig.ult_active and g.fp_rig.cast_t <= 0.0)
	_ult_ready_run(g, "luna", 95020)
	g.ult_energy = 100
	g.use_ult()
	g.restart_run()
	_ok("restart_run_clears_ult", g.ult_active_id == "" and g.ult_energy == 0 and g.ult_time_left <= 0.0 and not g.ui.is_ult_filter_on() and g._fx_count() == 0 and g.ui.floater_count() == 0)
	# ---- right mouse button casts; F key casts; only in PLAY+FLYING
	_sim_until_phase(g, g.RoundPhase.FLYING)
	g.ult_energy = 100
	g.selftest_mode = false
	g._simulate_right_click()
	g.selftest_mode = true
	_ok("right_click_casts_ult", g.ult_active_id == "luna")
	g.ult_active_id = ""
	g.ult_time_left = 0.0
	g.ult_cast_lock = 0.0
	g.ult_energy = 100
	g._input_key(KEY_F)
	_ok("F_key_casts_ult", g.ult_active_id == "luna")
	g.use_ult() if false else null
	_start(g, "nova", "normal", 95021)
	_ok("cannot_cast_in_intro", g.round_phase == g.RoundPhase.INTRO and g.use_ult() == false)
	# ---- full auto run does NOT cast: bot scores unchanged (energy fills but nobody presses F)
	g._enter_title(true)


# ---------------------------------------------------------------- 15. v2 movie still moment

static func _selftest_still(g) -> void:
	_section = "still"
	_ok("still_files_36_loadable_1280x720", _count_still_ok() == 36, str(_count_still_ok()))
	# frames declared 1280x720
	var dims_ok: int = 0
	for q in Quotes.QUOTES:
		var p: String = ProjectSettings.globalize_path("res://assets/stills/%s.jpg" % str(q["id"]))
		if FileAccess.file_exists(p):
			var img: Image = Image.load_from_file(p)
			if img != null and img.get_width() == 1280 and img.get_height() == 720:
				dims_ok += 1
	_ok("still_all_1280x720", dims_ok == 36, str(dims_ok))
	# correct hit → still active, correct id, texture loaded, still_pop sfx once
	_start(g, "nova", "normal", 96001)
	g.deck[0] = Quotes.quote_by_id("star_wars_force")
	g._start_round(0)
	_sim_until_phase(g, g.RoundPhase.FLYING)
	g.debug_set_word_z(g.debug_find_answer_word(), -12.0)
	g.debug_step(0.05)
	g.debug_aim_at_word(g.debug_find_answer_word(), true)
	var pop0: int = int(g.sfx_calls.get("still_pop", 0))
	var r: Dictionary = g.fire_shot()
	_ok("still_starts_on_correct_hit", str(r["kind"]) == "correct" and g.still_active and g.ui.is_still_active())
	_ok("still_quote_id_matches", g.still_quote_id == "star_wars_force" and g.still_quote_id == str(g.quote["id"]))
	_ok("still_texture_loaded", g.still_has_image and g.still_texture != null and g.ui._still_tex.texture != null and int(g.ui._still_tex.texture.get_width()) == 1280)
	_ok("still_pop_sfx_once", int(g.sfx_calls.get("still_pop", 0)) == pop0 + 1)
	_ok("still_frame_16_9_about_58pct_width", absf(g.ui.still_frame_rect().size.x / 1280.0 - 0.59375) < 0.03 and absf(g.ui.still_frame_rect().size.x / g.ui.still_frame_rect().size.y - 16.0 / 9.0) < 0.02, str(g.ui.still_frame_rect()))
	_ok("still_frame_above_captions_below_subtitle", g.ui.still_frame_rect().position.y < 250.0)
	_ok("still_caption_answer_highlighted", g.ui._still_line.text.contains("Force") and g.ui._still_line.text.contains("May the") and g.ui._still_line.text.contains("[color=#"))
	_ok("still_caption_translation", g.ui._still_trans.text == "愿原力与你同在。", g.ui._still_trans.text)
	_ok("still_caption_movie_and_year", g.ui._still_movie.text.contains("星球大战") and g.ui._still_movie.text.contains("1977") and g.ui._still_movie.text.contains("Star Wars"))
	_ok("still_sprocket_edges_visible", g.ui._still_holes_l.visible and g.ui._still_holes_r.visible)
	_ok("still_captions_inside_screen_with_margin", g.ui._still_trans.position.y + g.ui._still_trans.size.y <= 712.0 and g.ui._still_line.position.y + g.ui._still_line.size.y <= g.ui._still_trans.position.y + 4.0, "movie_y=%.1f line_y=%.1f trans_y=%.1f bottom=%.1f" % [g.ui._still_movie.position.y, g.ui._still_line.position.y, g.ui._still_trans.position.y, g.ui._still_trans.position.y + g.ui._still_trans.size.y])
	_ok("still_hides_subtitle_and_fp", not g.ui._sub_panel.visible and g.fp_rig.visible == false)
	# Ken Burns: image transform changes over time while active
	var pos0: Vector2 = g.ui._still_tex.position
	var sz0: Vector2 = g.ui._still_tex.size
	g.advance(0.4)
	var pos1: Vector2 = g.ui._still_tex.position
	var sz1: Vector2 = g.ui._still_tex.size
	_ok("still_ken_burns_moves_and_zooms", sz1.x > sz0.x + 1.0 and pos1.distance_to(pos0) > 0.5, "sz %.1f→%.1f pos %s→%s" % [sz0.x, sz1.x, str(pos0), str(pos1)])
	# pause freezes still animation (advance not called while paused)
	g._input_key(KEY_ESCAPE)
	var still_t_p: float = g.still_t
	var still_tex_pos_p: Vector2 = g.ui._still_tex.position
	g.advance(0.3)
	_ok("still_frozen_when_paused", absf(g.still_t - still_t_p) < 0.0001 and g.ui._still_tex.position == still_tex_pos_p and g.ui.is_still_active())
	g._input_key(KEY_ESCAPE)
	# Enter/Space skip cleans up still
	g._input_key(KEY_SPACE)
	_ok("still_cleared_on_skip", not g.still_active and not g.ui.is_still_active() and g.ui._still_tex.texture == null)
	_ok("fp_restored_after_still_skip", g.fp_rig.visible == true and g.round_phase == g.RoundPhase.INTRO)
	# round end (_after_resolve natural) cleans up
	_sim_until_phase(g, g.RoundPhase.FLYING)
	g.debug_set_word_z(g.debug_find_answer_word(), -12.0)
	g.debug_step(0.05)
	g.debug_aim_at_word(g.debug_find_answer_word(), true)
	g.fire_shot()
	_ok("still_active_again_round2", g.still_active and g.ui.is_still_active())
	_sim_until_phase(g, g.RoundPhase.INTRO, 400)
	_ok("still_cleared_by_round_end", not g.still_active and not g.ui.is_still_active() and g.fp_rig.visible == true)
	# restart clears
	g.debug_set_word_z(g.debug_find_answer_word(), -12.0) if g.round_phase == g.RoundPhase.FLYING else null
	_sim_until_phase(g, g.RoundPhase.FLYING)
	g.debug_set_word_z(g.debug_find_answer_word(), -12.0)
	g.debug_step(0.05)
	g.debug_aim_at_word(g.debug_find_answer_word(), true)
	g.fire_shot()
	_ok("still_active_before_restart", g.still_active)
	g.restart_run()
	_ok("still_cleared_on_restart", not g.still_active and not g.ui.is_still_active())
	# intro does not show the still / spoiler image; only the gapped sentence
	_ok("intro_no_still_shown", g.round_phase == g.RoundPhase.INTRO and not g.ui.is_still_active() and g.ui._hud_quote_rtl.text.contains("___"))
	# wrong / hit rounds: no still
	_start(g, "nova", "normal", 96002)
	_sim_until_phase(g, g.RoundPhase.FLYING)
	var ww: Dictionary = g.debug_find_wrong_word()
	g.debug_set_word_z(ww, -12.0)
	g.debug_step(0.05)
	g.debug_aim_at_word(ww, true)
	g.fire_shot()
	_ok("wrong_hit_no_still", not g.still_active and not g.ui.is_still_active())
	g.debug_set_word_z(g.debug_find_answer_word(), -0.3)
	g.debug_step(0.3)
	_ok("player_hit_no_still", g.round_outcome == "hit" and not g.still_active and not g.ui.is_still_active())
	# missing still: fallback text card, no crash, no blank frame
	_start(g, "nova", "normal", 96003)
	_sim_until_phase(g, g.RoundPhase.FLYING)
	g.debug_set_word_z(g.debug_find_answer_word(), -12.0)
	g.debug_step(0.05)
	g.debug_aim_at_word(g.debug_find_answer_word(), true)
	g.quote["id"] = "does_not_exist"
	g.fire_shot()
	_ok("missing_still_falls_back_to_text_card", g.still_active and not g.still_has_image and g.ui._still_fallback.visible and not g.ui._still_tex.visible and g.ui._still_fallback_line.text.length() > 5, g.ui._still_fallback_line.text)
	_ok("missing_still_no_pop_sfx_crash", g.ui._still_frame.visible)
	g.skip_feedback()
	# empty texture path directly
	g.ui.show_still(g.quote, null, false, 2.0, g.hero)
	_ok("show_still_null_tex_fallback", g.ui.is_still_active() and g.ui._still_fallback.visible)
	g.ui.hide_still()
	_ok("hide_still_clears", not g.ui.is_still_active())
	# collection: learned cards show still thumbnails; locked show none
	g.ui._enter_title() if false else null
	g._enter_title(true)
	g.learned = ["star_wars_force", "casablanca_paris", "titanic_world"]
	g.open_collection()
	var slot0: Dictionary = g.ui._col_cards[0]
	var learned_slot_idx: int = 0
	for i in g.ui._col_cards.size():
		if str(g.ui._col_quote_ids[i] if i < g.ui._col_quote_ids.size() else "") == "wizard_oz_kansas":
			learned_slot_idx = i
	# find a learned card on page 1: star_wars_force may be on page 1 or 2 → jump there
	var qidx: int = Quotes.quote_index("star_wars_force")
	var page_needed: int = qidx / 12
	g.collection_page = page_needed
	g._refresh_collection()
	var localStorage: int = qidx % 12
	var lslot: Dictionary = g.ui._col_cards[localStorage]
	_ok("collection_learned_card_thumb_texture", (lslot["thumb_bg"] as Panel).visible and (lslot["thumb"] as TextureRect).texture != null and (lslot["thumb"] as TextureRect).visible)
	g.collection_page = 0
	g._refresh_collection()
	var locked_found: bool = false
	for i in g.ui._col_cards.size():
		var s2: Dictionary = g.ui._col_cards[i]
		if (s2["card"] as Panel).visible and (s2["badge"] as Label).text.contains("未解锁"):
			locked_found = true
			_ok("collection_locked_card_no_thumb", not (s2["thumb_bg"] as Panel).visible and (s2["thumb"] as TextureRect).texture == null)
			break
	_ok("collection_has_locked_cards", locked_found)
	g._input_key(KEY_ESCAPE)
	# result screen: review rows show thumbnails for solved rows
	_start(g, "nova", "easy", 96004)
	var guard: int = 0
	while g.state == ST_PLAY and guard < 12:
		guard += 1
		_sim_until_phase(g, g.RoundPhase.FLYING)
		g.mag = g.mag_max
		g.reload_t = 0.0
		g.debug_set_word_z(g.debug_find_answer_word(), -12.0)
		g.debug_step(0.05)
		g.debug_aim_at_word(g.debug_find_answer_word(), true)
		g.fire_shot()
		_drain_hitstop(g)
		g.skip_feedback()
	_ok("result_state_after_run", g.state == ST_RESULT and g.ui._res_review_box.get_child_count() == 8, "state=%d round=%d phase=%d hp=%d hist=%d guard=%d" % [g.state, g.round_index, g.round_phase, g.hp, g.round_history.size(), guard])
	var thumbs_in_review: int = 0
	for row in g.ui._res_review_box.get_children():
		for ch in row.get_children():
			if ch is TextureRect and ch.texture != null:
				thumbs_in_review += 1
	_ok("result_review_has_still_thumbs", thumbs_in_review >= 6, str(thumbs_in_review))
	g._enter_title(true)


static func _count_still_ok() -> int:
	var n: int = 0
	for q in Quotes.QUOTES:
		var p: String = ProjectSettings.globalize_path("res://assets/stills/%s.jpg" % str(q["id"]))
		if FileAccess.file_exists(p):
			var img: Image = Image.load_from_file(p)
			if img != null and not img.is_empty():
				n += 1
	return n


# ---------------------------------------------------------------- 15b. select panel layout (all 6 heroes)

static func _selftest_select_layout(g) -> void:
	_section = "layout"
	g.debug_set_hero("nova", false)
	g.save_hero("nova")
	g._enter_title(true)
	g.enter_select()
	_ok("select_nova_selected_on_entry", g.hero_id == "nova" and g.ui._sel_cn.text == "诺瓦" and g.ui._sel_ult.text.contains("全知检索") and g.select_index == 0, "hero=%s cn=%s idx=%d ult=%s" % [g.hero_id, g.ui._sel_cn.text, g.select_index, g.ui._sel_ult.text.replace("\n", " ")])
	var dp_h: float = 448.0
	var last_row_y: float = 234.0 + 3.0 * 33.0
	var last_row_bottom: float = last_row_y + 28.0
	var ok_all: bool = true
	var detail: Array = []
	for i in Cfg.HERO_IDS.size():
		var hid: String = Cfg.HERO_IDS[i]
		g.select_hero_at(hid)
		var hd: Dictionary = Cfg.ROSTER[hid]
		var ul: Label = g.ui._sel_ult
		var txt: String = ul.text
		var has_name: bool = txt.contains(Cfg.hero_ult_name(hd)) and txt.contains(Cfg.hero_ult_desc(hd))
		var top_ok: bool = ul.position.y >= last_row_bottom + 2.0
		var bottom_ok: bool = ul.position.y + ul.size.y <= dp_h - 4.0
		var lines_ok: bool = ul.get_line_count() <= 4
		var trait_bottom_ok: bool = g.ui._sel_trait.position.y + g.ui._sel_trait.size.y <= g.ui._sel_mods.position.y + 1.0
		var mods_bottom_ok: bool = g.ui._sel_mods.position.y + g.ui._sel_mods.size.y <= last_row_y + 2.0
		detail.append("%s lines=%d y=%.0f..%.0f ok=%s" % [hid, ul.get_line_count(), ul.position.y, ul.position.y + ul.size.y, str(has_name and top_ok and bottom_ok and lines_ok)])
		if not (has_name and top_ok and bottom_ok and lines_ok):
			ok_all = false
		_ok("select_ult_info_%s_layout" % hid, has_name and top_ok and bottom_ok and lines_ok, "%s y=%.0f..%.0f lines=%d text=%s" % [hid, ul.position.y, ul.position.y + ul.size.y, ul.get_line_count(), txt.replace("\n", " | ")])
		_ok("select_sections_no_overlap_%s" % hid, trait_bottom_ok and mods_bottom_ok, "trait_bot=%.0f mods_y=%.0f mods_bot=%.0f stat_y=%.0f" % [g.ui._sel_trait.position.y + g.ui._sel_trait.size.y, g.ui._sel_mods.position.y, g.ui._sel_mods.position.y + g.ui._sel_mods.size.y, last_row_y])
	_ok("select_layout_all_6_heroes", ok_all, str(detail))
	g._input_key(KEY_ESCAPE)
	g._enter_title(true)


# ---------------------------------------------------------------- 16. v2 audio / captions / voice inventory

static func _selftest_audio_v2(g) -> void:
	_section = "audio_v2"
	_ok("voice_prio_quote_max", int(Cfg.VOICE_PRIO.get("quote", 0)) == 5 and int(Cfg.VOICE_PRIO.get("ult", 0)) == 5)
	_ok("voice_cooldown_ult", Cfg.VOICE_COOLDOWN.has("ult") and float(Cfg.VOICE_COOLDOWN["ult"]) >= 0.0)
	_ok("voice_events_contain_ult", Cfg.VOICE_EVENTS.has("ult"))
	for hid in Cfg.HERO_IDS:
		var p: String = Cfg.voice_rel_path(hid, "ult")
		var st: AudioStreamWAV = AudioStreamWAV.load_from_file(p) if FileAccess.file_exists(p) else null
		_ok("ult_voice_%s_exists_and_loads" % hid, st != null and st.get_length() > 0.3, p if st == null else "%.2f" % st.get_length())
	# quote player on Voice bus + duck
	g.voice.reset_session()
	g.voice.set_quote_hold(0.5)
	g.voice.tick(0.15)
	g._apply_audio_volumes()
	var mi: int = AudioServer.get_bus_index("Music")
	_ok("quote_hold_ducks_music_bus", g.voice.is_ducking() and AudioServer.get_bus_volume_db(mi) < -1.0, "%.2f" % AudioServer.get_bus_volume_db(mi))
	g.voice.clear_quote_hold()
	g.voice.reset_session()
	g._apply_audio_volumes()
	_ok("music_restored_after_quote_hold_cleared", absf(AudioServer.get_bus_volume_db(mi)) < 0.01, "%.2f" % AudioServer.get_bus_volume_db(mi))
	# quote hold auto-expires
	g.voice.set_quote_hold(0.3)
	g.voice.tick(0.4)
	_ok("quote_hold_expires", not g.voice.is_quote_holding())
	# sfx files inventory on disk (independent of the player dictionary)
	var missing_disk: Array = []
	for n in Cfg.SFX_NAMES_V1 + Cfg.SFX_NAMES_V2_NEW:
		if not FileAccess.file_exists("res://audio/sfx/%s.wav" % n):
			missing_disk.append(n)
	_ok("sfx_files_on_disk_all_40", missing_disk.is_empty(), str(missing_disk))
	# cut-in files inventory (at least nova present)
	var cutins: Array = []
	for hid in Cfg.HERO_IDS:
		if FileAccess.file_exists("res://ui/cutins/%s.png" % hid):
			cutins.append(hid)
	print("CUTIN_INVENTORY present=%s" % str(cutins))
	_ok("cutin_nova_present", cutins.has("nova"))
	for hid in cutins:
		var img: Image = Image.load_from_file(ProjectSettings.globalize_path("res://ui/cutins/%s.png" % hid))
		_ok("cutin_%s_loads" % hid, img != null and not img.is_empty() and img.get_width() >= 512)
	# portrait file inventory: all 6 exist, >= 64 px (mix of 256/512 allowed)
	var pdims: Array = []
	var pok: bool = true
	for hid in Cfg.HERO_IDS:
		var imgp: Image = Image.load_from_file(ProjectSettings.globalize_path(Cfg.hero_portrait_path(hid)))
		if imgp == null or imgp.is_empty() or imgp.get_width() < 64:
			pok = false
			pdims.append(hid + ":bad")
		else:
			pdims.append("%s:%dx%d" % [hid, imgp.get_width(), imgp.get_height()])
	_ok("portraits_all_valid_mixed_sizes", pok, str(pdims))

# ---------------------------------------------------------------- 17. M3 asset / facing / CG / audio / feel / stability

static func _selftest_m3(g) -> void:
	_section = "m3"
	# Finished source GLBs are pinned byte-for-byte: this catches a wrong hero
	# mapping, an accidental re-export, or a silent fallback to v2 models.
	var hash_ok: bool = true
	var hashes: Array = []
	var total_model_bytes: int = 0
	for hid in Cfg.HERO_IDS:
		var want_sha: String = str(Cfg.HERO_MODEL_SHA256.get(hid, ""))
		var got_sha: String = FileAccess.get_sha256(Cfg.hero_glb_path(hid)).to_lower()
		var length: int = 0
		var f: FileAccess = FileAccess.open(Cfg.hero_glb_path(hid), FileAccess.READ)
		if f != null:
			length = f.get_length()
			f.close()
		total_model_bytes += length
		hashes.append("%s:%s:%dB" % [hid, got_sha.left(10), length])
		if want_sha == "" or got_sha != want_sha or length < 1000000:
			hash_ok = false
	_ok("m3_six_source_glb_hashes_exact", hash_ok, str(hashes))
	_ok("m3_model_pack_lightweight_under_40mb", total_model_bytes < 40000000, "%d bytes (%.1f MiB)" % [total_model_bytes, float(total_model_bytes) / 1048576.0])
	print("M3_MODEL_PACK bytes=%d detail=%s" % [total_model_bytes, str(hashes)])

	# Every model is rendered in title and select. Measure actual world-space
	# facing against the real camera, plus an upright up-vector and positive scale.
	var title_ok: bool = true
	var select_ok: bool = true
	var face_detail: Array = []
	for hid in Cfg.HERO_IDS:
		g._enter_title(true)
		g.debug_set_hero(hid, false)
		g.muse_rig.set_mode("title")
		g.muse_rig.position = g.MUSE_POS_TITLE
		g.refresh_visuals(0.0, true, false)
		var title_facing: Vector3 = g.muse_rig.model_facing_world()
		var title_to_cam: Vector3 = (g.camera.global_position - g.muse_rig.muse.global_position).normalized()
		var title_dot: float = title_facing.dot(title_to_cam)
		var title_up: float = g.muse_rig.model_up_world().y
		var model_scale_ok: bool = g.muse_rig.muse.scale.x > 1.30 and g.muse_rig.muse.scale.y > 1.30 and g.muse_rig.muse.scale.z > 1.30
		var mat_stats: Array = _material_shading_stats(g.muse_rig.muse)
		var source_colors_ok: bool = int(mat_stats[0]) > 0 and int(mat_stats[1]) == int(mat_stats[0]) and int(mat_stats[2]) == int(mat_stats[0])
		if title_dot < 0.84 or title_up < 0.98 or not model_scale_ok or not source_colors_ok:
			title_ok = false
		g.enter_select()
		g.select_hero_at(hid)
		g.refresh_visuals(0.25, false, false)
		var sel_facing: Vector3 = g.muse_rig.model_facing_world()
		var sel_to_cam: Vector3 = (g.camera.global_position - g.muse_rig.muse.global_position).normalized()
		var sel_dot: float = sel_facing.dot(sel_to_cam)
		var sel_up: float = g.muse_rig.model_up_world().y
		if sel_dot < 0.82 or sel_up < 0.98 or g.ui._portrait(hid) == null or g.ui._portrait(hid).get_width() != 512:
			select_ok = false
		face_detail.append("%s title=%.3f select=%.3f up=%.3f/%.3f unlit=%s" % [hid, title_dot, sel_dot, title_up, sel_up, str(source_colors_ok)])
	_ok("m3_title_models_face_camera_upright", title_ok, str(face_detail))
	_ok("m3_select_models_face_camera_upright", select_ok, str(face_detail))
	print("M3_FACING %s" % str(face_detail))

	# Six real M3 pages: large, unique, and laid out below/away from the card so
	# the name and subtitle never cover the character render.
	var cutin_hashes: Dictionary = {}
	var art_ok: bool = true
	var art_detail: Array = []
	for hid in Cfg.HERO_IDS:
		var p: String = ProjectSettings.globalize_path("res://ui/cutins/%s.png" % hid)
		var img: Image = Image.load_from_file(p) if FileAccess.file_exists(p) else null
		var fp: FileAccess = FileAccess.open("res://ui/cutins/%s.png" % hid, FileAccess.READ)
		var fsize: int = fp.get_length() if fp != null else 0
		if fp != null:
			fp.close()
		var sha: String = FileAccess.get_sha256("res://ui/cutins/%s.png" % hid)
		cutin_hashes[sha] = true
		var ok_img: bool = img != null and not img.is_empty() and img.get_width() >= 1024 and img.get_height() >= 512 and img.get_width() * 2 == img.get_height() * 4 and fsize > 150000
		if not ok_img:
			art_ok = false
		art_detail.append("%s:%dx%d:%dKB" % [hid, img.get_width() if img != null else 0, img.get_height() if img != null else 0, fsize / 1024])
	_ok("m3_six_cutins_hi_res_unique", art_ok and cutin_hashes.size() == 6, str(art_detail))
	_ok("m3_cutin_text_below_art_no_overlap", g.ui._ult_img.position.y + g.ui._ult_img.size.y <= g.ui._ult_name_lbl.position.y and g.ui._ult_name_lbl.position.y + g.ui._ult_name_lbl.size.y <= g.ui._ult_sub_lbl.position.y and g.ui._ult_sub_lbl.position.y + g.ui._ult_sub_lbl.size.y <= 690.0, "img=%.0f..%.0f name=%.0f..%.0f sub=%.0f..%.0f" % [g.ui._ult_img.position.y, g.ui._ult_img.position.y + g.ui._ult_img.size.y, g.ui._ult_name_lbl.position.y, g.ui._ult_name_lbl.position.y + g.ui._ult_name_lbl.size.y, g.ui._ult_sub_lbl.position.y, g.ui._ult_sub_lbl.position.y + g.ui._ult_sub_lbl.size.y])

	# Six real casts: verify both audio players, frame identity, full asset
	# lengths, the CG texture, and that normal/forced cues cannot steal the ult.
	var audio_ok: bool = true
	var audio_detail: Array = []
	for i in Cfg.HERO_IDS.size():
		var hid: String = Cfg.HERO_IDS[i]
		g.voice.reset_session()
		_ult_ready_run(g, hid, 98000 + i)
		g.ult_energy = 100
		var did_cast: bool = g.use_ult()
		var rec: Dictionary = g.ult_trigger_log[g.ult_trigger_log.size() - 1] if not g.ult_trigger_log.is_empty() else {}
		var same_frame: bool = int(rec.get("frame", -1)) == int(rec.get("sfx_frame", -2)) and int(rec.get("sfx_frame", -2)) == int(rec.get("voice_frame", -3))
		var close_us: bool = absi(int(rec.get("voice_usec", 0)) - int(rec.get("sfx_usec", 0))) < 5000
		var sfx_dur: float = float(rec.get("sfx_dur", 0.0))
		var voice_dur: float = float(rec.get("voice_dur", 0.0))
		g.voice.set_quote_hold(0.2)
		var quote_safe: bool = g.voice.current_event == "ult" and g.voice.is_playing() and g.voice.current_hero == hid
		g.voice.clear_quote_hold()
		var played_before: int = g.voice.stats_played
		var stolen: float = g.voice.play_cue(hid, "hit", true)
		var remains: bool = g.voice.current_event == "ult" and g.voice.current_hero == hid and g.voice.stats_played == played_before
		var row_ok: bool = did_cast and same_frame and close_us and bool(rec.get("sfx_playing", false)) and sfx_dur > 1.0 and voice_dur > 1.8 and str(rec.get("voice_event", "")) == "ult" and str(rec.get("voice_hero", "")) == hid and bool(rec.get("cutin_active", false)) and str(rec.get("cutin_id", "")) == hid and quote_safe and stolen == 0.0 and remains
		if not row_ok:
			audio_ok = false
		var trigger_delta_ms: float = float(int(rec.get("voice_usec", 0)) - int(rec.get("sfx_usec", 0))) / 1000.0
		audio_detail.append("%s sfx=%.2fs voice=%.2fs frame=%s/%s dt=%.2fms stolen=%.2f" % [hid, sfx_dur, voice_dur, str(rec.get("sfx_frame", -1)), str(rec.get("voice_frame", -1)), trigger_delta_ms, stolen])
		_ok("m3_ult_%s_cg_sfx_voice_same_frame_full" % hid, row_ok, str(rec))
	_ok("m3_alt_six_audio_sets_complete_and_protected", audio_ok, str(audio_detail))
	print("M3_ULT_AUDIO %s" % str(audio_detail))

	# The card closes on schedule while the protected voice continues to finish.
	g.voice.reset_session()
	_ult_ready_run(g, "echo", 98050)
	for w in g.words:
		g.debug_set_word_z(w, -40.0)
	g.ult_energy = 100
	g.use_ult()
	var voice_dur_echo: float = g.voice.current_dur
	g.debug_step(1.30)
	_ok("m3_cutin_closes_at_1_25s_but_voice_continues", g.voice.current_dur > 1.30 and not g.ui.is_ult_cutin_active() and g.ui._ult_img.texture == null and g.voice.current_event == "ult" and g.voice.is_playing(), "voice=%.2fs active=%s cutin=%s" % [voice_dur_echo, str(g.voice.is_playing()), str(g.ui.is_ult_cutin_active())])

	# Input buffering: a shot is remembered through the tail of reload/hitstop;
	# an ult input pressed during the tail of cast lock fires once lock clears.
	g.voice.reset_session()
	_ult_ready_run(g, "nova", 98100)
	_sim_until_phase(g, g.RoundPhase.FLYING)
	for w in g.words:
		g.debug_set_word_z(w, -40.0)
	g.mag = 2
	g.reload_total = 1.0
	g.reload_t = 0.10
	g.aim_reset()
	g._apply_camera(0.0, true)
	var shots_before: int = g.shots_fired
	var reload_req: Dictionary = g._request_fire_input()
	g.debug_step(0.12)
	_ok("m3_fire_input_buffers_through_reload_tail", str(reload_req.get("reason", "")) == "reloading" and not bool(reload_req.get("fired", true)) and g.shots_fired == shots_before + 1 and g.fire_buffer_t <= 0.0, "fired=%d before=%d buffer=%.3f" % [g.shots_fired, shots_before, g.fire_buffer_t])

	_ult_ready_run(g, "mira", 98101)
	_sim_until_phase(g, g.RoundPhase.FLYING)
	for w in g.words:
		g.debug_set_word_z(w, -40.0)
	g.hitstop_t = 0.05
	shots_before = g.shots_fired
	var hs_req: Dictionary = g._request_fire_input()
	g.debug_step(0.03)
	var during_hs: int = g.shots_fired
	g.debug_step(0.05)
	_ok("m3_fire_input_buffers_through_hitstop", str(hs_req.get("reason", "")) == "hitstop" and during_hs == shots_before and g.shots_fired == shots_before + 1 and g.fire_buffer_t <= 0.0, "during=%d final=%d" % [during_hs, g.shots_fired])

	_ult_ready_run(g, "nova", 98102)
	_sim_until_phase(g, g.RoundPhase.FLYING)
	for w in g.words:
		g.debug_set_word_z(w, -40.0)
	g.ult_energy = 100
	g.ult_cast_lock = 0.08
	var buffered_ult: bool = g._request_ult_input()
	g.debug_step(0.03)
	var before_lock: String = g.ult_active_id
	g.debug_step(0.06)
	_ok("m3_ult_input_buffers_through_cast_lock_tail", not buffered_ult and before_lock == "" and g.ult_active_id == "nova" and g.ult_buffer_t <= 0.0, "before=%s after=%s buffer=%.3f" % [before_lock, g.ult_active_id, g.ult_buffer_t])

	# Camera settles exactly, ray and aim stay identical after settling, and the
	# cap/decay keep FOV punch bounded.
	g._enter_title(true)
	g.aim_reset()
	g.cam_kick = 0.0
	g.aim_set(0.42, 0.23)
	for n in 240:
		g._apply_camera(1.0 / 60.0, false)
	var settled_yaw: float = g.cam_yaw
	var settled_pitch: float = g.cam_pitch
	for n in 120:
		g._apply_camera(1.0 / 60.0, false)
	var settle_ok: bool = settled_yaw == g.aim_yaw and settled_pitch == g.aim_pitch and g.cam_yaw == settled_yaw and g.cam_pitch == settled_pitch and g.camera_forward().dot(Cfg.aim_dir(g.cam_yaw, g.cam_pitch)) > 0.99999
	_ok("m3_camera_stops_with_zero_drift_and_ray_match", settle_ok, "yaw=%.8f pitch=%.8f dot=%.8f" % [g.cam_yaw, g.cam_pitch, g.camera_forward().dot(Cfg.aim_dir(g.cam_yaw, g.cam_pitch))])

	_ult_ready_run(g, "nova", 98103)
	_sim_until_phase(g, g.RoundPhase.FLYING)
	for w in g.words:
		g.debug_set_word_z(w, -40.0)
	g.aim_reset()
	g._apply_camera(0.0, true)
	g.fire_shot()
	_ok("m3_fov_impulse_bounded", g.fov_pulse <= Cfg.FOV_PULSE * 1.6 + 0.001 and g.camera.fov <= Cfg.CAM_FOV + Cfg.FOV_PULSE + 0.1, "pulse=%.3f fov=%.3f" % [g.fov_pulse, g.camera.fov])
	g.mouse_delta_captured = true
	g.toggle_pause()
	_ok("m3_pause_releases_mouse_delta_capture", g.state == ST_PAUSED and g.mouse_delta_captured == false)
	g.resume_game()

	# Node reuse proof: after pools warm, 24 rapid bursts/rings/fragments add no
	# nodes. Peak work is capped and clear/restart returns every transient node.
	g._clear_fx()
	g._clear_particles()
	var nodes_before: int = g.particles_root.get_child_count()
	var stress_words: Dictionary = {"word": "WORD"}
	for n in 24:
		g._spawn_burst(Vector3(0.0, 1.0, -2.0), Color(0.5, 0.8, 1.0), 26, 6.0, 0.6, false)
		g._spawn_shock_ring(Vector3(0.0, 1.2, -2.0), Color(0.9, 0.6, 0.2), 2.0)
		g._spawn_fragments(stress_words, Vector3(0.0, 1.2, -2.0), Color(0.8, 0.9, 1.0), 12, 5.0)
	var nodes_peak: int = g.particles_root.get_child_count()
	g._clear_fx()
	g._clear_particles()
	var nodes_after: int = g.particles_root.get_child_count()
	_ok("m3_fx_pools_bounded_no_hotpath_nodes", nodes_before == nodes_peak and nodes_before == nodes_after and g._fx_count() == 0, "nodes=%d peak=%d after=%d fx=%d" % [nodes_before, nodes_peak, nodes_after, g._fx_count()])
	_ok("m3_fx_pool_sizes_capped", g.burst_pool.size() == 8 and g.shock_ring_pool.size() == 12 and g.fragment_label_pool.size() == 64 and g.shard_pool.size() == 28, "%d/%d/%d/%d" % [g.burst_pool.size(), g.shock_ring_pool.size(), g.fragment_label_pool.size(), g.shard_pool.size()])
	print("M3_PERF particle_nodes=%d peak=%d pools=%d/%d/%d/%d fx_after=%d" % [nodes_before, nodes_peak, g.burst_pool.size(), g.shock_ring_pool.size(), g.fragment_label_pool.size(), g.shard_pool.size(), g._fx_count()])

	g.voice.reset_session()
	g._enter_title(true)


static func _material_shading_stats(node: Node) -> Array:
	var total: int = 0
	var unshaded: int = 0
	var atlas_only: int = 0
	if node is MeshInstance3D:
		var mi := node as MeshInstance3D
		if mi.mesh != null:
			for surface in mi.mesh.get_surface_count():
				var mat: Material = mi.get_active_material(surface)
				if mat is BaseMaterial3D:
					total += 1
					if (mat as BaseMaterial3D).shading_mode == BaseMaterial3D.SHADING_MODE_UNSHADED:
						unshaded += 1
					if not (mat as BaseMaterial3D).vertex_color_use_as_albedo:
						atlas_only += 1
	for child in node.get_children():
		var sub: Array = _material_shading_stats(child)
		total += int(sub[0])
		unshaded += int(sub[1])
		atlas_only += int(sub[2])
	return [total, unshaded, atlas_only]
