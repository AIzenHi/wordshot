extends RefCounted
# WORD SHOT — English movie quote library (fill-in-the-blank) and question helpers.
# 36 iconic lines from 31 films. Each entry:
#   id, movie_en, movie_cn, year, line (exactly one "___"), answer (single word),
#   distractors (4 single words, distinct, != answer), translation (中文), level (1..3).

const QUOTES := [
	{"id": "wizard_oz_kansas", "movie_en": "The Wizard of Oz", "movie_cn": "绿野仙踪", "year": 1939,
		"line": "Toto, I've a feeling we're not in ___ anymore.",
		"answer": "Kansas", "distractors": ["Texas", "Nebraska", "Oklahoma", "Oz"],
		"translation": "托托，我有种感觉，我们再也不在堪萨斯了。", "level": 1},
	{"id": "wizard_oz_home", "movie_en": "The Wizard of Oz", "movie_cn": "绿野仙踪", "year": 1939,
		"line": "There's no place like ___.",
		"answer": "home", "distractors": ["house", "castle", "heaven", "hotel"],
		"translation": "没有哪里比得上家。", "level": 1},
	{"id": "casablanca_kid", "movie_en": "Casablanca", "movie_cn": "卡萨布兰卡", "year": 1942,
		"line": "Here's looking at you, ___.",
		"answer": "kid", "distractors": ["pal", "friend", "dear", "sir"],
		"translation": "敬你一杯，孩子。", "level": 1},
	{"id": "casablanca_paris", "movie_en": "Casablanca", "movie_cn": "卡萨布兰卡", "year": 1942,
		"line": "We'll always have ___.",
		"answer": "Paris", "distractors": ["Rome", "London", "Berlin", "Vienna"],
		"translation": "我们永远拥有巴黎。", "level": 1},
	{"id": "star_wars_force", "movie_en": "Star Wars", "movie_cn": "星球大战", "year": 1977,
		"line": "May the ___ be with you.",
		"answer": "Force", "distractors": ["Power", "Light", "Stars", "Destiny"],
		"translation": "愿原力与你同在。", "level": 1},
	{"id": "star_wars_father", "movie_en": "Star Wars", "movie_cn": "星球大战", "year": 1977,
		"line": "I am your ___.",
		"answer": "father", "distractors": ["brother", "master", "teacher", "enemy"],
		"translation": "我是你的父亲。", "level": 1},
	{"id": "godfather_refuse", "movie_en": "The Godfather", "movie_cn": "教父", "year": 1972,
		"line": "I'm gonna make him an offer he can't ___.",
		"answer": "refuse", "distractors": ["accept", "decline", "resist", "ignore"],
		"translation": "我会给他开一个他无法拒绝的条件。", "level": 3},
	{"id": "gone_wind_day", "movie_en": "Gone with the Wind", "movie_cn": "乱世佳人", "year": 1939,
		"line": "After all, tomorrow is another ___.",
		"answer": "day", "distractors": ["dawn", "night", "year", "chance"],
		"translation": "毕竟，明天又是新的一天。", "level": 1},
	{"id": "titanic_world", "movie_en": "Titanic", "movie_cn": "泰坦尼克号", "year": 1997,
		"line": "I'm the king of the ___!",
		"answer": "world", "distractors": ["ocean", "earth", "sea", "ship"],
		"translation": "我是世界之王！", "level": 1},
	{"id": "gump_chocolates", "movie_en": "Forrest Gump", "movie_cn": "阿甘正传", "year": 1994,
		"line": "Life is like a box of ___.",
		"answer": "chocolates", "distractors": ["cookies", "candies", "toys", "dreams"],
		"translation": "生活就像一盒巧克力。", "level": 1},
	{"id": "gump_does", "movie_en": "Forrest Gump", "movie_cn": "阿甘正传", "year": 1994,
		"line": "Stupid is as stupid ___.",
		"answer": "does", "distractors": ["says", "thinks", "goes", "looks"],
		"translation": "傻人有傻样。", "level": 3},
	{"id": "terminator_back", "movie_en": "The Terminator", "movie_cn": "终结者", "year": 1984,
		"line": "I'll be ___.",
		"answer": "back", "distractors": ["here", "right", "home", "ready"],
		"translation": "我会回来的。", "level": 1},
	{"id": "toy_story_beyond", "movie_en": "Toy Story", "movie_cn": "玩具总动员", "year": 1995,
		"line": "To infinity and ___!",
		"answer": "beyond", "distractors": ["after", "above", "further", "before"],
		"translation": "飞向宇宙，浩瀚无垠！", "level": 2},
	{"id": "apollo13_problem", "movie_en": "Apollo 13", "movie_cn": "阿波罗13号", "year": 1995,
		"line": "Houston, we have a ___.",
		"answer": "problem", "distractors": ["question", "mission", "solution", "crisis"],
		"translation": "休斯顿，我们有麻烦了。", "level": 1},
	{"id": "jaws_boat", "movie_en": "Jaws", "movie_cn": "大白鲨", "year": 1975,
		"line": "You're gonna need a bigger ___.",
		"answer": "boat", "distractors": ["gun", "net", "ship", "rope"],
		"translation": "你需要一艘更大的船。", "level": 1},
	{"id": "matrix_spoon", "movie_en": "The Matrix", "movie_cn": "黑客帝国", "year": 1999,
		"line": "There is no ___.",
		"answer": "spoon", "distractors": ["fork", "knife", "bowl", "plate"],
		"translation": "勺子并不存在。", "level": 1},
	{"id": "nemo_swimming", "movie_en": "Finding Nemo", "movie_cn": "海底总动员", "year": 2003,
		"line": "Just keep ___.",
		"answer": "swimming", "distractors": ["running", "going", "moving", "smiling"],
		"translation": "只要一直游下去。", "level": 1},
	{"id": "nemo_food", "movie_en": "Finding Nemo", "movie_cn": "海底总动员", "year": 2003,
		"line": "Fish are friends, not ___.",
		"answer": "food", "distractors": ["pets", "dinner", "lunch", "meals"],
		"translation": "鱼是朋友，不是食物。", "level": 1},
	{"id": "lion_king_hurt", "movie_en": "The Lion King", "movie_cn": "狮子王", "year": 1994,
		"line": "The past can ___.",
		"answer": "hurt", "distractors": ["heal", "fade", "help", "teach"],
		"translation": "过去是会让人受伤的。", "level": 2},
	{"id": "bttf_roads", "movie_en": "Back to the Future", "movie_cn": "回到未来", "year": 1985,
		"line": "Where we're going, we don't need ___.",
		"answer": "roads", "distractors": ["maps", "wheels", "cars", "plans"],
		"translation": "我们要去的地方，不需要路。", "level": 2},
	{"id": "dark_knight_serious", "movie_en": "The Dark Knight", "movie_cn": "蝙蝠侠：黑暗骑士", "year": 2008,
		"line": "Why so ___?",
		"answer": "serious", "distractors": ["sad", "angry", "quiet", "nervous"],
		"translation": "为什么这么严肃？", "level": 2},
	{"id": "spiderman_responsibility", "movie_en": "Spider-Man", "movie_cn": "蜘蛛侠", "year": 2002,
		"line": "With great power comes great ___.",
		"answer": "responsibility", "distractors": ["danger", "fortune", "courage", "freedom"],
		"translation": "能力越大，责任越大。", "level": 3},
	{"id": "kungfu_panda_ingredient", "movie_en": "Kung Fu Panda", "movie_cn": "功夫熊猫", "year": 2008,
		"line": "There is no secret ___.",
		"answer": "ingredient", "distractors": ["recipe", "formula", "sauce", "answer"],
		"translation": "根本没有什么秘方配料。", "level": 3},
	{"id": "et_home", "movie_en": "E.T. the Extra-Terrestrial", "movie_cn": "E.T. 外星人", "year": 1982,
		"line": "E.T. phone ___.",
		"answer": "home", "distractors": ["mom", "earth", "back", "out"],
		"translation": "E.T. 打电话回家。", "level": 1},
	{"id": "ratatouille_cook", "movie_en": "Ratatouille", "movie_cn": "美食总动员", "year": 2007,
		"line": "Anyone can ___.",
		"answer": "cook", "distractors": ["bake", "eat", "win", "learn"],
		"translation": "人人都能烹饪。", "level": 1},
	{"id": "frozen_go", "movie_en": "Frozen", "movie_cn": "冰雪奇缘", "year": 2013,
		"line": "Let it ___.",
		"answer": "go", "distractors": ["flow", "snow", "fall", "out"],
		"translation": "随它去吧。", "level": 1},
	{"id": "zootopia_hustle", "movie_en": "Zootopia", "movie_cn": "疯狂动物城", "year": 2016,
		"line": "It's called a ___, sweetheart.",
		"answer": "hustle", "distractors": ["bustle", "shuffle", "tussle", "trick"],
		"translation": "亲爱的，这叫拼搏。", "level": 3},
	{"id": "beauty_beast_time", "movie_en": "Beauty and the Beast", "movie_cn": "美女与野兽", "year": 1991,
		"line": "Tale as old as ___.",
		"answer": "time", "distractors": ["song", "story", "night", "rhyme"],
		"translation": "古老如时光的故事。", "level": 1},
	{"id": "cinderella_makes", "movie_en": "Cinderella", "movie_cn": "灰姑娘", "year": 1950,
		"line": "A dream is a wish your heart ___.",
		"answer": "makes", "distractors": ["takes", "keeps", "holds", "breaks"],
		"translation": "梦想是你心之所愿。", "level": 2},
	{"id": "sixth_sense_dead", "movie_en": "The Sixth Sense", "movie_cn": "第六感", "year": 1999,
		"line": "I see ___ people.",
		"answer": "dead", "distractors": ["old", "tall", "strange", "lost"],
		"translation": "我能看见死人。", "level": 1},
	{"id": "shawshank_hope", "movie_en": "The Shawshank Redemption", "movie_cn": "肖申克的救赎", "year": 1994,
		"line": "___ is a good thing, maybe the best of things.",
		"answer": "Hope", "distractors": ["Love", "Freedom", "Faith", "Patience"],
		"translation": "希望是件好东西，也许是世上最好的东西。", "level": 1},
	{"id": "truman_morning", "movie_en": "The Truman Show", "movie_cn": "楚门的世界", "year": 1998,
		"line": "Good ___, and in case I don't see ya...",
		"answer": "morning", "distractors": ["evening", "night", "luck", "day"],
		"translation": "早上好！假如再也见不到你……", "level": 1},
	{"id": "lotr_walk", "movie_en": "The Lord of the Rings: The Fellowship of the Ring", "movie_cn": "指环王：护戒使者", "year": 2001,
		"line": "One does not simply ___ into Mordor.",
		"answer": "walk", "distractors": ["run", "ride", "fly", "march"],
		"translation": "可不是说进魔多就能进魔多的。", "level": 2},
	{"id": "hunger_games_odds", "movie_en": "The Hunger Games", "movie_cn": "饥饿游戏", "year": 2012,
		"line": "May the ___ be ever in your favor.",
		"answer": "odds", "distractors": ["force", "luck", "gods", "stars"],
		"translation": "愿好运永远站在你这边。", "level": 3},
	{"id": "top_gun_speed", "movie_en": "Top Gun", "movie_cn": "壮志凌云", "year": 1986,
		"line": "I feel the need... the need for ___!",
		"answer": "speed", "distractors": ["power", "glory", "flight", "action"],
		"translation": "我感到一股渴望……对速度的渴望！", "level": 2},
	{"id": "jurassic_way", "movie_en": "Jurassic Park", "movie_cn": "侏罗纪公园", "year": 1993,
		"line": "Life finds a ___.",
		"answer": "way", "distractors": ["path", "road", "hope", "exit"],
		"translation": "生命总会找到出路。", "level": 1},
]

