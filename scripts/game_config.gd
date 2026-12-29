extends RefCounted
# WORD SHOT (台词射击) — gameplay constants, roster, difficulty table and scoring helpers.
# Shared by main.gd, ui.gd, player_rig.gd, selftest.gd and shots.gd.

const GAME_TITLE_CN := "台词射击"
const GAME_TITLE_EN := "WORD SHOT"
const GAME_TAGLINE := "霓虹靶场 · 英语电影台词填空射击"

# ---- rules
const TOTAL_ROUNDS := 8
const INTRO_TIME := 1.0
const RESOLVE_TIME := 1.8            # feedback display (Enter / click skips)
const RESOLVE_TIME_MIN := 1.5
const RESOLVE_TIME_MAX := 2.0
const SPAWN_Z := -30.0               # words spawn at the word gate
const DANGER_Z := 0.0                # plane where a word hits the player
const BIN_Z := 1.6                   # words are removed past this
const HIT_HALF_H := 0.42             # word panel half-height (m)
const HIT_HALF_W_BASE := 0.35        # half-width = base + per-char * len(word)
const HIT_HALF_W_PER_CHAR := 0.11
const SPAWN_X_MIN := -4.5
const SPAWN_X_MAX := 4.5
const SPAWN_Y_MIN := 0.30
const SPAWN_Y_MAX := 2.80
const WORLD_FONT_PX := 132           # Label3D font size on the word panels (scaled per word below)
const WORD_PANEL_H := 0.84           # physical height of a word panel in metres (2 * HIT_HALF_H)

# ---- camera & aim
const CAM_POS := Vector3(0.0, 1.62, 0.0)
const CAM_FOV := 62.0
const AIM_YAW_MAX_DEG := 20.0        # horizontal aim limit (±20°)
const AIM_PITCH_MAX_DEG := 12.0      # vertical aim limit (±12°)
const AIM_YAW_MAX_RAD := 0.34906585
const AIM_PITCH_MAX_RAD := 0.20943951
const AIM_SMOOTH := 14.0             # view follows the virtual aim with smoothing
const MOUSE_SENS := 0.0026
const MOUSE_LOCK := true

# ---- scoring (before hero.score_mul, then int())
const SCORE_CORRECT := 100
const SCORE_PERFECT := 40
const SCORE_COMBO_STEP := 10         # +10 × combo (combo = successes before this hit)
const SCORE_WRONG := -25
const SCORE_HIT := -100
const GRADE_S_MIN := 1200            # multiplied by hero score_mul
const GRADE_A_MIN := 900
const GRADE_B_MIN := 550

# ---- difficulty
const DIFFICULTY_IDS := ["easy", "normal", "hard"]
const DIFFICULTY_DEFAULT := "normal"
const DIFFICULTY := {
	"easy": {
		"id": "easy", "cn": "轻松", "en": "EASY",
		"desc": "3 个单词 · 飞行更慢，适合熟悉台词",
		"word_count": 3, "diff_speed": 0.78, "color": Color(0.30, 0.95, 0.62),
	},
	"normal": {
		"id": "normal", "cn": "标准", "en": "NORMAL",
		"desc": "4 个单词 · 标准速度，推荐体验",
		"word_count": 4, "diff_speed": 1.0, "color": Color(0.20, 0.78, 1.0),
	},
	"hard": {
		"id": "hard", "cn": "极限", "en": "HARD",
		"desc": "5 个单词 · 高速飞行，弹无虚发",
		"word_count": 5, "diff_speed": 1.3, "color": Color(1.0, 0.42, 0.30),
	},
}

# ---- hero roster (6 AI-moe girls)
const HERO_IDS := ["nova", "mira", "blaze", "luna", "volt", "echo"]
const HERO_DEFAULT := "nova"
const HERO_GLB := {
	"nova": "res://assets/heroes/nova.glb",
	"mira": "res://assets/heroes/mira.glb",
	"blaze": "res://assets/heroes/blaze.glb",
	"luna": "res://assets/heroes/luna.glb",
	"volt": "res://assets/heroes/volt.glb",
	"echo": "res://assets/heroes/echo.glb",
}
# Defaults applied on top of a hero's mods: hp 5, mag 6, reload 1.0, score_mul 1.0, slow_mul 1.0, shield 0
const HERO_BASE := {"hp": 5, "mag": 6, "reload_time": 1.0, "score_mul": 1.0, "slow_mul": 1.0, "shield": 0}
const STAT_KEYS := ["react", "aim", "ammo", "endure"]
const STAT_LABELS := ["反应", "精准", "弹药", "续航"]

