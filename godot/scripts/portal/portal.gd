extends Control

## OCEAN ZONE 海域選択ポータル (日本列島海図＋海域詳細カード＋アニメーションプレビュー＋ダイレクト潜航)

var _selected_id: String = "suruga"
var _time: float = 0.0
var _map_canvas: Control
var _preview_stage: Control
var _preview_sprites: Array[Dictionary] = []
var _tab_buttons: Dictionary = {}

# 詳細パネルUI参照
var _badge_label: Label
var _coords_label: Label
var _title_label: Label
var _english_label: Label
var _region_label: Label
var _meta_current: Label
var _meta_depth: Label
var _meta_temp: Label
var _meta_coords: Label
var _summary_label: Label
var _zones_box: HBoxContainer
var _species_flow: HFlowContainer
var _dive_btn: Button
var _preview_fallback: Label

func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	theme = OceanTheme.create_theme(Color("#7ca8ff"), Color(0.018, 0.058, 0.145, 0.78))
	_build_ui()
	select_sea(_selected_id)


func _process(delta: float) -> void:
	_time += delta
	queue_redraw()
	if _map_canvas != null:
		_map_canvas.queue_redraw()
	if _preview_stage != null:
		_preview_stage.queue_redraw()
		var st_sz := _preview_stage.size
		for sp in _preview_sprites:
			var tex_rect: TextureRect = sp["node"]
			var base_rel: Vector2 = sp["pos"]
			var ph: float = sp["phase"]
			var h_px := st_sz.y * float(sp["h"])
			var tex_sz := tex_rect.texture.get_size() if tex_rect.texture != null else Vector2(128, 128)
			var w_px := h_px * (tex_sz.x / maxf(1.0, tex_sz.y))
			tex_rect.size = Vector2(w_px, h_px)
			tex_rect.position = Vector2(
				st_sz.x * base_rel.x + sin(_time * 0.7 + ph) * 8.0,
				st_sz.y * base_rel.y + cos(_time * 1.15 + ph) * 6.0
			)


func _draw() -> void:
	var sz := size
	var sea := SeasData.get_sea(_selected_id)
	var th: Dictionary = sea["theme"]
	var top_c: Color = th["top"]
	var mid_c: Color = th["mid"]
	var deep_c: Color = th["deep"]
	var acc_c: Color = th["accent"]

	# 背景の深海縦グラデーション
	var steps := 18
	for i in range(steps):
		var f0 := float(i) / float(steps)
		var f1 := float(i + 1) / float(steps)
		var c := top_c.lerp(mid_c, f0 * 2.0) if f0 < 0.5 else mid_c.lerp(deep_c, (f0 - 0.5) * 2.0)
		draw_rect(Rect2(0.0, sz.y * f0, sz.x, sz.y * (f1 - f0) + 1.5), c.darkened(0.42))

	# ゆるやかな水中光のゆらぎ＆深海プランクトン粒子
	for k in range(5):
		var cx := sz.x * (0.14 + float(k) * 0.19) + sin(_time * 0.25 + float(k) * 1.6) * 42.0
		var cy := sz.y * (0.12 + float(k % 2) * 0.18)
		var rad := 160.0 + float(k % 3) * 65.0
		draw_circle(Vector2(cx, cy), rad, Color(acc_c.r, acc_c.g, acc_c.b, 0.035))

	for p in range(28):
		var px := fposmod(float(p * 173 + 41) + sin(_time * 0.35 + float(p)) * 18.0, maxf(1.0, sz.x))
		var py := fposmod(float(p * 97 + 23) + _time * (6.0 + float(p % 5) * 2.2), maxf(1.0, sz.y))
		var pulse := 0.22 + 0.30 * sin(_time * 1.8 + float(p) * 1.3)
		draw_circle(Vector2(px, py), 1.4 + float(p % 3) * 0.6, Color(acc_c.r, acc_c.g, acc_c.b, pulse))


