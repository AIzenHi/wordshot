extends CanvasLayer
# WORD SHOT UI: title, character select, HUD, pause, result, collection and subtitle strip,
# all built in code. Emits intent signals; main.gd owns every piece of game state.
# Fonts: ZCOOL KuaiLe (Chinese) + Orbitron (Latin / numbers) from res://fonts/.

signal start_requested
signal resume_requested
signal restart_requested
signal quit_requested
signal select_open_requested
signal select_confirmed
signal select_cancelled
signal hero_preview_requested(hero_id: String)
signal diff_cycle_requested
signal diff_set_requested(diff_id: String)
signal collection_open_requested
signal collection_close_requested
signal collection_page_requested(dir: int)
signal collection_filter_requested
signal skip_requested
signal result_again_requested
signal result_title_requested

const Cfg = preload("res://scripts/game_config.gd")
const Fonts = preload("res://scripts/fonts.gd")

const W := 1280.0
const H := 720.0
const COL_TEXT := Color(0.93, 0.96, 1.0)
const COL_DIM := Color(0.66, 0.74, 0.92)
const COL_GOLD := Color(1.0, 0.84, 0.36)
const COL_CYAN := Color(0.25, 0.88, 1.0)
const COL_PINK := Color(1.0, 0.42, 0.78)
const COL_GREEN := Color(0.40, 1.0, 0.62)
const COL_RED := Color(1.0, 0.42, 0.42)
const COL_ORANGE := Color(1.0, 0.62, 0.20)
const STILL_FRAME_Y := 162.0

var font_cn: Font
var font_num: Font

var root: Control
var title_root: Control
var select_root: Control
var hud_root: Control
var pause_root: Control
var result_root: Control
var collection_root: Control

var main: Node = null
var _portrait_cache: Dictionary = {}
var _accent: Color = Color(0.10, 0.85, 1.0)
var _hero_color: Color = Color(1.0, 0.45, 0.08)
var _hero: Dictionary = {}
var _difficulty: Dictionary = {}
var _screen: String = ""

# ---- title widgets
var _title_hero_portrait: TextureRect
var _title_hero_cn: Label
var _title_hero_en: Label
var _title_hero_title: Label
var _title_hero_trait: Label
var _title_glow: Label
var _title_main: Label
var _title_sub_cn: Label
var _title_tagline: Label
var _title_best_labels: Dictionary = {}
var _title_diff_btns: Array = []
var _title_dots: Array = []
var _title_learned: Label
var _btn_start: Button
var _btn_select: Button
var _btn_collection: Button
var _title_hint: Label
var _title_t: float = 0.0

# ---- select widgets
var _sel_cards: Array = []
var _sel_index: int = 0
var _sel_portrait: TextureRect
var _sel_cn: Label
var _sel_en_title: Label
var _sel_tagline: Label
var _sel_trait: Label
var _sel_mods: Label
var _sel_stat_rows: Array = []
var _sel_badge: Label
var _sel_hint: Label
var _sel_ult: Label

# ---- hud widgets
var _hud_quote_panel: Panel
var _hud_quote_rtl: RichTextLabel
var _hud_movie: Label
var _hud_round_pill: Panel
var _hud_round_lbl: Label
var _hud_score_lbl: Label
var _hud_combo_panel: Panel
var _hud_combo_lbl: Label
var _hud_best_lbl: Label
var _hud_hp_box: HBoxContainer
var _hud_shield_box: HBoxContainer
var _hud_ammo_lbl: Label
var _hud_ammo_pips: HBoxContainer
var _hud_reload_lbl: Label
var _hud_reload_bar: ProgressBar
var _hud_reload_fill: StyleBoxFlat
var _hud_hero_portrait: TextureRect
var _hud_hero_name: Label
var _hud_hero_trait: Label
var _hud_diff_lbl: Label
var _hud_banner: Label
var _hud_banner_sub: Label
var _hud_toast: Label
var _toast_t: float = 0.0
var _hud_flash: ColorRect
var _crosshair: Control
var _crosshair_gap: float = 6.0
var _hud_tip: Label
var _hud_hp_pips: Array = []
var _hud_shield_pips: Array = []
var _hud_ammo_pip_nodes: Array = []

# ---- pause widgets
var _pause_stats: Label
var _pause_hero_lbl: Label

# ---- result widgets
var _res_grade_lbl: Label
var _res_grade_cap: Label
var _res_score_lbl: Label
var _res_record_lbl: Label
var _res_best_lbl: Label
var _res_stats: Dictionary = {}
var _res_review_box: VBoxContainer
var _res_review_scroll: ScrollContainer
var _res_hero_lbl: Label
var _res_diff_lbl: Label

# ---- collection widgets
var _col_cards: Array = []
var _col_page_lbl: Label
var _col_count_lbl: Label
var _col_filter_btn: Button
var _col_prev_btn: Button
var _col_next_btn: Button
var _col_quote_ids: Array = []

# ---- v2: ult HUD, cut-in, still moment, floating text, hit marker
var _hud_ult_panel: Panel
var _hud_ult_title: Label
var _hud_ult_hint: Label
var _hud_ult_bar: ProgressBar
var _hud_ult_fill: StyleBoxFlat
var _hud_ult_time: Label
var _hud_ult_time_bar: ProgressBar
var _hud_ult_time_fill: StyleBoxFlat
var _hud_ult_ready: bool = false
var _hud_ult_active: bool = false
var _ult_root: Control
var _ult_dim: ColorRect
var _ult_sweep: ColorRect
var _ult_lines: Control
var _ult_img: TextureRect
var _ult_fallback_bg: Panel
var _ult_fallback_portrait: TextureRect
var _ult_tag_bg: Panel
var _ult_title_lbl: Label
var _ult_name_lbl: Label
var _ult_sub_lbl: Label
var _ult_cutin_t: float = 0.0
var _ult_cutin_dur: float = 1.25
var _ult_cutin_color: Color = Color(1.0, 0.5, 0.1)
var _ult_cutin_active: bool = false
var _ult_cutin_id: String = ""
var _ult_line_seed: int = 0
var _ult_filter_id: String = ""
var _ult_filter_on: bool = false
var _filter_overlay: ColorRect
var _filter_shader_rect: ColorRect
var _filter_mat: ShaderMaterial
var _filter_t: float = 0.0
var _still_root: Control
var _still_frame: Control
var _still_clip: Control
var _still_tex: TextureRect
var _still_fallback: Panel
var _still_fallback_line: Label
var _still_grade: ColorRect
var _still_vignette: ColorRect
var _still_holes_l: Control
var _still_holes_r: Control
var _still_movie: Label
var _still_line: RichTextLabel
var _still_trans: Label
var _still_t: float = 0.0
var _still_dur: float = 1.8
var _still_active: bool = false
var _still_pop_t: float = 0.0
var _still_quote: Dictionary = {}
var _still_hero: Dictionary = {}
var _still_has_img: bool = false
var _floaters: Array = []
var _top_marker: Control
var _float_layer: Control
var _hitmarker_t: float = 0.0
var _hitmarker_kind: String = ""
var _hitmarker_show: bool = true
var _crosshair_hover: bool = false
var _combo_pop_t: float = 0.0
var _combo_break_t: float = 0.0
var _ult_ready_flash_t: float = 0.0
var _hurt_t: float = 0.0
var _hurt_flash: ColorRect
var _hurt_vignette: TextureRect
var _shield_fx_t: float = 0.0
var _shield_ring: Control
var _bullet_fx_t: float = 0.0
var _still_tex_cache: Dictionary = {}
var _crack_tex: Texture2D = null

# ---- subtitle strip
var _sub_panel: Panel
var _sub_speaker: Label
var _sub_line: Label
var subtitle_t: float = 0.0
var last_subtitle_text: String = ""
var last_subtitle_speaker: String = ""


func build(main_node: Node) -> void:
	main = main_node
	font_cn = Fonts.cn()
	font_num = Fonts.num()
	root = Control.new()
	root.name = "Root"
	root.position = Vector2.ZERO
	root.size = Vector2(W, H)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)
	_build_title()
	_build_select()
	_build_hud()
	_build_pause()
	_build_result()
	_build_collection()
	_build_still()
	_build_ult_cutin()
	_build_floater_layer()
	_build_subtitle()
	show_screen("title")


# ---------------------------------------------------------------- helpers

static func _is_ascii(s: String) -> bool:
	for i in s.length():
		if s.unicode_at(i) >= 128:
			return false
	return true


func _portrait(id: String) -> Texture2D:
	if _portrait_cache.has(id):
		return _portrait_cache[id]
	var tex: Texture2D = null
	var path: String = ProjectSettings.globalize_path(Cfg.hero_portrait_path(id))
	if FileAccess.file_exists(path):
		var img: Image = Image.load_from_file(path)
		if img != null and not img.is_empty():
			tex = ImageTexture.create_from_image(img)
	_portrait_cache[id] = tex
	return tex


func _style(bg: Color, border: Color, bw: int = 2, radius: int = 16, shadow: Color = Color(0, 0, 0, 0.45), shadow_size: int = 10) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(bw)
	sb.set_corner_radius_all(radius)
	sb.shadow_color = shadow
	sb.shadow_size = shadow_size
	sb.shadow_offset = Vector2(0, 3)
	sb.anti_aliasing = true
	sb.content_margin_left = 12.0
	sb.content_margin_right = 12.0
	sb.content_margin_top = 6.0
	sb.content_margin_bottom = 6.0
	return sb


func _panel(parent: Control, rect: Rect2, sb: StyleBoxFlat, name: String = "Panel") -> Panel:
	var p := Panel.new()
	p.name = name
	p.position = rect.position
	p.size = rect.size
	p.add_theme_stylebox_override("panel", sb)
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(p)
	return p


func _label(parent: Control, text: String, pos: Vector2, sz: Vector2, font_size: int, color: Color, align: int = HORIZONTAL_ALIGNMENT_LEFT, valign: int = VERTICAL_ALIGNMENT_TOP, outline_color: Color = Color(0, 0, 0, 0), outline_size: int = 0, shadow_color: Color = Color(0, 0, 0, 0), shadow_size: int = 0, num: int = -1, autowrap: bool = false) -> Label:
	var l := Label.new()
	l.text = text
	l.position = pos
	l.size = sz
	l.horizontal_alignment = align
	l.vertical_alignment = valign
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if num == -1:
		num = 1 if _is_ascii(text) else 0
	l.add_theme_font_override("font", font_num if num == 1 else font_cn)
	l.add_theme_font_size_override("font_size", font_size)
	l.add_theme_color_override("font_color", color)
	if outline_size > 0:
		l.add_theme_color_override("font_outline_color", outline_color)
		l.add_theme_constant_override("outline_size", outline_size)
	if shadow_size > 0:
		l.add_theme_color_override("font_shadow_color", shadow_color)
		l.add_theme_constant_override("shadow_offset_x", 3)
		l.add_theme_constant_override("shadow_offset_y", 4)
		l.add_theme_constant_override("shadow_outline_size", shadow_size)
	if autowrap:
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	parent.add_child(l)
	return l


func _button(parent: Control, text: String, rect: Rect2, primary: bool = false, font_size: int = 20, accent: Color = Color(0.10, 0.85, 1.0), num: bool = 0) -> Button:
	var b := Button.new()
	b.text = text
	b.position = rect.position
	b.size = rect.size
	b.focus_mode = Control.FOCUS_NONE
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	var bg: Color = Color(0.05, 0.14, 0.24, 0.96) if primary else Color(0.07, 0.09, 0.17, 0.94)
	var bg_h: Color = Color(0.10, 0.26, 0.40, 0.98) if primary else Color(0.13, 0.17, 0.30, 0.98)
	var border: Color = Color(accent.r, accent.g, accent.b, 0.95) if primary else Color(0.42, 0.52, 0.82, 0.75)
	b.add_theme_stylebox_override("normal", _style(bg, border, 2 if primary else 1, 14, Color(accent.r, accent.g, accent.b, 0.35) if primary else Color(0, 0, 0, 0.35), 12 if primary else 6))
	b.add_theme_stylebox_override("hover", _style(bg_h, Color(minf(1.0, accent.r + 0.2), minf(1.0, accent.g + 0.2), minf(1.0, accent.b + 0.2), 1.0), 2, 14, Color(accent.r, accent.g, accent.b, 0.5), 14))
	b.add_theme_stylebox_override("pressed", _style(bg_h.darkened(0.15), accent, 2, 14, Color(accent.r, accent.g, accent.b, 0.5), 8))
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	b.add_theme_font_override("font", font_cn)
	b.add_theme_font_size_override("font_size", font_size)
	b.add_theme_color_override("font_color", COL_TEXT)
	b.add_theme_color_override("font_hover_color", Color(1, 1, 1))
	b.add_theme_color_override("font_pressed_color", Color(1, 1, 1))
	parent.add_child(b)
	return b


func _rtl(parent: Control, rect: Rect2, font_size: int, num: bool = true, align_center: bool = true) -> RichTextLabel:
	var r := RichTextLabel.new()
	r.bbcode_enabled = true
	r.position = rect.position
	r.size = rect.size
	r.fit_content = true
	r.scroll_active = false
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	r.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	r.add_theme_font_override("normal_font", font_num if num else font_cn)
	r.add_theme_font_override("bold_font", font_num if num else font_cn)
	r.add_theme_font_size_override("normal_font_size", font_size)
	r.add_theme_font_size_override("bold_font_size", font_size)
	r.add_theme_color_override("default_color", COL_TEXT)
	r.add_theme_constant_override("outline_size", 0)
	r.text = ""
	parent.add_child(r)
	return r


func _rect(parent: Control, rect: Rect2, color: Color, name: String = "Rect") -> ColorRect:
	var c := ColorRect.new()
	c.name = name
	c.position = rect.position
	c.size = rect.size
	c.color = color
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(c)
	return c


func _stroke(l: Label, color: Color = Color(0.02, 0.03, 0.08), size: int = 8) -> void:
	l.add_theme_color_override("font_outline_color", color)
	l.add_theme_constant_override("outline_size", size)


# ================================================================ v2: HUD feedback helpers (hitmarker, floaters, ult, hurt)

func _make_vignette_tex() -> Texture2D:
	# radial transparent-center → dark-red edge (used for the hurt flash quad)
	var g := Gradient.new()
	g.offsets = PackedFloat32Array([0.0, 0.45, 0.75, 1.0])
	g.colors = PackedColorArray([Color(1, 1, 1, 0.0), Color(1, 1, 1, 0.0), Color(1, 1, 1, 0.55), Color(1, 1, 1, 1.0)])
	var t := GradientTexture2D.new()
	t.gradient = g
	t.width = 128
	t.height = 128
	t.fill = GradientTexture2D.FILL_RADIAL
	t.fill_from = Vector2(0.5, 0.5)
	t.fill_to = Vector2(1.0, 0.5)
	return t


func set_hitmarker(t: float, kind: String) -> void:
	_hitmarker_t = maxf(0.0, t)
	_hitmarker_kind = kind if t > 0.0 else ""
	if _crosshair != null:
		_crosshair.queue_redraw()
	if _top_marker != null:
		_top_marker.queue_redraw()


func _draw_top_marker() -> void:
	# X hit marker (cyan = correct, gold = perfect, red = wrong / player hit) for 0.18 s
	if _hitmarker_t <= 0.0:
		return
	var c: Vector2 = Vector2(W * 0.5, H * 0.5)
	var u: float = clampf(_hitmarker_t / 0.18, 0.0, 1.0)
	var hcol: Color = Color(0.55, 0.96, 1.0)
	if _hitmarker_kind == "perfect":
		hcol = Color(1.0, 0.84, 0.30)
	elif _hitmarker_kind == "wrong" or _hitmarker_kind == "hit":
		hcol = Color(1.0, 0.32, 0.30)
	var r0: float = 12.0 + (1.0 - u) * 5.0
	var r1: float = 30.0 + (1.0 - u) * 8.0
	for sx in [-1.0, 1.0]:
		for sy in [-1.0, 1.0]:
			var a: Vector2 = c + Vector2(float(sx) * r0, float(sy) * r0)
			var b: Vector2 = c + Vector2(float(sx) * r1, float(sy) * r1)
			_top_marker.draw_line(a, b, Color(0.02, 0.03, 0.08, 0.9 * u), 9.0, true)
			_top_marker.draw_line(a, b, Color(hcol.r, hcol.g, hcol.b, u), 4.2, true)


func is_hitmarker_active() -> bool:
	return _hitmarker_t > 0.0


func hitmarker_spacing(extra: float) -> void:
	_crosshair_gap = maxf(_crosshair_gap, 14.0 + extra)


func set_crosshair_hover(on: bool) -> void:
	if _crosshair_hover != on:
		_crosshair_hover = on
		if _crosshair != null:
			_crosshair.queue_redraw()


func combo_pop() -> void:
	_combo_pop_t = 0.22
	if _hud_combo_lbl != null:
		_hud_combo_lbl.scale = Vector2(1.0, 1.0)


func combo_break(had_combo: int) -> void:
	if had_combo > 0:
		_combo_break_t = 0.45


