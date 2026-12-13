class_name DeepSeaHudV2
extends Control

## 駿河湾深海 ROV ドキュメンタリー HUD (NHK Deep Ocean / BBC Blue Planet スタイル)
## - リアルタイムROVテレメトリ (水深 m・水温 ℃・方位 °・LED状態)
## - ゾーン切替 (自動巡航 / トワイライト帯 / 大陸棚斜面 / 冷水湧出帯)
## - 生物フォーカス切替 & リアル・バイオメカニクス解説カード
## - ROV ヘッドライト ON/OFF・3D生き物ガイド ON/OFF・ハイドロフォン音 ON/OFF・ポータル戻る
## - 日本語 SystemFont + 豆腐ゼロのクリーンな幾何Unicode記号

const GuideOverlayV2Script := preload("res://scripts/v2/ui/guide_overlay_v2.gd")

const ACCENT_CYAN := Color("#6ec4ff")
const ACCENT_ACTIVE := Color("#96d8ff")
const ACCENT_WARM := Color("#ffe0a3")
const BG_PANEL := Color(0.008, 0.022, 0.048, 0.74)
const BG_BTN := Color(0.014, 0.036, 0.074, 0.72)
const BG_BTN_HOVER := Color(0.055, 0.135, 0.245, 0.86)
const BG_BTN_ACTIVE := Color(0.095, 0.245, 0.425, 0.90)
const BORDER_SUBTLE := Color(0.45, 0.74, 0.98, 0.26)
const BORDER_ACTIVE := Color(0.62, 0.88, 1.0, 0.88)

const ZONE_META := {
	"auto": {
		"label": "自動巡航",
		"icon": "▸",
		"caption": "駿河トラフ全層を巡航観測 — 薄明帯から大陸棚斜面・冷水湧出帯へ潜航",
	},
	"twilight": {
		"label": "トワイライト帯",
		"icon": "◈",
		"caption": "水深 230–420 m — わずかな蒼光が届く中層をリュウグウノツカイ・サクラエビ・ハダカイワシが舞う",
	},
	"canyon": {
		"label": "大陸棚斜面",
		"icon": "▲",
		"caption": "水深 480–650 m — 急峻な泥岩テラスをタカアシガニが歩み、ラブカ・キンメダイ・サクラダイが棲む",
	},
	"seep": {
		"label": "冷水湧出帯",
		"icon": "✦",
		"caption": "水深 720–840 m — メタン湧出と生物発光の世界でメンダコ・オオグソクムシ・チョウチンアンコウが息づく",
	},
}

const ZONE_ORDER: Array[String] = ["auto", "twilight", "canyon", "seep"]

const ZONE_SHORT_BADGE := {
	"twilight": "トワイライト",
	"canyon": "大陸棚斜面",
	"seep": "冷水湧出帯",
}

# 外部参照
var _controller: Node = null
var _camera_rig: Node = null
var _ecosystem: Node = null
var _audio: Node = null

# 内部状態
var _current_zone: String = "auto"
var _focused_species_id: String = ""
var _focus_targets: Array[Dictionary] = []
var _rov_light_on: bool = true
var _guide_on: bool = false
var _sound_on: bool = false
var _focus_drawer_open: bool = false
var _idle_timer: float = 0.0
var _hud_faded: bool = false
var _pulse_time: float = 0.0
var _targets_synced: bool = false

# UIノード参照
var _frame_overlay: Control
var _guide_overlay: GuideOverlayV2Script
var _top_bar: PanelContainer
var _status_dot: Label
var _mode_badge: Label
var _depth_value: Label
var _temp_value: Label
var _hdg_value: Label
var _led_value: Label
var _zone_caption_panel: PanelContainer
var _zone_caption_label: Label
var _intro_overlay: CenterContainer
var _bio_card: PanelContainer
var _bio_zone_lbl: Label
var _bio_name_lbl: Label
var _bio_sci_lbl: Label
var _bio_note_lbl: Label
var _focus_drawer: PanelContainer
var _focus_grid: GridContainer
var _focus_buttons: Dictionary = {} # species_id -> Button
var _bottom_dock: MarginContainer
var _zone_buttons: Dictionary = {} # zone_id -> Button
var _focus_toggle_btn: Button
var _light_btn: Button
var _guide_btn: Button
var _sound_btn: Button

# 再利用スタイル
var _style_btn_active: StyleBoxFlat
var _style_btn_active_warm: StyleBoxFlat


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	theme = _build_documentary_theme()
	_build_ui()
	_fade_intro_after_delay()


func setup(controller: Node, camera_rig: Node, ecosystem: Node, audio: Node) -> void:
	## SurugaV2Controller からの自動ワイヤリング契約 (architecture_spec.md Section 3 & 6.B)
	_controller = controller
	_camera_rig = camera_rig
	_ecosystem = ecosystem
	_audio = audio

	if _camera_rig != null and is_instance_valid(_camera_rig):
		if _camera_rig.has_signal("activity_detected") and not _camera_rig.is_connected("activity_detected", _on_user_activity):
			_camera_rig.connect("activity_detected", _on_user_activity)
		if _camera_rig.has_signal("zone_changed") and not _camera_rig.is_connected("zone_changed", _on_camera_zone_changed):
			_camera_rig.connect("zone_changed", _on_camera_zone_changed)
		if _camera_rig.has_signal("focus_changed") and not _camera_rig.is_connected("focus_changed", _on_camera_focus_changed):
			_camera_rig.connect("focus_changed", _on_camera_focus_changed)
		if _camera_rig.has_signal("rov_light_changed") and not _camera_rig.is_connected("rov_light_changed", _on_camera_light_changed):
			_camera_rig.connect("rov_light_changed", _on_camera_light_changed)

		if _camera_rig.has_method("get_current_zone"):
			_current_zone = str(_camera_rig.call("get_current_zone"))
		if _camera_rig.has_method("is_rov_light_enabled"):
			_rov_light_on = bool(_camera_rig.call("is_rov_light_enabled"))

	if _audio != null and is_instance_valid(_audio) and _audio.has_method("is_sound_enabled"):
		_sound_on = bool(_audio.call("is_sound_enabled"))

	refresh_focus_targets()
	_sync_zone_ui()
	_sync_light_ui()
	_sync_guide_ui()
	_sync_sound_ui()
	_sync_focus_ui()