const WORDS_PER_ROUND_BY_DIFF := {"easy": 3, "normal": 4, "hard": 5}
# Level sampling weights per difficulty (1=热词基础, 2=中等, 3=难词).
const LEVEL_WEIGHTS := {
	"easy": {1: 5.0, 2: 2.0, 3: 1.0},
	"normal": {1: 3.0, 2: 3.0, 3: 2.0},
	"hard": {1: 1.0, 2: 2.5, 3: 5.0},
}
# Fixed column x positions & zigzag height pattern for N words on the stage.
# Adjacent columns always differ in height by ≥ 1.0 m (> 2 * HIT_HALF_H), so panels
# never overlap; columns at the same height are ≥ 3.8 m apart.
const SLOT_X := {3: [-2.9, 0.0, 2.9], 4: [-3.6, -1.2, 1.2, 3.6], 5: [-3.84, -1.92, 0.0, 1.92, 3.84]}
const SLOT_Y := {
	3: [0.50, 2.55, 1.50],
	4: [0.46, 2.54, 1.50, 0.50],
	5: [0.45, 2.55, 1.50, 0.53, 2.47],
}


static func count() -> int:
	return QUOTES.size()


static func movie_names() -> Array:
	var seen: Array = []
	for q in QUOTES:
		var m: String = str(q["movie_en"])
		if not seen.has(m):
			seen.append(m)
	return seen