func _build_ui() -> void:
	var root_margin := MarginContainer.new()
	root_margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	root_margin.add_theme_constant_override("margin_left", 24)
	root_margin.add_theme_constant_override("margin_right", 24)
	root_margin.add_theme_constant_override("margin_top", 18)
	root_margin.add_theme_constant_override("margin_bottom", 18)
	add_child(root_margin)

	var root_vb := VBoxContainer.new()
	root_vb.add_theme_constant_override("separation", 14)
	root_margin.add_child(root_vb)

	# 1. ヘッダーバー
	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 14)
	root_vb.add_child(header)

	var brand_vb := VBoxContainer.new()
	brand_vb.add_theme_constant_override("separation", 2)
	brand_vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(brand_vb)

	var brand_title := Label.new()
	brand_title.text = "OCEAN ZONE  —  日本の海 3D インタラクティブ・ダイブ"
	brand_title.add_theme_font_size_override("font_size", 20)
	brand_title.add_theme_color_override("font_color", Color("#f2f8ff"))
	brand_vb.add_child(brand_title)

	var brand_sub := Label.new()
	brand_sub.text = "Godot 4.8 Compatibility (WebGL 2 / デスクトップ両対応)  ·  共通3D骨格基盤＋Vol.04 駿河湾 試作版"
	brand_sub.add_theme_font_size_override("font_size", 11)
	brand_sub.add_theme_color_override("font_color", Color("#9bc0ff"))
	brand_vb.add_child(brand_sub)

	var status_pill := PanelContainer.new()
	var pill_sb := StyleBoxFlat.new()
	pill_sb.bg_color = Color(0.08, 0.20, 0.44, 0.72)
	pill_sb.border_color = Color(0.49, 0.68, 1.0, 0.55)
	pill_sb.set_border_width_all(1)
	pill_sb.set_corner_radius_all(999)
	pill_sb.content_margin_left = 14
	pill_sb.content_margin_right = 14
	pill_sb.content_margin_top = 6
	pill_sb.content_margin_bottom = 6
	status_pill.add_theme_stylebox_override("panel", pill_sb)
	var pill_lbl := Label.new()
	pill_lbl.text = "●  Vol.04 駿河湾  潜航可能"
	pill_lbl.add_theme_font_size_override("font_size", 12)
	pill_lbl.add_theme_color_override("font_color", Color("#b8dcff"))
	status_pill.add_child(pill_lbl)
	header.add_child(status_pill)

	# 2. メイン2カラム (左: 日本列島海図, 右: 海域詳細カード)
	var main_hb := HBoxContainer.new()
	main_hb.size_flags_vertical = Control.SIZE_EXPAND_FILL
	main_hb.add_theme_constant_override("separation", 18)
	root_vb.add_child(main_hb)

	# 左パネル: 日本列島海図
	var map_panel := PanelContainer.new()
	map_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	map_panel.size_flags_stretch_ratio = 0.92
	map_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	main_hb.add_child(map_panel)

	_map_canvas = _JapanMapControl.new()
	_map_canvas.portal = self
	_map_canvas.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_map_canvas.size_flags_vertical = Control.SIZE_EXPAND_FILL
	map_panel.add_child(_map_canvas)

	# 右パネル: 海域詳細カード
	var detail_panel := PanelContainer.new()
	detail_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	detail_panel.size_flags_stretch_ratio = 1.15
	detail_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	main_hb.add_child(detail_panel)

	var detail_vb := VBoxContainer.new()
	detail_vb.add_theme_constant_override("separation", 10)
	detail_panel.add_child(detail_vb)

	# Badge + Coords row
	var top_row := HBoxContainer.new()
	detail_vb.add_child(top_row)
	_badge_label = Label.new()
	_badge_label.add_theme_font_size_override("font_size", 12)
	_badge_label.add_theme_color_override("font_color", Color("#7ca8ff"))
	_badge_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top_row.add_child(_badge_label)

	_coords_label = Label.new()
	_coords_label.add_theme_font_size_override("font_size", 11)
	_coords_label.add_theme_color_override("font_color", Color("#8fb0e0"))
	top_row.add_child(_coords_label)

	# Title row
	var title_hb := HBoxContainer.new()
	title_hb.add_theme_constant_override("separation", 14)
	detail_vb.add_child(title_hb)
	_title_label = Label.new()
	_title_label.add_theme_font_size_override("font_size", 32)
	_title_label.add_theme_color_override("font_color", Color("#ffffff"))
	title_hb.add_child(_title_label)

	var eng_vb := VBoxContainer.new()
	eng_vb.alignment = BoxContainer.ALIGNMENT_END
	title_hb.add_child(eng_vb)
	_english_label = Label.new()
	_english_label.add_theme_font_size_override("font_size", 12)
	_english_label.add_theme_color_override("font_color", Color("#8eb8ff"))
	eng_vb.add_child(_english_label)
	_region_label = Label.new()
	_region_label.add_theme_font_size_override("font_size", 12)
	_region_label.add_theme_color_override("font_color", Color("#c6dcff"))
	eng_vb.add_child(_region_label)

	# Animated Preview Stage
	_preview_stage = _PreviewStageControl.new()
	_preview_stage.portal = self
	_preview_stage.custom_minimum_size = Vector2(0, 195)
	_preview_stage.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_preview_stage.clip_contents = true
	detail_vb.add_child(_preview_stage)

	_preview_fallback = Label.new()
	_preview_fallback.set_anchors_preset(Control.PRESET_FULL_RECT)
	_preview_fallback.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_preview_fallback.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_preview_fallback.add_theme_font_size_override("font_size", 13)
	_preview_fallback.add_theme_color_override("font_color", Color("#a6c8f5"))
	_preview_stage.add_child(_preview_fallback)

	# 4メタデータ行
	var meta_grid := GridContainer.new()
	meta_grid.columns = 4
	meta_grid.add_theme_constant_override("h_separation", 8)
	detail_vb.add_child(meta_grid)
	_meta_current = _make_meta_box(meta_grid, "海流")
	_meta_depth = _make_meta_box(meta_grid, "水深")
	_meta_temp = _make_meta_box(meta_grid, "水温")
	_meta_coords = _make_meta_box(meta_grid, "海域座標")

	# 概要テキスト
	_summary_label = Label.new()
	_summary_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_summary_label.add_theme_font_size_override("font_size", 12)
	_summary_label.add_theme_color_override("font_color", Color("#d8e8ff"))
	detail_vb.add_child(_summary_label)

	# ゾーン直接潜航ボタン行
	var zone_title := Label.new()
	zone_title.text = "ゾーンを選んで直接潜航："
	zone_title.add_theme_font_size_override("font_size", 11)
	zone_title.add_theme_color_override("font_color", Color("#8eb4ea"))
	detail_vb.add_child(zone_title)

	_zones_box = HBoxContainer.new()
	_zones_box.add_theme_constant_override("separation", 8)
	detail_vb.add_child(_zones_box)

	# 登場生物チップ
	var sp_title := Label.new()
	sp_title.text = "主な登場生物："
	sp_title.add_theme_font_size_override("font_size", 11)
	sp_title.add_theme_color_override("font_color", Color("#8eb4ea"))
	detail_vb.add_child(sp_title)

	_species_flow = HFlowContainer.new()
	_species_flow.add_theme_constant_override("h_separation", 6)
	_species_flow.add_theme_constant_override("v_separation", 6)
	detail_vb.add_child(_species_flow)

	# メイン潜航ボタン
	_dive_btn = Button.new()
	_dive_btn.custom_minimum_size = Vector2(0, 44)
	_dive_btn.add_theme_font_size_override("font_size", 15)
	_dive_btn.pressed.connect(_on_dive_pressed)
	detail_vb.add_child(_dive_btn)

	# 3. ボトム Vol.01 - Vol.06 タブバー
	var tabs_hb := HBoxContainer.new()
	tabs_hb.add_theme_constant_override("separation", 8)
	tabs_hb.alignment = BoxContainer.ALIGNMENT_CENTER
	root_vb.add_child(tabs_hb)

	for s in SeasData.SEAS:
		var sid: String = s["id"]
		var btn := Button.new()
		var mark := "● " if s["status"] == "available" else "○ "
		btn.text = "%s%s %s" % [mark, s["vol"], s["name"]]
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn.pressed.connect(func() -> void: select_sea(sid))
		tabs_hb.add_child(btn)
		_tab_buttons[sid] = btn