const ROSTER := {
	"nova": {
		"id": "nova", "cn": "诺瓦", "en": "NOVA", "title": "万能助手",
		"tagline": "全能均衡 · 新人首选",
		"trait": "均衡：生命 5、弹匣 6、标准换弹，得分倍率 ×1.0——什么题都能稳稳接住。",
		"color": Color(1.0, 0.45, 0.08), "accent": Color(0.10, 0.85, 1.0),
		"grades": {"react": "A", "aim": "A", "ammo": "B", "endure": "A"},
		"bars": {"react": 4, "aim": 4, "ammo": 3, "endure": 4},
		"mods": {"hp": 5, "mag": 6, "reload_time": 1.0, "score_mul": 1.0, "slow_mul": 1.0, "shield": 0},
	},
	"mira": {
		"id": "mira", "cn": "米拉", "en": "MIRA", "title": "猫系语料官",
		"tagline": "猫耳耳机 · 换弹飞快",
		"trait": "换弹快：弹匣打空后仅 0.6 秒完成换弹（标准 1.0 秒），节奏不断档。",
		"color": Color(0.10, 0.88, 0.72), "accent": Color(0.66, 1.0, 0.93),
		"grades": {"react": "S", "aim": "A", "ammo": "B", "endure": "B"},
		"bars": {"react": 5, "aim": 4, "ammo": 3, "endure": 3},
		"mods": {"reload_time": 0.6},
	},
	"blaze": {
		"id": "blaze", "cn": "布雷兹", "en": "BLAZE", "title": "烈焰声优",
		"tagline": "高分脆皮 · 一枪顶两枪",
		"trait": "高分脆皮：所有得分 ×1.25，但生命只有 4 点，容错更低。",
		"color": Color(1.0, 0.25, 0.08), "accent": Color(1.0, 0.52, 0.10),
		"grades": {"react": "A", "aim": "S", "ammo": "B", "endure": "C"},
		"bars": {"react": 4, "aim": 5, "ammo": 3, "endure": 2},
		"mods": {"score_mul": 1.25, "hp": 4},
	},
	"luna": {
		"id": "luna", "cn": "露娜", "en": "LUNA", "title": "星月绘师",
		"tagline": "星月披风 · 词速减慢",
		"trait": "词速慢：单词飞行速度 ×0.86（慢 14%），有更多时间读题和瞄准。",
		"color": Color(0.66, 0.40, 1.0), "accent": Color(1.0, 0.86, 0.44),
		"grades": {"react": "B", "aim": "A", "ammo": "B", "endure": "A"},
		"bars": {"react": 3, "aim": 4, "ammo": 3, "endure": 4},
		"mods": {"slow_mul": 0.86},
	},
	"volt": {
		"id": "volt", "cn": "伏特", "en": "VOLT", "title": "算力闪电",
		"tagline": "电池背包 · 大弹匣",
		"trait": "大弹匣：弹匣 9 发（标准 6 发），换弹 0.85 秒，可以放心连射试词。",
		"color": Color(1.0, 0.80, 0.14), "accent": Color(0.25, 0.60, 1.0),
		"grades": {"react": "A", "aim": "B", "ammo": "S", "endure": "B"},
		"bars": {"react": 4, "aim": 3, "ammo": 5, "endure": 3},
		"mods": {"mag": 9, "reload_time": 0.85},
	},
	"echo": {
		"id": "echo", "cn": "艾可", "en": "ECHO", "title": "声波歌姬",
		"tagline": "大耳麦 · 声波护盾",
		"trait": "声波护盾：前 2 次被单词撞到由护盾吸收，不扣血（仍会清零连击）。",
		"color": Color(0.16, 0.92, 0.52), "accent": Color(0.55, 1.0, 0.80),
		"grades": {"react": "B", "aim": "B", "ammo": "B", "endure": "S"},
		"bars": {"react": 3, "aim": 3, "ammo": 3, "endure": 5},
		"mods": {"shield": 2},
	},
}