func flash_ult_ready() -> void:
	_ult_ready_flash_t = 1.4


func hurt_crack() -> void:
	_hurt_t = 0.5


func shield_break_fx() -> void:
	_shield_fx_t = 0.45


func bullet_time_fx(on: bool) -> void:
	_bullet_fx_t = 0.3 if on else 0.0


func _build_floater_layer() -> void:
	# Screen-space floating texts (+150 / PERFECT! / COMBO ×n): drawn on the HUD above the scene.
	_float_layer = Control.new()
	_float_layer.name = "Floaters"
	_float_layer.position = Vector2.ZERO
	_float_layer.size = Vector2(W, H)
	_float_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_float_layer)
	# v2: hit-marker X drawn on the top-most layer (above the floating text)
	_top_marker = Control.new()
	_top_marker.name = "TopMarker"
	_top_marker.position = Vector2.ZERO
	_top_marker.size = Vector2(W, H)
	_top_marker.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_top_marker.draw.connect(_draw_top_marker)
	root.add_child(_top_marker)


func add_floater(pos: Vector2, text: String, color: Color, font_size: int = 28) -> void:
	if _float_layer == null:
		return
	var l := Label.new()
	l.text = text
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l.add_theme_font_override("font", font_num if _is_ascii(text) else font_cn)
	l.add_theme_font_size_override("font_size", font_size)
	l.add_theme_color_override("font_color", color)
	l.add_theme_color_override("font_outline_color", Color(0.03, 0.03, 0.08, 0.95))
	l.add_theme_constant_override("outline_size", 8)
	l.position = pos - Vector2(90.0, 30.0)
	l.size = Vector2(180.0, 44.0)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_float_layer.add_child(l)
	_floaters.append({"node": l, "t": 0.0, "life": 0.78, "vy": -70.0, "drift": 14.0 * (1.0 if _floaters.size() % 2 == 0 else -1.0)})
	if _floaters.size() > 40:
		var old: Dictionary = _floaters.pop_front()
		var on = old.get("node", null)
		if on != null and is_instance_valid(on):
			if on.get_parent() != null:
				on.get_parent().remove_child(on)
			on.free()


func floater_count() -> int:
	return _floaters.size()


func _tick_floaters(dt: float) -> void:
	var keep: Array = []
	for f in _floaters:
		f["t"] = float(f["t"]) + dt
		var n: Label = f["node"]
		if float(f["t"]) >= float(f["life"]) or n == null or not is_instance_valid(n):
			if n != null and is_instance_valid(n):
				if n.get_parent() != null:
					n.get_parent().remove_child(n)
				n.free()
			continue
		var u: float = float(f["t"]) / float(f["life"])
		n.position.y += float(f["vy"]) * dt * (1.0 - 0.5 * u)
		n.position.x += float(f["drift"]) * dt
		n.modulate.a = clampf(1.0 - (u - 0.65) / 0.35, 0.0, 1.0)
		var sc: float = 0.8 + 0.45 * minf(1.0, u * 5.0)
		n.scale = Vector2(sc, sc)
		n.pivot_offset = Vector2(90, 22)
		keep.append(f)
	_floaters = keep


func clear_floaters() -> void:
	for f in _floaters:
		var n = f.get("node", null)
		if n != null and is_instance_valid(n):
			if n.get_parent() != null:
				n.get_parent().remove_child(n)
			n.free()
	_floaters = []


func _set_ult_hud(g) -> void:
	if _hud_ult_title == null:
		return
	var hid: String = str(g.hero_id)
	var un: String = Cfg.hero_ult_name(g.hero)
	_hud_ult_title.text = "大招 · %s" % un
	_hud_ult_bar.value = float(g.ult_energy)
	var pct: int = int(round(float(g.ult_energy) / float(Cfg.ULT_ENERGY_MAX) * 100.0))
	var active: bool = (g.ult_active_id != "" and g.ult_time_left > 0.0)
	var ready: bool = g.ult_energy >= Cfg.ULT_ENERGY_MAX and not active
	_hud_ult_ready = ready
	_hud_ult_active = active
	var hc: Color = g.hero.get("color", Color(1.0, 0.45, 0.08))
	var ac: Color = g.hero.get("accent", Color(0.1, 0.85, 1.0))
	if active:
		var frac: float = clampf(g.ult_time_left / maxf(g.ult_dur, 0.01), 0.0, 1.0)
		_hud_ult_hint.text = "发动中 · 剩余 %.1fs" % g.ult_time_left
		_hud_ult_hint.add_theme_color_override("font_color", Color(1, 1, 1))
		_hud_ult_fill.bg_color = hc.lightened(0.15)
		_hud_ult_bar.value = frac * 100.0
		_hud_ult_time.text = "%.1fs" % g.ult_time_left
		_hud_ult_title.add_theme_color_override("font_color", hc.lightened(0.4))
		var sb := _style(Color(hc.r * 0.22 + 0.03, hc.g * 0.22 + 0.03, hc.b * 0.22 + 0.05, 0.92), Color(hc.r, hc.g, hc.b, 0.95), 2, 14, Color(hc.r, hc.g, hc.b, 0.45), 12)
		_hud_ult_panel.add_theme_stylebox_override("panel", sb)
	elif ready:
		_hud_ult_hint.text = "能量已满！按 F 或 鼠标右键 释放"
		_hud_ult_hint.add_theme_color_override("font_color", COL_GOLD)
		_hud_ult_fill.bg_color = COL_GOLD
		_hud_ult_time.text = "READY"
		_hud_ult_title.add_theme_color_override("font_color", COL_GOLD)
		_hud_ult_panel.add_theme_stylebox_override("panel", _style(Color(0.28, 0.17, 0.03, 0.92), Color(1.0, 0.82, 0.30, 0.95), 2, 14, Color(1.0, 0.7, 0.2, 0.5), 14))
	else:
		_hud_ult_hint.text = "能量 %d%% · 正确命中 +%d" % [pct, Cfg.ULT_ENERGY_PER_HIT]
		_hud_ult_hint.add_theme_color_override("font_color", COL_DIM)
		_hud_ult_fill.bg_color = ac.lerp(hc, 0.4)
		_hud_ult_time.text = ""
		_hud_ult_title.add_theme_color_override("font_color", COL_GOLD.lerp(ac, 0.3))
		_hud_ult_panel.add_theme_stylebox_override("panel", _style(Color(0.04, 0.045, 0.11, 0.86), Color(0.45, 0.55, 0.95, 0.55), 1, 14, Color(0, 0, 0, 0.35), 6))


# ---------------------------------------------------------------- ult cut-in

func _build_ult_cutin() -> void:
	_ult_root = Control.new()
	_ult_root.name = "UltCutin"
	_ult_root.position = Vector2.ZERO
	_ult_root.size = Vector2(W, H)
	_ult_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ult_root.visible = false
	_ult_root.process_mode = Node.PROCESS_MODE_PAUSABLE
	root.add_child(_ult_root)
	_ult_dim = ColorRect.new()
	_ult_dim.name = "Dim"
	_ult_dim.position = Vector2.ZERO
	_ult_dim.size = Vector2(W, H)
	_ult_dim.color = Color(0.01, 0.01, 0.04, 0.55)
	_ult_dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ult_root.add_child(_ult_dim)
	_ult_sweep = ColorRect.new()
	_ult_sweep.name = "Sweep"
	_ult_sweep.position = Vector2(0, 150)
	_ult_sweep.size = Vector2(W, 420)
	_ult_sweep.color = Color(1.0, 0.5, 0.1, 0.35)
	_ult_sweep.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ult_root.add_child(_ult_sweep)
	_ult_lines = Control.new()
	_ult_lines.name = "SpeedLines"
	_ult_lines.position = Vector2.ZERO
	_ult_lines.size = Vector2(W, H)
	_ult_lines.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ult_lines.draw.connect(_draw_speed_lines)
	_ult_root.add_child(_ult_lines)
	# fallback: colored block + enlarged portrait (used when ui/cutins/{id}.png is missing)
	_ult_fallback_bg = Panel.new()
	_ult_fallback_bg.name = "FallbackBg"
	_ult_fallback_bg.position = Vector2(128, 54)
	_ult_fallback_bg.size = Vector2(1024, 500)
	_ult_fallback_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ult_root.add_child(_ult_fallback_bg)
	_ult_fallback_portrait = TextureRect.new()
	_ult_fallback_portrait.position = Vector2(40, 50)
	_ult_fallback_portrait.size = Vector2(400, 400)
	_ult_fallback_portrait.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_ult_fallback_portrait.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_ult_fallback_portrait.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ult_fallback_bg.add_child(_ult_fallback_portrait)
	_ult_img = TextureRect.new()
	_ult_img.name = "Cutin"
	_ult_img.position = Vector2(128, 54)
	_ult_img.size = Vector2(1024, 500)
	_ult_img.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_ult_img.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_ult_img.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ult_root.add_child(_ult_img)
	_ult_tag_bg = Panel.new()
	_ult_tag_bg.name = "UltTagBg"
	_ult_tag_bg.position = Vector2(W * 0.5 - 96, 14)
	_ult_tag_bg.size = Vector2(192, 42)
	_ult_tag_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ult_root.add_child(_ult_tag_bg)
	_ult_title_lbl = _label(_ult_root, "ULTIMATE", Vector2(0, 15), Vector2(W, 40), 26, Color(1, 1, 1), HORIZONTAL_ALIGNMENT_CENTER, VERTICAL_ALIGNMENT_CENTER, Color(0.03, 0.03, 0.1), 8, Color(0, 0, 0, 0.0), 0, 1)
	_ult_name_lbl = _label(_ult_root, "全知检索", Vector2(0, 558), Vector2(W, 68), 58, COL_GOLD, HORIZONTAL_ALIGNMENT_CENTER, VERTICAL_ALIGNMENT_CENTER, Color(0.08, 0.04, 0.02), 14, Color(0, 0, 0, 0.6), 8, 0)
	_ult_sub_lbl = _label(_ult_root, "", Vector2(0, 646), Vector2(W, 38), 22, Color(1, 1, 1), HORIZONTAL_ALIGNMENT_CENTER, VERTICAL_ALIGNMENT_CENTER, Color(0.06, 0.04, 0.12), 8, Color(0, 0, 0, 0.5), 4, 0)


func _cutin_tex(id: String) -> Texture2D:
	if _portrait_cache.has("cutin_" + id):
		return _portrait_cache["cutin_" + id]
	var tex: Texture2D = null
	var path: String = ProjectSettings.globalize_path("res://ui/cutins/%s.png" % id)
	if FileAccess.file_exists(path):
		var img: Image = Image.load_from_file(path)
		if img != null and not img.is_empty():
			tex = ImageTexture.create_from_image(img)
	_portrait_cache["cutin_" + id] = tex
	return tex


func show_ult_cutin(hero_id_v: String, hero: Dictionary, dur: float) -> void:
	if _ult_root == null:
		return
	_ult_cutin_active = true
	_ult_cutin_id = hero_id_v
	_ult_cutin_t = dur
	_ult_cutin_dur = maxf(dur, 0.3)
	var hc: Color = hero.get("color", Color(1.0, 0.45, 0.08))
	var ac: Color = hero.get("accent", Color(0.1, 0.85, 1.0))
	_ult_cutin_color = hc
	_ult_line_seed = int(Time.get_ticks_msec() % 997) + hero_id_v.length() * 13
	var tex: Texture2D = _cutin_tex(hero_id_v)
	_ult_img.texture = tex
	_ult_img.visible = tex != null
	_ult_fallback_bg.visible = tex == null
	if tex == null:
		_ult_fallback_bg.add_theme_stylebox_override("panel", _style(Color(hc.r * 0.35, hc.g * 0.35, hc.b * 0.35, 0.9), ac, 4, 28, Color(hc.r, hc.g, hc.b, 0.6), 30))
		_ult_fallback_portrait.texture = _portrait(hero_id_v)
		_ult_fallback_portrait.position = Vector2(60, 50)
		_ult_fallback_portrait.size = Vector2(400, 400)
	_ult_sweep.color = Color(hc.r, hc.g, hc.b, 0.45)
	_ult_tag_bg.add_theme_stylebox_override("panel", _style(Color(0.03, 0.03, 0.08, 0.88), Color(ac.r, ac.g, ac.b, 0.9), 2, 14, Color(hc.r, hc.g, hc.b, 0.4), 8))
	# the cut-in itself carries the voice line: keep the bottom subtitle strip out of the way
	if _sub_panel != null:
		_sub_panel.visible = false
	subtitle_t = 0.0
	_ult_name_lbl.text = Cfg.hero_ult_name(hero)
	_ult_name_lbl.add_theme_color_override("font_color", hc.lightened(0.4))
	_ult_title_lbl.add_theme_color_override("font_color", ac.lightened(0.3))
	_ult_sub_lbl.text = str(Cfg.VOICE_LINES.get(hero_id_v, {}).get("ult", ""))
	_ult_root.visible = true
	_ult_root.modulate.a = 1.0
	_ult_lines.queue_redraw()


func is_ult_cutin_active() -> bool:
	return _ult_cutin_active


func set_ult_cutin(hero_id_v: String, dur: float) -> void:
	# compatibility helper: "" hides
	if hero_id_v == "" or dur <= 0.0:
		_ult_cutin_active = false
		_ult_cutin_t = 0.0
		if _ult_root != null:
			_ult_root.visible = false


func show_ult_subtitle(text: String) -> void:
	if _ult_sub_lbl != null and text != "":
		_ult_sub_lbl.text = text


func _tick_ult_cutin(dt: float) -> void:
	if not _ult_cutin_active or _ult_root == null:
		return
	_ult_cutin_t = maxf(0.0, _ult_cutin_t - dt)
	var u: float = 1.0 - clampf(_ult_cutin_t / _ult_cutin_dur, 0.0, 1.0)
	# slide in from the right with overshoot (0..0.18), hold, slide out left (0.82..1.0)
	var slide: float = 0.0
	var alpha: float = 1.0
	if u < 0.16:
		var k: float = u / 0.16
		slide = (1.0 - ease(k, 0.35)) * 1400.0
	elif u > 0.80:
		var k2: float = (u - 0.80) / 0.20
		slide = -ease(k2, 2.0) * 1500.0
		alpha = 1.0 - k2 * 0.6
	if u > 0.94:
		alpha = clampf((1.0 - u) / 0.06, 0.0, 1.0)
	_ult_root.modulate.a = alpha
	_ult_dim.color = Color(0.01, 0.01, 0.04, 0.55 * clampf(u / 0.12, 0.0, 1.0))
	_ult_sweep.position.x = -W + fmod(u * 2.6, 1.0) * (W * 2.0)
	_ult_img.position.x = 128.0 + slide
	_ult_fallback_bg.position.x = 128.0 + slide
	_ult_title_lbl.position.x = slide
	_ult_img.position.y = 54.0
	_ult_fallback_bg.position.y = 54.0
	_ult_tag_bg.position.x = W * 0.5 - 96 + slide
	_ult_name_lbl.position.x = slide * 0.6
	_ult_sub_lbl.position.x = slide * 0.4
	var pop: float = 1.0 + 0.12 * sin(clampf(u / 0.16, 0.0, 1.0) * PI)
	_ult_name_lbl.pivot_offset = Vector2(W * 0.5, 42)
	_ult_name_lbl.scale = Vector2(pop, pop)
	if _ult_lines != null:
		_ult_lines.queue_redraw()
	if _ult_cutin_t <= 0.0:
		_ult_cutin_active = false
		_ult_root.visible = false
		_ult_img.texture = null


func _draw_speed_lines() -> void:
	# radial anime speed lines around the cut-in
	if _ult_lines == null:
		return
	var c: Vector2 = Vector2(W * 0.5, H * 0.5)
	var rng := RandomNumberGenerator.new()
	rng.seed = _ult_line_seed
	var col: Color = _ult_cutin_color.lightened(0.25)
	for i in 46:
		var a: float = TAU * float(i) / 46.0 + rng.randf_range(-0.05, 0.05)
		var r0: float = rng.randf_range(300.0, 420.0)
		var r1: float = 760.0
		var p0: Vector2 = c + Vector2(cos(a), sin(a)) * r0
		var p1: Vector2 = c + Vector2(cos(a), sin(a)) * r1
		var wd: float = rng.randf_range(1.5, 5.0)
		_ult_lines.draw_line(p0, p1, Color(col.r, col.g, col.b, 0.35), wd, true)


# ---------------------------------------------------------------- active ult filter (starfield / electric etc.)