func _make_meta_box(parent: GridContainer, label_txt: String) -> Label:
	var box := PanelContainer.new()
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.03, 0.09, 0.20, 0.65)
	sb.border_color = Color(0.45, 0.65, 1.0, 0.22)
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(8)
	sb.content_margin_left = 8
	sb.content_margin_right = 8
	sb.content_margin_top = 5
	sb.content_margin_bottom = 5
	box.add_theme_stylebox_override("panel", sb)
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 1)
	var k := Label.new()
	k.text = label_txt
	k.add_theme_font_size_override("font_size", 10)
	k.add_theme_color_override("font_color", Color("#7ea6df"))
	var v := Label.new()
	v.add_theme_font_size_override("font_size", 11)
	v.add_theme_color_override("font_color", Color("#eef6ff"))
	vb.add_child(k)
	vb.add_child(v)
	box.add_child(vb)
	parent.add_child(box)
	return v


func select_sea(sea_id: String) -> void:
	_selected_id = sea_id
	var sea := SeasData.get_sea(sea_id)
	var is_avail: bool = sea["status"] == "available"
	var acc: Color = sea["theme"]["accent"]

	_badge_label.text = "%s  ·  %s" % [sea["vol"], "Godot 3D 公開中" if is_avail else "Godot版 順次移植予定"]
	_badge_label.add_theme_color_override("font_color", acc if is_avail else Color("#8aa4c8"))
	_coords_label.text = sea["coords"]
	_title_label.text = sea["name"]
	_english_label.text = sea["english"]
	_region_label.text = sea["region"]
	_meta_current.text = sea["current"]
	_meta_depth.text = sea["depth"]
	_meta_temp.text = sea["temp"]
	_meta_coords.text = sea["coords"]
	_summary_label.text = sea["summary"]

	# プレビュースプライト再構築
	for sp in _preview_sprites:
		(sp["node"] as Node).queue_free()
	_preview_sprites.clear()

	var sprites_cfg: Array = sea["preview_sprites"]
	_preview_fallback.visible = sprites_cfg.is_empty()
	if sprites_cfg.is_empty():
		_preview_fallback.text = "%s %s — Godot 3D版 順次移植予定\n（現在は Vol.04 駿河湾 の3D深海を体験できます）" % [sea["vol"], sea["name"]]
	else:
		var idx := 0
		for cfg in sprites_cfg:
			var tex := load(cfg["path"]) as Texture2D
			if tex == null:
				continue
			var tex_rect := TextureRect.new()
			tex_rect.texture = tex
			tex_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			tex_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			tex_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
			_preview_stage.add_child(tex_rect)
			_preview_sprites.append({
				"node": tex_rect,
				"pos": cfg["pos"],
				"h": cfg["h"],
				"phase": float(idx) * 1.45,
			})
			idx += 1

	# ゾーン直接潜航ボタン再構築
	for ch in _zones_box.get_children():
		ch.queue_free()
	for z in sea["zones"]:
		var zb := Button.new()
		zb.text = str(z["label"])
		zb.disabled = not is_avail
		var zid: String = z["id"]
		zb.pressed.connect(func() -> void: dive_into(sea_id, zid))
		_zones_box.add_child(zb)

	# 生物チップ再構築
	for ch in _species_flow.get_children():
		ch.queue_free()
	var chip_sb := StyleBoxFlat.new()
	chip_sb.bg_color = Color(0.05, 0.13, 0.28, 0.72)
	chip_sb.border_color = Color(acc.r, acc.g, acc.b, 0.36)
	chip_sb.set_border_width_all(1)
	chip_sb.set_corner_radius_all(999)
	chip_sb.content_margin_left = 9
	chip_sb.content_margin_right = 9
	chip_sb.content_margin_top = 3
	chip_sb.content_margin_bottom = 3
	for sp_name in sea["species"]:
		var pc := PanelContainer.new()
		pc.add_theme_stylebox_override("panel", chip_sb)
		var lb := Label.new()
		lb.text = str(sp_name)
		lb.add_theme_font_size_override("font_size", 11)
		lb.add_theme_color_override("font_color", Color("#d8eaff"))
		pc.add_child(lb)
		_species_flow.add_child(pc)

	# メインCTAボタン
	if is_avail:
		_dive_btn.text = "▶  %s へ潜る（自動遊泳）" % sea["name"]
		_dive_btn.add_theme_stylebox_override("normal", OceanTheme.make_active_button_style(acc))
	else:
		_dive_btn.text = "▶  試作公開中の Vol.04 駿河湾 を体験する"
		_dive_btn.remove_theme_stylebox_override("normal")

	# タブのアクティブ強調
	for sid in _tab_buttons:
		var tb: Button = _tab_buttons[sid]
		if sid == _selected_id:
			tb.add_theme_stylebox_override("normal", OceanTheme.make_active_button_style(acc))
		else:
			tb.remove_theme_stylebox_override("normal")


