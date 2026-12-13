class_name OceanTheme
extends RefCounted

## 日本語対応 SystemFont + ガラス風深海UI共通テーマ

static func create_theme(accent: Color = Color("#7ca8ff"), panel_bg: Color = Color(0.016, 0.055, 0.133, 0.72)) -> Theme:
	var theme := Theme.new()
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
	theme.default_font = font
	theme.default_font_size = 13

	# Normal button
	var btn_normal := StyleBoxFlat.new()
	btn_normal.bg_color = Color(panel_bg.r, panel_bg.g, panel_bg.b, 0.68)
	btn_normal.border_color = Color(accent.r, accent.g, accent.b, 0.34)
	btn_normal.set_border_width_all(1)
	btn_normal.set_corner_radius_all(999)
	btn_normal.content_margin_left = 14
	btn_normal.content_margin_right = 14
	btn_normal.content_margin_top = 7
	btn_normal.content_margin_bottom = 7

	var btn_hover := btn_normal.duplicate()
	btn_hover.bg_color = Color(accent.r * 0.22, accent.g * 0.34, accent.b * 0.52, 0.82)
	btn_hover.border_color = Color(accent.r, accent.g, accent.b, 0.72)

	var btn_pressed := btn_normal.duplicate()
	btn_pressed.bg_color = Color(accent.r * 0.34, accent.g * 0.48, accent.b * 0.78, 0.88)
	btn_pressed.border_color = Color(min(1.0, accent.r * 1.25), min(1.0, accent.g * 1.25), 1.0, 0.96)

	theme.set_stylebox("normal", "Button", btn_normal)
	theme.set_stylebox("hover", "Button", btn_hover)
	theme.set_stylebox("pressed", "Button", btn_pressed)
	theme.set_stylebox("focus", "Button", btn_hover)
	theme.set_color("font_color", "Button", Color("#eaf2ff"))
	theme.set_color("font_hover_color", "Button", Color("#ffffff"))
	theme.set_color("font_pressed_color", "Button", Color("#ffffff"))
	theme.set_font_size("font_size", "Button", 12)

	var panel_sb := StyleBoxFlat.new()
	panel_sb.bg_color = panel_bg
	panel_sb.border_color = Color(accent.r, accent.g, accent.b, 0.34)
	panel_sb.set_border_width_all(1)
	panel_sb.set_corner_radius_all(12)
	panel_sb.content_margin_left = 14
	panel_sb.content_margin_right = 14
	panel_sb.content_margin_top = 9
	panel_sb.content_margin_bottom = 9
	theme.set_stylebox("panel", "PanelContainer", panel_sb)

	theme.set_color("font_color", "Label", Color("#eaf2ff"))
	return theme


static func make_active_button_style(accent: Color = Color("#7ca8ff")) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(accent.r * 0.36, accent.g * 0.50, accent.b * 0.82, 0.84)
	sb.border_color = Color(min(1.0, accent.r * 1.2), min(1.0, accent.g * 1.2), 1.0, 0.94)
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(999)
	sb.content_margin_left = 14
	sb.content_margin_right = 14
	sb.content_margin_top = 7
	sb.content_margin_bottom = 7
	return sb