func refresh_focus_targets() -> void:
	if _ecosystem == null or not is_instance_valid(_ecosystem) or not _ecosystem.has_method("get_focus_targets"):
		return
	var raw: Variant = _ecosystem.call("get_focus_targets")
	if not (raw is Array):
		return
	var list: Array[Dictionary] = []
	for item in raw:
		if item is Dictionary:
			list.append(item)
	_focus_targets = list
	_targets_synced = not _focus_targets.is_empty()

	if _camera_rig != null and is_instance_valid(_camera_rig) and _camera_rig.has_method("set_focus_targets"):
		_camera_rig.call("set_focus_targets", _focus_targets)
	if _guide_overlay != null:
		_guide_overlay.set_targets(_focus_targets)
	_rebuild_focus_drawer_buttons()


# ── パブリック制御 API (QA検証スクリプト / コントローラ / UI 共通) ────────────

func set_zone(zone_id: String, snap: bool = false) -> void:
	if not ZONE_META.has(zone_id):
		return
	_current_zone = zone_id
	_focused_species_id = ""
	set_focus_drawer_open(false)
	if _camera_rig != null and is_instance_valid(_camera_rig) and _camera_rig.has_method("set_zone"):
		_camera_rig.call("set_zone", zone_id, snap)
	_sync_zone_ui()
	_sync_focus_ui()
	_on_user_activity()


func focus_creature(species_id: String, snap: bool = false) -> void:
	if not _targets_synced:
		refresh_focus_targets()
	if species_id.is_empty() or species_id == "none":
		_focused_species_id = ""
		if _camera_rig != null and is_instance_valid(_camera_rig) and _camera_rig.has_method("clear_focus"):
			_camera_rig.call("clear_focus", snap)
		_sync_focus_ui()
		_on_user_activity()
		return

	if _camera_rig != null and is_instance_valid(_camera_rig) and _camera_rig.has_method("focus_creature"):
		_camera_rig.call("focus_creature", species_id, snap)
		if _camera_rig.has_method("get_focused_species_id"):
			_focused_species_id = str(_camera_rig.call("get_focused_species_id"))
		else:
			_focused_species_id = species_id
	else:
		_focused_species_id = species_id

	if _audio != null and is_instance_valid(_audio) and _audio.has_method("trigger_focus_ping"):
		_audio.call("trigger_focus_ping")

	_sync_focus_ui()
	_on_user_activity()


func set_rov_light(enabled: bool, snap: bool = false) -> void:
	_rov_light_on = enabled
	if _camera_rig != null and is_instance_valid(_camera_rig) and _camera_rig.has_method("set_rov_light"):
		_camera_rig.call("set_rov_light", enabled, snap)
	_sync_light_ui()
	_on_user_activity()


func set_guide_visible(enabled: bool) -> void:
	_guide_on = enabled
	if not _targets_synced:
		refresh_focus_targets()
	if _guide_overlay != null:
		_guide_overlay.set_guide_enabled(enabled)
	_sync_guide_ui()
	_on_user_activity()


func set_sound_enabled(enabled: bool) -> void:
	_sound_on = enabled
	if _audio != null and is_instance_valid(_audio) and _audio.has_method("set_sound_enabled"):
		_audio.call("set_sound_enabled", enabled)
	_sync_sound_ui()
	_on_user_activity()


func set_focus_drawer_open(open: bool) -> void:
	if open and not _targets_synced:
		refresh_focus_targets()
	_focus_drawer_open = open
	if _focus_drawer != null:
		_focus_drawer.visible = open
	_sync_focus_ui()


func hide_intro_now() -> void:
	if _intro_overlay != null:
		_intro_overlay.visible = false


# ── フレーム更新 & キーボード操作 ─────────────────────────────────────────────

func _process(delta: float) -> void:
	var dt := minf(delta, 0.1)
	_pulse_time += dt

	# エコシステムが遅延生成された場合も自動同期
	if not _targets_synced and _ecosystem != null and is_instance_valid(_ecosystem):
		refresh_focus_targets()

	# ライブテレメトリ更新
	_update_telemetry_readout()

	# 3D→2D 生き物ガイド投影更新
	if _guide_overlay != null and _guide_on:
		var cam := _get_active_camera()
		if cam != null:
			_guide_overlay.update_overlay(cam)

	# ライブ計測インジケータの控えめな呼吸明滅
	if _status_dot != null:
		_status_dot.modulate.a = 0.55 + 0.45 * sin(_pulse_time * 2.2)

	# アイドル時 HUD 穏やかフェード (フォーカスドロワー開時は維持)
	if not _focus_drawer_open:
		_idle_timer += dt
		if _idle_timer > 14.0 and not _hud_faded:
			_hud_faded = true
			_tween_hud_alpha(0.46)


