extends RefCounted
# WORD SHOT voice director: single cue channel + priority + cooldown + BGM duck + subtitle hooks.
#  * 6 heroes x 8 events = 48 WAVs at res://audio/voice/<hero>/<event>.wav (48 kHz stereo 16-bit).
#  * One AudioStreamPlayer on the `Voice` bus: a higher-priority cue preempts the current one;
#    same-or-lower priority is blocked while `hold` (cue duration) is still open.
#  * Cooldown per event blocks identical spam.
#  * While a cue plays, the Music bus is ducked by VOICE_DUCK_DB with 0.10 s in / 0.25 s out
#    (driven in tick(dt)).
#  * Lazily loaded + cached; a missing file simply returns 0.0 (silent, no error).

const Cfg = preload("res://scripts/game_config.gd")

var player: AudioStreamPlayer = null
var voice_enabled: bool = true
var cache: Dictionary = {}
var current_hero: String = ""
var current_event: String = ""
var current_prio: int = 99
var current_dur: float = 0.0
var hold_left: float = 0.0
var cooldown: Dictionary = {}
var history: Array = []            # last cues: [{hero, event, prio, t, dur, line}] (selftest / debugging)
var duck_db: float = 0.0           # current duck offset applied to the Music bus (<= 0)
var _duck_active: bool = false
var _duck_hold: float = 0.0
var _duck_release_t: float = 0.0
var stats_played: int = 0
var stats_blocked_prio: int = 0
var stats_blocked_cooldown: int = 0
var stats_missing: int = 0
var stats_duck_events: int = 0
var stats_blocked_quote: int = 0
var quote_hold_left: float = 0.0   # >0 while the English quote line has the mic (blocks every cue)
var _clock: float = 0.0
var _last_sub: Dictionary = {}
var on_cue_started: Callable = Callable()


func setup(parent: Node) -> void:
	if player != null and is_instance_valid(player):
		player.queue_free()
	player = AudioStreamPlayer.new()
	player.name = "VoiceCue"
	player.bus = "Voice"
	parent.add_child(player)
	reset_session()


func reset_session() -> void:
	cooldown.clear()
	history.clear()
	hold_left = 0.0
	current_hero = ""
	current_event = ""
	current_prio = 99
	current_dur = 0.0
	quote_hold_left = 0.0
	duck_db = 0.0
	_duck_active = false
	_duck_hold = 0.0
	_duck_release_t = 0.0
	if player != null and is_instance_valid(player):
		player.stop()
		player.stream_paused = false


func set_voice_enabled(on: bool) -> void:
	voice_enabled = on
	if not on:
		stop()


func stop() -> void:
	if player != null and is_instance_valid(player):
		player.stop()
	hold_left = 0.0
	current_hero = ""
	current_event = ""
	current_prio = 99
	current_dur = 0.0


func pause() -> void:
	if player != null and is_instance_valid(player) and player.playing:
		player.stream_paused = true


func unpause() -> void:
	if player != null and is_instance_valid(player) and player.stream_paused:
		player.stream_paused = false


func load_stream(hero_id: String, event: String) -> AudioStream:
	var key: String = "%s/%s" % [hero_id, event]
	if cache.has(key):
		return cache[key]
	var st: AudioStreamWAV = null
	var path: String = Cfg.voice_rel_path(hero_id, event)
	if FileAccess.file_exists(path):
		st = AudioStreamWAV.load_from_file(path)
		if st == null:
			push_error("WordShot: failed to load voice %s" % path)
	cache[key] = st
	return st


func is_playing() -> bool:
	return player != null and is_instance_valid(player) and player.playing


func set_quote_hold(dur: float) -> void:
	# The English quote line owns the ordinary cue channel for `dur` seconds.
	# An ultimate line is protected: it finishes at full length, while the
	# quote still gets its own player, hold and music duck.
	quote_hold_left = maxf(quote_hold_left, dur)
	if not (current_event == "ult" and is_playing()):
		stop()
	_start_duck(dur)


func is_quote_holding() -> bool:
	return quote_hold_left > 0.0


func clear_quote_hold() -> void:
	quote_hold_left = 0.0


func is_blocked_by_priority(prio: int) -> bool:
	return hold_left > 0.0 and prio <= current_prio and is_playing()