func set_ult_filter(id: String, on: bool, dur: float = 0.0) -> void:
	_ult_filter_id = id if on else ""
	_ult_filter_on = on
	_filter_t = 0.0
	if _filter_overlay == null:
		return
	if not on:
		_filter_overlay.color = Color(0, 0, 0, 0)
		if _filter_shader_rect != null:
			_filter_shader_rect.visible = false
		return
	var hc: Color = _hero_color
	# shader-based starfield for luna; simple tinted vignette for others
	if _filter_shader_rect != null and _filter_mat != null and id == "luna":
		_filter_shader_rect.visible = true
		_filter_mat.set_shader_parameter("tint", hc)
		_filter_mat.set_shader_parameter("intensity", 0.85)
		_filter_overlay.color = Color(0.25, 0.1, 0.5, 0.0)
	else:
		if _filter_shader_rect != null:
			_filter_shader_rect.visible = false
		var a: float = 0.0
		match id:
			"nova":
				a = 0.10
			"mira":
				a = 0.10
			"volt":
				a = 0.12
			"echo":
				a = 0.12
			"blaze":
				a = 0.08
		_filter_overlay.color = Color(hc.r, hc.g, hc.b, a)


func is_ult_filter_on() -> bool:
	return _ult_filter_on


func _tick_ult_filter(dt: float) -> void:
	if not _ult_filter_on or _filter_overlay == null:
		return
	_filter_t += dt
	if _ult_filter_id == "echo":
		# expanding sound rings
		_filter_overlay.color = Color(_hero_color.r, _hero_color.g, _hero_color.b, 0.10 + 0.06 * sin(_filter_t * 6.0))
	elif _ult_filter_id == "volt":
		_filter_overlay.color = Color(_hero_color.r, _hero_color.g, _hero_color.b, 0.08 + 0.05 * absf(sin(_filter_t * 23.0)))
	elif _ult_filter_id == "luna":
		if _filter_mat != null and _filter_shader_rect != null and _filter_shader_rect.visible:
			_filter_mat.set_shader_parameter("time", _filter_t)


# ---------------------------------------------------------------- still moment (cinema still)

func _build_still() -> void:
	_still_root = Control.new()
	_still_root.name = "StillMoment"
	_still_root.position = Vector2.ZERO
	_still_root.size = Vector2(W, H)
	_still_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_still_root.visible = false
	_still_root.process_mode = Node.PROCESS_MODE_PAUSABLE
	root.add_child(_still_root)
	# frame: centered upper area, ~58% of the screen width (16:9)
	var fw: float = 760.0
	var fh: float = fw * 9.0 / 16.0   # 427.5
	var fx: float = (W - fw) * 0.5     # 260
	var fy: float = STILL_FRAME_Y
	_still_frame = Control.new()
	_still_frame.name = "Frame"
	_still_frame.position = Vector2(fx, fy)
	_still_frame.size = Vector2(fw, fh)
	_still_frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_still_root.add_child(_still_frame)
	# black letterbox bars above/below (cinema scope)
	_rect(_still_root, Rect2(fx - 14, fy - 16, fw + 28, 16), Color(0.0, 0.0, 0.0, 0.92), "BarTop")
	_rect(_still_root, Rect2(fx - 14, fy + fh, fw + 28, 16), Color(0.0, 0.0, 0.0, 0.92), "BarBottom")
	# image (clipped inside frame)
	_still_clip = Control.new()
	_still_clip.name = "Clip"
	_still_clip.position = Vector2(0, 0)
	_still_clip.size = Vector2(fw, fh)
	_still_clip.clip_contents = true
	_still_clip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_still_frame.add_child(_still_clip)
	_still_tex = TextureRect.new()
	_still_tex.name = "StillImage"
	_still_tex.position = Vector2(0, 0)
	_still_tex.size = Vector2(fw, fh)
	_still_tex.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_still_tex.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	_still_tex.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_still_clip.add_child(_still_tex)
	# fallback text card (v1-style) when no still image exists
	_still_fallback = Panel.new()
	_still_fallback.name = "FallbackCard"
	_still_fallback.position = Vector2(0, 0)
	_still_fallback.size = Vector2(fw, fh)
	_still_fallback.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_still_frame.add_child(_still_fallback)
	_still_fallback_line = _label(_still_fallback, "", Vector2(20, 40), Vector2(fw - 40, fh - 80), 34, Color(1.0, 0.95, 0.8), HORIZONTAL_ALIGNMENT_CENTER, VERTICAL_ALIGNMENT_CENTER, Color(0.05, 0.04, 0.1), 8, Color(0, 0, 0, 0.0), 0, 1, true)
	_still_fallback_line.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	# film grain / grade overlay
	_still_grade = ColorRect.new()
	_still_grade.name = "Grade"
	_still_grade.position = Vector2(0, 0)
	_still_grade.size = Vector2(fw, fh)
	_still_grade.color = Color(1.0, 0.9, 0.7, 0.06)
	_still_grade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_still_frame.add_child(_still_grade)
	# sprocket holes on left/right film edges
	_still_holes_l = Control.new()
	_still_holes_l.name = "HolesL"
	_still_holes_l.position = Vector2(0, 0)
	_still_holes_l.size = Vector2(22, fh)
	_still_holes_l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_still_holes_l.draw.connect(_draw_sprockets.bind(_still_holes_l))
	_still_frame.add_child(_still_holes_l)
	_still_holes_r = Control.new()
	_still_holes_r.name = "HolesR"
	_still_holes_r.position = Vector2(fw - 22, 0)
	_still_holes_r.size = Vector2(22, fh)
	_still_holes_r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_still_holes_r.draw.connect(_draw_sprockets.bind(_still_holes_r))
	_still_frame.add_child(_still_holes_r)
	# warm edge vignette on the still
	_still_vignette = ColorRect.new()
	_still_vignette.name = "Vignette"
	_still_vignette.position = Vector2(0, 0)
	_still_vignette.size = Vector2(fw, fh)
	_still_vignette.color = Color(0.05, 0.03, 0.08, 0.22)
	_still_vignette.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_still_frame.add_child(_still_vignette)
	# captions below the frame: movie title, full English line with highlighted answer, translation
	_still_movie = _label(_still_root, "", Vector2(fx, fy + fh + 16), Vector2(fw, 26), 16, Color(1.0, 0.86, 0.5), HORIZONTAL_ALIGNMENT_CENTER, VERTICAL_ALIGNMENT_CENTER, Color(0.03, 0.03, 0.08), 5, Color(0, 0, 0, 0.5), 4)
	_still_line = _rtl(_still_root, Rect2(fx - 40, fy + fh + 43, fw + 80, 44), 32, true, true)
	_still_line.fit_content = false
	_still_trans = _label(_still_root, "", Vector2(fx - 40, fy + fh + 87), Vector2(fw + 80, 28), 19, Color(0.92, 0.95, 1.0), HORIZONTAL_ALIGNMENT_CENTER, VERTICAL_ALIGNMENT_CENTER, Color(0.02, 0.03, 0.08), 5, Color(0, 0, 0, 0.4), 3)
	# soft dark scrim behind captions so they read over the scene
	_still_frame.visible = true


func _draw_sprockets(ctrl: Control) -> void:
	# film sprocket holes: dark strip with rounded light holes
	var h: float = ctrl.size.y
	ctrl.draw_rect(Rect2(0, 0, ctrl.size.x, h), Color(0.02, 0.02, 0.03, 0.96))
	var step: float = 26.0
	var y: float = 8.0
	while y + 14.0 < h:
		ctrl.draw_rect(Rect2(5, y, 12, 14), Color(0.80, 0.78, 0.70, 0.85))
		y += step


func _still_tex_for(qid: String) -> Texture2D:
	if _still_tex_cache.has(qid):
		return _still_tex_cache[qid]
	var tex: Texture2D = null
	var path: String = "res://assets/stills/%s.jpg" % qid
	if FileAccess.file_exists(path):
		var img: Image = Image.load_from_file(ProjectSettings.globalize_path(path))
		if img != null and not img.is_empty():
			tex = ImageTexture.create_from_image(img)
	_still_tex_cache[qid] = tex
	return tex


func show_still(q: Dictionary, tex: Texture2D, has_image: bool, dur: float, hero: Dictionary) -> void:
	if _still_root == null:
		return
	_still_quote = q
	_still_hero = hero
	_still_has_img = has_image and tex != null
	_still_t = 0.0
	_still_dur = maxf(dur, 0.8)
	_still_active = true
	_still_pop_t = 0.26
	_still_root.visible = true
	_still_root.modulate.a = 1.0
	# hide the bottom subtitle strip while the still is showing
	if _sub_panel != null:
		_sub_panel.visible = false
	subtitle_t = 0.0
	var hc: Color = hero.get("color", Color(1.0, 0.45, 0.08))
	var ans: String = str(q.get("answer", ""))
	var line: String = str(q.get("line", ""))
	var parts: PackedStringArray = line.split("___")
	var before: String = parts[0] if parts.size() > 0 else line
	var after: String = parts[1] if parts.size() > 1 else ""
	var ans_col: String = hc.lightened(0.35).to_html(false)
	_still_line.text = "[center]%s[b][color=#%s]%s[/color][/b]%s[/center]" % [_esc(before), ans_col, _esc(ans), _esc(after)]
	_still_line.fit_content = false
	_still_movie.text = "《%s》 %s · %d" % [str(q.get("movie_cn", "")), str(q.get("movie_en", "")), int(q.get("year", 0))]
	_still_trans.text = str(q.get("translation", ""))
	_still_tex.texture = tex if _still_has_img else null
	_still_tex.visible = _still_has_img
	_still_fallback.visible = not _still_has_img
	_still_fallback.add_theme_stylebox_override("panel", _style(Color(0.05, 0.04, 0.11, 0.94), Color(hc.r, hc.g, hc.b, 0.9), 3, 18, Color(hc.r, hc.g, hc.b, 0.35), 18))
	if not _still_has_img:
		_still_fallback_line.text = Quotes_answer_in_line(q)
		_still_fallback_line.add_theme_color_override("font_color", Color(1.0, 0.95, 0.8))
	_still_grade.color = Color(1.0, 0.9, 0.7, 0.05 if _still_has_img else 0.0)
	_still_vignette.visible = _still_has_img
	_still_holes_l.visible = _still_has_img
	_still_holes_r.visible = _still_has_img
	# smaller caption stack when the image is missing (card itself carries the sentence)
	_still_line.visible = _still_has_img
	_still_root.modulate.a = 1.0
	_still_holes_l.queue_redraw()
	_still_holes_r.queue_redraw()
	_apply_still_pose(0.0)


var _still_quotes_ref = preload("res://scripts/quotes_data.gd")


func Quotes_answer_in_line(q: Dictionary) -> String:
	return _still_quotes_ref.answer_in_line(q)


func is_still_active() -> bool:
	return _still_active and _still_root != null and _still_root.visible


func still_frame_rect() -> Rect2:
	if _still_frame == null:
		return Rect2()
	return Rect2(_still_frame.position, _still_frame.size)


func _apply_still_pose(u: float) -> void:
	# Ken Burns: slow zoom + pan on the still image; pop-in scale on the whole frame.
	var fw: float = _still_frame.size.x
	var fh: float = _still_frame.size.y
	var kb: float = clampf(u, 0.0, 1.0)
	var z: float = 1.06 + 0.10 * kb
	var px: float = lerpf(-0.025, 0.02, kb) * fw
	var py: float = lerpf(0.015, -0.015, kb) * fh
	if _still_has_img:
		# expand the TextureRect around the center so zoom/pan never reveals a border
		var sz: Vector2 = Vector2(fw, fh) * z
		_still_tex.pivot_offset = Vector2(fw, fh) * 0.5
		_still_tex.size = sz
		_still_tex.position = Vector2((fw - sz.x) * 0.5 + px, (fh - sz.y) * 0.5 + py)
	else:
		_still_tex.size = Vector2(fw, fh)
		_still_tex.position = Vector2.ZERO
	# pop-in: white flash fades out while the frame scales from 1.12 → 1.0
	if _still_pop_t > 0.0:
		var k: float = 1.0 - clampf(_still_pop_t / 0.26, 0.0, 1.0)
		var sc: float = lerpf(1.12, 1.0, ease(k, 0.3))
		_still_frame.pivot_offset = Vector2(fw, fh) * 0.5
		_still_frame.scale = Vector2(sc, sc)
		_still_frame.position = Vector2((W - fw) * 0.5, STILL_FRAME_Y)
		_still_frame.modulate = Color(1.0 + 1.4 * (1.0 - k), 1.0 + 1.4 * (1.0 - k), 1.0 + 1.4 * (1.0 - k), 1.0)
	else:
		_still_frame.scale = Vector2.ONE
		_still_frame.modulate = Color(1, 1, 1, 1)
	# fade out in the last 12 %
	var a: float = 1.0
	if u > 0.88:
		a = clampf((1.0 - u) / 0.12, 0.0, 1.0)
	_still_root.modulate.a = a


func tick_still(dt: float) -> void:
	if not _still_active or _still_root == null:
		return
	_still_t += dt
	_still_pop_t = maxf(0.0, _still_pop_t - dt)
	_apply_still_pose(_still_t / maxf(_still_dur, 0.01))


func hide_still() -> void:
	_still_active = false
	_still_t = 0.0
	if _still_root != null:
		_still_root.visible = false
		_still_root.modulate.a = 1.0
	if _still_frame != null:
		_still_frame.scale = Vector2.ONE
		_still_frame.modulate = Color(1, 1, 1, 1)
	if _still_tex != null:
		_still_tex.texture = null


func show_quote_line(line: String, translation: String, dur: float) -> void:
	# Caption used on RESOLVED for a correct hit (subtitle strip shows the English line).
	last_subtitle_text = line


# ---------------------------------------------------------------- per-frame tick additions

func _tick_v2(dt: float) -> void:
	_tick_floaters(dt)
	_tick_ult_cutin(dt)
	_tick_ult_filter(dt)
	if _hitmarker_t > 0.0:
		_hitmarker_t = maxf(0.0, _hitmarker_t - dt)
		if _top_marker != null:
			_top_marker.queue_redraw()
	if _combo_pop_t > 0.0:
		_combo_pop_t = maxf(0.0, _combo_pop_t - dt)
		if _hud_combo_lbl != null:
			var k: float = _combo_pop_t / 0.22
			_hud_combo_lbl.pivot_offset = Vector2(74, 13)
			var sc: float = 1.0 + 0.35 * sin(k * PI)
			_hud_combo_lbl.scale = Vector2(sc, sc)
	if _combo_break_t > 0.0:
		_combo_break_t = maxf(0.0, _combo_break_t - dt)
		if _hud_combo_lbl != null:
			var k2: float = _combo_break_t / 0.45
			_hud_combo_lbl.position.x = sin(_combo_break_t * 70.0) * 6.0 * k2
			_hud_combo_lbl.add_theme_color_override("font_color", COL_RED if k2 > 0.0 else (COL_GOLD if main.combo > 0 else COL_DIM))
			if _combo_break_t <= 0.0:
				_hud_combo_lbl.position.x = 0.0
	if _ult_ready_flash_t > 0.0:
		_ult_ready_flash_t = maxf(0.0, _ult_ready_flash_t - dt)
		if _hud_ult_panel != null:
			_hud_ult_panel.modulate.a = 0.6 + 0.4 * absf(sin(_ult_ready_flash_t * 10.0))
			if _ult_ready_flash_t <= 0.0:
				_hud_ult_panel.modulate.a = 1.0
	if _hurt_t > 0.0:
		_hurt_t = maxf(0.0, _hurt_t - dt)
		if _hurt_flash != null:
			var hu: float = _hurt_t / 0.5
			_hurt_flash.color = Color(1.0, 0.10, 0.08, 0.26 * hu)
			# pulse the vignette scale for a shake feel
			_hurt_flash.position = Vector2(sin(_hurt_t * 80.0) * 8.0 * hu, cos(_hurt_t * 67.0) * 6.0 * hu)
			if _hurt_vignette != null:
				_hurt_vignette.modulate = Color(1.0, 0.15, 0.10, 0.85 * hu)
				_hurt_vignette.position = _hurt_flash.position
			if _hurt_t <= 0.0:
				_hurt_flash.color = Color(1.0, 0.1, 0.08, 0.0)
				_hurt_flash.position = Vector2.ZERO
				if _hurt_vignette != null:
					_hurt_vignette.modulate = Color(1.0, 0.15, 0.10, 0.0)
	if _shield_fx_t > 0.0:
		_shield_fx_t = maxf(0.0, _shield_fx_t - dt)
	if _bullet_fx_t > 0.0:
		_bullet_fx_t = maxf(0.0, _bullet_fx_t - dt)
	if _filter_shader_rect != null and _filter_shader_rect.visible:
		_filter_t += dt
		if _filter_mat != null and _ult_filter_id == "luna":
			_filter_mat.set_shader_parameter("time", _filter_t)
	# crosshair hover state
	if main != null and main.has_method("debug_state_name"):
		var hov: bool = false
		if int(main.state) == 1 and int(main.round_phase) == 1:
			hov = int(main.hover_word_idx) >= 0
		set_crosshair_hover(hov)


# ================================================================ TITLE