# ---- voice: 6 heroes × 8 events = 48 wavs
const VOICE_EVENTS := ["select", "round_start", "correct", "perfect", "wrong", "hit", "finish_win", "finish_lose"]
const VOICE_HERO_TO_VOICE := {
	"nova": "gw_gpt", "mira": "gw_gemini", "blaze": "gw_ds",
	"luna": "gw_kimi", "volt": "gw_glm", "echo": "gw_claude",
}
# Priority: higher preempts the current cue; same-or-lower is blocked while a cue is still "held".
const VOICE_PRIO := {
	"hit": 4, "finish_win": 4, "finish_lose": 4, "perfect": 3, "correct": 3,
	"wrong": 2, "round_start": 2, "select": 1,
}
const VOICE_COOLDOWN := {
	"select": 0.3, "round_start": 0.4, "correct": 0.4, "perfect": 0.4, "wrong": 0.5,
	"hit": 0.6, "finish_win": 0.5, "finish_lose": 0.5,
}
# Subtitle text per hero/event — single source of truth mirrored in tools/audio/voice_bank.json.
const VOICE_LINES := {
	"nova": {
		"select": "诺瓦上线，题库已加载完毕。",
		"round_start": "下一句台词，瞄准空格再开火。",
		"correct": "答对了，这句台词归你了。",
		"perfect": "完美！一枪命中，干净利落。",
		"wrong": "这个词不对哦，再想想。",
		"hit": "被单词撞到了啦！",
		"finish_win": "全部通关，今晚的台词王就是你。",
		"finish_lose": "没关系，错题我都记下了，再来一次。",
	},
	"mira": {
		"select": "米拉登场！换弹超快的喵！",
		"round_start": "这一句台词，看本喵一枪搞定喵！",
		"correct": "喵！答对啦，本喵的眼光不会错。",
		"perfect": "完美喵！连空枪都没有，厉害吧！",
		"wrong": "这个词不对喵，猫猫摇头。",
		"hit": "喵呜！被单词砸到脑袋了啦！",
		"finish_win": "全对通关喵！快给本喵小鱼干！",
		"finish_lose": "哼，就差一点点喵，下次一定赢！",
	},
	"blaze": {
		"select": "布雷兹，开火！今天要拿最高分！",
		"round_start": "台词来啦！让我一枪把它点燃！",
		"correct": "答对啦！燃起来了！",
		"perfect": "完美！这一枪火候刚刚好！",
		"wrong": "哎呀，打错词了，手快了点！",
		"hit": "呜哇！撞得我眼冒金星！",
		"finish_win": "通关啦！这分数，燃到爆！",
		"finish_lose": "可恶，血太薄了，下次一口气冲到底！",
	},
	"luna": {
		"select": "露娜。台词像星图，慢慢读，慢慢瞄准。",
		"round_start": "句子来了。别着急，像看星星一样看它。",
		"correct": "答对了。这句话，很美。",
		"perfect": "完美。像流星划过夜空一样精准。",
		"wrong": "这个词，好像不太对。",
		"hit": "啊，被单词撞到了。星星掉了一颗。",
		"finish_win": "全部答对。今晚的星空，属于我们。",
		"finish_lose": "没关系的。月光会照着我们，再来一次。",
	},
	"volt": {
		"select": "伏特上线！电量满格，弹匣也满格！",
		"round_start": "下一题！算力全开，锁定正确单词！",
		"correct": "答对！计算正确，得分到手！",
		"perfect": "完美！快得像一道闪电！",
		"wrong": "哎哟，选错词了，得重新算一下！",
		"hit": "触电啦！单词撞到我头上了！",
		"finish_win": "满分通关！这就是最优解！",
		"finish_lose": "差一点点。电量还够，再来一局！",
	},
	"echo": {
		"select": "艾可。声波护盾已就绪，请安静地听题。",
		"round_start": "听好这句台词。听完了，再开枪。",
		"correct": "答对了。台词和旋律，刚好对上。",
		"perfect": "完美。这一个音符，分毫不差。",
		"wrong": "这个词不对。没关系，再听一次。",
		"hit": "护盾，被撞到了。安静一点。",
		"finish_win": "通关。这一场演出，很完整。",
		"finish_lose": "结束。留点遗憾，下次唱得更好。",
	},
}