func _unhandled_input(event: InputEvent) -> void:
	if not (event is InputEventKey):
		return
	var ke := event as InputEventKey
	if not ke.pressed or ke.echo:
		return
	match ke.keycode:
		KEY_1:
			set_zone("auto", false)
		KEY_2:
			set_zone("twilight", false)
		KEY_3:
			set_zone("canyon", false)
		KEY_4:
			set_zone("seep", false)
		KEY_L:
			set_rov_light(not _rov_light_on)
		KEY_G:
			set_guide_visible(not _guide_on)
		KEY_M:
			set_sound_enabled(not _sound_on)
		KEY_F:
			set_focus_drawer_open(not _focus_drawer_open)
		KEY_BRACKETRIGHT, KEY_RIGHT:
			if not _focused_species_id.is_empty():
				_step_focus_creature(1)
		KEY_BRACKETLEFT, KEY_LEFT:
			if not _focused_species_id.is_empty():
				_step_focus_creature(-1)
		KEY_ESCAPE:
			if _focus_drawer_open:
				set_focus_drawer_open(false)
			elif not _focused_species_id.is_empty():
				focus_creature("", false)


# ── UI 構築 ───────────────────────────────────────────────────────────────────

func _build_documentary_theme() -> Theme:
	var t := Theme.new()
	var font := SystemFont.new()
	font.font_names = PackedStringArray([
		"Hiragino Sans",
		"Hiragino Kaku Gothic ProN",
		"YuGothic",
		"Noto Sans JP",
		"Meiryo",
		"sans-serif",
	])
	font.antialiasing = TextServer.FONT_ANTIALIASING_LCD
	t.default_font = font
	t.default_font_size = 12

	var btn_n := StyleBoxFlat.new()
	btn_n.bg_color = BG_BTN
	btn_n.border_color = BORDER_SUBTLE
	btn_n.set_border_width_all(1)
	btn_n.set_corner_radius_all(6)
	btn_n.content_margin_left = 12
	btn_n.content_margin_right = 12
	btn_n.content_margin_top = 6
	btn_n.content_margin_bottom = 6

	var btn_h := btn_n.duplicate() as StyleBoxFlat
	btn_h.bg_color = BG_BTN_HOVER
	btn_h.border_color = Color(ACCENT_CYAN.r, ACCENT_CYAN.g, ACCENT_CYAN.b, 0.68)

	var btn_p := btn_n.duplicate() as StyleBoxFlat
	btn_p.bg_color = BG_BTN_ACTIVE
	btn_p.border_color = BORDER_ACTIVE

	_style_btn_active = btn_p.duplicate() as StyleBoxFlat

	_style_btn_active_warm = btn_n.duplicate() as StyleBoxFlat
	_style_btn_active_warm.bg_color = Color(0.24, 0.22, 0.12, 0.84)
	_style_btn_active_warm.border_color = Color(ACCENT_WARM.r, ACCENT_WARM.g, ACCENT_WARM.b, 0.78)

	t.set_stylebox("normal", "Button", btn_n)
	t.set_stylebox("hover", "Button", btn_h)
	t.set_stylebox("pressed", "Button", btn_p)
	t.set_stylebox("focus", "Button", btn_h)
	t.set_color("font_color", "Button", Color("#e6f2ff"))
	t.set_color("font_hover_color", "Button", Color("#ffffff"))
	t.set_color("font_pressed_color", "Button", Color("#ffffff"))
	t.set_font_size("font_size", "Button", 12)

	var panel_sb := StyleBoxFlat.new()
	panel_sb.bg_color = BG_PANEL
	panel_sb.border_color = BORDER_SUBTLE
	panel_sb.set_border_width_all(1)
	panel_sb.set_corner_radius_all(8)
	panel_sb.content_margin_left = 14
	panel_sb.content_margin_right = 14
	panel_sb.content_margin_top = 8
	panel_sb.content_margin_bottom = 8
	t.set_stylebox("panel", "PanelContainer", panel_sb)
	t.set_color("font_color", "Label", Color("#e6f2ff"))
	return t


