class_name GuideOverlayV2
extends Control

## 駿河湾深海 ROV ドキュメンタリー 3D→2D 生き物ガイドオーバーレイ
## - ライブ3D座標を2D投影し、精密なリーダー線＋ターゲットリング＋生態カードを距離順・重なり抑制で表示
## - フォーカス中の種は詳細バイオメカニクスカード側で表示するため自動除外

const MAX_TAGS := 6
const MAX_DIST := 38.0
const MIN_DIST := 0.85

const COLOR_LINE := Color(0.56, 0.82, 1.0, 0.48)
const COLOR_RING := Color(0.68, 0.90, 1.0, 0.72)
const COLOR_CARD_BG := Color(0.012, 0.032, 0.072, 0.78)
const COLOR_CARD_BORDER := Color(0.46, 0.74, 0.98, 0.42)

var _targets: Array[Dictionary] = []
var _cards: Array[PanelContainer] = []
var _enabled: bool = false
var _excluded_id: String = ""
var _draw_segments: Array[Dictionary] = [] # {anchor: Vector2, elbow: Vector2, card_edge: Vector2, alpha: float}


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	visible = false


func set_targets(targets: Array[Dictionary]) -> void:
	_targets = targets


func set_excluded_species(species_id: String) -> void:
	_excluded_id = species_id


func set_guide_enabled(enabled: bool) -> void:
	_enabled = enabled
	visible = enabled
	if not enabled:
		_draw_segments.clear()
		for card in _cards:
			card.visible = false
		queue_redraw()


func is_guide_enabled() -> bool:
	return _enabled


func _ensure_cards() -> void:
	if _cards.size() >= MAX_TAGS:
		return

	var sb := StyleBoxFlat.new()
	sb.bg_color = COLOR_CARD_BG
	sb.border_color = COLOR_CARD_BORDER
	sb.border_width_left = 2
	sb.border_width_top = 1
	sb.border_width_right = 1
	sb.border_width_bottom = 1
	sb.set_corner_radius_all(6)
	sb.content_margin_left = 10
	sb.content_margin_right = 10
	sb.content_margin_top = 6
	sb.content_margin_bottom = 6
	sb.shadow_color = Color(0.0, 0.0, 0.0, 0.45)
	sb.shadow_size = 8

	for _i in range(MAX_TAGS):
		var card := PanelContainer.new()
		card.mouse_filter = Control.MOUSE_FILTER_IGNORE
		card.add_theme_stylebox_override("panel", sb)
		card.custom_minimum_size = Vector2(215, 0)
		card.visible = false

		var vb := VBoxContainer.new()
		vb.name = "VBox"
		vb.mouse_filter = Control.MOUSE_FILTER_IGNORE
		vb.add_theme_constant_override("separation", 2)

		var header := HBoxContainer.new()
		header.name = "Header"
		header.mouse_filter = Control.MOUSE_FILTER_IGNORE
		header.add_theme_constant_override("separation", 6)

		var title := Label.new()
		title.name = "Title"
		title.mouse_filter = Control.MOUSE_FILTER_IGNORE
		title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		title.add_theme_font_size_override("font_size", 12)
		title.add_theme_color_override("font_color", Color("#f2f7ff"))

		var dist_lbl := Label.new()
		dist_lbl.name = "Dist"
		dist_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		dist_lbl.add_theme_font_size_override("font_size", 10)
		dist_lbl.add_theme_color_override("font_color", Color("#7dc4ff"))

		header.add_child(title)
		header.add_child(dist_lbl)

		var sci := Label.new()
		sci.name = "Sci"
		sci.mouse_filter = Control.MOUSE_FILTER_IGNORE
		sci.add_theme_font_size_override("font_size", 10)
		sci.add_theme_color_override("font_color", Color("#7e9fc4"))

		var note := Label.new()
		note.name = "Note"
		note.mouse_filter = Control.MOUSE_FILTER_IGNORE
		note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		note.custom_minimum_size = Vector2(205, 0)
		note.add_theme_font_size_override("font_size", 10)
		note.add_theme_color_override("font_color", Color("#c2daf5"))

		vb.add_child(header)
		vb.add_child(sci)
		vb.add_child(note)
		card.add_child(vb)
		add_child(card)
		_cards.append(card)