func _build_title() -> void:
	title_root = Control.new()
	title_root.name = "Title"
	title_root.position = Vector2.ZERO
	title_root.size = Vector2(W, H)
	title_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(title_root)
	var t := title_root
	# left dark gradient scrim so the left column text reads over the bright stage
	var scrim := _rect(t, Rect2(0, 0, 880, 720), Color(0.012, 0.016, 0.055, 0.40), "Scrim")
	scrim.visible = true
	# top-left: current hero card
	var card := _panel(t, Rect2(22, 16, 330, 146), _style(Color(0.03, 0.05, 0.11, 0.86), Color(0.42, 0.52, 0.9, 0.55), 1, 18, Color(0, 0, 0, 0.4), 10), "HeroCard")
	_rect(card, Rect2(10, 10, 104, 104), Color(0.08, 0.12, 0.24, 0.95), "PortraitBg")
	_title_hero_portrait = TextureRect.new()
	_title_hero_portrait.position = Vector2(10, 10)
	_title_hero_portrait.size = Vector2(104, 104)
	_title_hero_portrait.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_title_hero_portrait.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_title_hero_portrait.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.add_child(_title_hero_portrait)
	_label(card, "当前角色  CURRENT HERO", Vector2(124, 8), Vector2(200, 22), 14, COL_DIM, HORIZONTAL_ALIGNMENT_LEFT, VERTICAL_ALIGNMENT_TOP, Color(0, 0, 0), 0, Color(0, 0, 0, 0), 0, 0)
	_title_hero_cn = _label(card, "诺瓦", Vector2(124, 26), Vector2(70, 34), 28, COL_TEXT)
	_title_hero_en = _label(card, "NOVA", Vector2(194, 32), Vector2(130, 26), 20, _accent, HORIZONTAL_ALIGNMENT_LEFT, VERTICAL_ALIGNMENT_TOP, Color(0, 0, 0), 0, Color(0, 0, 0, 0), 0, 1)
	_title_hero_title = _label(card, "万能助手", Vector2(124, 62), Vector2(200, 22), 16, COL_GOLD)
	_title_hero_trait = _label(card, "", Vector2(124, 90), Vector2(198, 44), 15, COL_DIM, HORIZONTAL_ALIGNMENT_LEFT, VERTICAL_ALIGNMENT_TOP, Color(0, 0, 0), 0, Color(0, 0, 0, 0), 0, 0, true)
	# top-right: best records
	var best := _panel(t, Rect2(928, 16, 330, 190), _style(Color(0.035, 0.03, 0.10, 0.86), Color(0.72, 0.42, 0.95, 0.55), 1, 18, Color(0, 0, 0, 0.4), 10), "BestCard")
	_label(best, "最佳纪录  BEST RECORD", Vector2(16, 8), Vector2(300, 22), 15, Color(0.82, 0.68, 1.0), HORIZONTAL_ALIGNMENT_LEFT, VERTICAL_ALIGNMENT_TOP, Color(0, 0, 0), 0, Color(0, 0, 0, 0), 0, 0)
	for i in Cfg.DIFFICULTY_IDS.size():
		var did: String = Cfg.DIFFICULTY_IDS[i]
		var d: Dictionary = Cfg.DIFFICULTY[did]
		var y: float = 36.0 + float(i) * 32.0
		var dc: Color = d["color"]
		var tag := _label(best, str(d["cn"]), Vector2(16, y), Vector2(70, 26), 18, dc)
		var vl := _label(best, "0", Vector2(96, y - 1), Vector2(120, 28), 22, COL_TEXT, HORIZONTAL_ALIGNMENT_RIGHT, VERTICAL_ALIGNMENT_TOP, Color(0, 0, 0), 0, Color(0, 0, 0, 0), 0, 1)
		var en := _label(best, str(d["en"]), Vector2(226, y + 4), Vector2(90, 20), 13, COL_DIM, HORIZONTAL_ALIGNMENT_RIGHT, VERTICAL_ALIGNMENT_TOP, Color(0, 0, 0), 0, Color(0, 0, 0, 0), 0, 1)
		_title_best_labels[did] = vl
	_title_learned = _label(best, "台词图鉴  0 / 36", Vector2(16, 134), Vector2(300, 22), 15, COL_DIM)
	_label(best, "最高连击 / 已学会台词", Vector2(16, 158), Vector2(300, 22), 13, Color(0.55, 0.62, 0.8))
	# title block (centered on the left 62% of the screen so the 3D muse on the right stays visible)
	# soft dark glass plate behind the title block so the logo reads over the bright stage
	_panel(t, Rect2(14, 168, 828, 170), _style(Color(0.02, 0.03, 0.09, 0.74), Color(0.30, 0.55, 1.0, 0.25), 1, 28, Color(0, 0, 0, 0.0), 0), "TitlePlate")
	_title_glow = _label(t, "WORD SHOT", Vector2(0, 180), Vector2(860, 130), 100, Color(0.25, 0.80, 1.0, 0.55), HORIZONTAL_ALIGNMENT_CENTER, VERTICAL_ALIGNMENT_CENTER, Color(0.1, 0.4, 1.0, 0.30), 22, Color(0, 0, 0, 0), 0, 1)
	_title_glow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_title_main = _label(t, "WORD SHOT", Vector2(0, 174), Vector2(860, 130), 100, Color(0.96, 0.98, 1.0), HORIZONTAL_ALIGNMENT_CENTER, VERTICAL_ALIGNMENT_CENTER, Color(0.06, 0.20, 0.52), 10, Color(0.02, 0.04, 0.16, 0.9), 10, 1)
	# Chinese title line: 台词射击 with neon bars
	_title_sub_cn = _label(t, "台 词 射 击", Vector2(0, 262), Vector2(860, 56), 46, COL_GOLD, HORIZONTAL_ALIGNMENT_CENTER, VERTICAL_ALIGNMENT_CENTER, Color(0.28, 0.12, 0.02), 10, Color(0, 0, 0, 0.6), 6)
	_title_tagline = _label(t, "英语电影台词填空 · 第一人称 3D 射击靶场", Vector2(0, 316), Vector2(860, 30), 20, Color(0.86, 0.90, 1.0), HORIZONTAL_ALIGNMENT_CENTER, VERTICAL_ALIGNMENT_CENTER, Color(0.02, 0.03, 0.1), 5)
	# decorative lines
	_rect(t, Rect2(300, 306, 260, 2), Color(1.0, 0.62, 0.2, 0.75), "TitleLineL")
	_rect(t, Rect2(300, 306, 260, 2), Color(1.0, 0.62, 0.2, 0.0), "TitleLineL2")
	_rect(t, Rect2(270, 200, 320, 3), Color(0.2, 0.85, 1.0, 0.0), "TitleLine")
	# difficulty selector row: 3 pill buttons
	var dy: float = 366.0
	_label(t, "难度", Vector2(180, dy + 4), Vector2(58, 30), 20, COL_DIM, HORIZONTAL_ALIGNMENT_RIGHT, VERTICAL_ALIGNMENT_TOP, Color(0.02, 0.03, 0.1), 4)
	for i in Cfg.DIFFICULTY_IDS.size():
		var did: String = Cfg.DIFFICULTY_IDS[i]
		var d: Dictionary = Cfg.DIFFICULTY[did]
		var b := Button.new()
		b.name = "Diff_" + did
		b.position = Vector2(250 + float(i) * 134.0, dy)
		b.size = Vector2(124, 38)
		b.focus_mode = Control.FOCUS_NONE
		b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		b.add_theme_font_override("font", font_cn)
		b.add_theme_font_size_override("font_size", 18)
		b.pressed.connect(_on_diff_button.bind(did))
		t.add_child(b)
		_title_diff_btns.append({"id": did, "btn": b, "color": d["color"]})
	_title_diff_btns[0]["btn"].text = ""
	# start button
	_btn_start = _button(t, "▶  按 Enter / 空格 / 点击 开始", Rect2(210, 446, 440, 66), true, 23, Color(0.10, 0.85, 1.0))
	_btn_start.pressed.connect(func(): start_requested.emit())
	_btn_select = _button(t, "选择角色  (C)", Rect2(250, 524, 210, 44), false, 19, Color(0.10, 0.85, 1.0))
	_btn_select.pressed.connect(func(): select_open_requested.emit())
	_btn_collection = _button(t, "台词图鉴  (G)", Rect2(474, 524, 200, 44), false, 19, Color(0.85, 0.6, 1.0))
	_btn_collection.pressed.connect(func(): collection_open_requested.emit())
	# bottom hint bar
	var hint_panel := _panel(t, Rect2(40, 596, 780, 44), _style(Color(0.03, 0.04, 0.10, 0.82), Color(0.40, 0.50, 0.85, 0.45), 1, 14, Color(0, 0, 0, 0.3), 6), "HintBar")
	_label(hint_panel, "鼠标 瞄准    左键 开火    F / 右键 大招    R 换弹    Esc 暂停    Enter / 空格 确认 · 跳过", Vector2(0, 0), Vector2(780, 44), 17, Color(0.9, 0.94, 1.0), HORIZONTAL_ALIGNMENT_CENTER, VERTICAL_ALIGNMENT_CENTER)
	_title_hint = _label(t, "30+ 部经典电影台词 · 6 名 AI 拟人少女 · 8 回合通关", Vector2(40, 650), Vector2(760, 26), 15, Color(0.70, 0.78, 0.96), HORIZONTAL_ALIGNMENT_CENTER, VERTICAL_ALIGNMENT_CENTER, Color(0.02, 0.03, 0.1), 4)
	_label(t, "WORD SHOT v2.0 · Godot 4.8", Vector2(40, 690), Vector2(260, 22), 12, Color(0.5, 0.58, 0.78, 0.85))


func _diff_pill_style(active: bool, col: Color) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	if active:
		sb.bg_color = Color(col.r * 0.30, col.g * 0.30, col.b * 0.30, 0.95)
		sb.border_color = col
		sb.shadow_color = Color(col.r, col.g, col.b, 0.55)
		sb.shadow_size = 10
	else:
		sb.bg_color = Color(0.06, 0.08, 0.15, 0.9)
		sb.border_color = Color(col.r, col.g, col.b, 0.4)
		sb.shadow_size = 0
	sb.set_border_width_all(2 if active else 1)
	sb.set_corner_radius_all(19)
	sb.anti_aliasing = true
	sb.content_margin_left = 8.0
	sb.content_margin_right = 8.0
	sb.content_margin_top = 4.0
	sb.content_margin_bottom = 4.0
	return sb


func apply_hero(hero: Dictionary) -> void:
	_hero = hero
	_accent = hero.get("accent", Color(0.10, 0.85, 1.0))
	_hero_color = hero.get("color", Color(1.0, 0.45, 0.08))
	if _title_hero_portrait == null:
		return
	var hid: String = str(hero.get("id", "nova"))
	var tex: Texture2D = _portrait(hid)
	_title_hero_portrait.texture = tex
	_title_hero_cn.text = str(hero.get("cn", ""))
	_title_hero_en.text = str(hero.get("en", ""))
	_title_hero_en.add_theme_color_override("font_color", _accent)
	_title_hero_title.text = str(hero.get("title", ""))
	_title_hero_title.add_theme_color_override("font_color", _hero_color.lightened(0.25))
	_title_hero_trait.text = str(hero.get("tagline", ""))
	# hud mini card
	_hud_hero_portrait.texture = tex
	_hud_hero_name.text = "%s %s · %s" % [str(hero.get("cn", "")), str(hero.get("en", "")), str(hero.get("title", ""))]
	_hud_hero_name.add_theme_color_override("font_color", _hero_color.lightened(0.3))
	_hud_hero_trait.text = str(hero.get("tagline", ""))
	_title_main.add_theme_color_override("font_shadow_color", Color(_accent.r, _accent.g, _accent.b, 0.25))
	if select_root != null and select_root.visible:
		set_select_hero(_sel_index, hero)


func apply_difficulty(difficulty: Dictionary) -> void:
	_difficulty = difficulty
	if title_root == null:
		return
	for e in _title_diff_btns:
		var active: bool = str(e["id"]) == str(difficulty.get("id", ""))
		var b: Button = e["btn"]
		var col: Color = e["color"]
		var d: Dictionary = Cfg.DIFFICULTY[str(e["id"])]
		b.text = "%s  %s" % [str(d["cn"]), str(d["en"])]
		b.add_theme_stylebox_override("normal", _diff_pill_style(active, col))
		b.add_theme_stylebox_override("hover", _diff_pill_style(true, col))
		b.add_theme_stylebox_override("pressed", _diff_pill_style(true, col))
		b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
		b.add_theme_color_override("font_color", Color(1, 1, 1) if active else Color(0.78, 0.84, 0.96))
		b.add_theme_color_override("font_hover_color", Color(1, 1, 1))
	if _hud_diff_lbl != null:
		_hud_diff_lbl.text = "%s %s · %d 词" % [str(difficulty.get("cn", "")), str(difficulty.get("en", "")), int(difficulty.get("word_count", 4))]


func _on_diff_button(did: String) -> void:
	diff_set_requested.emit(did)


func refresh_title(hero: Dictionary, difficulty: Dictionary, best_scores: Dictionary, learned_n: int) -> void:
	apply_hero(hero)
	apply_difficulty(difficulty)
	for did in Cfg.DIFFICULTY_IDS:
		var v: int = int(best_scores.get(did, 0))
		var l: Label = _title_best_labels.get(did, null)
		if l != null:
			l.text = ("%d" % v) if v > 0 else "—"
			l.add_theme_color_override("font_color", COL_GOLD if v > 0 else COL_DIM)
	_title_learned.text = "台词图鉴  %d / %d" % [learned_n, main.Quotes.count() if main != null else 36]
	_title_learned.add_theme_color_override("font_color", COL_GREEN if learned_n > 0 else COL_DIM)


# ================================================================ SELECT

