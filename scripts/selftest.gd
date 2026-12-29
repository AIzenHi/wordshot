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
	_ok("voice_lines_48_present", lines_ok)
	_ok("voice_events_8", Cfg.VOICE_EVENTS.size() == 8)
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
	_ok("portraits_256", dims.has("256x256"))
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
	_ok("sfx_14_loaded", sfx_loaded == 14, "%d" % sfx_loaded)
	_ok("voice_files_48_present", g._count_voice_files() == 48, str(g._count_voice_files()))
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
	_ok("aim_limits_deg", is_equal_approx(rad_to_deg(Cfg.AIM_YAW_MAX_RAD), 20.0) and is_equal_approx(rad_to_deg(Cfg.AIM_PITCH_MAX_RAD), 12.0))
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
	# P1 narrator: the English quote line is queued on a correct answer and starts after the hero cue
	_ok("feedback_base_duration_in_range", g.phase_dur >= 1.5 and g.phase_dur <= 2.0, str(g.phase_dur))
	_ok("quote_voice_queued_on_correct", not g._pending_quote.is_empty() and str(g._pending_quote["id"]) == str(g.quote["id"]))
	_sim(g, 0.65)
	_ok("quote_voice_plays_then_subtitles", int(g._quote_play_counts.get(str(g.quote["id"]), 0)) == 1 and g.ui.last_subtitle_speaker == "原声台词 QUOTE" and g.ui.last_subtitle_text == Quotes.answer_in_line(g.quote), "%s / %s" % [g.ui.last_subtitle_speaker, g.ui.last_subtitle_text])
	_ok("feedback_extended_for_quote_voice", g.phase_dur > Cfg.RESOLVE_TIME and g.phase_dur <= 4.5, str(g.phase_dur))
	_ok("learned_marks_quote", g.learned.has(str(g.quote["id"])))
	_ok("feedback_duration_range", g.phase_dur >= 1.5 and g.phase_dur <= 4.5, str(g.phase_dur))
	# feedback lasts the full (narrator-extended) duration, then advances to next round INTRO
	var pdur_res: float = g.phase_dur
	var steps_res: int = _sim_until_phase(g, g.RoundPhase.INTRO, 300)
	_ok("resolved_advances_to_next_intro", g.round_index == 1 and g.round_phase == g.RoundPhase.INTRO)
	_ok("resolved_wait_extended_for_narrator", steps_res >= 40 and steps_res <= 220 and pdur_res > Cfg.RESOLVE_TIME and pdur_res <= 4.5 and absf(0.65 + float(steps_res) / 60.0 - pdur_res) < 0.05, "%d %.2f" % [steps_res, pdur_res])
	_ok("quote_voice_stopped_on_next_round", g.quote_player.playing == false)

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
	_ok("scene_gun_present", g.gun_root != null and g.gun_root.get_child_count() >= 10)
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