func update_overlay(cam: Camera3D) -> void:
	if not _enabled or cam == null or _targets.is_empty():
		if not _draw_segments.is_empty():
			_draw_segments.clear()
			queue_redraw()
		return

	_ensure_cards()
	var vp := get_viewport_rect().size
	var cam_pos := cam.global_position
	var cands: Array[Dictionary] = []

	for gt in _targets:
		var sid := str(gt.get("id", ""))
		if not _excluded_id.is_empty() and sid == _excluded_id:
			continue
		if not (gt.has("get_pos") and gt["get_pos"] is Callable):
			continue
		var fn: Callable = gt["get_pos"]
		if not fn.is_valid():
			continue
		var wp: Vector3 = fn.call()
		var dist := wp.distance_to(cam_pos)
		if dist < MIN_DIST or dist > MAX_DIST:
			continue
		if cam.is_position_behind(wp):
			continue
		var sp := cam.unproject_position(wp)
		if sp.x < 48.0 or sp.x > vp.x - 48.0 or sp.y < 64.0 or sp.y > vp.y - 96.0:
			continue
		cands.append({
			"gt": gt,
			"dist": dist,
			"sp": sp,
		})

	cands.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return float(a["dist"]) < float(b["dist"])
	)

	var placed: Array[Dictionary] = []
	for c in cands:
		var sp: Vector2 = c["sp"]
		var overlaps := false
		for p in placed:
			var psp: Vector2 = p["sp"]
			if absf(psp.x - sp.x) < 235.0 and absf(psp.y - sp.y) < 88.0:
				overlaps = true
				break
		if overlaps:
			continue
		placed.append(c)
		if placed.size() >= MAX_TAGS:
			break

	_draw_segments.clear()

	for i in range(_cards.size()):
		var card := _cards[i]
		if i < placed.size():
			var p: Dictionary = placed[i]
			var gt: Dictionary = p["gt"]
			var sp: Vector2 = p["sp"]
			var dist: float = float(p["dist"])

			var vb := card.get_node("VBox") as VBoxContainer
			var title := vb.get_node("Header/Title") as Label
			var dist_lbl := vb.get_node("Header/Dist") as Label
			var sci := vb.get_node("Sci") as Label
			var note := vb.get_node("Note") as Label

			title.text = str(gt.get("name", ""))
			dist_lbl.text = "%.1f m" % dist
			var sci_txt := str(gt.get("sci_name", ""))
			sci.text = sci_txt
			sci.visible = not sci_txt.is_empty()
			var note_txt := str(gt.get("behavior_note", gt.get("desc", "")))
			note.text = note_txt
			note.visible = not note_txt.is_empty()

			var sz := card.get_combined_minimum_size()
			# 右上にオフセット配置 (画面右端に近い場合は左上)
			var place_right := sp.x < vp.x * 0.68
			var offset_x := 28.0 if place_right else -(sz.x + 28.0)
			var cx := clampf(sp.x + offset_x, 22.0, maxf(22.0, vp.x - sz.x - 22.0))
			var cy := clampf(sp.y - sz.y - 22.0, 62.0, maxf(62.0, vp.y - sz.y - 88.0))
			card.position = Vector2(cx, cy)

			var alpha := clampf(1.18 - dist / MAX_DIST, 0.45, 0.96)
			card.modulate.a = alpha
			card.visible = true

			var card_edge := Vector2(cx if place_right else cx + sz.x, cy + sz.y * 0.5)
			var elbow := Vector2(sp.x + (16.0 if place_right else -16.0), card_edge.y)
			_draw_segments.append({
				"anchor": sp,
				"elbow": elbow,
				"edge": card_edge,
				"alpha": alpha,
			})
		else:
			card.visible = false

	queue_redraw()


func _draw() -> void:
	if not _enabled or _draw_segments.is_empty():
		return
	for seg in _draw_segments:
		var a: Vector2 = seg["anchor"]
		var elbow: Vector2 = seg["elbow"]
		var edge: Vector2 = seg["edge"]
		var alpha: float = float(seg["alpha"])
		var l_col := Color(COLOR_LINE.r, COLOR_LINE.g, COLOR_LINE.b, COLOR_LINE.a * alpha)
		var r_col := Color(COLOR_RING.r, COLOR_RING.g, COLOR_RING.b, COLOR_RING.a * alpha)

		# ターゲットリング
		draw_arc(a, 5.5, 0.0, TAU, 18, r_col, 1.25, true)
		draw_circle(a, 1.8, r_col)
		# 精密リーダー線 (斜め→水平)
		draw_line(a, elbow, l_col, 1.1, true)
		draw_line(elbow, edge, l_col, 1.1, true)