func _build_select() -> void:
	select_root = Control.new()
	select_root.name = "Select"
	select_root.position = Vector2.ZERO
	select_root.size = Vector2(W, H)
	select_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(select_root)
	var s := select_root
	_label(s, "选择角色", Vector2(30, 14), Vector2(240, 46), 40, COL_TEXT, HORIZONTAL_ALIGNMENT_LEFT, VERTICAL_ALIGNMENT_CENTER, Color(0.04, 0.08, 0.22), 8)
	_label(s, "SELECT YOUR MUSE  ·  6 名 AI 拟人少女", Vector2(32, 58), Vector2(520, 24), 16, COL_CYAN, HORIZONTAL_ALIGNMENT_LEFT, VERTICAL_ALIGNMENT_TOP, Color(0, 0, 0), 0, Color(0, 0, 0, 0), 0, 1)
	_label(s, "← / → 或 A / D 切换  ·  点击卡片预览  ·  Enter 确认  ·  Esc 返回", Vector2(520, 24), Vector2(470, 26), 15, Color(0.82, 0.88, 1.0), HORIZONTAL_ALIGNMENT_RIGHT, VERTICAL_ALIGNMENT_CENTER, Color(0.02, 0.03, 0.1), 4)
	var btn_back := _button(s, "返回 Esc", Rect2(1000, 14, 130, 42), false, 18, Color(0.7, 0.78, 1.0))
	btn_back.pressed.connect(func(): select_cancelled.emit())
	var btn_ok := _button(s, "确认出战 Enter", Rect2(1138, 14, 118, 42), true, 16, _accent)
	btn_ok.pressed.connect(func(): select_confirmed.emit())
	# detail panel (left)
	var dp := _panel(s, Rect2(24, 86, 432, 448), _style(Color(0.03, 0.045, 0.105, 0.9), Color(0.42, 0.52, 0.9, 0.6), 1, 18, Color(0, 0, 0, 0.45), 12), "DetailPanel")
	_rect(dp, Rect2(14, 14, 140, 140), Color(0.07, 0.11, 0.22, 0.95), "PortraitBg")
	_sel_portrait = TextureRect.new()
	_sel_portrait.position = Vector2(14, 14)
	_sel_portrait.size = Vector2(140, 140)
	_sel_portrait.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_sel_portrait.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_sel_portrait.mouse_filter = Control.MOUSE_FILTER_IGNORE
	dp.add_child(_sel_portrait)
	_sel_cn = _label(dp, "诺瓦", Vector2(168, 10), Vector2(160, 48), 40, COL_TEXT, HORIZONTAL_ALIGNMENT_LEFT, VERTICAL_ALIGNMENT_TOP, Color(0.03, 0.06, 0.18), 6)
	_sel_en_title = _label(dp, "NOVA · 万能助手", Vector2(170, 62), Vector2(256, 26), 18, _accent, HORIZONTAL_ALIGNMENT_LEFT, VERTICAL_ALIGNMENT_TOP, Color(0, 0, 0), 0, Color(0, 0, 0, 0), 0, 0)
	_sel_tagline = _label(dp, "", Vector2(170, 92), Vector2(256, 24), 17, COL_GOLD)
	_sel_badge = _label(dp, "", Vector2(170, 122), Vector2(256, 24), 14, COL_GREEN)
	_sel_trait = _label(dp, "", Vector2(16, 160), Vector2(402, 42), 14, Color(0.88, 0.92, 1.0), HORIZONTAL_ALIGNMENT_LEFT, VERTICAL_ALIGNMENT_TOP, Color(0, 0, 0), 0, Color(0, 0, 0, 0), 0, 0, true)
	_sel_mods = _label(dp, "", Vector2(16, 206), Vector2(404, 22), 12, Color(0.62, 0.95, 1.0), HORIZONTAL_ALIGNMENT_LEFT, VERTICAL_ALIGNMENT_TOP, Color(0, 0, 0), 0, Color(0, 0, 0, 0), 0, 0)
	# stat rows: label + 5 segments + grade letter (compressed: 4 rows from y=234, step 33)
	for i in Cfg.STAT_KEYS.size():
		var y: float = 234.0 + float(i) * 33.0
		var lab := _label(dp, Cfg.STAT_LABELS[i], Vector2(18, y), Vector2(70, 28), 18, Color(0.86, 0.90, 1.0), HORIZONTAL_ALIGNMENT_LEFT, VERTICAL_ALIGNMENT_CENTER)
		var segs: Array = []
		for k in 5:
			var seg := Panel.new()
			seg.position = Vector2(96 + float(k) * 48.0, y + 5)
			seg.size = Vector2(40, 18)
			seg.mouse_filter = Control.MOUSE_FILTER_IGNORE
			dp.add_child(seg)
			segs.append(seg)
		var gl := _label(dp, "A", Vector2(344, y), Vector2(60, 28), 24, COL_TEXT, HORIZONTAL_ALIGNMENT_RIGHT, VERTICAL_ALIGNMENT_CENTER, Color(0, 0, 0), 0, Color(0, 0, 0, 0), 0, 0, 1)
		_sel_stat_rows.append({"segs": segs, "grade": gl})
	# ult info: below the stat rows, 2–3 wrapped lines (longest = echo), fully inside the panel
	_sel_ult = _label(dp, "", Vector2(16, 366), Vector2(404, 74), 12, COL_GOLD, HORIZONTAL_ALIGNMENT_LEFT, VERTICAL_ALIGNMENT_TOP)
	_sel_ult.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_sel_ult.add_theme_constant_override("line_spacing", 1)
	_sel_hint = _label(s, "实时 3D 预览 · 选中的角色会保存并在标题页与对局中出现", Vector2(470, 476), Vector2(520, 24), 14, Color(0.86, 0.90, 1.0), HORIZONTAL_ALIGNMENT_CENTER, VERTICAL_ALIGNMENT_CENTER, Color(0.02, 0.03, 0.1), 5)
	# 6 hero cards
	var cw: float = 192.0
	var gap: float = 10.0
	var x0: float = (W - (cw * 6.0 + gap * 5.0)) * 0.5
	for i in Cfg.HERO_IDS.size():
		var hid: String = Cfg.HERO_IDS[i]
		var hd: Dictionary = Cfg.ROSTER[hid]
		var rect := Rect2(x0 + float(i) * (cw + gap), 538, cw, 126)
		var b := Button.new()
		b.name = "Card_" + hid
		b.position = rect.position
		b.size = rect.size
		b.focus_mode = Control.FOCUS_NONE
		b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		b.pressed.connect(_on_card_pressed.bind(hid))
		s.add_child(b)
		# portrait
		var pr := TextureRect.new()
		pr.position = Vector2(8, 8)
		pr.size = Vector2(54, 54)
		pr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		pr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		pr.texture = _portrait(hid)
		pr.mouse_filter = Control.MOUSE_FILTER_IGNORE
		b.add_child(pr)
		var en := _label(b, str(hd["en"]), Vector2(66, 10), Vector2(120, 26), 18, (hd["accent"] as Color).lightened(0.15), HORIZONTAL_ALIGNMENT_LEFT, VERTICAL_ALIGNMENT_CENTER, Color(0, 0, 0), 0, Color(0, 0, 0, 0), 0, 1)
		var cn := _label(b, "%s · %s" % [str(hd["cn"]), str(hd["title"])], Vector2(66, 36), Vector2(124, 22), 13, COL_TEXT)
		var tg := _label(b, str(hd["tagline"]), Vector2(10, 74), Vector2(172, 44), 13, Color(0.72, 0.80, 0.96), HORIZONTAL_ALIGNMENT_LEFT, VERTICAL_ALIGNMENT_TOP, Color(0, 0, 0), 0, Color(0, 0, 0, 0), 0, 0, true)
		_sel_cards.append({"id": hid, "btn": b, "color": hd["color"], "accent": hd["accent"], "en": en, "cn": cn})


func _on_card_pressed(hid: String) -> void:
	hero_preview_requested.emit(hid)


func _card_style(selected: bool, col: Color, accent: Color) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	if selected:
		sb.bg_color = Color(accent.r * 0.16, accent.g * 0.16, accent.b * 0.18, 0.96)
		sb.border_color = accent
		sb.shadow_color = Color(accent.r, accent.g, accent.b, 0.55)
		sb.shadow_size = 14
		sb.set_border_width_all(3)
	else:
		sb.bg_color = Color(0.05, 0.065, 0.13, 0.92)
		sb.border_color = Color(col.r, col.g, col.b, 0.55)
		sb.shadow_size = 0
		sb.set_border_width_all(1)
	sb.set_corner_radius_all(14)
	sb.anti_aliasing = true
	return sb


func set_select_hero(index: int, hero: Dictionary) -> void:
	_sel_index = index
	_hero = hero
	var hid: String = str(hero.get("id", ""))
	var hc: Color = hero.get("color", Color(1.0, 0.45, 0.08))
	var ac: Color = hero.get("accent", Color(0.10, 0.85, 1.0))
	_sel_portrait.texture = _portrait(hid)
	_sel_cn.text = str(hero.get("cn", ""))
	_sel_cn.add_theme_color_override("font_color", hc.lightened(0.35))
	_sel_en_title.text = "%s · %s" % [str(hero.get("en", "")), str(hero.get("title", ""))]
	_sel_en_title.add_theme_color_override("font_color", ac.lightened(0.15))
	_sel_tagline.text = str(hero.get("tagline", ""))
	_sel_trait.text = str(hero.get("trait", ""))
	_sel_mods.text = _mods_summary(hero)
	_sel_badge.text = "所选角色" if hid == main.hero_id else ""
	if _sel_ult != null:
		var un: String = Cfg.hero_ult_name(hero)
		var ud: String = Cfg.hero_ult_desc(hero)
		var udur: float = Cfg.hero_ult_dur(hero)
		var dur_txt: String = ("%.0fs" % udur) if udur > 0.0 else "瞬发"
		_sel_ult.text = "大招 · %s（%s）：\n%s" % [un, dur_txt, ud]
		_sel_ult.add_theme_color_override("font_color", hc.lightened(0.35))
	var bars: Dictionary = hero.get("bars", {})
	var grades: Dictionary = hero.get("grades", {})
	for i in Cfg.STAT_KEYS.size():
		var key: String = Cfg.STAT_KEYS[i]
		var val: int = int(bars.get(key, 3))
		var row: Dictionary = _sel_stat_rows[i]
		var segs: Array = row["segs"]
		for k in segs.size():
			var sp: Panel = segs[k]
			var sb := StyleBoxFlat.new()
			if k < val:
				sb.bg_color = ac
				sb.shadow_color = Color(ac.r, ac.g, ac.b, 0.45)
				sb.shadow_size = 5
			else:
				sb.bg_color = Color(0.13, 0.17, 0.28, 0.95)
				sb.border_color = Color(0.30, 0.38, 0.60, 0.5)
				sb.set_border_width_all(1)
			sb.set_corner_radius_all(4)
			sp.add_theme_stylebox_override("panel", sb)
		var gl: Label = row["grade"]
		gl.text = str(grades.get(key, "-"))
		gl.add_theme_color_override("font_color", Cfg.grade_color(str(grades.get(key, "-"))))
	for e in _sel_cards:
		var selected: bool = str(e["id"]) == hid
		var b: Button = e["btn"]
		var col: Color = e["color"]
		var acc: Color = e["accent"]
		b.add_theme_stylebox_override("normal", _card_style(selected, col, acc))
		b.add_theme_stylebox_override("hover", _card_style(true, col, acc))
		b.add_theme_stylebox_override("pressed", _card_style(true, col, acc))
		b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())


func _mods_summary(hero: Dictionary) -> String:
	var m: Dictionary = Cfg.hero_mods(hero)
	return "HP%d · 弹匣%d · 换弹%.2fs · 得分×%.2f · 词速×%.2f · 护盾%d" % [int(m["hp"]), int(m["mag"]), float(m["reload_time"]), float(m["score_mul"]), float(m["slow_mul"]), int(m["shield"])]


# ================================================================ HUD

func _build_hud() -> void:
	hud_root = Control.new()
	hud_root.name = "HUD"
	hud_root.position = Vector2.ZERO
	hud_root.size = Vector2(W, H)
	hud_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(hud_root)
	var h := hud_root
	# full-screen flash (damage / shield)
	_hud_flash = _rect(h, Rect2(0, 0, W, H), Color(1.0, 0.15, 0.1, 0.0), "Flash")
	_hud_flash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# ---- top-center quote card
	_hud_quote_panel = _panel(h, Rect2(190, 10, 900, 148), _style(Color(0.025, 0.04, 0.10, 0.88), Color(0.35, 0.65, 1.0, 0.65), 2, 20, Color(0, 0, 0, 0.5), 14), "QuotePanel")
	_hud_round_pill = _panel(_hud_quote_panel, Rect2(18, 12, 130, 32), _style(Color(0.10, 0.24, 0.45, 0.95), Color(0.35, 0.82, 1.0, 0.9), 1, 16, Color(0, 0, 0, 0.25), 4), "RoundPill")
	_hud_round_lbl = _label(_hud_round_pill, "ROUND 1/8", Vector2(0, 0), Vector2(130, 32), 16, Color(0.86, 0.96, 1.0), HORIZONTAL_ALIGNMENT_CENTER, VERTICAL_ALIGNMENT_CENTER, Color(0, 0, 0), 0, Color(0, 0, 0, 0), 0, 1)
	_hud_movie = _label(_hud_quote_panel, "《The Wizard of Oz》 1939", Vector2(160, 12), Vector2(590, 32), 17, Color(0.82, 0.88, 1.0), HORIZONTAL_ALIGNMENT_RIGHT, VERTICAL_ALIGNMENT_CENTER, Color(0, 0, 0), 0, Color(0, 0, 0, 0), 0, 0)
	_hud_quote_rtl = _rtl(_hud_quote_panel, Rect2(20, 46, 860, 96), 28, true, true)
	_hud_banner = _label(h, "", Vector2(240, 170), Vector2(800, 54), 42, COL_GOLD, HORIZONTAL_ALIGNMENT_CENTER, VERTICAL_ALIGNMENT_CENTER, Color(0.16, 0.08, 0.02), 12, Color(0, 0, 0, 0.55), 6, 0)
	_hud_banner_sub = _label(h, "", Vector2(240, 224), Vector2(800, 26), 17, Color(0.86, 0.92, 1.0), HORIZONTAL_ALIGNMENT_CENTER, VERTICAL_ALIGNMENT_CENTER, Color(0.02, 0.03, 0.1), 5)
	# ---- top-left score card
	var sc := _panel(h, Rect2(16, 14, 168, 124), _style(Color(0.03, 0.04, 0.10, 0.86), Color(0.40, 0.55, 0.95, 0.55), 1, 16, Color(0, 0, 0, 0.4), 8), "ScoreCard")
	_label(sc, "SCORE", Vector2(12, 6), Vector2(140, 20), 13, COL_DIM, HORIZONTAL_ALIGNMENT_LEFT, VERTICAL_ALIGNMENT_TOP, Color(0, 0, 0), 0, Color(0, 0, 0, 0), 0, 1)
	_hud_score_lbl = _label(sc, "0", Vector2(8, 24), Vector2(152, 44), 36, Color(0.96, 0.98, 1.0), HORIZONTAL_ALIGNMENT_RIGHT, VERTICAL_ALIGNMENT_CENTER, Color(0.05, 0.12, 0.3), 5, Color(0, 0, 0, 0), 0, 1)
	_hud_best_lbl = _label(sc, "BEST 0", Vector2(12, 70), Vector2(144, 20), 13, COL_GOLD, HORIZONTAL_ALIGNMENT_LEFT, VERTICAL_ALIGNMENT_TOP, Color(0, 0, 0), 0, Color(0, 0, 0, 0), 0, 1)
	_hud_combo_panel = _panel(sc, Rect2(10, 92, 148, 26), _style(Color(0.28, 0.16, 0.02, 0.9), Color(1.0, 0.72, 0.25, 0.75), 1, 13, Color(0, 0, 0, 0.0), 0), "ComboPill")
	_hud_combo_lbl = _label(_hud_combo_panel, "COMBO ×0", Vector2(0, 0), Vector2(148, 26), 15, COL_GOLD, HORIZONTAL_ALIGNMENT_CENTER, VERTICAL_ALIGNMENT_CENTER, Color(0, 0, 0), 0, Color(0, 0, 0, 0), 0, 1)
	# ---- top-right status: HP, shield, ammo
	var st := _panel(h, Rect2(1078, 14, 186, 182), _style(Color(0.03, 0.04, 0.10, 0.86), Color(0.40, 0.55, 0.95, 0.55), 1, 16, Color(0, 0, 0, 0.4), 8), "StatusCard")
	_label(st, "HP", Vector2(12, 6), Vector2(40, 22), 14, COL_DIM, HORIZONTAL_ALIGNMENT_LEFT, VERTICAL_ALIGNMENT_CENTER, Color(0, 0, 0), 0, Color(0, 0, 0, 0), 0, 1)
	_hud_hp_box = HBoxContainer.new()
	_hud_hp_box.position = Vector2(46, 8)
	_hud_hp_box.size = Vector2(118, 20)
	_hud_hp_box.add_theme_constant_override("separation", 4)
	_hud_hp_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	st.add_child(_hud_hp_box)
	_hud_shield_box = HBoxContainer.new()
	_hud_shield_box.position = Vector2(46, 32)
	_hud_shield_box.size = Vector2(118, 16)
	_hud_shield_box.add_theme_constant_override("separation", 4)
	_hud_shield_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	st.add_child(_hud_shield_box)
	_label(st, "AMMO", Vector2(12, 50), Vector2(70, 22), 14, COL_DIM, HORIZONTAL_ALIGNMENT_LEFT, VERTICAL_ALIGNMENT_CENTER, Color(0, 0, 0), 0, Color(0, 0, 0, 0), 0, 1)
	_hud_reload_lbl = _label(st, "R 换弹", Vector2(84, 50), Vector2(94, 22), 13, Color(0.7, 0.78, 0.95), HORIZONTAL_ALIGNMENT_RIGHT, VERTICAL_ALIGNMENT_CENTER, Color(0, 0, 0), 0, Color(0, 0, 0, 0), 0, 0)
	_hud_ammo_lbl = _label(st, "6/6", Vector2(12, 70), Vector2(160, 36), 30, Color(0.96, 0.98, 1.0), HORIZONTAL_ALIGNMENT_LEFT, VERTICAL_ALIGNMENT_CENTER, Color(0.05, 0.12, 0.3), 4, Color(0, 0, 0, 0), 0, 1)
	_hud_ammo_pips = HBoxContainer.new()
	_hud_ammo_pips.position = Vector2(12, 110)
	_hud_ammo_pips.size = Vector2(160, 18)
	_hud_ammo_pips.add_theme_constant_override("separation", 3)
	_hud_ammo_pips.mouse_filter = Control.MOUSE_FILTER_IGNORE
	st.add_child(_hud_ammo_pips)
	_hud_reload_bar = ProgressBar.new()
	_hud_reload_bar.position = Vector2(12, 136)
	_hud_reload_bar.size = Vector2(160, 10)
	_hud_reload_bar.show_percentage = false
	_hud_reload_bar.max_value = 1.0
	_hud_reload_bar.value = 0.0
	var rb_bg := StyleBoxFlat.new()
	rb_bg.bg_color = Color(0.10, 0.13, 0.22, 0.9)
	rb_bg.set_corner_radius_all(5)
	_hud_reload_bar.add_theme_stylebox_override("background", rb_bg)
	_hud_reload_fill = StyleBoxFlat.new()
	_hud_reload_fill.bg_color = COL_ORANGE
	_hud_reload_fill.set_corner_radius_all(5)
	_hud_reload_bar.add_theme_stylebox_override("fill", _hud_reload_fill)
	st.add_child(_hud_reload_bar)
	_hud_diff_lbl = _label(st, "标准 NORMAL · 4 词", Vector2(4, 152), Vector2(178, 22), 13, Color(0.78, 0.86, 1.0), HORIZONTAL_ALIGNMENT_CENTER, VERTICAL_ALIGNMENT_CENTER)
	# ---- bottom-left hero mini card
	var hc := _panel(h, Rect2(16, 632, 252, 76), _style(Color(0.03, 0.04, 0.10, 0.82), Color(0.40, 0.55, 0.95, 0.45), 1, 14, Color(0, 0, 0, 0.35), 6), "HeroMini")
	_rect(hc, Rect2(8, 8, 60, 60), Color(0.07, 0.10, 0.2, 0.95), "PortraitBg")
	_hud_hero_portrait = TextureRect.new()
	_hud_hero_portrait.position = Vector2(8, 8)
	_hud_hero_portrait.size = Vector2(60, 60)
	_hud_hero_portrait.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_hud_hero_portrait.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_hud_hero_portrait.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hc.add_child(_hud_hero_portrait)
	_hud_hero_name = _label(hc, "诺瓦 NOVA · 万能助手", Vector2(76, 10), Vector2(172, 24), 16, COL_TEXT, HORIZONTAL_ALIGNMENT_LEFT, VERTICAL_ALIGNMENT_TOP, Color(0, 0, 0), 0, Color(0, 0, 0, 0), 0, 0)
	_hud_hero_trait = _label(hc, "", Vector2(76, 36), Vector2(170, 34), 12, Color(0.74, 0.82, 0.97), HORIZONTAL_ALIGNMENT_LEFT, VERTICAL_ALIGNMENT_TOP, Color(0, 0, 0), 0, Color(0, 0, 0, 0), 0, 0, true)
	# ---- toast (near bottom-center, above subtitle)
	_hud_toast = _label(h, "", Vector2(340, 560), Vector2(600, 34), 24, COL_RED, HORIZONTAL_ALIGNMENT_CENTER, VERTICAL_ALIGNMENT_CENTER, Color(0.08, 0.02, 0.02), 8, Color(0, 0, 0, 0.5), 4)
	_hud_toast.modulate.a = 0.0
	# ---- crosshair (drawn)
	_crosshair = Control.new()
	_crosshair.name = "Crosshair"
	_crosshair.position = Vector2.ZERO
	_crosshair.size = Vector2(W, H)
	_crosshair.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_crosshair.draw.connect(_draw_crosshair)
	h.add_child(_crosshair)
	# bottom-right control hint
	_hud_tip = _label(h, "左键 开火 · F / 右键 大招 · R 换弹 · Esc 暂停", Vector2(676, 690), Vector2(420, 22), 13, Color(0.82, 0.88, 1.0, 0.9), HORIZONTAL_ALIGNMENT_RIGHT, VERTICAL_ALIGNMENT_CENTER, Color(0.02, 0.03, 0.1), 4)
	# ---- v2: ult energy card (bottom-left, above the hero mini card)
	_hud_ult_panel = _panel(h, Rect2(16, 548, 252, 76), _style(Color(0.04, 0.045, 0.11, 0.86), Color(0.45, 0.55, 0.95, 0.55), 1, 14, Color(0, 0, 0, 0.35), 6), "UltCard")
	_hud_ult_title = _label(_hud_ult_panel, "大招 · 全知检索", Vector2(12, 6), Vector2(228, 22), 15, COL_GOLD, HORIZONTAL_ALIGNMENT_LEFT, VERTICAL_ALIGNMENT_CENTER)
	_hud_ult_hint = _label(_hud_ult_panel, "能量 0%", Vector2(12, 28), Vector2(228, 18), 12, COL_DIM, HORIZONTAL_ALIGNMENT_LEFT, VERTICAL_ALIGNMENT_CENTER)
	_hud_ult_bar = ProgressBar.new()
	_hud_ult_bar.position = Vector2(12, 50)
	_hud_ult_bar.size = Vector2(228, 12)
	_hud_ult_bar.show_percentage = false
	_hud_ult_bar.max_value = 100.0
	_hud_ult_bar.value = 0.0
	var ub_bg := StyleBoxFlat.new()
	ub_bg.bg_color = Color(0.10, 0.13, 0.22, 0.9)
	ub_bg.set_corner_radius_all(6)
	_hud_ult_bar.add_theme_stylebox_override("background", ub_bg)
	_hud_ult_fill = StyleBoxFlat.new()
	_hud_ult_fill.bg_color = COL_GOLD
	_hud_ult_fill.set_corner_radius_all(6)
	_hud_ult_bar.add_theme_stylebox_override("fill", _hud_ult_fill)
	_hud_ult_panel.add_child(_hud_ult_bar)
	_hud_ult_time = _label(_hud_ult_panel, "", Vector2(158, 6), Vector2(82, 18), 12, Color(0.9, 0.95, 1.0), HORIZONTAL_ALIGNMENT_RIGHT, VERTICAL_ALIGNMENT_CENTER, Color(0, 0, 0), 0, Color(0, 0, 0, 0), 0, 1)
	# ---- v2: ult status filter overlay (behind HUD? inside hud, drawn under crosshair)
	_filter_overlay = ColorRect.new()
	_filter_overlay.name = "UltFilter"
	_filter_overlay.position = Vector2.ZERO
	_filter_overlay.size = Vector2(W, H)
	_filter_overlay.color = Color(0, 0, 0, 0)
	_filter_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud_root.add_child(_filter_overlay)
	hud_root.move_child(_filter_overlay, 0)
	_filter_shader_rect = ColorRect.new()
	_filter_shader_rect.name = "UltFilterShader"
	_filter_shader_rect.position = Vector2.ZERO
	_filter_shader_rect.size = Vector2(W, H)
	_filter_shader_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_filter_shader_rect.visible = false
	var fsh: Shader = load("res://shaders/ult_filter.gdshader")
	if fsh != null:
		_filter_mat = ShaderMaterial.new()
		_filter_mat.shader = fsh
		_filter_shader_rect.material = _filter_mat
	hud_root.add_child(_filter_shader_rect)
	hud_root.move_child(_filter_shader_rect, 1)
	# ---- v2: hurt crack overlay (red vignette + cracks) / shield break ring
	_hurt_flash = ColorRect.new()
	_hurt_flash.name = "HurtFlash"
	_hurt_flash.position = Vector2.ZERO
	_hurt_flash.size = Vector2(W, H)
	_hurt_flash.color = Color(1.0, 0.1, 0.08, 0.0)
	_hurt_flash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud_root.add_child(_hurt_flash)
	_hurt_vignette = TextureRect.new()
	_hurt_vignette.name = "HurtVignette"
	_hurt_vignette.position = Vector2.ZERO
	_hurt_vignette.size = Vector2(W, H)
	_hurt_vignette.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_hurt_vignette.stretch_mode = TextureRect.STRETCH_SCALE
	_hurt_vignette.texture = _make_vignette_tex()
	_hurt_vignette.modulate = Color(1.0, 0.15, 0.10, 0.0)
	_hurt_vignette.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud_root.add_child(_hurt_vignette)
	hud_root.move_child(_hurt_vignette, 2)
	hud_root.move_child(_hurt_flash, 2)