# ---- audio mix (dB on the AudioServer buses)
const AUDIO_BUS_NAMES := ["Music", "Sfx", "Voice"]
const MUSIC_BASE_DB := -7.0
const VOICE_DUCK_DB := -8.0
const VOICE_DUCK_IN := 0.10
const VOICE_DUCK_OUT := 0.25
const SFX_BASE_VOLUME_DB := {
	"shot": -3.0, "hit_correct": -1.0, "wrong": -3.0, "damage": -1.0, "reload": -4.0,
	"round_start": -3.0, "combo": -4.0, "perfect": -1.0, "record": -1.0, "ui_move": -6.0,
	"ui_confirm": -4.0, "game_over": -2.0, "shield_break": -2.0, "word_whoosh": -6.0,
}


static func difficulty_ids() -> Array:
	return DIFFICULTY_IDS


static func get_difficulty(id: String) -> Dictionary:
	if DIFFICULTY.has(id):
		return DIFFICULTY[id]
	return DIFFICULTY[DIFFICULTY_DEFAULT]


static func difficulty_index(id: String) -> int:
	var i: int = DIFFICULTY_IDS.find(id)
	return i if i >= 0 else 1


static func difficulty_at(index: int) -> String:
	var n: int = DIFFICULTY_IDS.size()
	return DIFFICULTY_IDS[((index % n) + n) % n]


static func next_difficulty(id: String, step: int = 1) -> String:
	return difficulty_at(difficulty_index(id) + step)


static func hero_ids() -> Array:
	return HERO_IDS


static func get_hero(id: String) -> Dictionary:
	if ROSTER.has(id):
		return ROSTER[id]
	return ROSTER[HERO_DEFAULT]


static func hero_index(id: String) -> int:
	var i: int = HERO_IDS.find(id)
	return i if i >= 0 else 0


static func hero_id_at(index: int) -> String:
	var n: int = HERO_IDS.size()
	return HERO_IDS[((index % n) + n) % n]


static func hero_portrait_path(id: String) -> String:
	return "res://ui/portraits/%s.png" % id


static func hero_glb_path(id: String) -> String:
	return str(HERO_GLB.get(id, HERO_GLB[HERO_DEFAULT]))


static func hero_mods(hero: Dictionary) -> Dictionary:
	# Effective mods = HERO_BASE overridden by the hero's mods dict.
	var m: Dictionary = HERO_BASE.duplicate()
	var hm: Dictionary = hero.get("mods", {})
	for k in hm.keys():
		m[k] = hm[k]
	return m


static func hero_hp(hero: Dictionary) -> int:
	return int(hero_mods(hero)["hp"])


static func hero_mag(hero: Dictionary) -> int:
	return int(hero_mods(hero)["mag"])


static func hero_reload_time(hero: Dictionary) -> float:
	return float(hero_mods(hero)["reload_time"])


static func hero_score_mul(hero: Dictionary) -> float:
	return float(hero_mods(hero)["score_mul"])


static func hero_slow_mul(hero: Dictionary) -> float:
	return float(hero_mods(hero)["slow_mul"])


static func hero_shield(hero: Dictionary) -> int:
	return int(hero_mods(hero)["shield"])


# ---- word flight & hit boxes

static func round_word_count(difficulty: Dictionary) -> int:
	return int(difficulty.get("word_count", 4))


static func word_speed(round_index: int, diff_speed: float, slow_mul: float) -> float:
	# v = (4.2 + 0.45 * round_index) * diff_speed * hero.slow_mul  (m/s, +Z toward the player)
	return (4.2 + 0.45 * float(round_index)) * diff_speed * slow_mul


static func round_speed(round_index: int, diff: Dictionary, hero: Dictionary) -> float:
	return word_speed(round_index, float(diff.get("diff_speed", 1.0)), hero_slow_mul(hero))


static func word_half_w(word: String) -> float:
	return HIT_HALF_W_BASE + HIT_HALF_W_PER_CHAR * float(word.length())


static func word_hit_box(word: String) -> Vector2:
	# x = half width, y = half height
	return Vector2(word_half_w(word), HIT_HALF_H)


static func panel_scale_for(word: String) -> float:
	# Label3D pixel_size is chosen so the physical panel height is WORD_PANEL_H;
	# long words simply get wider panels (matching the hit box).
	return 1.0