func _build_ui() -> void:
	# 0. ROV 光学ファインダーの繊細なコーナーブラケット (最背面・操作透過)
	_frame_overlay = _RovFrameTicks.new()
	_frame_overlay.name = "RovFrameTicks"
	add_child(_frame_overlay)

	# 1. 3D→2D 生き物ガイドオーバーレイ
	_guide_overlay = GuideOverlayV2Script.new()
	_guide_overlay.name = "GuideOverlayV2"
	add_child(_guide_overlay)

	# 2. 上部 ROV テレメトリバー
	var top_margin := MarginContainer.new()
	top_margin.name = "TopTelemetryMargin"
	top_margin.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	top_margin.add_theme_constant_override("margin_left", 20)
	top_margin.add_theme_constant_override("margin_right", 20)
	top_margin.add_theme_constant_override("margin_top", 14)
	top_margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(top_margin)

	_top_bar = PanelContainer.new()
	_top_bar.name = "TopTelemetryBar"
	_top_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var top_sb := StyleBoxFlat.new()
	top_sb.bg_color = Color(0.008, 0.020, 0.044, 0.68)
	top_sb.border_color = Color(0.45, 0.74, 0.98, 0.24)
	top_sb.border_width_bottom = 1
	top_sb.border_width_top = 1
	top_sb.border_width_left = 2
	top_sb.border_width_right = 1
	top_sb.set_corner_radius_all(6)
	top_sb.content_margin_left = 14
	top_sb.content_margin_right = 16
	top_sb.content_margin_top = 7
	top_sb.content_margin_bottom = 7
	_top_bar.add_theme_stylebox_override("panel", top_sb)
	top_margin.add_child(_top_bar)

	var top_hb := HBoxContainer.new()
	top_hb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top_hb.add_theme_constant_override("separation", 14)
	_top_bar.add_child(top_hb)

	var title_grp := HBoxContainer.new()
	title_grp.mouse_filter = Control.MOUSE_FILTER_IGNORE
	title_grp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_grp.add_theme_constant_override("separation", 10)
	top_hb.add_child(title_grp)

	_status_dot = Label.new()
	_status_dot.text = "●"
	_status_dot.add_theme_font_size_override("font_size", 10)
	_status_dot.add_theme_color_override("font_color", Color("#56e0ff"))
	title_grp.add_child(_status_dot)

	var mission_lbl := Label.new()
	mission_lbl.text = "駿河湾  SURUGA TROUGH  ROV"
	mission_lbl.add_theme_font_size_override("font_size", 12)
	mission_lbl.add_theme_color_override("font_color", Color("#eaf4ff"))
	title_grp.add_child(mission_lbl)

	var sep_l := Label.new()
	sep_l.text = "│"
	sep_l.add_theme_color_override("font_color", Color(0.45, 0.72, 0.98, 0.35))
	title_grp.add_child(sep_l)

	_mode_badge = Label.new()
	_mode_badge.text = "▸ 自動巡航"
	_mode_badge.add_theme_font_size_override("font_size", 12)
	_mode_badge.add_theme_color_override("font_color", ACCENT_ACTIVE)
	title_grp.add_child(_mode_badge)

	var telem_grp := HBoxContainer.new()
	telem_grp.mouse_filter = Control.MOUSE_FILTER_IGNORE
	telem_grp.add_theme_constant_override("separation", 18)
	top_hb.add_child(telem_grp)

	_depth_value = _add_telemetry_cell(telem_grp, "水深", "420 m", Color("#f2f8ff"))
	_temp_value = _add_telemetry_cell(telem_grp, "水温", "8.4℃", Color("#9fd8ff"))
	_hdg_value = _add_telemetry_cell(telem_grp, "方位", "016°", Color("#b8d2ee"))
	_led_value = _add_telemetry_cell(telem_grp, "LED", "ON", ACCENT_WARM)

	# 3. ゾーン解説マイクロキャプション (左上・テレメトリバー直下)
	_zone_caption_panel = PanelContainer.new()
	_zone_caption_panel.name = "ZoneCaptionPanel"
	_zone_caption_panel.position = Vector2(20, 56)
	_zone_caption_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var cap_sb := StyleBoxFlat.new()
	cap_sb.bg_color = Color(0.008, 0.020, 0.044, 0.56)
	cap_sb.border_color = Color(0.45, 0.74, 0.98, 0.18)
	cap_sb.set_border_width_all(1)
	cap_sb.set_corner_radius_all(6)
	cap_sb.content_margin_left = 12
	cap_sb.content_margin_right = 12
	cap_sb.content_margin_top = 5
	cap_sb.content_margin_bottom = 5
	_zone_caption_panel.add_theme_stylebox_override("panel", cap_sb)
	add_child(_zone_caption_panel)

	_zone_caption_label = Label.new()
	_zone_caption_label.text = str(ZONE_META["auto"]["caption"])
	_zone_caption_label.add_theme_font_size_override("font_size", 11)
	_zone_caption_label.add_theme_color_override("font_color", Color("#b7d3f2"))
	_zone_caption_panel.add_child(_zone_caption_label)

	# 4. 中央イントロタイトル (3.2秒後に自動フェードアウト)
	_intro_overlay = CenterContainer.new()
	_intro_overlay.name = "IntroOverlay"
	_intro_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_intro_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var intro_vb := VBoxContainer.new()
	intro_vb.alignment = BoxContainer.ALIGNMENT_CENTER
	intro_vb.add_theme_constant_override("separation", 6)

	var intro_kicker := Label.new()
	intro_kicker.text = "SURUGA BAY DEEP-SEA EXPEDITION  ・  DEPTH 240–820 m"
	intro_kicker.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	intro_kicker.add_theme_font_size_override("font_size", 11)
	intro_kicker.add_theme_color_override("font_color", Color("#8ec4ff"))

	var intro_h1 := Label.new()
	intro_h1.text = "駿  河  湾"
	intro_h1.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	intro_h1.add_theme_font_size_override("font_size", 50)
	intro_h1.add_theme_color_override("font_color", Color("#f2f7ff"))
	intro_h1.add_theme_color_override("font_shadow_color", Color(0.0, 0.02, 0.06, 0.88))
	intro_h1.add_theme_constant_override("shadow_offset_y", 3)

	var intro_sub := Label.new()
	intro_sub.text = "薄明のトワイライト帯から駿河トラフ冷水湧出帯へ"
	intro_sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	intro_sub.add_theme_font_size_override("font_size", 13)
	intro_sub.add_theme_color_override("font_color", Color("#c2dcf8"))

	intro_vb.add_child(intro_kicker)
	intro_vb.add_child(intro_h1)
	intro_vb.add_child(intro_sub)
	_intro_overlay.add_child(intro_vb)
	add_child(_intro_overlay)

	# 5. 生物フォーカス・バイオメカニクス詳細カード (左下・フォーカス時のみ表示、下部ドック直上に自動整列)
	var bio_anchor := VBoxContainer.new()
	bio_anchor.name = "BioCardAnchor"
	bio_anchor.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	bio_anchor.alignment = BoxContainer.ALIGNMENT_END
	bio_anchor.offset_left = 20
	bio_anchor.offset_right = 468
	bio_anchor.offset_top = -340
	bio_anchor.offset_bottom = -74
	bio_anchor.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(bio_anchor)

	_bio_card = PanelContainer.new()
	_bio_card.name = "BioFocusCard"
	_bio_card.visible = false
	var bio_sb := StyleBoxFlat.new()
	bio_sb.bg_color = Color(0.008, 0.024, 0.056, 0.84)
	bio_sb.border_color = Color(0.52, 0.82, 1.0, 0.50)
	bio_sb.border_width_left = 3
	bio_sb.border_width_top = 1
	bio_sb.border_width_right = 1
	bio_sb.border_width_bottom = 1
	bio_sb.set_corner_radius_all(8)
	bio_sb.content_margin_left = 14
	bio_sb.content_margin_right = 14
	bio_sb.content_margin_top = 11
	bio_sb.content_margin_bottom = 11
	bio_sb.shadow_color = Color(0.0, 0.0, 0.0, 0.5)
	bio_sb.shadow_size = 12
	_bio_card.add_theme_stylebox_override("panel", bio_sb)
	bio_anchor.add_child(_bio_card)

	var bio_vb := VBoxContainer.new()
	bio_vb.add_theme_constant_override("separation", 5)
	_bio_card.add_child(bio_vb)

	_bio_zone_lbl = Label.new()
	_bio_zone_lbl.add_theme_font_size_override("font_size", 10)
	_bio_zone_lbl.add_theme_color_override("font_color", ACCENT_CYAN)
	bio_vb.add_child(_bio_zone_lbl)

	var bio_title_row := HBoxContainer.new()
	bio_title_row.add_theme_constant_override("separation", 10)
	bio_vb.add_child(bio_title_row)

	_bio_name_lbl = Label.new()
	_bio_name_lbl.add_theme_font_size_override("font_size", 18)
	_bio_name_lbl.add_theme_color_override("font_color", Color("#f5faff"))
	bio_title_row.add_child(_bio_name_lbl)

	_bio_sci_lbl = Label.new()
	_bio_sci_lbl.size_flags_vertical = Control.SIZE_SHRINK_END
	_bio_sci_lbl.add_theme_font_size_override("font_size", 11)
	_bio_sci_lbl.add_theme_color_override("font_color", Color("#87a8ce"))
	bio_title_row.add_child(_bio_sci_lbl)

	_bio_note_lbl = Label.new()
	_bio_note_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_bio_note_lbl.custom_minimum_size = Vector2(380, 0)
	_bio_note_lbl.add_theme_font_size_override("font_size", 11)
	_bio_note_lbl.add_theme_color_override("font_color", Color("#cfe4fa"))
	bio_vb.add_child(_bio_note_lbl)

	var bio_ctrl := HBoxContainer.new()
	bio_ctrl.add_theme_constant_override("separation", 6)
	bio_vb.add_child(bio_ctrl)

	var prev_btn := Button.new()
	prev_btn.text = "◀ 前の生物"
	prev_btn.pressed.connect(func() -> void: _step_focus_creature(-1))
	bio_ctrl.add_child(prev_btn)

	var next_btn := Button.new()
	next_btn.text = "次の生物 ▶"
	next_btn.pressed.connect(func() -> void: _step_focus_creature(1))
	bio_ctrl.add_child(next_btn)

	var close_focus_btn := Button.new()
	close_focus_btn.text = "✕ 解除"
	close_focus_btn.pressed.connect(func() -> void: focus_creature("", false))
	bio_ctrl.add_child(close_focus_btn)

	var bio_hint := Label.new()
	bio_hint.text = "ドラッグで周回 ・ ホイールで接近"
	bio_hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bio_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	bio_hint.add_theme_font_size_override("font_size", 10)
	bio_hint.add_theme_color_override("font_color", Color(0.68, 0.82, 0.96, 0.72))
	bio_ctrl.add_child(bio_hint)

	# 6. 生物フォーカス選択ドロワー (下部ドック直上にポップアップ、自動下端揃え)
	var drawer_anchor := VBoxContainer.new()
	drawer_anchor.name = "FocusDrawerAnchor"
	drawer_anchor.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	drawer_anchor.alignment = BoxContainer.ALIGNMENT_END
	drawer_anchor.offset_left = -560
	drawer_anchor.offset_right = -20
	drawer_anchor.offset_top = -340
	drawer_anchor.offset_bottom = -74
	drawer_anchor.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(drawer_anchor)

	_focus_drawer = PanelContainer.new()
	_focus_drawer.name = "FocusSpeciesDrawer"
	_focus_drawer.visible = false
	var drw_sb := StyleBoxFlat.new()
	drw_sb.bg_color = Color(0.008, 0.022, 0.052, 0.90)
	drw_sb.border_color = Color(0.48, 0.78, 1.0, 0.45)
	drw_sb.set_border_width_all(1)
	drw_sb.set_corner_radius_all(8)
	drw_sb.content_margin_left = 12
	drw_sb.content_margin_right = 12
	drw_sb.content_margin_top = 10
	drw_sb.content_margin_bottom = 10
	drw_sb.shadow_color = Color(0.0, 0.0, 0.0, 0.55)
	drw_sb.shadow_size = 14
	_focus_drawer.add_theme_stylebox_override("panel", drw_sb)
	drawer_anchor.add_child(_focus_drawer)

	var drw_vb := VBoxContainer.new()
	drw_vb.add_theme_constant_override("separation", 8)
	_focus_drawer.add_child(drw_vb)

	var drw_head := HBoxContainer.new()
	drw_vb.add_child(drw_head)

	var drw_title := Label.new()
	drw_title.text = "◎ 生物クローズアップ観測 — 生態・遊泳モーションを至近距離で観察"
	drw_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	drw_title.add_theme_font_size_override("font_size", 11)
	drw_title.add_theme_color_override("font_color", ACCENT_ACTIVE)
	drw_head.add_child(drw_title)

	var drw_clear := Button.new()
	drw_clear.text = "✕ 解除"
	drw_clear.pressed.connect(func() -> void:
		focus_creature("", false)
		set_focus_drawer_open(false)
	)
	drw_head.add_child(drw_clear)

	_focus_grid = GridContainer.new()
	_focus_grid.columns = 3
	_focus_grid.add_theme_constant_override("h_separation", 6)
	_focus_grid.add_theme_constant_override("v_separation", 6)
	drw_vb.add_child(_focus_grid)

	# 7. 下部ミニマル・ドキュメンタリーコントロールバー
	_bottom_dock = MarginContainer.new()
	_bottom_dock.name = "BottomControlDock"
	_bottom_dock.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	_bottom_dock.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_bottom_dock.offset_top = -62
	_bottom_dock.offset_bottom = 0
	_bottom_dock.add_theme_constant_override("margin_left", 20)
	_bottom_dock.add_theme_constant_override("margin_right", 20)
	_bottom_dock.add_theme_constant_override("margin_bottom", 14)
	_bottom_dock.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_bottom_dock)

	var dock_hb := HBoxContainer.new()
	dock_hb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	dock_hb.add_theme_constant_override("separation", 8)
	_bottom_dock.add_child(dock_hb)

	# 左グループ: ゾーン切替
	var left_grp := HBoxContainer.new()
	left_grp.mouse_filter = Control.MOUSE_FILTER_IGNORE
	left_grp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left_grp.add_theme_constant_override("separation", 6)
	dock_hb.add_child(left_grp)

	for zid in ZONE_ORDER:
		var meta: Dictionary = ZONE_META[zid]
		var btn := Button.new()
		btn.text = "%s %s" % [str(meta["icon"]), str(meta["label"])]
		btn.pressed.connect(func() -> void: set_zone(zid, false))
		left_grp.add_child(btn)
		_zone_buttons[zid] = btn

	var drag_hint := Label.new()
	drag_hint.text = "ドラッグで見回す ・ ホイールでズーム"
	drag_hint.add_theme_font_size_override("font_size", 10)
	drag_hint.add_theme_color_override("font_color", Color(0.72, 0.84, 0.98, 0.56))
	left_grp.add_child(drag_hint)

	# 右グループ: 生物フォーカス / ROVライト / 生き物ガイド / サウンド / ポータル戻る
	var right_grp := HBoxContainer.new()
	right_grp.mouse_filter = Control.MOUSE_FILTER_IGNORE
	right_grp.add_theme_constant_override("separation", 6)
	dock_hb.add_child(right_grp)

	_focus_toggle_btn = Button.new()
	_focus_toggle_btn.text = "◎ 生物フォーカス"
	_focus_toggle_btn.pressed.connect(func() -> void:
		_on_user_activity()
		set_focus_drawer_open(not _focus_drawer_open)
	)
	right_grp.add_child(_focus_toggle_btn)

	_light_btn = Button.new()
	_light_btn.text = "◉ ROVライト ON"
	_light_btn.pressed.connect(func() -> void: set_rov_light(not _rov_light_on))
	right_grp.add_child(_light_btn)

	_guide_btn = Button.new()
	_guide_btn.text = "◈ 生き物ガイド"
	_guide_btn.pressed.connect(func() -> void: set_guide_visible(not _guide_on))
	right_grp.add_child(_guide_btn)

	_sound_btn = Button.new()
	_sound_btn.text = "♪ サウンド OFF"
	_sound_btn.pressed.connect(func() -> void: set_sound_enabled(not _sound_on))
	right_grp.add_child(_sound_btn)

	var portal_btn := Button.new()
	portal_btn.text = "◁ ポータル"
	portal_btn.pressed.connect(func() -> void:
		get_tree().change_scene_to_file("res://scenes/portal.tscn")
	)
	right_grp.add_child(portal_btn)

	_sync_zone_ui()
	_sync_light_ui()
	_sync_guide_ui()
	_sync_sound_ui()
	_sync_focus_ui()


