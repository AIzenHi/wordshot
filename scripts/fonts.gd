extends RefCounted
# Shared font loader: ZCOOL KuaiLe (Chinese display) and Orbitron (numbers/Latin),
# both OFL fonts copied into res://fonts/. Falls back to SystemFont when missing.
# Web builds have no system fonts, so Noto Sans SC (OFL, res://fonts/) is the bundled
# fallback for Latin/Chinese glyphs the display fonts lack.

static var _cn: Font = null
static var _num: Font = null
static var _noto: Font = null


static func _noto_font(weight: int = 400) -> Font:
	if weight > 500 and ResourceLoader.exists("res://fonts/NotoSansSC-Bold.otf"):
		var nb: Resource = load("res://fonts/NotoSansSC-Bold.otf")
		if nb is Font:
			return nb as Font
	if _noto != null:
		return _noto
	if ResourceLoader.exists("res://fonts/NotoSansSC-Regular.otf"):
		var nr: Resource = load("res://fonts/NotoSansSC-Regular.otf")
		if nr is Font:
			_noto = nr as Font
			return _noto
	return _system_cn()


static func _system_cn() -> Font:
	var sf := SystemFont.new()
	sf.font_names = PackedStringArray(["Microsoft YaHei UI", "Microsoft YaHei", "SimHei", "Noto Sans CJK SC", "Segoe UI", "Arial"])
	sf.font_weight = 700
	return sf


static func _load_ttf(file_name: String, fallback: Font) -> Font:
	var p: String = "res://fonts/" + file_name
	# Exported builds (e.g. Web) ship the imported font resource; source checkouts load the
	# raw TTF from disk (no editor import needed).
	if ResourceLoader.exists(p):
		var res: Resource = load(p)
		if res is Font:
			var f_res: Font = res as Font
			f_res.fallbacks = [_noto_font(400)]
			return f_res
	var ff := FontFile.new()
	var err: int = ff.load_dynamic_font(p)
	if err != OK:
		err = ff.load_dynamic_font(ProjectSettings.globalize_path(p))
	if err == OK:
		ff.fallbacks = [_noto_font(400)]
		return ff
	return fallback


static func cn() -> Font:
	if _cn == null:
		_cn = _load_ttf("ZCOOLKuaiLe-Regular.ttf", _noto_font(700))
	return _cn


static func num() -> Font:
	if _num == null:
		_num = _load_ttf("Orbitron.ttf", _noto_font(700))
	return _num


static func is_custom_cn() -> bool:
	return cn() is FontFile


static func is_custom_num() -> bool:
	return num() is FontFile