func _draw_crosshair() -> void:
	var c: Vector2 = Vector2(W * 0.5, H * 0.5)
	var g: float = _crosshair_gap
	var dark := Color(0.02, 0.05, 0.12, 0.85)
	var col := Color(0.55, 0.96, 1.0, 0.95)
	if _crosshair_hover:
		col = Color(1.0, 0.92, 0.45, 1.0)
	# v2: shield break ring (blue expanding ring + shards) on shield absorb
	if _shield_fx_t > 0.0:
		var su: float = 1.0 - _shield_fx_t / 0.45
		var sr: float = 60.0 + 150.0 * su
		_crosshair.draw_arc(c, sr, 0.0, TAU, 48, Color(0.35, 0.85, 1.0, (1.0 - su) * 0.9), 5.0, true)
		_crosshair.draw_arc(c, sr * 0.72, 0.0, TAU, 48, Color(0.85, 0.97, 1.0, (1.0 - su) * 0.6), 2.5, true)
		for k in 10:
			var a: float = TAU * float(k) / 10.0 + su * 1.4
			var p0: Vector2 = c + Vector2(cos(a), sin(a)) * (sr * 0.82)
			var p1: Vector2 = c + Vector2(cos(a), sin(a)) * (sr * 0.92)
			_crosshair.draw_line(p0, p1, Color(0.55, 0.92, 1.0, (1.0 - su) * 0.95), 4.0, true)
	# outer ring (dark halo + cyan/gold on hover)
	_crosshair.draw_arc(c, 15.0 + g, 0.0, TAU, 40, dark, 4.0, true)
	_crosshair.draw_arc(c, 15.0 + g, 0.0, TAU, 40, col, 2.0, true)
	# four ticks
	for d in [Vector2(1, 0), Vector2(-1, 0), Vector2(0, 1), Vector2(0, -1)]:
		var a2: Vector2 = c + d * (21.0 + g)
		var b2: Vector2 = c + d * (31.0 + g)
		_crosshair.draw_line(a2, b2, dark, 5.0, true)
		_crosshair.draw_line(a2, b2, col, 2.4, true)
	# hover: target brackets
	if _crosshair_hover:
		var br: float = 22.0
		var bl: float = 10.0
		var bcol: Color = Color(1.0, 0.88, 0.36, 0.95)
		for sx2 in [-1.0, 1.0]:
			for sy2 in [-1.0, 1.0]:
				var corner: Vector2 = c + Vector2(float(sx2) * br, float(sy2) * br)
				_crosshair.draw_line(corner, corner + Vector2(-float(sx2) * bl, 0), bcol, 3.0, true)
				_crosshair.draw_line(corner, corner + Vector2(0, -float(sy2) * bl), bcol, 3.0, true)
	# center dot
	_crosshair.draw_circle(c, 3.6, dark)
	_crosshair.draw_circle(c, 2.2, Color(1.0, 0.95, 0.8, 1.0))


func _pip_style(col: Color, filled: bool) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	if filled:
		sb.bg_color = col
		sb.shadow_color = Color(col.r, col.g, col.b, 0.55)
		sb.shadow_size = 5
		sb.border_color = col.lightened(0.35)
	else:
		sb.bg_color = Color(0.12, 0.15, 0.24, 0.9)
		sb.border_color = Color(0.32, 0.40, 0.62, 0.5)
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(5)
	sb.anti_aliasing = true
	return sb


func _ensure_pips(container: HBoxContainer, count: int, w: float, h: float) -> void:
	while container.get_child_count() < count:
		var p := Panel.new()
		p.custom_minimum_size = Vector2(w, h)
		p.size = Vector2(w, h)
		p.mouse_filter = Control.MOUSE_FILTER_IGNORE
		container.add_child(p)
	while container.get_child_count() > count:
		var last: Node = container.get_child(container.get_child_count() - 1)
		container.remove_child(last)
		last.queue_free()


func refresh_hud(g) -> void:
	if hud_root == null:
		return
	# score / combo / best
	_hud_score_lbl.text = str(g.score)
	_hud_combo_lbl.text = "COMBO ×%d" % g.combo
	_hud_combo_panel.add_theme_stylebox_override("panel", _style(Color(0.30, 0.17, 0.02, 0.92) if g.combo > 0 else Color(0.08, 0.10, 0.18, 0.85), Color(1.0, 0.72, 0.25, 0.85) if g.combo > 0 else Color(0.35, 0.42, 0.62, 0.6), 1, 13, Color(0, 0, 0, 0.0), 0))
	_hud_combo_lbl.add_theme_color_override("font_color", COL_GOLD if g.combo > 0 else COL_DIM)
	var best_now: int = maxi(int(g.best_scores.get(g.difficulty_id, 0)), g.score)
	_hud_best_lbl.text = "BEST %d%s" % [int(g.best_scores.get(g.difficulty_id, 0)), ("   ▲NEW" if g.score > int(g.best_scores.get(g.difficulty_id, 0)) and g.score > 0 else "")]
	_hud_round_lbl.text = "ROUND %d/%d" % [mini(g.round_index + 1, Cfg.TOTAL_ROUNDS), Cfg.TOTAL_ROUNDS]
	# HP pips
	_ensure_pips(_hud_hp_box, g.hp_max, 20, 20)
	for i in _hud_hp_box.get_child_count():
		var p: Panel = _hud_hp_box.get_child(i)
		var filled: bool = i < g.hp
		var col: Color = Color(1.0, 0.32, 0.40) if g.hp > 1 else Color(1.0, 0.20, 0.25)
		p.add_theme_stylebox_override("panel", _pip_style(col if filled else Color(0.3, 0.3, 0.4), filled))
	# shield pips
	_ensure_pips(_hud_shield_box, maxi(1, g.shield_max), 24, 14)
	_hud_shield_box.visible = g.shield_max > 0
	for i in _hud_shield_box.get_child_count():
		var p2: Panel = _hud_shield_box.get_child(i)
		var filled2: bool = i < g.shield
		p2.add_theme_stylebox_override("panel", _pip_style(Color(0.30, 0.90, 1.0), filled2))
	# ammo
	var free_fire: bool = str(g.ult_active_id) == "volt" and float(g.ult_time_left) > 0.0
	_hud_ammo_lbl.text = ("∞/%d" % g.mag_max) if free_fire else ("%d/%d" % [g.mag, g.mag_max])
	_hud_ammo_lbl.add_theme_color_override("font_color", COL_GOLD if free_fire else (COL_RED if (g.mag <= 1 and g.reload_t <= 0.0) else (COL_ORANGE if g.reload_t > 0.0 else Color(0.96, 0.98, 1.0))))
	_ensure_pips(_hud_ammo_pips, g.mag_max, 13, 16)
	(_hud_ammo_pips.get_parent() as Control).size.x = 148
	for i in _hud_ammo_pips.get_child_count():
		var p3: Panel = _hud_ammo_pips.get_child(i)
		var filled3: bool = i < g.mag
		p3.add_theme_stylebox_override("panel", _pip_style(Color(0.35, 0.88, 1.0), filled3))
	if g.reload_t > 0.0:
		_hud_reload_lbl.text = "换弹中 %.1fs" % g.reload_t
		_hud_reload_lbl.add_theme_color_override("font_color", COL_ORANGE)
		_hud_reload_bar.value = 1.0 - clamp(g.reload_t / maxf(g.reload_total, 0.01), 0.0, 1.0)
		_hud_reload_bar.visible = true
	else:
		_hud_reload_lbl.text = "R 换弹" if g.mag < g.mag_max else "弹匣已满"
		_hud_reload_lbl.add_theme_color_override("font_color", Color(0.7, 0.78, 0.95))
		_hud_reload_bar.value = 0.0
		_hud_reload_bar.visible = false
	# difficulty label
	_hud_diff_lbl.text = "%s %s · %d 词" % [str(g.difficulty.get("cn", "")), str(g.difficulty.get("en", "")), Cfg.round_word_count(g.difficulty)]
	_set_ult_hud(g)


func _sentence_bbcode(q: Dictionary, revealed: bool) -> String:
	var line: String = str(q.get("line", ""))
	var ans: String = str(q.get("answer", ""))
	var parts: PackedStringArray = line.split("___")
	var before: String = parts[0] if parts.size() > 0 else line
	var after: String = parts[1] if parts.size() > 1 else ""
	if revealed:
		return "%s[color=#ffd75e][b]%s[/b][/color]%s" % [_esc(before), _esc(ans), _esc(after)]
	return "%s[bgcolor=#123a66][color=#7fe3ff][b]  ___  [/b][/color][/bgcolor]%s" % [_esc(before), _esc(after)]


func _esc(s: String) -> String:
	return s.replace("[", "[lb]")


func set_round_intro(g) -> void:
	var q: Dictionary = g.quote
	if q.is_empty():
		return
	_hud_quote_rtl.text = "[center]" + _sentence_bbcode(q, false) + "[/center]"
	_hud_movie.text = "《%s》 %s · %d" % [str(q.get("movie_cn", "")), str(q.get("movie_en", "")), int(q.get("year", 0))]
	_hud_banner.text = ""
	_hud_banner_sub.text = ""
	_hud_quote_panel.add_theme_stylebox_override("panel", _style(Color(0.025, 0.04, 0.10, 0.88), Color(0.35, 0.65, 1.0, 0.65), 2, 20, Color(0, 0, 0, 0.5), 14))
	_crosshair_gap = 6.0
	refresh_hud(g)


func set_round_phase(g) -> void:
	if g.round_phase == g.RoundPhase.FLYING:
		_hud_banner_sub.text = ""
	elif g.round_phase == g.RoundPhase.INTRO:
		_hud_banner.text = ""
		_hud_banner_sub.text = ""


func set_feedback(g, outcome: String) -> void:
	var q: Dictionary = g.quote
	_hud_quote_rtl.text = "[center]" + _sentence_bbcode(q, true) + "[/center]"
	_hud_movie.text = "《%s》 %s · %d" % [str(q.get("movie_cn", "")), str(q.get("movie_en", "")), int(q.get("year", 0))]
	if outcome == "perfect":
		_hud_banner.text = "PERFECT!  +%d" % g.round_points_last
		_hud_banner.add_theme_color_override("font_color", COL_GOLD)
		_hud_quote_panel.add_theme_stylebox_override("panel", _style(Color(0.05, 0.05, 0.08, 0.9), Color(1.0, 0.80, 0.30, 0.95), 3, 20, Color(1.0, 0.7, 0.2, 0.35), 18))
	elif outcome == "success":
		_hud_banner.text = "命中!  +%d" % g.round_points_last
		_hud_banner.add_theme_color_override("font_color", COL_GREEN)
		_hud_quote_panel.add_theme_stylebox_override("panel", _style(Color(0.025, 0.06, 0.09, 0.9), Color(0.30, 0.95, 0.70, 0.9), 3, 20, Color(0.2, 0.9, 0.6, 0.3), 16))
	else:
		_hud_banner.text = "被击中了…"
		_hud_banner.add_theme_color_override("font_color", COL_RED)
		_hud_quote_panel.add_theme_stylebox_override("panel", _style(Color(0.09, 0.025, 0.035, 0.92), Color(1.0, 0.38, 0.40, 0.95), 3, 20, Color(1.0, 0.2, 0.25, 0.35), 18))
	_hud_banner_sub.text = "正确答案：%s   ·   按 Enter / 空格 跳过（左键不跳过）" % str(q.get("answer", ""))
	_crosshair_gap = 6.0