func _add_telemetry_cell(parent: HBoxContainer, label_text: String, initial_val: String, val_color: Color) -> Label:
	var cell := HBoxContainer.new()
	cell.mouse_filter = Control.MOUSE_FILTER_IGNORE
	cell.add_theme_constant_override("separation", 5)
	parent.add_child(cell)

	var k := Label.new()
	k.text = label_text
	k.add_theme_font_size_override("font_size", 10)
	k.add_theme_color_override("font_color", Color("#7ea6cc"))
	cell.add_child(k)

	var v := Label.new()
	v.text = initial_val
	v.add_theme_font_size_override("font_size", 12)
	v.add_theme_color_override("font_color", val_color)
	cell.add_child(v)
	return v


func _rebuild_focus_drawer_buttons() -> void:
	if _focus_grid == null:
		return
	for ch in _focus_grid.get_children():
		ch.queue_free()
	_focus_buttons.clear()

	for target in _focus_targets:
		var sid := str(target.get("id", ""))
		var sname := str(target.get("name", sid))
		var zkey := str(target.get("zone", ""))
		var z_icon := str(ZONE_META.get(zkey, {}).get("icon", "◎"))
		var btn := Button.new()
		btn.text = "%s %s" % [z_icon, sname]
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
		btn.pressed.connect(func() -> void:
			if _focused_species_id == sid:
				focus_creature("", false)
			else:
				focus_creature(sid, false)
				set_focus_drawer_open(false)
		)
		_focus_grid.add_child(btn)
		_focus_buttons[sid] = btn

	_sync_focus_ui()