static func movie_count() -> int:
	return movie_names().size()


static func quote_ids() -> Array:
	var out: Array = []
	for q in QUOTES:
		out.append(str(q["id"]))
	return out


static func quote_index(id: String) -> int:
	for i in QUOTES.size():
		if str(QUOTES[i]["id"]) == id:
			return i
	return -1


static func quote_by_id(id: String) -> Dictionary:
	var i: int = quote_index(id)
	return QUOTES[i] if i >= 0 else {}


static func answer_in_line(q: Dictionary) -> String:
	# The full sentence with the blank filled with its answer.
	return str(q["line"]).replace("___", str(q["answer"]))


static func _level_weight(level: int, difficulty_id: String) -> float:
	var w: Dictionary = LEVEL_WEIGHTS.get(difficulty_id, LEVEL_WEIGHTS["normal"])
	return float(w.get(level, 1.0))


static func build_round_deck(rng: RandomNumberGenerator, difficulty_id: String, total: int = 8) -> Array:
	# Weighted sampling WITHOUT replacement: every round gets a different quote.
	var pool: Array = []
	for i in QUOTES.size():
		pool.append(i)
	var out: Array = []
	var n: int = mini(total, pool.size())
	for _k in n:
		var total_w: float = 0.0
		for i in pool:
			total_w += _level_weight(int(QUOTES[i]["level"]), difficulty_id)
		var roll: float = rng.randf() * total_w
		var pick_pos: int = pool.size() - 1
		var acc: float = 0.0
		for pos in pool.size():
			acc += _level_weight(int(QUOTES[pool[pos]]["level"]), difficulty_id)
			if roll <= acc:
				pick_pos = pos
				break
		out.append(QUOTES[pool[pick_pos]].duplicate(true))
		pool.remove_at(pick_pos)
	return out


