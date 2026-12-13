class_name GuideOverlay
extends Control

## 全海域共通 3D→2D 投影 生き物ガイドオーバーレイ (距離順ソート・重なり自動抑制・最大7件)

const MAX_TAGS := 7

var _targets: Array[Dictionary] = []
var _cards: Array[PanelContainer] = []
var _enabled: bool = false
var _accent: Color = Color("#7ca8ff")

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)
	visible = false


func setup(accent: Color = Color("#7ca8ff")) -> void:
	_accent = accent
	_ensure_cards()


func register_target(bio_name: String, desc: String, get_pos: Callable) -> void:
	_targets.append({
		"name": bio_name,
		"desc": desc,
		"get_pos": get_pos,
	})


func set_guide_enabled(on: bool) -> void:
	_enabled = on
	visible = on
	if not on:
		for card in _cards:
			card.visible = false


func is_guide_enabled() -> bool:
	return _enabled


func _ensure_cards() -> void:
	if _cards.size() >= MAX_TAGS:
		return
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.016, 0.055, 0.133, 0.80)
	sb.border_color = Color(_accent.r, _accent.g, _accent.b, 0.48)
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(10)
	sb.content_margin_left = 10
	sb.content_margin_right = 10
	sb.content_margin_top = 6
	sb.content_margin_bottom = 6
	sb.shadow_color = Color(0, 0, 0, 0.42)
	sb.shadow_size = 8

	for _i in range(MAX_TAGS):
		var card := PanelContainer.new()
		card.mouse_filter = Control.MOUSE_FILTER_IGNORE
		card.add_theme_stylebox_override("panel", sb)
		card.custom_minimum_size = Vector2(180, 0)
		card.visible = false

		var vb := VBoxContainer.new()
		vb.mouse_filter = Control.MOUSE_FILTER_IGNORE
		vb.add_theme_constant_override("separation", 2)

		var title := Label.new()
		title.name = "Title"
		title.mouse_filter = Control.MOUSE_FILTER_IGNORE
		title.add_theme_font_size_override("font_size", 12)
		title.add_theme_color_override("font_color", Color("#f2f8ff"))

		var desc := Label.new()
		desc.name = "Desc"
		desc.mouse_filter = Control.MOUSE_FILTER_IGNORE
		desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		desc.custom_minimum_size = Vector2(215, 0)
		desc.add_theme_font_size_override("font_size", 10)
		desc.add_theme_color_override("font_color", Color("#9fc2ff"))

		vb.add_child(title)
		vb.add_child(desc)
		card.add_child(vb)
		add_child(card)
		_cards.append(card)


func update_overlay(cam: Camera3D) -> void:
	if not _enabled or _targets.is_empty() or cam == null:
		return
	_ensure_cards()

	var vp_size := get_viewport_rect().size
	var cam_pos := cam.global_position
	var cands: Array[Dictionary] = []

	for gt in _targets:
		var fn: Callable = gt["get_pos"]
		var wp: Vector3 = fn.call()
		var dist := wp.distance_to(cam_pos)
		if dist > 32.0 or dist < 1.0:
			continue
		if cam.is_position_behind(wp):
			continue
		var sp := cam.unproject_position(wp)
		if sp.x < 70.0 or sp.x > vp_size.x - 70.0 or sp.y < 50.0 or sp.y > vp_size.y - 90.0:
			continue
		cands.append({"gt": gt, "dist": dist, "sx": sp.x, "sy": sp.y})

	cands.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return float(a["dist"]) < float(b["dist"])
	)

	var placed: Array[Dictionary] = []
	for c in cands:
		var overlap := false
		for p in placed:
			if absf(float(p["sx"]) - float(c["sx"])) < 220.0 and absf(float(p["sy"]) - float(c["sy"])) < 72.0:
				overlap = true
				break
		if overlap:
			continue
		placed.append(c)
		if placed.size() >= MAX_TAGS:
			break

	for i in range(_cards.size()):
		var card := _cards[i]
		if i < placed.size():
			var p := placed[i]
			var gt: Dictionary = p["gt"]
			var title := card.get_node("VBoxContainer/Title") as Label if card.has_node("VBoxContainer/Title") else card.get_child(0).get_child(0) as Label
			var desc := card.get_child(0).get_child(1) as Label
			title.text = str(gt["name"])
			desc.text = str(gt["desc"])
			var sz := card.get_combined_minimum_size()
			var sx := clampf(float(p["sx"]) - sz.x * 0.5, 16.0, maxf(16.0, vp_size.x - sz.x - 16.0))
			var sy := clampf(float(p["sy"]) - sz.y - 16.0, 68.0, maxf(68.0, vp_size.y - sz.y - 78.0))
			card.position = Vector2(sx, sy)
			card.modulate.a = clampf(1.25 - float(p["dist"]) / 30.0, 0.44, 0.96)
			card.visible = true
		else:
			card.visible = false