# ── UI 状態同期 & テレメトリ更新 ──────────────────────────────────────────────

func _update_telemetry_readout() -> void:
	var depth_m := 420.0
	var temp_c := 8.4
	var hdg := 0.0

	if _camera_rig != null and is_instance_valid(_camera_rig):
		if _camera_rig.has_method("get_depth_meters"):
			depth_m = float(_camera_rig.call("get_depth_meters"))
		if _camera_rig.has_method("get_water_temp_c"):
			temp_c = float(_camera_rig.call("get_water_temp_c"))
		if _camera_rig.has_method("get_heading_deg"):
			hdg = float(_camera_rig.call("get_heading_deg"))
	else:
		var cam := _get_active_camera()
		if cam != null:
			depth_m = clampf(220.0 + (30.0 - cam.global_position.y) * 14.5, 200.0, 950.0)
			var u := clampf((depth_m - 220.0) / 630.0, 0.0, 1.0)
			temp_c = lerpf(11.8, 4.2, pow(u, 0.72))

	if _depth_value != null:
		_depth_value.text = "%d m" % roundi(depth_m)
	if _temp_value != null:
		_temp_value.text = "%.1f℃" % temp_c
	if _hdg_value != null:
		_hdg_value.text = "%03d°" % (roundi(hdg) % 360)