static func build_words(quote: Dictionary, rng: RandomNumberGenerator, word_count: int) -> Array:
	# Returns [{word, is_answer}] of length word_count: the answer + (word_count-1)
	# distractors drawn from this quote's distractors, shuffled.
	var distractors: Array = quote["distractors"].duplicate()
	# Fisher–Yates with the supplied rng for deterministic selection.
	for i in range(distractors.size() - 1, 0, -1):
		var j: int = rng.randi_range(0, i)
		var tmp = distractors[i]
		distractors[i] = distractors[j]
		distractors[j] = tmp
	var out: Array = [{"word": str(quote["answer"]), "is_answer": true}]
	var want: int = clampi(word_count - 1, 0, distractors.size())
	for k in want:
		out.append({"word": str(distractors[k]), "is_answer": false})
	for i in range(out.size() - 1, 0, -1):
		var j2: int = rng.randi_range(0, i)
		var tmp2 = out[i]
		out[i] = out[j2]
		out[j2] = tmp2
	return out


static func _word_half_w(word: String) -> float:
	return 0.35 + 0.11 * float(word.length())


static func slots_overlap(slots: Array, words: Array) -> bool:
	# True if any two word panels (half-width from word length, half-height 0.42) overlap in XY.
	for i in slots.size():
		for j in range(i + 1, slots.size()):
			var dx: float = absf(float(slots[i]["x"]) - float(slots[j]["x"]))
			var dy: float = absf(float(slots[i]["y"]) - float(slots[j]["y"]))
			var wx: float = _word_half_w(str(words[i])) + _word_half_w(str(words[j])) + 0.10
			var wy: float = 0.42 + 0.42 + 0.10
			if dx < wx and dy < wy:
				return true
	return false