static func aim_angles(yaw: float, pitch: float) -> Vector2:
	# Clamp aim to the allowed cone.
	return Vector2(clamp(yaw, -AIM_YAW_MAX_RAD, AIM_YAW_MAX_RAD), clamp(pitch, -AIM_PITCH_MAX_RAD, AIM_PITCH_MAX_RAD))


static func aim_dir(yaw: float, pitch: float) -> Vector3:
	# Forward is -Z; yaw>0 turns right (+X), pitch>0 looks up (+Y).
	var a: Vector2 = aim_angles(yaw, pitch)
	var cp: float = cos(a.y)
	return Vector3(sin(a.x) * cp, sin(a.y), -cos(a.x) * cp).normalized()


# ---- hit test: ray from origin along dir against a word panel at z = word_z

static func ray_hits_word(origin: Vector3, dir: Vector3, word_z: float, cx: float, cy: float, half_w: float, half_h: float) -> bool:
	if dir.z >= -0.0001:
		return false
	var t: float = (word_z - origin.z) / dir.z
	if t <= 0.0:
		return false
	var px: float = origin.x + dir.x * t
	var py: float = origin.y + dir.y * t
	return absf(px - cx) <= half_w and absf(py - cy) <= half_h


static func ray_word_hit_distance(origin: Vector3, dir: Vector3, word_z: float) -> float:
	if dir.z >= -0.0001:
		return -1.0
	var t: float = (word_z - origin.z) / dir.z
	return t if t > 0.0 else -1.0


static func aim_at_point(origin: Vector3, target: Vector3) -> Vector2:
	# Returns (yaw, pitch) in radians pointing from origin at target (clamped to the aim cone).
	var d: Vector3 = (target - origin).normalized()
	var yaw: float = atan2(d.x, -d.z)
	var pitch: float = asin(clamp(d.y, -1.0, 1.0))
	return aim_angles(yaw, pitch)


# ---- scoring

static func combo_bonus(combo: int) -> int:
	return SCORE_COMBO_STEP * maxi(combo, 0)


static func round_points(perfect: bool, combo_before: int, score_mul: float) -> int:
	var raw: int = SCORE_CORRECT + (SCORE_PERFECT if perfect else 0) + combo_bonus(combo_before)
	return int(round(float(raw) * score_mul))


static func apply_wrong(score: int) -> int:
	return maxi(0, score + SCORE_WRONG)


static func apply_hit(score: int) -> int:
	return maxi(0, score + SCORE_HIT)


static func grade_s_min(hero: Dictionary) -> int:
	return int(round(float(GRADE_S_MIN) * hero_score_mul(hero)))


static func grade_a_min(hero: Dictionary) -> int:
	return int(round(float(GRADE_A_MIN) * hero_score_mul(hero)))


static func grade_b_min(hero: Dictionary) -> int:
	return int(round(float(GRADE_B_MIN) * hero_score_mul(hero)))


static func grade_for(score: int, perfect_rounds: int, correct_rounds: int, hero: Dictionary) -> String:
	# S: all rounds correct AND every one of them PERFECT — or score ≥ 1200 × score_mul.
	if correct_rounds >= TOTAL_ROUNDS and perfect_rounds >= TOTAL_ROUNDS:
		return "S"
	if score >= grade_s_min(hero):
		return "S"
	if score >= grade_a_min(hero):
		return "A"
	if score >= grade_b_min(hero):
		return "B"
	return "C"


static func grade_color(g: String) -> Color:
	match g:
		"S":
			return Color(1.0, 0.84, 0.30)
		"A":
			return Color(0.30, 0.92, 1.0)
		"B":
			return Color(0.55, 1.0, 0.62)
		_:
			return Color(0.85, 0.72, 0.95)


# ---- voice helpers

static func voice_line(hero_id: String, event: String) -> String:
	if VOICE_LINES.has(hero_id) and VOICE_LINES[hero_id].has(event):
		return str(VOICE_LINES[hero_id][event])
	return ""


static func voice_prio(event: String) -> int:
	return int(VOICE_PRIO.get(event, 1))


static func voice_cooldown(event: String) -> float:
	return float(VOICE_COOLDOWN.get(event, 0.8))


static func voice_rel_path(hero_id: String, event: String) -> String:
	return "res://audio/voice/%s/%s.wav" % [hero_id, event]


static func fmt_time(t: float) -> String:
	var s: float = max(0.0, t)
	return "%d:%04.1f" % [int(s) / 60, fmod(s, 60.0)]