func _sync_zone_ui() -> void:
	var meta: Dictionary = ZONE_META.get(_current_zone, ZONE_META["auto"])
	if _zone_caption_label != null:
		_zone_caption_label.text = str(meta["caption"])
	for zid in _zone_buttons.keys():
		var btn: Button = _zone_buttons[zid]
		if zid == _current_zone and _focused_species_id.is_empty():
			btn.add_theme_stylebox_override("normal", _style_btn_active)
		else:
			btn.remove_theme_stylebox_override("normal")
	if _mode_badge != null and _focused_species_id.is_empty():
		_mode_badge.text = "%s %s" % [str(meta["icon"]), str(meta["label"])]


func _sync_focus_ui() -> void:
	var active_target := _find_target(_focused_species_id)
	var is_focusing := not _focused_species_id.is_empty() and not active_target.is_empty()

	if _guide_overlay != null:
		_guide_overlay.set_excluded_species(_focused_species_id if is_focusing else "")

	if _bio_card != null:
		_bio_card.visible = is_focusing
		if is_focusing:
			var z_key := str(active_target.get("zone", ""))
			var z_name := str(ZONE_SHORT_BADGE.get(z_key, "駿河湾深海"))
			var d_txt := str(active_target.get("depth_text", ""))
			_bio_zone_lbl.text = "%s  ・  生息水深 %s" % [z_name, d_txt] if not d_txt.is_empty() else z_name
			_bio_name_lbl.text = str(active_target.get("name", _focused_species_id))
			_bio_sci_lbl.text = str(active_target.get("sci_name", ""))
			_bio_note_lbl.text = str(active_target.get("behavior_note", ""))

	if _zone_caption_panel != null:
		_zone_caption_panel.visible = not is_focusing

	if _focus_toggle_btn != null:
		if is_focusing:
			_focus_toggle_btn.text = "◎ %s" % str(active_target.get("name", "フォーカス中"))
			_focus_toggle_btn.add_theme_stylebox_override("normal", _style_btn_active)
		else:
			_focus_toggle_btn.text = "◎ 生物フォーカス"
			if _focus_drawer_open:
				_focus_toggle_btn.add_theme_stylebox_override("normal", _style_btn_active)
			else:
				_focus_toggle_btn.remove_theme_stylebox_override("normal")

	if _mode_badge != null:
		if is_focusing:
			_mode_badge.text = "◎ フォーカス: %s" % str(active_target.get("name", _focused_species_id))
		else:
			var meta: Dictionary = ZONE_META.get(_current_zone, ZONE_META["auto"])
			_mode_badge.text = "%s %s" % [str(meta["icon"]), str(meta["label"])]

	for sid in _focus_buttons.keys():
		var btn: Button = _focus_buttons[sid]
		if sid == _focused_species_id:
			btn.add_theme_stylebox_override("normal", _style_btn_active)
		else:
			btn.remove_theme_stylebox_override("normal")

	_sync_zone_ui()


func _sync_light_ui() -> void:
	if _light_btn != null:
		_light_btn.text = "◉ ROVライト ON" if _rov_light_on else "○ ROVライト OFF"
		if _rov_light_on:
			_light_btn.add_theme_stylebox_override("normal", _style_btn_active_warm)
		else:
			_light_btn.remove_theme_stylebox_override("normal")
	if _led_value != null:
		_led_value.text = "ON" if _rov_light_on else "OFF"
		_led_value.add_theme_color_override("font_color", ACCENT_WARM if _rov_light_on else Color("#6e849e"))