static func build_spawn_slots(words: Array, rng: RandomNumberGenerator) -> Array:
	# Assign the N words to N non-overlapping (x, y) slots on the stage.
	# Deterministic for a given rng; always returns N slots inside
	# x∈[-4.5,4.5], y∈[0.3,2.8].
	var n: int = words.size()
	var xs: Array = (SLOT_X.get(n, SLOT_X[5]) as Array).duplicate()
	var ys: Array = (SLOT_Y.get(n, SLOT_Y[5]) as Array).duplicate()
	var best: Array = []
	var order: Array = []
	for i in n:
		order.append(i)
	for _attempt in 16:
		# shuffle x columns and y rows independently, then pair by index
		for i in range(xs.size() - 1, 0, -1):
			var j: int = rng.randi_range(0, i)
			var t1 = xs[i]; xs[i] = xs[j]; xs[j] = t1
			var k: int = rng.randi_range(0, i)
			var t2 = ys[k]; ys[k] = ys[i]; ys[i] = t2
		var cand: Array = []
		for i in n:
			cand.append({"x": float(xs[i]), "y": float(ys[i]), "col": i})
		best = cand
		if not slots_overlap(cand, words):
			return cand
	# Fallback: guaranteed layout where adjacent columns alternate low/high.
	var fb_x: Array = SLOT_X.get(n, [-3.84, -1.92, 0.0, 1.92, 3.84])
	var fb_y: Array = SLOT_Y.get(n, [0.45, 2.55, 1.50, 0.53, 2.47])
	var out: Array = []
	for i in n:
		out.append({"x": float(fb_x[i]), "y": float(fb_y[i]), "col": i})
	return out


static func check_library() -> Array:
	# Returns a list of human-readable problems (empty when the library is valid).
	var problems: Array = []
	var seen_id: Dictionary = {}
	var re_word := RegEx.new()
	re_word.compile("^[A-Za-z]+$")
	for q in QUOTES:
		var id: String = str(q.get("id", ""))
		if seen_id.has(id):
			problems.append("duplicate id %s" % id)
		seen_id[id] = true
		var line: String = str(q.get("line", ""))
		var parts: PackedStringArray = line.split("___")
		if parts.size() != 2:
			problems.append("%s: line must contain exactly one ___" % id)
		if line.length() > 90:
			problems.append("%s: line too long (%d)" % [id, line.length()])
		var ans: String = str(q.get("answer", ""))
		if re_word.search(ans) == null:
			problems.append("%s: answer not a single English word (%s)" % [id, ans])
		if ans.length() < 2 or ans.length() > 14:
			problems.append("%s: answer length unreasonable (%s)" % [id, ans])
		var ds: Array = q.get("distractors", [])
		if ds.size() != 4:
			problems.append("%s: needs 4 distractors, has %d" % [id, ds.size()])
		var seen_d: Dictionary = {}
		for d in ds:
			var dw: String = str(d)
			if re_word.search(dw) == null:
				problems.append("%s: distractor not a single word (%s)" % [id, dw])
			if dw.to_lower() == ans.to_lower():
				problems.append("%s: distractor equals answer (%s)" % [id, dw])
			if seen_d.has(dw.to_lower()):
				problems.append("%s: duplicate distractor (%s)" % [id, dw])
			seen_d[dw.to_lower()] = true
		if str(q.get("translation", "")).strip_edges() == "":
			problems.append("%s: empty translation" % id)
		if str(q.get("movie_en", "")).strip_edges() == "" or str(q.get("movie_cn", "")).strip_edges() == "":
			problems.append("%s: missing movie name" % id)
		if int(q.get("year", 0)) < 1920 or int(q.get("year", 0)) > 2026:
			problems.append("%s: bad year" % id)
		var lv: int = int(q.get("level", 0))
		if lv < 1 or lv > 3:
			problems.append("%s: bad level" % id)
	return problems