func hud_toast(text: String, color: Color = COL_RED) -> void:
	_hud_toast.text = text
	_hud_toast.add_theme_color_override("font_color", color)
	_hud_toast.modulate.a = 1.0
	_toast_t = 1.6


func hud_kick_mag() -> void:
	_crosshair_gap = 14.0


func set_flash(hit_u: float, shield_u: float) -> void:
	if _hud_flash == null:
		return
	var hu: float = clamp(hit_u, 0.0, 1.0)
	var su: float = clamp(shield_u, 0.0, 1.0)
	if hu > 0.01:
		_hud_flash.color = Color(1.0, 0.12, 0.10, 0.30 * hu)
	elif su > 0.01:
		_hud_flash.color = Color(0.25, 0.80, 1.0, 0.26 * su)
	else:
		_hud_flash.color = Color(1.0, 0.12, 0.10, 0.0)


# ================================================================ PAUSE

func _build_pause() -> void:
	pause_root = Control.new()
	pause_root.name = "Pause"
	pause_root.position = Vector2.ZERO
	pause_root.size = Vector2(W, H)
	pause_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(pause_root)
	var p := pause_root
	_rect(p, Rect2(0, 0, W, H), Color(0.01, 0.015, 0.05, 0.72), "Dim")
	var panel := _panel(p, Rect2(410, 140, 460, 420), _style(Color(0.035, 0.05, 0.115, 0.97), Color(0.35, 0.80, 1.0, 0.8), 2, 22, Color(0, 0, 0, 0.6), 20), "PausePanel")
	_label(panel, "暂停", Vector2(0, 16), Vector2(460, 50), 42, COL_TEXT, HORIZONTAL_ALIGNMENT_CENTER, VERTICAL_ALIGNMENT_CENTER, Color(0.06, 0.14, 0.34), 8)
	_label(panel, "PAUSED", Vector2(0, 62), Vector2(460, 22), 16, COL_CYAN, HORIZONTAL_ALIGNMENT_CENTER, VERTICAL_ALIGNMENT_CENTER, Color(0, 0, 0), 0, Color(0, 0, 0, 0), 0, 1)
	_pause_hero_lbl = _label(panel, "", Vector2(0, 92), Vector2(460, 26), 18, COL_GOLD, HORIZONTAL_ALIGNMENT_CENTER, VERTICAL_ALIGNMENT_CENTER)
	_pause_stats = _label(panel, "", Vector2(0, 120), Vector2(460, 56), 17, Color(0.88, 0.93, 1.0), HORIZONTAL_ALIGNMENT_CENTER, VERTICAL_ALIGNMENT_CENTER, Color(0, 0, 0), 0, Color(0, 0, 0, 0), 0, 0, true)
	var b1 := _button(panel, "继续游戏  (Enter / Esc)", Rect2(70, 196, 320, 54), true, 21, Color(0.10, 0.85, 1.0))
	b1.pressed.connect(func(): resume_requested.emit())
	var b2 := _button(panel, "重新开始  (R)", Rect2(70, 262, 320, 50), false, 20, Color(1.0, 0.62, 0.25))
	b2.pressed.connect(func(): restart_requested.emit())
	var b3 := _button(panel, "返回标题  (Q)", Rect2(70, 324, 320, 50), false, 20, Color(0.85, 0.55, 0.95))
	b3.pressed.connect(func(): quit_requested.emit())
	_label(panel, "暂停时音乐、语音与单词飞行全部静止", Vector2(0, 384), Vector2(460, 22), 13, COL_DIM, HORIZONTAL_ALIGNMENT_CENTER, VERTICAL_ALIGNMENT_CENTER)


func show_pause(on: bool) -> void:
	pause_root.visible = on


func refresh_pause(g) -> void:
	_pause_hero_lbl.text = "%s %s · %s 难度" % [str(g.hero.get("cn", "")), str(g.hero.get("en", "")), str(g.difficulty.get("cn", ""))]
	_pause_stats.text = "第 %d / %d 回合 · 得分 %d · 连击 ×%d\nHP %d/%d · 弹匣 %d/%d · 大招能量 %d%%" % [mini(g.round_index + 1, Cfg.TOTAL_ROUNDS), Cfg.TOTAL_ROUNDS, g.score, g.combo, g.hp, g.hp_max, g.mag, g.mag_max, g.ult_energy]


# ================================================================ RESULT

func _build_result() -> void:
	result_root = Control.new()
	result_root.name = "Result"
	result_root.position = Vector2.ZERO
	result_root.size = Vector2(W, H)
	result_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(result_root)
	var r := result_root
	_rect(r, Rect2(0, 0, W, H), Color(0.012, 0.018, 0.06, 0.80), "Dim")
	var panel := _panel(r, Rect2(60, 28, 1160, 664), _style(Color(0.03, 0.045, 0.105, 0.95), Color(0.38, 0.62, 1.0, 0.75), 2, 24, Color(0, 0, 0, 0.55), 24), "ResultPanel")
	# ---- left column: grade + stats
	var left := _panel(panel, Rect2(20, 20, 470, 624), _style(Color(0.04, 0.055, 0.12, 0.9), Color(0.32, 0.45, 0.8, 0.5), 1, 18, Color(0, 0, 0, 0.3), 8), "LeftCol")
	_label(left, "通关结算", Vector2(20, 10), Vector2(200, 30), 24, COL_TEXT, HORIZONTAL_ALIGNMENT_LEFT, VERTICAL_ALIGNMENT_CENTER, Color(0.05, 0.1, 0.28), 5)
	_label(left, "MISSION RESULT", Vector2(250, 14), Vector2(200, 24), 14, COL_CYAN, HORIZONTAL_ALIGNMENT_RIGHT, VERTICAL_ALIGNMENT_CENTER, Color(0, 0, 0), 0, Color(0, 0, 0, 0), 0, 1)
	_res_hero_lbl = _label(left, "", Vector2(20, 42), Vector2(430, 22), 15, COL_GOLD)
	_res_diff_lbl = _label(left, "", Vector2(20, 42), Vector2(430, 22), 15, Color(0.82, 0.88, 1.0), HORIZONTAL_ALIGNMENT_RIGHT, VERTICAL_ALIGNMENT_TOP, Color(0, 0, 0), 0, Color(0, 0, 0, 0), 0, 0)
	# grade badge
	var badge := _panel(left, Rect2(20, 72, 180, 180), _style(Color(0.06, 0.08, 0.16, 0.95), Color(1.0, 0.84, 0.36, 0.85), 3, 26, Color(1.0, 0.75, 0.25, 0.3), 18), "GradeBadge")
	_res_grade_lbl = _label(badge, "S", Vector2(0, -8), Vector2(180, 136), 124, COL_GOLD, HORIZONTAL_ALIGNMENT_CENTER, VERTICAL_ALIGNMENT_CENTER, Color(0.30, 0.14, 0.02), 16, Color(0, 0, 0, 0.4), 8, 1)
	_res_grade_cap = _label(badge, "评级 GRADE", Vector2(0, 132), Vector2(180, 30), 16, COL_DIM, HORIZONTAL_ALIGNMENT_CENTER, VERTICAL_ALIGNMENT_CENTER, Color(0, 0, 0), 0, Color(0, 0, 0, 0), 0, 0)
	# score block
	_label(left, "SCORE  得分", Vector2(216, 70), Vector2(240, 24), 15, COL_DIM, HORIZONTAL_ALIGNMENT_LEFT, VERTICAL_ALIGNMENT_CENTER, Color(0, 0, 0), 0, Color(0, 0, 0, 0), 0, 0)
	_res_score_lbl = _label(left, "0", Vector2(210, 92), Vector2(248, 70), 58, Color(0.97, 0.99, 1.0), HORIZONTAL_ALIGNMENT_LEFT, VERTICAL_ALIGNMENT_CENTER, Color(0.05, 0.12, 0.32), 8, Color(0, 0, 0, 0), 0, 1)
	_res_best_lbl = _label(left, "最佳 0", Vector2(216, 166), Vector2(240, 26), 17, COL_GOLD, HORIZONTAL_ALIGNMENT_LEFT, VERTICAL_ALIGNMENT_CENTER)
	_res_record_lbl = _label(left, "", Vector2(216, 196), Vector2(240, 34), 21, Color(1.0, 0.88, 0.35), HORIZONTAL_ALIGNMENT_LEFT, VERTICAL_ALIGNMENT_CENTER, Color(0.25, 0.12, 0.02), 6)
	# stat grid 2x3
	var stats_def := [["correct", "答对回合"], ["accuracy", "命中率"], ["combo", "最大连击"], ["shots", "开火 / 命中"], ["wrong", "错射 / 空枪"], ["shield", "护盾吸收"]]
	for i in stats_def.size():
		var col: int = i % 2
		var row: int = i / 2
		var x: float = 20.0 + float(col) * 222.0
		var y: float = 272.0 + float(row) * 62.0
		var cell := _panel(left, Rect2(x, y, 210, 54), _style(Color(0.055, 0.075, 0.15, 0.9), Color(0.3, 0.42, 0.75, 0.45), 1, 12, Color(0, 0, 0, 0.0), 0), "Stat_" + str(stats_def[i][0]))
		_label(cell, str(stats_def[i][1]), Vector2(12, 4), Vector2(100, 20), 13, COL_DIM)
		var val := _label(cell, "-", Vector2(86, 14), Vector2(112, 32), 24, COL_TEXT, HORIZONTAL_ALIGNMENT_RIGHT, VERTICAL_ALIGNMENT_CENTER, Color(0.04, 0.1, 0.28), 4)
		_res_stats[str(stats_def[i][0])] = val
	# threshold legend
	_label(left, "评级线（含角色得分倍率）\nS 全对且全 PERFECT 或 1200× 以上 · A 900× 以上\nB 550× 以上 · C 其余", Vector2(20, 460), Vector2(430, 56), 12, Color(0.66, 0.74, 0.92), HORIZONTAL_ALIGNMENT_LEFT, VERTICAL_ALIGNMENT_TOP, Color(0, 0, 0), 0, Color(0, 0, 0, 0), 0, 0)
	# buttons
	var b_again := _button(left, "再来一局  (Enter)", Rect2(20, 532, 210, 54), true, 19, Color(0.10, 0.85, 1.0))
	b_again.pressed.connect(func(): result_again_requested.emit())
	var b_title := _button(left, "返回标题  (Esc)", Rect2(240, 532, 210, 54), false, 19, Color(0.85, 0.55, 0.95))
	b_title.pressed.connect(func(): result_title_requested.emit())
	# ---- right column: quote review
	var right := _panel(panel, Rect2(502, 20, 638, 624), _style(Color(0.04, 0.055, 0.12, 0.9), Color(0.32, 0.45, 0.8, 0.5), 1, 18, Color(0, 0, 0, 0.3), 8), "RightCol")
	_label(right, "本局台词回顾", Vector2(20, 10), Vector2(240, 30), 24, COL_TEXT, HORIZONTAL_ALIGNMENT_LEFT, VERTICAL_ALIGNMENT_CENTER, Color(0.05, 0.1, 0.28), 5)
	_label(right, "QUOTE REVIEW", Vector2(360, 14), Vector2(258, 24), 14, COL_CYAN, HORIZONTAL_ALIGNMENT_RIGHT, VERTICAL_ALIGNMENT_CENTER, Color(0, 0, 0), 0, Color(0, 0, 0, 0), 0, 1)
	_res_review_scroll = ScrollContainer.new()
	_res_review_scroll.position = Vector2(16, 48)
	_res_review_scroll.size = Vector2(606, 564)
	_res_review_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_res_review_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	right.add_child(_res_review_scroll)
	_res_review_box = VBoxContainer.new()
	_res_review_box.add_theme_constant_override("separation", 8)
	_res_review_box.custom_minimum_size = Vector2(590, 0)
	_res_review_scroll.add_child(_res_review_box)


func _clear_review() -> void:
	for c in _res_review_box.get_children():
		_res_review_box.remove_child(c)
		c.queue_free()


func show_result(g) -> void:
	var d: Dictionary = g.result_data
	result_root.visible = true
	var gr: String = str(d.get("grade", "C"))
	var gc: Color = Cfg.grade_color(gr)
	_res_grade_lbl.text = gr
	_res_grade_lbl.add_theme_color_override("font_color", gc)
	_res_score_lbl.text = str(int(d.get("score", 0)))
	_res_hero_lbl.text = "%s %s · %s" % [str(d.get("hero_cn", "")), str(d.get("hero_en", "")), str(g.hero.get("title", ""))]
	_res_diff_lbl.text = "%s难度  %s" % [str(d.get("difficulty_cn", "")), str(d.get("difficulty", "")).to_upper()]
	_res_best_lbl.text = "最佳纪录  %d" % int(d.get("best", 0))
	if bool(d.get("new_record", false)):
		_res_record_lbl.text = "★ 新纪录！+%d" % (int(d.get("score", 0)) - int(d.get("prev_best", 0)))
	else:
		_res_record_lbl.text = "历史最佳 %d" % int(d.get("best", 0))
	var acc: float = float(d.get("accuracy", 0.0)) * 100.0
	_res_stats["correct"].text = "%d / %d" % [int(d.get("correct", 0)), Cfg.TOTAL_ROUNDS]
	_res_stats["accuracy"].text = "%.0f%%" % acc
	_res_stats["combo"].text = "×%d" % int(d.get("combo_max", 0))
	_res_stats["shots"].text = "%d / %d" % [int(d.get("shots_fired", 0)), int(d.get("shots_hit", 0))]
	_res_stats["wrong"].text = "%d / %d" % [int(d.get("wrong_shots", 0)), int(d.get("missed_shots", 0))]
	_res_stats["shield"].text = "%d 次" % int(d.get("shield_breaks", 0))
	_clear_review()
	var hist: Array = d.get("history", [])
	for h in hist:
		var q: Dictionary = h["quote"]
		var outcome: String = str(h.get("outcome", ""))
		var ok: bool = outcome != "hit"
		var row := Panel.new()
		row.custom_minimum_size = Vector2(586, 96)
		row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var border: Color = (Color(0.35, 0.95, 0.6, 0.7) if outcome == "perfect" else (Color(0.35, 0.75, 1.0, 0.65) if outcome == "success" else Color(1.0, 0.4, 0.42, 0.75)))
		row.add_theme_stylebox_override("panel", _style(Color(0.06, 0.08, 0.155, 0.92) if ok else Color(0.12, 0.05, 0.07, 0.92), border, 1, 12, Color(0, 0, 0, 0.25), 4))
		_res_review_box.add_child(row)
		var mark := _label(row, "✓" if ok else "✗", Vector2(10, 4), Vector2(30, 30), 24, COL_GREEN if ok else COL_RED, HORIZONTAL_ALIGNMENT_CENTER, VERTICAL_ALIGNMENT_CENTER, Color(0, 0, 0), 0, Color(0, 0, 0, 0), 0, 0)
		var pts_txt: String = ("PERFECT +%d" % int(h.get("points", 0))) if outcome == "perfect" else (("+%d" % int(h.get("points", 0))) if outcome == "success" else ("%d" % int(h.get("points", -100))))
		var pts_col: Color = COL_GOLD if outcome == "perfect" else (COL_GREEN if outcome == "success" else COL_RED)
		_label(row, pts_txt, Vector2(430, 8), Vector2(150, 24), 14, pts_col, HORIZONTAL_ALIGNMENT_RIGHT, VERTICAL_ALIGNMENT_CENTER, Color(0, 0, 0), 0, Color(0, 0, 0, 0), 0, 1)
		# v2: small 16:9 still thumbnail on the left for solved rows
		var row_thumb := TextureRect.new()
		row_thumb.position = Vector2(44, 8)
		row_thumb.size = Vector2(88, 50)
		row_thumb.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		row_thumb.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		row_thumb.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(row_thumb)
		var row_thumb_ph := _label(row, "剧照\n缺失" if ok else "—", Vector2(44, 8), Vector2(88, 50), 11, Color(0.55, 0.62, 0.8), HORIZONTAL_ALIGNMENT_CENTER, VERTICAL_ALIGNMENT_CENTER)
		if ok:
			var rtex: Texture2D = _still_tex_for(str(q.get("id", "")))
			if rtex != null:
				row_thumb.texture = rtex
				row_thumb_ph.visible = false
		else:
			row_thumb.visible = false
		var men2: String = str(q.get("movie_en", ""))
		if men2.length() > 26:
			men2 = men2.substr(0, 25) + "…"
		var mv := _label(row, "《%s》 %s · %d" % [str(q.get("movie_cn", "")), men2, int(q.get("year", 0))], Vector2(140, 9), Vector2(286, 24), 12, Color(0.72, 0.80, 0.96))
		mv.clip_text = true
		var rtl := _rtl(row, Rect2(138, 32, 440, 36), 18, true, false)
		rtl.fit_content = true
		rtl.add_theme_font_size_override("normal_font_size", 18)
		rtl.add_theme_font_size_override("bold_font_size", 18)
		rtl.text = _sentence_bbcode(q, true)
		var tr := _label(row, "%s  —  %s" % [str(q.get("translation", "")), str(q.get("answer", ""))], Vector2(44, 68), Vector2(534, 22), 14, Color(0.85, 0.90, 1.0))
		tr.clip_text = true
		# force rows to a stable height
		row.custom_minimum_size = Vector2(586, 96)
		row.size = Vector2(586, 96)
	_res_review_scroll.scroll_vertical = 0