func _on_dive_pressed() -> void:
	var sea := SeasData.get_sea(_selected_id)
	if sea["status"] == "available":
		dive_into(_selected_id, "auto")
	else:
		select_sea("suruga")
		dive_into("suruga", "auto")


func dive_into(sea_id: String, mode_id: String = "auto") -> void:
	var sea := SeasData.get_sea(sea_id)
	if sea["status"] != "available" or str(sea["scene_path"]).is_empty():
		return
	SeasData.launch_mode = mode_id
	get_tree().change_scene_to_file(str(sea["scene_path"]))


## 日本列島海図カスタム描画コントロール
class _JapanMapControl extends Control:
	var portal: Control

	const HOKKAIDO := [Vector2(372, 166), Vector2(394, 134), Vector2(416, 102), Vector2(448, 128), Vector2(474, 146), Vector2(452, 178), Vector2(422, 186), Vector2(396, 206), Vector2(372, 198)]
	const HONSHU := [Vector2(382, 224), Vector2(404, 240), Vector2(402, 290), Vector2(392, 342), Vector2(378, 378), Vector2(342, 396), Vector2(304, 404), Vector2(268, 412), Vector2(220, 424), Vector2(174, 434), Vector2(166, 418), Vector2(204, 398), Vector2(256, 384), Vector2(298, 360), Vector2(332, 326), Vector2(354, 278), Vector2(368, 232)]
	const SHIKOKU := [Vector2(218, 444), Vector2(258, 434), Vector2(262, 460), Vector2(226, 474), Vector2(206, 458)]
	const KYUSHU := [Vector2(146, 454), Vector2(178, 456), Vector2(182, 496), Vector2(162, 536), Vector2(138, 526), Vector2(132, 482)]
	const OKINAWA := [Vector2(114, 144), Vector2(136, 132), Vector2(146, 148), Vector2(126, 162)]
	const OGASAWARA := [Vector2(464, 512), Vector2(476, 516), Vector2(472, 532), Vector2(460, 524)]

	func _map_to_local(pt: Vector2) -> Vector2:
		var pad := 24.0
		var w := maxf(1.0, size.x - pad * 2.0)
		var h := maxf(1.0, size.y - pad * 2.0)
		var scale_f := minf(w / 560.0, h / 600.0)
		var off := Vector2((size.x - 560.0 * scale_f) * 0.5, (size.y - 600.0 * scale_f) * 0.5)
		return off + pt * scale_f

	func _to_poly(pts: Array) -> PackedVector2Array:
		var out := PackedVector2Array()
		for p in pts:
			out.append(_map_to_local(p))
		return out

	func _draw() -> void:
		if portal == null:
			return
		var font := ThemeDB.fallback_font
		if portal.theme != null and portal.theme.default_font != null:
			font = portal.theme.default_font

		# 緯線・経線グリッド
		var grid_col := Color(0.45, 0.68, 1.0, 0.12)
		for gx in range(1, 7):
			var x := size.x * float(gx) / 7.0
			draw_line(Vector2(x, 12.0), Vector2(x, size.y - 12.0), grid_col, 1.0)
		for gy in range(1, 8):
			var y := size.y * float(gy) / 8.0
			draw_line(Vector2(12.0, y), Vector2(size.x - 12.0, y), grid_col, 1.0)

		# 沖縄・小笠原インセット枠
		var oki_tl := _map_to_local(Vector2(66, 102))
		var oki_br := _map_to_local(Vector2(184, 194))
		draw_rect(Rect2(oki_tl, oki_br - oki_tl), Color(0.42, 0.68, 1.0, 0.24), false, 1.0)
		draw_string(font, oki_tl + Vector2(6, 14), "沖縄・慶良間", HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color("#8ab6eb"))

		var oga_tl := _map_to_local(Vector2(418, 476))
		var oga_br := _map_to_local(Vector2(524, 562))
		draw_rect(Rect2(oga_tl, oga_br - oga_tl), Color(0.42, 0.68, 1.0, 0.24), false, 1.0)
		draw_string(font, oga_tl + Vector2(6, 14), "小笠原諸島", HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color("#8ab6eb"))

		# 黒潮・親潮の海流ライン
		var kuroshio := PackedVector2Array([_map_to_local(Vector2(190, 540)), _map_to_local(Vector2(265, 488)), _map_to_local(Vector2(342, 434)), _map_to_local(Vector2(422, 376))])
		draw_polyline(kuroshio, Color(0.32, 0.72, 1.0, 0.25), 2.0, true)
		var oyashio := PackedVector2Array([_map_to_local(Vector2(494, 152)), _map_to_local(Vector2(452, 232)), _map_to_local(Vector2(426, 304))])
		draw_polyline(oyashio, Color(0.46, 0.94, 0.95, 0.24), 2.0, true)

		# 日本列島ポリゴン
		var land_fill := Color(0.11, 0.24, 0.42, 0.72)
		var land_edge := Color(0.50, 0.76, 1.0, 0.55)
		for island in [HOKKAIDO, HONSHU, SHIKOKU, KYUSHU, OKINAWA, OGASAWARA]:
			var poly := _to_poly(island)
			draw_colored_polygon(poly, land_fill)
			var closed := poly.duplicate()
			closed.append(poly[0])
			draw_polyline(closed, land_edge, 1.4, true)

		# タイトル & 凡例
		draw_string(font, Vector2(14, 24), "JAPAN ARCHIPELAGO  ·  SEA CHART", HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color("#8db6eb"))
		draw_string(font, Vector2(14, size.y - 12), "海域ピンをクリックして詳細を表示（● 潜航可能 / ○ 順次移植予定）", HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color("#7ea6dc"))

		# 6海域のピン描画
		var t_val: float = portal._time
		for s in SeasData.SEAS:
			var p := _map_to_local(s["map_pos"])
			var is_sel: bool = s["id"] == portal._selected_id
			var is_avail: bool = s["status"] == "available"
			var acc: Color = s["theme"]["accent"]

			if is_sel or is_avail:
				var pulse_r := (14.0 if is_sel else 10.0) + sin(t_val * 3.0) * 3.5
				draw_arc(p, pulse_r, 0.0, TAU, 28, Color(acc.r, acc.g, acc.b, 0.65 if is_sel else 0.35), 1.8, true)

			var core_col := acc if is_avail else Color(0.55, 0.68, 0.85, 0.68)
			draw_circle(p, 7.0 if is_sel else 5.2, core_col)
			draw_circle(p, 2.8, Color.WHITE if is_avail else Color("#c8daf0"))

			var lbl := "%s %s" % [s["vol"], s["name"]]
			var off := Vector2(12, 4)
			if s["id"] == "ogasawara":
				off = Vector2(-114, 4)
			elif s["id"] == "shiretoko":
				off = Vector2(-118, -10)
			elif s["id"] == "genkai":
				off = Vector2(-108, -10)
			draw_string(font, p + off, lbl, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color.WHITE if is_sel else Color("#b6d2f5"))

	func _gui_input(event: InputEvent) -> void:
		if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
			var best_id := ""
			var best_d := 34.0
			for s in SeasData.SEAS:
				var d := _map_to_local(s["map_pos"]).distance_to(event.position)
				if d < best_d:
					best_d = d
					best_id = s["id"]
			if not best_id.is_empty():
				portal.select_sea(best_id)


