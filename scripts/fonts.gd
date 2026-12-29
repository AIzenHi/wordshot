extends RefCounted
# Shared font loader: ZCOOL KuaiLe (Chinese display) and Orbitron (numbers/Latin),
# both OFL fonts copied into res://fonts/. Falls back to SystemFont when missing.

static var _cn: Font = null
static var _num: Font = null


static func _system_cn() -> SystemFont:
	var sf := SystemFont.new()
	sf.font_names = PackedStringArray(["Microsoft YaHei UI", "Microsoft YaHei", "SimHei", "Noto Sans CJK SC", "Segoe UI", "Arial"])
	sf.font_weight = 700
	return sf


static func _load_ttf(file_name: String, fallback: SystemFont) -> Font:
	var p: String = "res://fonts/" + file_name
	var ff := FontFile.new()
	var err: int = ff.load_dynamic_font(p)
	if err != OK:
		err = ff.load_dynamic_font(ProjectSettings.globalize_path(p))
	if err == OK:
		ff.fallbacks = [fallback]
		return ff
	return fallback


static func cn() -> Font:
	if _cn == null:
		_cn = _load_ttf("ZCOOLKuaiLe-Regular.ttf", _system_cn())
	return _cn


static func num() -> Font:
	if _num == null:
		_num = _load_ttf("Orbitron.ttf", _system_cn())
	return _num


static func is_custom_cn() -> bool:
	return cn() is FontFile


static func is_custom_num() -> bool:
	return num() is FontFile