func play_cue(hero_id: String, event: String, force: bool = false) -> float:
	# Returns cue duration (seconds) when the cue started, 0.0 when blocked/missing/disabled.
	if not voice_enabled:
		return 0.0
	if quote_hold_left > 0.0:
		stats_blocked_quote += 1
		return 0.0
	# Cast voicelines are a completed audio contract. Even a forced finish
	# cue is dropped while the short ultimate line is still audible.
	if current_event == "ult" and is_playing() and event != "ult":
		stats_blocked_prio += 1
		return 0.0
	var line: String = Cfg.voice_line(hero_id, event)
	if line == "":
		stats_missing += 1
		return 0.0
	var prio: int = Cfg.voice_prio(event)
	var cd: float = Cfg.voice_cooldown(event)
	var last_t: float = float(cooldown.get(event, -999.0))
	if not force and _clock - last_t < cd:
		stats_blocked_cooldown += 1
		return 0.0
	if not force and is_blocked_by_priority(prio):
		stats_blocked_prio += 1
		return 0.0
	var st: AudioStream = load_stream(hero_id, event)
	if st == null:
		stats_missing += 1
		return 0.0
	var dur: float = st.get_length()
	if dur <= 0.0:
		dur = 1.2
	player.stop()
	player.stream = st
	player.volume_db = 0.0
	player.stream_paused = false
	player.play()
	current_hero = hero_id
	current_event = event
	current_prio = prio
	current_dur = dur
	hold_left = dur
	cooldown[event] = _clock
	stats_played += 1
	history.append({
		"hero": hero_id, "event": event, "prio": prio, "t": _clock, "dur": dur,
		"line": line, "frame": Engine.get_process_frames(), "usec": Time.get_ticks_usec(),
	})
	if history.size() > 64:
		history.pop_front()
	_start_duck(dur)
	_last_sub = {"hero": hero_id, "event": event, "line": line, "dur": dur, "t": _clock}
	if on_cue_started.is_valid():
		on_cue_started.call(hero_id, event)
	return dur


func _start_duck(hold: float) -> void:
	_duck_active = true
	_duck_hold = max(hold, 0.05)
	_duck_release_t = 0.0
	stats_duck_events += 1


func _step_duck(dt: float) -> void:
	if not _duck_active:
		duck_db = 0.0
		return
	if _duck_release_t <= 0.0 and duck_db > Cfg.VOICE_DUCK_DB + 0.01:
		duck_db = move_toward(duck_db, Cfg.VOICE_DUCK_DB, (absf(Cfg.VOICE_DUCK_DB) / maxf(Cfg.VOICE_DUCK_IN, 0.001)) * dt)
		_duck_hold = maxf(0.0, _duck_hold - dt)
		if _duck_hold <= 0.0:
			_duck_release_t = Cfg.VOICE_DUCK_OUT
		return
	if _duck_hold > 0.0:
		duck_db = Cfg.VOICE_DUCK_DB
		_duck_hold = maxf(0.0, _duck_hold - dt)
		if _duck_hold <= 0.0:
			_duck_release_t = Cfg.VOICE_DUCK_OUT
		return
	if _duck_release_t > 0.0:
		_duck_release_t = maxf(0.0, _duck_release_t - dt)
		duck_db = move_toward(duck_db, 0.0, (absf(Cfg.VOICE_DUCK_DB) / maxf(Cfg.VOICE_DUCK_OUT, 0.001)) * dt)
		if duck_db >= -0.01:
			duck_db = 0.0
			_duck_active = false
	else:
		duck_db = move_toward(duck_db, 0.0, (absf(Cfg.VOICE_DUCK_DB) / maxf(Cfg.VOICE_DUCK_OUT, 0.001)) * dt)
		if duck_db >= -0.01:
			duck_db = 0.0
			_duck_active = false


func tick(dt: float) -> void:
	_clock += dt
	if hold_left > 0.0:
		hold_left = maxf(0.0, hold_left - dt)
	if quote_hold_left > 0.0:
		quote_hold_left = maxf(0.0, quote_hold_left - dt)
	_step_duck(dt)


func last_subtitle() -> Dictionary:
	return _last_sub


func is_ducking() -> bool:
	return _duck_active