# ================================================================ COLLECTION

func _build_collection() -> void:
	collection_root = Control.new()
	collection_root.name = "Collection"
	collection_root.position = Vector2.ZERO
	collection_root.size = Vector2(W, H)
	collection_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(collection_root)
	var c := collection_root
	_rect(c, Rect2(0, 0, W, H), Color(0.012, 0.018, 0.06, 0.90), "Dim")
	_label(c, "台词图鉴", Vector2(28, 12), Vector2(200, 44), 38, COL_TEXT, HORIZONTAL_ALIGNMENT_LEFT, VERTICAL_ALIGNMENT_CENTER, Color(0.04, 0.08, 0.22), 8)
	_label(c, "QUOTE COLLECTION", Vector2(30, 54), Vector2(360, 22), 15, COL_CYAN, HORIZONTAL_ALIGNMENT_LEFT, VERTICAL_ALIGNMENT_CENTER, Color(0, 0, 0), 0, Color(0, 0, 0, 0), 0, 1)
	_col_count_lbl = _label(c, "已学会 0 / 36", Vector2(420, 24), Vector2(260, 30), 20, COL_GOLD, HORIZONTAL_ALIGNMENT_LEFT, VERTICAL_ALIGNMENT_CENTER, Color(0, 0, 0), 0, Color(0, 0, 0, 0), 0, 0)
	_col_filter_btn = _button(c, "筛选：全部  (F)", Rect2(720, 18, 170, 40), false, 17, Color(0.6, 0.9, 1.0))
	_col_filter_btn.pressed.connect(func(): collection_filter_requested.emit())
	var back := _button(c, "返回 Esc", Rect2(1136, 18, 126, 40), true, 17, Color(0.10, 0.85, 1.0))
	back.pressed.connect(func(): collection_close_requested.emit())
	# 12 card slots (4 cols x 3 rows)
	for i in 12:
		var col: int = i % 4
		var row: int = i / 4
		var rect := Rect2(30.0 + float(col) * 308.0, 82.0 + float(row) * 170.0, 296.0, 160.0)
		var card := Panel.new()
		card.name = "Card_%d" % i
		card.position = rect.position
		card.size = rect.size
		card.mouse_filter = Control.MOUSE_FILTER_IGNORE
		c.add_child(card)
		var mv := _label(card, "", Vector2(12, 5), Vector2(206, 20), 12, Color(0.78, 0.86, 1.0), HORIZONTAL_ALIGNMENT_LEFT, VERTICAL_ALIGNMENT_CENTER)
		mv.clip_text = true
		var badge := _label(card, "", Vector2(214, 5), Vector2(74, 20), 12, COL_GREEN, HORIZONTAL_ALIGNMENT_RIGHT, VERTICAL_ALIGNMENT_CENTER, Color(0, 0, 0), 0, Color(0, 0, 0, 0), 0, 0)
		# v2: 16:9 still thumbnail (learned cards only)
		var thumb_bg := Panel.new()
		thumb_bg.position = Vector2(12, 62)
		thumb_bg.size = Vector2(96, 54)
		thumb_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
		card.add_child(thumb_bg)
		var thumb := TextureRect.new()
		thumb.position = Vector2(0, 0)
		thumb.size = Vector2(96, 54)
		thumb.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		thumb.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		thumb.mouse_filter = Control.MOUSE_FILTER_IGNORE
		thumb_bg.add_child(thumb)
		var thumb_ph := _label(thumb_bg, "无剧照", Vector2(0, 0), Vector2(96, 54), 12, Color(0.6, 0.66, 0.82), HORIZONTAL_ALIGNMENT_CENTER, VERTICAL_ALIGNMENT_CENTER)
		var rtl := _rtl(card, Rect2(12, 26, 272, 76), 16, true, false)
		rtl.fit_content = false
		var tr := _label(card, "", Vector2(12, 104), Vector2(272, 48), 14, Color(0.86, 0.90, 1.0), HORIZONTAL_ALIGNMENT_LEFT, VERTICAL_ALIGNMENT_TOP, Color(0, 0, 0), 0, Color(0, 0, 0, 0), 0, 0, true)
		_col_cards.append({"card": card, "movie": mv, "badge": badge, "rtl": rtl, "tr": tr, "thumb_bg": thumb_bg, "thumb": thumb, "thumb_ph": thumb_ph})
	# pager
	_col_prev_btn = _button(c, "◀ 上一页  (A / ←)", Rect2(390, 604, 190, 44), false, 18, Color(0.7, 0.8, 1.0))
	_col_prev_btn.pressed.connect(func(): collection_page_requested.emit(-1))
	_col_page_lbl = _label(c, "1 / 3", Vector2(590, 604), Vector2(120, 44), 22, COL_TEXT, HORIZONTAL_ALIGNMENT_CENTER, VERTICAL_ALIGNMENT_CENTER, Color(0, 0, 0), 0, Color(0, 0, 0, 0), 0, 1)
	_col_next_btn = _button(c, "下一页  (D / →) ▶", Rect2(720, 604, 190, 44), false, 18, Color(0.7, 0.8, 1.0))
	_col_next_btn.pressed.connect(func(): collection_page_requested.emit(1))
	_label(c, "答对台词即可学会并点亮 ✓ · 每页 12 条 · F 切换「只看已学会」", Vector2(380, 660), Vector2(520, 20), 13, Color(0.66, 0.74, 0.92), HORIZONTAL_ALIGNMENT_CENTER, VERTICAL_ALIGNMENT_CENTER)


func refresh_collection(quotes: Array, learned: Array, page: int, filter_learned: bool, page_count: int) -> void:
	var items: Array = []
	for q in quotes:
		var qid: String = str(q["id"])
		var is_learned: bool = learned.has(qid)
		if filter_learned and not is_learned:
			continue
		items.append({"q": q, "learned": is_learned})
	_col_count_lbl.text = "已学会 %d / %d" % [learned.size(), quotes.size()]
	_col_filter_btn.text = ("筛选：已学会  (F)" if filter_learned else "筛选：全部  (F)")
	var per_page: int = 12
	var start: int = page * per_page
	_col_quote_ids = []
	for i in 12:
		var slot: Dictionary = _col_cards[i]
		var card: Panel = slot["card"]
		if start + i >= items.size():
			card.visible = false
			continue
		card.visible = true
		var it: Dictionary = items[start + i]
		var q: Dictionary = it["q"]
		var lrn: bool = bool(it["learned"])
		_col_quote_ids.append(str(q["id"]))
		var lv: int = int(q.get("level", 1))
		var lv_col: Color = [Color(0.5, 0.95, 0.65), Color(0.35, 0.80, 1.0), Color(1.0, 0.55, 0.45)][lv - 1]
		var mv: Label = slot["movie"]
		var men: String = str(q["movie_en"])
		if men.length() > 15:
			men = men.substr(0, 14) + "…"
		mv.text = "《%s》%s %d" % [str(q["movie_cn"]), men, int(q["year"])]
		var badge: Label = slot["badge"]
		var rtl: RichTextLabel = slot["rtl"]
		var tr: Label = slot["tr"]
		var thumb_bg: Panel = slot["thumb_bg"]
		var thumb: TextureRect = slot["thumb"]
		var thumb_ph: Label = slot["thumb_ph"]
		if lrn:
			badge.text = "✓ 已学会"
			badge.add_theme_color_override("font_color", COL_GREEN)
			card.add_theme_stylebox_override("panel", _style(Color(0.035, 0.075, 0.11, 0.95), Color(0.30, 0.90, 0.62, 0.85), 2, 14, Color(0.2, 0.9, 0.6, 0.18), 8))
			rtl.text = _sentence_bbcode(q, true)
			tr.text = str(q.get("translation", ""))
			tr.add_theme_color_override("font_color", Color(0.90, 0.94, 1.0))
			# v2: still thumbnail under the sentence (missing → text placeholder, never a blank box)
			var tex: Texture2D = _still_tex_for(str(q["id"]))
			thumb_bg.visible = true
			thumb.visible = tex != null
			thumb.texture = tex
			thumb_ph.visible = tex == null
			thumb_bg.add_theme_stylebox_override("panel", _style(Color(0.03, 0.05, 0.10, 0.95), Color(0.32, 0.80, 0.66, 0.7), 1, 8, Color(0, 0, 0, 0.3), 4))
			rtl.position = Vector2(116, 26)
			rtl.size = Vector2(168, 76)
			rtl.add_theme_font_size_override("normal_font_size", 13)
			rtl.add_theme_font_size_override("bold_font_size", 13)
			tr.position = Vector2(116, 104)
			tr.size = Vector2(168, 48)
			rtl.text = _sentence_bbcode(q, true)
		else:
			badge.text = "未解锁 Lv.%d" % lv
			badge.add_theme_color_override("font_color", lv_col)
			card.add_theme_stylebox_override("panel", _style(Color(0.045, 0.055, 0.11, 0.92), Color(0.30, 0.40, 0.68, 0.55), 1, 14, Color(0, 0, 0, 0.25), 4))
			# unrevealed: keep the blank visible, hide the answer + translation + NO still image
			var parts: PackedStringArray = str(q["line"]).split("___")
			var before: String = parts[0] if parts.size() > 0 else str(q["line"])
			var after: String = parts[1] if parts.size() > 1 else ""
			rtl.position = Vector2(12, 26)
			rtl.size = Vector2(272, 76)
			rtl.add_theme_font_size_override("normal_font_size", 16)
			rtl.add_theme_font_size_override("bold_font_size", 16)
			tr.position = Vector2(12, 104)
			tr.size = Vector2(272, 48)
			rtl.text = "[color=#b8c4dc]%s[bgcolor=#1c2a48][color=#7fb6ff]  ???  [/color][/bgcolor]%s[/color]" % [_esc(before), _esc(after)]
			tr.text = "（答对这句台词后解锁答案与翻译）"
			tr.add_theme_color_override("font_color", Color(0.55, 0.62, 0.8))
			thumb_bg.visible = false
			thumb.texture = null
			thumb.visible = false
			thumb_ph.visible = false
	_col_page_lbl.text = "%d / %d" % [page + 1, maxi(1, page_count)]
	_col_prev_btn.disabled = page <= 0
	_col_next_btn.disabled = page >= page_count - 1
	for b in [_col_prev_btn, _col_next_btn]:
		b.modulate.a = 0.4 if b.disabled else 1.0


# ================================================================ SUBTITLE

func _build_subtitle() -> void:
	_sub_panel = _panel(root, Rect2(282, 662, 772, 46), _style(Color(0.03, 0.04, 0.10, 0.92), Color(0.5, 0.78, 1.0, 0.7), 1, 14, Color(0, 0, 0, 0.45), 8), "Subtitle")
	_sub_panel.visible = false
	_sub_speaker = _label(_sub_panel, "诺瓦 NOVA", Vector2(14, 0), Vector2(120, 46), 16, COL_CYAN, HORIZONTAL_ALIGNMENT_LEFT, VERTICAL_ALIGNMENT_CENTER, Color(0, 0, 0), 0, Color(0, 0, 0, 0), 0, 0)
	_sub_line = _label(_sub_panel, "", Vector2(126, 0), Vector2(636, 46), 19, COL_TEXT, HORIZONTAL_ALIGNMENT_LEFT, VERTICAL_ALIGNMENT_CENTER, Color(0.02, 0.03, 0.1), 4)
	_sub_line.clip_text = true
	_sub_line.clip_text = false


func show_subtitle(cn: String, en: String, line: String, accent: Color, dur: float) -> void:
	last_subtitle_text = line
	last_subtitle_speaker = "%s %s" % [cn, en]
	_sub_speaker.text = last_subtitle_speaker
	_sub_speaker.add_theme_color_override("font_color", accent.lightened(0.25))
	_sub_line.text = line
	# v2: while the cinema-still moment is on screen the still carries the English line + translation,
	# so the bottom subtitle strip stays hidden (no doubled captions); last_subtitle_text still updates.
	if is_still_active():
		_sub_panel.visible = false
		subtitle_t = 0.0
		_title_glow.modulate.a = 1.0
		return
	_sub_panel.visible = true
	_sub_panel.modulate.a = 1.0
	subtitle_t = maxf(1.4, dur + 0.4)
	_title_glow.modulate.a = 1.0


func is_subtitle_visible() -> bool:
	return _sub_panel != null and _sub_panel.visible and subtitle_t > 0.0


func hide_subtitle() -> void:
	subtitle_t = 0.0
	if _sub_panel != null:
		_sub_panel.visible = false


# ================================================================ SCREENS/TICK

func clear_transient() -> void:
	# Drop per-round HUD feedback (banner, toast) so state never leaks into a new run / shot.
	_toast_t = 0.0
	if _hud_toast != null:
		_hud_toast.modulate.a = 0.0
		_hud_toast.text = ""
	if _hud_banner != null:
		_hud_banner.text = ""
	if _hud_banner_sub != null:
		_hud_banner_sub.text = ""
	subtitle_t = 0.0
	if _sub_panel != null:
		_sub_panel.visible = false
	hide_still()
	set_ult_cutin("", 0.0)
	set_ult_filter("", false)
	clear_floaters()
	_hitmarker_t = 0.0
	_hitmarker_kind = ""
	_hurt_t = 0.0
	_shield_fx_t = 0.0
	_combo_break_t = 0.0
	_combo_pop_t = 0.0
	_ult_ready_flash_t = 0.0
	if _hud_ult_panel != null:
		_hud_ult_panel.modulate.a = 1.0
	if _hud_combo_lbl != null:
		_hud_combo_lbl.position.x = 0.0
		_hud_combo_lbl.scale = Vector2.ONE
	if _hurt_flash != null:
		_hurt_flash.color = Color(1.0, 0.1, 0.08, 0.0)
		_hurt_flash.position = Vector2.ZERO
	if _hurt_vignette != null:
		_hurt_vignette.modulate = Color(1.0, 0.15, 0.10, 0.0)
		_hurt_vignette.position = Vector2.ZERO
	if _crosshair != null:
		_crosshair.queue_redraw()
	if _top_marker != null:
		_top_marker.queue_redraw()


func show_screen(name: String) -> void:
	clear_transient()
	_screen = name
	title_root.visible = name == "title"
	select_root.visible = name == "select"
	hud_root.visible = name == "play"
	result_root.visible = name == "result"
	collection_root.visible = name == "collection"
	pause_root.visible = false
	if name != "play":
		hud_root.visible = false
	# Subtitle strip sits above everything; it is allowed on title/select/collection/result.
	if name == "play" and not is_subtitle_visible():
		_sub_panel.visible = false


func tick(dt: float) -> void:
	_title_t += dt
	if subtitle_t > 0.0:
		subtitle_t -= dt
		if subtitle_t <= 0.0:
			_sub_panel.visible = false
		elif subtitle_t < 0.3:
			_sub_panel.modulate.a = clamp(subtitle_t / 0.3, 0.0, 1.0)
	if _toast_t > 0.0:
		_toast_t -= dt
		_hud_toast.modulate.a = clamp(_toast_t / 0.35, 0.0, 1.0)
	if title_root != null and title_root.visible:
		var pulse: float = 0.5 + 0.5 * sin(_title_t * 2.2)
		_title_glow.modulate.a = 0.30 + 0.35 * pulse
		_title_glow.position.y = 180.0 + sin(_title_t * 1.6) * 3.0
		_btn_start.modulate = Color(1.0, 1.0, 1.0, 0.88 + 0.12 * pulse)
	if hud_root != null and hud_root.visible:
		if _crosshair_gap > 6.0:
			_crosshair_gap = maxf(6.0, _crosshair_gap - dt * 46.0)
		if _crosshair != null:
			_crosshair.queue_redraw()
		# pulsing ring around the crosshair while reloading
		# (drawn by _draw_crosshair via _crosshair_gap)
	if select_root != null and select_root.visible:
		_sel_hint.modulate.a = 0.7 + 0.3 * sin(_title_t * 2.5)
	_tick_v2(dt)