func _sync_guide_ui() -> void:
	if _guide_btn != null:
		_guide_btn.text = "◈ 生き物ガイド ON" if _guide_on else "◈ 生き物ガイド"
		if _guide_on:
			_guide_btn.add_theme_stylebox_override("normal", _style_btn_active)
		else:
			_guide_btn.remove_theme_stylebox_override("normal")


func _sync_sound_ui() -> void:
	if _sound_btn != null:
		_sound_btn.text = "♪ サウンド ON" if _sound_on else "♪ サウンド OFF"
		if _sound_on:
			_sound_btn.add_theme_stylebox_override("normal", _style_btn_active)
		else:
			_sound_btn.remove_theme_stylebox_override("normal")


func _step_focus_creature(step: int) -> void:
	if not _targets_synced:
		refresh_focus_targets()
	if _focus_targets.is_empty():
		return
	var idx := -1
	for i in range(_focus_targets.size()):
		if str(_focus_targets[i].get("id", "")) == _focused_species_id:
			idx = i
			break
	var next_idx := posmod(idx + step, _focus_targets.size()) if idx >= 0 else 0
	focus_creature(str(_focus_targets[next_idx].get("id", "")), false)


func _find_target(species_id: String) -> Dictionary:
	if species_id.is_empty():
		return {}
	for item in _focus_targets:
		if str(item.get("id", "")) == species_id or str(item.get("name", "")) == species_id:
			return item
	return {}


func _get_active_camera() -> Camera3D:
	if _camera_rig != null and is_instance_valid(_camera_rig) and _camera_rig.has_method("get_camera"):
		return _camera_rig.call("get_camera") as Camera3D
	var vp := get_viewport()
	return vp.get_camera_3d() if vp != null else null


# ── シグナルハンドラ & アイドルフェード ───────────────────────────────────────

func _on_camera_zone_changed(zone_id: String) -> void:
	_current_zone = zone_id
	_sync_zone_ui()


func _on_camera_focus_changed(species_id: String, _target: Dictionary) -> void:
	_focused_species_id = species_id
	_sync_focus_ui()


func _on_camera_light_changed(enabled: bool) -> void:
	_rov_light_on = enabled
	_sync_light_ui()


func _on_user_activity() -> void:
	_idle_timer = 0.0
	if _hud_faded:
		_hud_faded = false
		_tween_hud_alpha(1.0)


func _tween_hud_alpha(alpha: float) -> void:
	var tw := create_tween()
	tw.set_parallel(true)
	if _top_bar != null:
		tw.tween_property(_top_bar, "modulate:a", alpha, 0.45)
	if _zone_caption_panel != null:
		tw.tween_property(_zone_caption_panel, "modulate:a", alpha, 0.45)
	if _bottom_dock != null:
		tw.tween_property(_bottom_dock, "modulate:a", alpha, 0.45)


func _fade_intro_after_delay() -> void:
	if _intro_overlay == null:
		return
	var tw := create_tween()
	tw.tween_interval(3.0)
	tw.tween_property(_intro_overlay, "modulate:a", 0.0, 1.8)
	tw.tween_callback(func() -> void:
		if _intro_overlay != null:
			_intro_overlay.visible = false
	)


# ── 内部クラス: ROV 光学ファインダー極細コーナーティック ───────────────────────

class _RovFrameTicks extends Control:
	func _ready() -> void:
		set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		resized.connect(queue_redraw)

	func _draw() -> void:
		var s := size
		if s.x < 100.0 or s.y < 100.0:
			return
		var col := Color(0.62, 0.85, 1.0, 0.16)
		var m_x := 16.0
		var m_top := 56.0
		var m_bot := 68.0
		var tick := 14.0

		# 左上・右上・左下・右下の極細 L 字ブラケット
		draw_line(Vector2(m_x, m_top), Vector2(m_x + tick, m_top), col, 1.0)
		draw_line(Vector2(m_x, m_top), Vector2(m_x, m_top + tick), col, 1.0)

		draw_line(Vector2(s.x - m_x, m_top), Vector2(s.x - m_x - tick, m_top), col, 1.0)
		draw_line(Vector2(s.x - m_x, m_top), Vector2(s.x - m_x, m_top + tick), col, 1.0)

		draw_line(Vector2(m_x, s.y - m_bot), Vector2(m_x + tick, s.y - m_bot), col, 1.0)
		draw_line(Vector2(m_x, s.y - m_bot), Vector2(m_x, s.y - m_bot - tick), col, 1.0)

		draw_line(Vector2(s.x - m_x, s.y - m_bot), Vector2(s.x - m_x - tick, s.y - m_bot), col, 1.0)
		draw_line(Vector2(s.x - m_x, s.y - m_bot), Vector2(s.x - m_x, s.y - m_bot - tick), col, 1.0)

		# 中央の極微クロスヘア (不透明度 0.09 のみ、視覚を邪魔しない)
		var c := s * 0.5
		var cc := Color(0.72, 0.90, 1.0, 0.09)
		draw_line(c + Vector2(-10.0, 0.0), c + Vector2(-4.0, 0.0), cc, 1.0)
		draw_line(c + Vector2(4.0, 0.0), c + Vector2(10.0, 0.0), cc, 1.0)
		draw_line(c + Vector2(0.0, -10.0), c + Vector2(0.0, -4.0), cc, 1.0)
		draw_line(c + Vector2(0.0, 4.0), c + Vector2(0.0, 10.0), cc, 1.0)