## プレビュー水槽ステージの背景描画
class _PreviewStageControl extends Control:
	var portal: Control

	func _draw() -> void:
		if portal == null:
			return
		var sea := SeasData.get_sea(portal._selected_id)
		var th: Dictionary = sea["theme"]
		var top_c: Color = th["top"]
		var deep_c: Color = th["deep"]
		var acc: Color = th["accent"]
		var steps := 12
		for i in range(steps):
			var f0 := float(i) / float(steps)
			var f1 := float(i + 1) / float(steps)
			draw_rect(Rect2(0.0, size.y * f0, size.x, size.y * (f1 - f0) + 1.5), top_c.lerp(deep_c, f0))
		# 微かな光柱
		for r in range(4):
			var rx := size.x * (0.18 + float(r) * 0.22) + sin(portal._time * 0.5 + float(r)) * 12.0
			var poly := PackedVector2Array([
				Vector2(rx - 14.0, 0.0), Vector2(rx + 14.0, 0.0),
				Vector2(rx + 48.0, size.y), Vector2(rx - 32.0, size.y),
			])
			draw_colored_polygon(poly, Color(acc.r, acc.g, acc.b, 0.06))
		draw_rect(Rect2(Vector2.ZERO, size), Color(acc.r, acc.g, acc.b, 0.30), false, 1.0)
