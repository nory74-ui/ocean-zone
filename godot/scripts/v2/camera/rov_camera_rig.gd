class_name RovCameraRig
extends Node3D

## 駿河湾深海 ROV シネマティックカメラリグ (Godot 4.8 Forward+)
## - 水中慣性・流体抵抗(線形+二次抗力)を備えた物理ベースのROV姿勢・移動シミュレーション
## - マウスドラッグ見回し / ホイールズーム (ゾーン時FOV・フォーカス時接近距離)
## - CameraAttributesPractical による自然なシネマティック被写界深度ボケ (オート露出無効で深海の暗さを保持)
## - ボリュメトリックフォグ散乱・実影対応のデュアル SpotLight3D ROV LED ヘッドライト (ON/OFF滑らか減光)
## - ゾーン滑らか潜航 + 生物クローズアップ追従モード (Creature Focus Tracking)

signal activity_detected
signal zone_changed(zone_id: String)
signal focus_changed(species_id: String, target: Dictionary)
signal rov_light_changed(enabled: bool)

const DEFAULT_FOV := 52.0
const MIN_FOV := 32.0
const MAX_FOV := 64.0
const MIN_PITCH := -1.18
const MAX_PITCH := 1.18
const SURF_Y := 30.0

# Species ID エイリアス (仕様書・モデル間で表記揺れがあっても確実にフォーカス可能)
const SPECIES_ALIASES := {
	"sakura_anthias": "sakuradai",
	"sakuradai": "sakura_anthias",
	"alfonsino": "kinmedai",
	"ctenophore": "comb_jelly",
	"flapjack": "mendako",
	"isopod": "giant_isopod",
}

# 外部コントローラ / エコシステム参照
var _controller: Node = null
var _ecosystem: Node = null
var _height_query_script: Script = null

# 冷水湧出帯の代表中心座標 (architecture_spec.md Section 4)
var _seep_center: Vector3 = Vector3(13.8, -8.8, -1.6)
var _seep_radius: float = 16.0

# 内部ノード
var _camera: Camera3D
var _cam_attrs: CameraAttributesPractical
var _light_left: SpotLight3D
var _light_right: SpotLight3D
var _macro_fill: OmniLight3D

# ゾーン定義: zone_id -> {pos: Vector3, look_at: Vector3, yaw: float, pitch: float, fov: float, orbit_amp: Vector3, pos_fn: Callable}
var _zones: Dictionary = {}
var _current_zone: String = "auto"
var _height_query: Callable = Callable()

# 生物フォーカス対象: Array[Dictionary]
# 各要素: {id, name, sci_name, depth, behavior_note, get_pos: Callable, focus_dist: float}
var _focus_targets: Array[Dictionary] = []
var _focused_species_id: String = ""
var _focused_target: Dictionary = {}
var _focus_orbit_yaw: float = 0.55
var _focus_orbit_pitch: float = 0.16
var _focus_look_offset: Vector3 = Vector3.ZERO
var _focus_dist_mult: float = 1.0
var _focus_zoom_scale: float = 1.0
var _focus_target_pos_smooth: Vector3 = Vector3.ZERO
var _focus_has_pos: bool = false

# 物理状態 (水中慣性・流体抵抗)
var _velocity: Vector3 = Vector3.ZERO
var _yaw: float = 0.20
var _pitch: float = -0.10
var _target_yaw: float = 0.20
var _target_pitch: float = -0.10
var _yaw_vel: float = 0.0
var _pitch_vel: float = 0.0
var _roll: float = 0.0
var _target_fov: float = DEFAULT_FOV

# ROV ヘッドライト制御
var _rov_light_enabled: bool = true
var _light_factor: float = 1.0
var _light_target_factor: float = 1.0
var _headlight_base_energy: float = 7.4
var _headlight_fog_energy: float = 3.2
var _macro_fill_base_energy: float = 0.42

# 入力・時間管理
var _dragging: bool = false
var _elapsed: float = 0.0
var _last_interact: float = -100.0
var _initialized: bool = false
var _auto_step_enabled: bool = true


func _ready() -> void:
	rotation_order = EULER_ORDER_YXZ
	_ensure_rig_nodes()
	if _zones.is_empty():
		_install_default_zones()
	if not _initialized:
		set_zone(_current_zone, true)
		_initialized = true


func _ensure_rig_nodes() -> void:
	# 既存の Camera3D があれば採用し、なければ生成
	_camera = get_node_or_null("Camera3D") as Camera3D
	if _camera == null:
		for child in get_children():
			if child is Camera3D:
				_camera = child as Camera3D
				break
	if _camera == null:
		_camera = Camera3D.new()
		_camera.name = "Camera3D"
		add_child(_camera)

	_camera.current = true
	_camera.fov = DEFAULT_FOV
	_camera.near = 0.08
	_camera.far = 360.0

	# CameraAttributesPractical: 深海の暗さを壊さないよう auto_exposure は OFF、繊細な遠景DOFボケのみ有効化
	_cam_attrs = CameraAttributesPractical.new()
	_cam_attrs.auto_exposure_enabled = false
	_cam_attrs.exposure_multiplier = 1.0
	_cam_attrs.dof_blur_far_enabled = true
	_cam_attrs.dof_blur_far_distance = 28.0
	_cam_attrs.dof_blur_far_transition = 24.0
	_cam_attrs.dof_blur_near_enabled = false
	_cam_attrs.dof_blur_near_distance = 0.15
	_cam_attrs.dof_blur_near_transition = 0.10
	_cam_attrs.dof_blur_amount = 0.045
	_camera.attributes = _cam_attrs

	# デュアル ROV LED ヘッドライト (左主灯のみ影有効でシャドウ描画負荷を半減しつつ、左右視差＋ボリュメトリック光錐を維持)
	_light_left = _create_or_get_headlight("RovHeadlightLeft", Vector3(-0.68, -0.26, -0.18), deg_to_rad(-2.2), deg_to_rad(4.6), true)
	_light_right = _create_or_get_headlight("RovHeadlightRight", Vector3(0.68, -0.26, -0.18), deg_to_rad(-2.2), deg_to_rad(-4.6), false)

	# 近接マクロ撮影時の微弱補助光 (ハード影を作らず湿潤クリアコートの質感を引き出す)
	_macro_fill = get_node_or_null("RovMacroFill") as OmniLight3D
	if _macro_fill == null:
		_macro_fill = OmniLight3D.new()
		_macro_fill.name = "RovMacroFill"
		add_child(_macro_fill)
	_macro_fill.position = Vector3(0.0, 0.16, -0.35)
	_macro_fill.light_color = Color(0.84, 0.94, 1.0)
	_macro_fill.light_energy = _macro_fill_base_energy
	_macro_fill.light_volumetric_fog_energy = 0.35
	_macro_fill.omni_range = 6.5
	_macro_fill.omni_attenuation = 1.8
	_macro_fill.shadow_enabled = false

	_apply_light_factor(_light_factor)


func _create_or_get_headlight(node_name: String, offset: Vector3, pitch_rad: float, yaw_rad: float, cast_shadow: bool) -> SpotLight3D:
	var light := get_node_or_null(node_name) as SpotLight3D
	if light == null:
		light = SpotLight3D.new()
		light.name = node_name
		add_child(light)
	light.position = offset
	light.rotation = Vector3(pitch_rad, yaw_rad, 0.0)
	light.light_color = Color(0.86, 0.96, 1.0) # 5400K 海洋調査用高演色LED
	light.light_energy = _headlight_base_energy
	light.light_indirect_energy = 0.65
	light.light_volumetric_fog_energy = _headlight_fog_energy
	light.light_specular = 0.95
	light.spot_range = 38.0
	light.spot_attenuation = 1.45
	light.spot_angle = 33.0
	light.spot_angle_attenuation = 1.85
	light.shadow_enabled = cast_shadow
	light.shadow_bias = 0.045
	light.shadow_normal_bias = 1.2
	light.shadow_blur = 1.6
	return light


func _install_default_zones() -> void:
	# architecture_spec.md Section 4 の駿河湾公式ゾーン座標
	_zones = {
		"auto": {
			"pos": Vector3(-4.0, 11.0, 19.0),
			"look_at": Vector3(2.0, 2.0, -1.0),
			"yaw": 0.28,
			"pitch": -0.22,
			"fov": 52.0,
		},
		"twilight": {
			"pos": Vector3(-5.5, 16.5, 16.0),
			"look_at": Vector3(-1.5, 13.5, 0.0),
			"yaw": 0.24,
			"pitch": -0.14,
			"fov": 54.0,
		},
		"canyon": {
			"pos": Vector3(-4.5, 3.2, 13.5),
			"look_at": Vector3(-1.2, -0.4, 0.5),
			"yaw": -0.24,
			"pitch": -0.24,
			"fov": 50.0,
		},
		"seep": {
			"pos": Vector3(7.2, -5.2, 9.8),
			"look_at": Vector3(13.8, -8.8, -1.6),
			"yaw": -0.52,
			"pitch": -0.32,
			"fov": 48.0,
		},
	}


# ── 外部設定 / 統合 API ───────────────────────────────────────────────────────

func setup(controller: Node, ecosystem: Node = null) -> void:
	## SurugaV2Controller からの自動ワイヤリング契約 (architecture_spec.md Section 3 & 6.B)
	_controller = controller
	_ecosystem = ecosystem
	_ensure_rig_nodes()

	# SurugaHeightQuery が存在する場合は動的ロードして地形衝突回避と湧出帯強度に連携
	var hq_path := "res://scripts/v2/env/suruga_height_query.gd"
	if ResourceLoader.exists(hq_path):
		var loaded := load(hq_path)
		if loaded is Script:
			_height_query_script = loaded as Script

	# コントローラからゾーン定義を取得 (提供されていれば優先、なければ公式デフォルト)
	if _controller != null and _controller.has_method("get_zones"):
		var ctrl_zones: Variant = _controller.call("get_zones")
		if ctrl_zones is Dictionary and not (ctrl_zones as Dictionary).is_empty():
			var merged := _zones.duplicate(true)
			for zid in (ctrl_zones as Dictionary).keys():
				var zval: Variant = (ctrl_zones as Dictionary)[zid]
				if zval is Dictionary:
					var entry: Dictionary = merged.get(zid, {}).duplicate(true)
					for k in (zval as Dictionary).keys():
						entry[k] = (zval as Dictionary)[k]
					# pos / cam_pos どちらのキー名にも対応
					if entry.has("cam_pos") and not entry.has("pos"):
						entry["pos"] = entry["cam_pos"]
					if entry.has("camera_pos") and not entry.has("pos"):
						entry["pos"] = entry["camera_pos"]
					if entry.has("target") and not entry.has("look_at"):
						entry["look_at"] = entry["target"]
					merged[zid] = entry
			_zones = merged

	if _zones.is_empty():
		_install_default_zones()

	# エコシステムのフォーカス対象を取得
	_refresh_focus_targets_from_ecosystem()

	# ポータルからの launch_mode を反映
	var init_zone := _current_zone
	var seas_path := "res://data/seas_data.gd"
	if ResourceLoader.exists(seas_path):
		var sd: Variant = load(seas_path)
		if sd != null and "launch_mode" in sd:
			var lm := str(sd.get("launch_mode"))
			if _zones.has(lm):
				init_zone = lm

	_initialized = true
	set_zone(init_zone, true)


func _refresh_focus_targets_from_ecosystem() -> void:
	if _ecosystem != null and is_instance_valid(_ecosystem) and _ecosystem.has_method("get_focus_targets"):
		var raw: Variant = _ecosystem.call("get_focus_targets")
		if raw is Array:
			var typed: Array[Dictionary] = []
			for item in raw:
				if item is Dictionary:
					typed.append(item)
			if not typed.is_empty():
				_focus_targets = typed


func configure_zones(zones_cfg: Dictionary, initial_zone: String = "auto", snap: bool = true) -> void:
	## architecture_spec.md のゾーン座標辞書を登録
	## 各値: {pos: Vector3, look_at: Vector3 (任意), yaw: float (任意), pitch: float (任意), fov: float (任意), pos_fn: Callable (任意)}
	_zones = zones_cfg.duplicate(true)
	_initialized = true
	if _zones.has(initial_zone):
		set_zone(initial_zone, snap)
	elif not _zones.is_empty():
		set_zone(str(_zones.keys()[0]), snap)


func set_height_query(query_fn: Callable) -> void:
	## 地形衝突回避用 HeightQuery(x: float, z: float) -> float を登録
	_height_query = query_fn


func set_seep_center(center: Vector3, radius: float = 16.0) -> void:
	_seep_center = center
	_seep_radius = maxf(2.0, radius)


func set_focus_targets(targets: Array[Dictionary]) -> void:
	## SurugaEcosystemV2.get_focus_targets() の配列を登録
	_focus_targets = targets
	if not _focused_species_id.is_empty():
		var found := _find_focus_target(_focused_species_id)
		if not found.is_empty():
			_focused_target = found


func set_auto_step_enabled(enabled: bool) -> void:
	## シーン側から step_camera(t, dt) を明示呼び出ししたい場合は false にする
	_auto_step_enabled = enabled


func get_camera() -> Camera3D:
	return _camera


# ── パブリック制御 API (HUD / QA 検証スクリプト共通) ──────────────────────────

func set_zone(zone_id: String, snap: bool = false) -> void:
	if not _zones.has(zone_id):
		return
	var was_focusing := not _focused_species_id.is_empty()
	_focused_species_id = ""
	_focused_target = {}
	_focus_has_pos = false
	_current_zone = zone_id

	var cfg: Dictionary = _zones[zone_id]
	var desired_pos := _enforce_terrain_clearance(_eval_zone_pos(zone_id, _elapsed), 1.35)
	var desired_angles := _compute_zone_angles(cfg, desired_pos)
	_target_yaw = desired_angles.x
	_target_pitch = clampf(desired_angles.y, MIN_PITCH, MAX_PITCH)
	_target_fov = clampf(float(cfg.get("fov", DEFAULT_FOV)), MIN_FOV, MAX_FOV)

	if zone_id != "auto":
		_last_interact = _elapsed

	if snap:
		_set_world_pos(desired_pos)
		_velocity = Vector3.ZERO
		_yaw = _target_yaw
		_pitch = _target_pitch
		_yaw_vel = 0.0
		_pitch_vel = 0.0
		_roll = 0.0
		rotation = Vector3(_pitch, _yaw, 0.0)
		if _camera != null:
			_camera.fov = _target_fov
		_update_dof(16.0, false, true)

	if was_focusing:
		focus_changed.emit("", {})
	zone_changed.emit(zone_id)


func focus_creature(species_id: String, snap: bool = false) -> void:
	## 指定生物へのクローズアップ追従モード切替 ("" または "none" でフォーカス解除)
	if species_id.is_empty() or species_id == "none":
		if not _focused_species_id.is_empty():
			_focused_species_id = ""
			_focused_target = {}
			_focus_has_pos = false
			focus_changed.emit("", {})
			set_zone(_current_zone, snap)
		return

	if _focus_targets.is_empty():
		_refresh_focus_targets_from_ecosystem()

	var target := _find_focus_target(species_id)
	if target.is_empty():
		_refresh_focus_targets_from_ecosystem()
		target = _find_focus_target(species_id)
	if target.is_empty():
		return

	_focused_species_id = str(target.get("id", species_id))
	_focused_target = target
	_focus_zoom_scale = 1.0
	_last_interact = _elapsed

	# 種ごとの最適なシネマティック構図 (3/4 アングル・垂直種の上部余白・底生種の見通し確保)
	var is_benthic := _focused_species_id in ["giant_isopod", "mendako", "spider_crab"]
	var default_yaw := float(target.get("orbit_yaw", 0.56))
	var default_pitch := float(target.get("orbit_pitch", 0.28 if is_benthic else (0.04 if _focused_species_id == "oarfish" else 0.12)))
	_focus_look_offset = Vector3.ZERO
	_focus_dist_mult = 1.0

	if target.has("focus_offset") and target["focus_offset"] is Vector3:
		var fo: Vector3 = target["focus_offset"]
		var horiz_len := Vector2(fo.x, fo.z).length()
		if horiz_len < 0.01:
			# 純粋な垂直オフセットはカメラ俯角ではなく注視点の高さ補正として適用
			_focus_look_offset = fo
		elif fo.length_squared() > 0.001:
			var fdir := fo.normalized()
			default_yaw = atan2(fdir.x, fdir.z)
			default_pitch = asin(clampf(fdir.y, -0.45, 0.52))

	if _focused_species_id == "oarfish":
		# 縦泳ぎリュウグウノツカイの頭部冠と背鰭全体が画面内に美しく収まるよう注視点を引き上げ
		_focus_look_offset.y = maxf(_focus_look_offset.y, 0.72)

	_focus_orbit_pitch = clampf(default_pitch, -0.45, 0.62)
	_target_fov = clampf(float(target.get("focus_fov", 48.0 if _focused_species_id == "oarfish" else 46.0)), MIN_FOV, MAX_FOV)

	var creature_pos := _eval_target_pos(target) + _focus_look_offset
	_focus_target_pos_smooth = creature_pos
	_focus_has_pos = true

	var dist := _get_target_focus_dist(target) * _focus_dist_mult
	# 噴出孔・気泡柱・岩塊に遮られない最も見通しの良い方位角を自動選定
	_focus_orbit_yaw = _pick_clear_focus_yaw(creature_pos, dist, _focus_orbit_pitch, default_yaw)

	if snap:
		var cam_pos := _compute_focus_camera_pos(creature_pos, dist, _focus_orbit_yaw, _focus_orbit_pitch)
		_set_world_pos(cam_pos)
		_velocity = Vector3.ZERO
		var aim := _angles_towards(cam_pos, creature_pos)
		_yaw = aim.x
		_pitch = aim.y
		_target_yaw = aim.x
		_target_pitch = aim.y
		_yaw_vel = 0.0
		_pitch_vel = 0.0
		_roll = 0.0
		rotation = Vector3(_pitch, _yaw, 0.0)
		if _camera != null:
			_camera.fov = _target_fov
		_update_dof(cam_pos.distance_to(creature_pos), true, true)

	focus_changed.emit(_focused_species_id, _focused_target)


func clear_focus(snap: bool = false) -> void:
	focus_creature("", snap)


func set_rov_light(enabled: bool, snap: bool = false) -> void:
	_rov_light_enabled = enabled
	_light_target_factor = 1.0 if enabled else 0.0
	if snap:
		_light_factor = _light_target_factor
		_apply_light_factor(_light_factor)
	rov_light_changed.emit(enabled)


func is_rov_light_enabled() -> bool:
	return _rov_light_enabled


func get_current_zone() -> String:
	return _current_zone


func get_focused_species_id() -> String:
	return _focused_species_id


func get_focused_target() -> Dictionary:
	return _focused_target


func get_focus_targets() -> Array[Dictionary]:
	return _focus_targets


# ── テレメトリ取得 API (architecture_spec.md Section 2 準拠) ─────────────────

static func world_y_to_depth_m(world_y: float) -> float:
	return clampf(220.0 + (SURF_Y - world_y) * 14.5, 200.0, 950.0)


static func depth_m_to_temp_c(depth_m: float) -> float:
	var t := clampf((depth_m - 220.0) / 630.0, 0.0, 1.0)
	return lerpf(11.8, 4.2, pow(t, 0.72))


func get_depth_meters() -> float:
	var y: float
	if _camera != null and _camera.is_inside_tree():
		y = _camera.global_position.y
	else:
		y = _get_world_pos().y
	return world_y_to_depth_m(y)


func get_water_temp_c() -> float:
	return depth_m_to_temp_c(get_depth_meters())


func get_heading_deg() -> float:
	var deg := fmod(rad_to_deg(-_yaw), 360.0)
	if deg < 0.0:
		deg += 360.0
	return deg


func get_pitch_deg() -> float:
	return rad_to_deg(_pitch)


func get_speed_mps() -> float:
	return _velocity.length()


func get_angular_speed() -> float:
	return sqrt(_yaw_vel * _yaw_vel + _pitch_vel * _pitch_vel)


func get_seep_proximity() -> float:
	var p := _get_world_pos()
	var dist := p.distance_to(_seep_center)
	var radial := clampf(1.0 - dist / _seep_radius, 0.0, 1.0)
	if _height_query_script != null and _height_query_script.has_method("get_seep_intensity"):
		var floor_seep: float = float(_height_query_script.call("get_seep_intensity", p.x, p.z))
		var h: float = float(_height_query_script.call("get_height", p.x, p.z))
		var alt_fade := clampf(1.0 - maxf(0.0, p.y - h) / 14.0, 0.0, 1.0)
		return maxf(radial, floor_seep * alt_fade)
	return radial


func _get_world_pos() -> Vector3:
	return global_position if is_inside_tree() else position


func _set_world_pos(p: Vector3) -> void:
	if is_inside_tree():
		global_position = p
	else:
		position = p


# ── 入力ハンドリング ──────────────────────────────────────────────────────────

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT:
			_dragging = mb.pressed
			if mb.pressed:
				_last_interact = _elapsed
				activity_detected.emit()
		elif mb.button_index == MOUSE_BUTTON_WHEEL_UP and mb.pressed:
			_last_interact = _elapsed
			activity_detected.emit()
			if not _focused_species_id.is_empty():
				_focus_zoom_scale = clampf(_focus_zoom_scale * 0.88, 0.52, 2.25)
			else:
				_target_fov = clampf(_target_fov - 3.2, MIN_FOV, MAX_FOV)
		elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN and mb.pressed:
			_last_interact = _elapsed
			activity_detected.emit()
			if not _focused_species_id.is_empty():
				_focus_zoom_scale = clampf(_focus_zoom_scale * 1.12, 0.52, 2.25)
			else:
				_target_fov = clampf(_target_fov + 3.2, MIN_FOV, MAX_FOV)
	elif event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		activity_detected.emit()
		if _dragging:
			_last_interact = _elapsed
			if not _focused_species_id.is_empty():
				_focus_orbit_yaw -= mm.relative.x * 0.0052
				_focus_orbit_pitch = clampf(_focus_orbit_pitch + mm.relative.y * 0.0044, -0.58, 1.05)
			else:
				_target_yaw -= mm.relative.x * 0.0036
				_target_pitch = clampf(_target_pitch - mm.relative.y * 0.0034, MIN_PITCH, MAX_PITCH)
	elif event is InputEventKey and event.pressed and not event.echo:
		activity_detected.emit()


func _input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT and not mb.pressed:
			_dragging = false


# ── フレーム更新 (水中物理 + 追従 + DOF + ライト) ─────────────────────────────

func _process(delta: float) -> void:
	if not _auto_step_enabled:
		return
	var dt := minf(delta, 0.08)
	_elapsed += dt
	step_camera(_elapsed, dt)


func step_camera(t: float, dt: float) -> void:
	_elapsed = t
	if dt <= 0.0:
		return

	# 1. ROV ヘッドライトの滑らかな点灯/消灯ランプ
	var light_k := 1.0 - exp(-dt * 6.5)
	if absf(_light_factor - _light_target_factor) > 0.0005:
		_light_factor = lerpf(_light_factor, _light_target_factor, light_k)
		_apply_light_factor(_light_factor)

	# 2. 目標位置 & 姿勢の計算
	var desired_pos: Vector3
	var is_focusing := not _focused_species_id.is_empty() and not _focused_target.is_empty()
	var focus_dist_live := 16.0

	if is_focusing:
		var raw_target_pos := _eval_target_pos(_focused_target) + _focus_look_offset
		if not _focus_has_pos:
			_focus_target_pos_smooth = raw_target_pos
			_focus_has_pos = true
		else:
			# 俊敏な逃避行動でもカメラがガクつかないよう目標位置に軽い慣性フィルタ
			var track_k := 1.0 - exp(-dt * 6.8)
			_focus_target_pos_smooth = _focus_target_pos_smooth.lerp(raw_target_pos, track_k)

		# ドラッグしていない時はゆっくりとドキュメンタリー的な回り込み観測
		if not _dragging and (t - _last_interact) > 2.0:
			_focus_orbit_yaw += dt * 0.09

		var base_dist := _get_target_focus_dist(_focused_target) * _focus_dist_mult * _focus_zoom_scale
		desired_pos = _compute_focus_camera_pos(
			_focus_target_pos_smooth,
			base_dist,
			_focus_orbit_yaw,
			_focus_orbit_pitch
		)
		# 有機的な微浮遊ドリフト (近接時は控えめに)
		desired_pos += Vector3(
			sin(t * 0.42) * 0.06,
			sin(t * 0.58 + 0.7) * 0.045,
			cos(t * 0.37) * 0.06
		)
		var aim := _angles_towards(global_position, _focus_target_pos_smooth)
		_target_yaw = aim.x
		_target_pitch = clampf(aim.y, MIN_PITCH, MAX_PITCH)
		focus_dist_live = global_position.distance_to(_focus_target_pos_smooth)
	else:
		desired_pos = _eval_zone_pos(_current_zone, t)
		# アイドル時の穏やかなROV自律見回し
		if not _dragging and (t - _last_interact) > 6.5:
			if _current_zone == "auto":
				var auto_look := _eval_auto_look_target(t)
				var aim := _angles_towards(global_position, auto_look)
				_target_yaw = _lerp_angle_step(_target_yaw, aim.x, 1.0 - exp(-dt * 1.1))
				_target_pitch = lerpf(_target_pitch, clampf(aim.y, -0.55, 0.35), 1.0 - exp(-dt * 1.1))
			else:
				_target_yaw += sin(t * 0.16) * dt * 0.022

	# 3. 物理ベース水中慣性 + 線形・二次流体抵抗
	var spring_k := 4.4 if is_focusing else (1.55 if _current_zone == "auto" else 2.8)
	var drag_linear := 2.9 if is_focusing else 2.1
	var drag_quad := 0.22
	var disp := desired_pos - global_position
	var accel := disp * spring_k - _velocity * (drag_linear + drag_quad * _velocity.length())
	var max_accel := 18.0 if is_focusing else 12.0
	if accel.length() > max_accel:
		accel = accel.normalized() * max_accel
	_velocity += accel * dt
	var max_speed := 10.5 if is_focusing else 7.5
	if _velocity.length() > max_speed:
		_velocity = _velocity.normalized() * max_speed

	var next_pos := global_position + _velocity * dt
	var min_clearance := 0.55 if is_focusing else 1.25
	next_pos = _enforce_terrain_clearance(next_pos, min_clearance)
	global_position = next_pos

	# 4. 角速度ダンピング (ROV の重心慣性による滑らかな旋回とバンク)
	var dyaw := _wrap_angle(_target_yaw - _yaw)
	var dpitch := _target_pitch - _pitch
	var ang_spring := 16.0 if is_focusing else 10.5
	var ang_damp := 6.2 if is_focusing else 5.2
	_yaw_vel += (dyaw * ang_spring - _yaw_vel * ang_damp) * dt
	_pitch_vel += (dpitch * ang_spring - _pitch_vel * ang_damp) * dt
	_yaw += _yaw_vel * dt
	_pitch = clampf(_pitch + _pitch_vel * dt, MIN_PITCH, MAX_PITCH)

	# 横移動・旋回によるわずかな水中バンク (ロール角) + 微浮遊揺れ
	var local_vel := global_transform.basis.inverse() * _velocity
	var target_roll := clampf(-_yaw_vel * 0.08 - local_vel.x * 0.015, -0.075, 0.075)
	_roll = lerpf(_roll, target_roll, 1.0 - exp(-dt * 3.8))

	var micro_pitch := sin(t * 0.31) * 0.007
	var micro_yaw := sin(t * 0.19 + 0.5) * 0.009
	var micro_roll := sin(t * 0.27 + 1.2) * 0.006
	rotation = Vector3(_pitch + micro_pitch, _yaw + micro_yaw, _roll + micro_roll)

	# 5. 光学 FOV と被写界深度 (DOF) の更新
	if _camera != null:
		_camera.fov = lerpf(_camera.fov, _target_fov, 1.0 - exp(-dt * 5.0))
	_update_dof(focus_dist_live, is_focusing, false, dt)


func _update_dof(focus_dist: float, is_focusing: bool, snap: bool, dt: float = 0.016) -> void:
	if _cam_attrs == null:
		return
	var target_far_dist: float
	var target_far_trans: float
	var target_amount: float

	# 近接マクロ時に被写体や触角が前ボケしないよう near DOF は常に OFF、遠景のみ上品なシネマティックボケ
	_cam_attrs.dof_blur_near_enabled = false

	if is_focusing:
		var d := clampf(focus_dist, 0.8, 28.0)
		target_far_dist = maxf(d * 2.15, d + 2.8)
		target_far_trans = maxf(6.5, d * 2.4)
		target_amount = 0.055
	else:
		target_far_dist = 28.0
		target_far_trans = 24.0
		target_amount = 0.045

	if snap:
		_cam_attrs.dof_blur_far_distance = target_far_dist
		_cam_attrs.dof_blur_far_transition = target_far_trans
		_cam_attrs.dof_blur_amount = target_amount
	else:
		var k := 1.0 - exp(-dt * 4.5)
		_cam_attrs.dof_blur_far_distance = lerpf(_cam_attrs.dof_blur_far_distance, target_far_dist, k)
		_cam_attrs.dof_blur_far_transition = lerpf(_cam_attrs.dof_blur_far_transition, target_far_trans, k)
		_cam_attrs.dof_blur_amount = lerpf(_cam_attrs.dof_blur_amount, target_amount, k)


func _apply_light_factor(f: float) -> void:
	# ROV ヘッドライト減光 (完全OFF時は visible = false でシャドウパス負荷ゼロ)
	var is_vis := f > 0.005
	if _light_left != null:
		_light_left.visible = is_vis
		_light_left.light_energy = _headlight_base_energy * f
		_light_left.light_volumetric_fog_energy = _headlight_fog_energy * f
	if _light_right != null:
		_light_right.visible = is_vis
		_light_right.light_energy = _headlight_base_energy * f
		_light_right.light_volumetric_fog_energy = _headlight_fog_energy * f
	if _macro_fill != null:
		_macro_fill.visible = is_vis
		_macro_fill.light_energy = _macro_fill_base_energy * f


# ── 内部計算ヘルパー ──────────────────────────────────────────────────────────

func _eval_zone_pos(zone_id: String, t: float) -> Vector3:
	if not _zones.has(zone_id):
		return global_position
	var cfg: Dictionary = _zones[zone_id]
	if cfg.has("pos_fn") and cfg["pos_fn"] is Callable:
		var fn: Callable = cfg["pos_fn"]
		if fn.is_valid():
			return fn.call(t)

	if zone_id == "auto" and _zones.has("twilight") and _zones.has("canyon") and _zones.has("seep"):
		# ヒーロー俯瞰点 -> トワイライト帯 -> 大陸棚斜面 -> 冷水湧出帯を優雅に周回するシネマティック潜航軌道
		var p_au: Vector3 = cfg.get("pos", Vector3(-4.0, 11.0, 19.0))
		var p_tw: Vector3 = _zones["twilight"].get("pos", Vector3(-5.5, 16.5, 16.0))
		var p_ca: Vector3 = _zones["canyon"].get("pos", Vector3(-4.5, 3.2, 13.5))
		var p_sp: Vector3 = _zones["seep"].get("pos", Vector3(7.2, -5.2, 9.8))
		var u := fmod(t * 0.025, 4.0)
		var pos: Vector3
		if u < 1.0:
			var s := _smoothstep01(u)
			pos = p_au.lerp(p_tw, s) + Vector3(0.0, sin(s * PI) * 0.8, sin(s * PI) * 0.8)
		elif u < 2.0:
			var s := _smoothstep01(u - 1.0)
			pos = p_tw.lerp(p_ca, s) + Vector3(sin(s * PI) * 2.0, sin(s * PI) * 0.9, sin(s * PI) * 1.4)
		elif u < 3.0:
			var s := _smoothstep01(u - 2.0)
			pos = p_ca.lerp(p_sp, s) + Vector3(0.0, sin(s * PI) * 1.6, sin(s * PI) * 2.0)
		else:
			var s := _smoothstep01(u - 3.0)
			pos = p_sp.lerp(p_au, s) + Vector3(-sin(s * PI) * 2.2, sin(s * PI) * 1.2, sin(s * PI) * 1.6)
		return pos

	var base_pos: Vector3 = cfg.get("pos", Vector3(0.0, 8.0, 8.0))
	var amp: Vector3 = cfg.get("drift_amp", Vector3(0.85, 0.28, 0.75))
	return base_pos + Vector3(
		sin(t * 0.075) * amp.x,
		sin(t * 0.145 + 0.6) * amp.y,
		cos(t * 0.068) * amp.z
	)


func _eval_auto_look_target(t: float) -> Vector3:
	if _zones.has("twilight") and _zones.has("canyon") and _zones.has("seep"):
		var l_au: Vector3 = _zones.get("auto", {}).get("look_at", Vector3(2.0, 2.0, -1.0))
		var l_tw: Vector3 = _zones["twilight"].get("look_at", Vector3(-1.5, 13.5, 0.0))
		var l_ca: Vector3 = _zones["canyon"].get("look_at", Vector3(-1.2, -0.4, 0.5))
		var l_sp: Vector3 = _zones["seep"].get("look_at", Vector3(13.8, -8.8, -1.6))
		var u := fmod(t * 0.025, 4.0)
		if u < 1.0:
			return l_au.lerp(l_tw, _smoothstep01(u))
		elif u < 2.0:
			return l_tw.lerp(l_ca, _smoothstep01(u - 1.0))
		elif u < 3.0:
			return l_ca.lerp(l_sp, _smoothstep01(u - 2.0))
		else:
			return l_sp.lerp(l_au, _smoothstep01(u - 3.0))
	return Vector3(2.0, 2.0, -1.0)


func _compute_zone_angles(cfg: Dictionary, from_pos: Vector3) -> Vector2:
	if cfg.has("look_at"):
		var look_pt: Vector3 = cfg["look_at"]
		return _angles_towards(from_pos, look_pt)
	return Vector2(float(cfg.get("yaw", 0.0)), float(cfg.get("pitch", -0.1)))


func _compute_focus_camera_pos(target_pos: Vector3, dist: float, orbit_yaw: float, orbit_pitch: float) -> Vector3:
	var cos_p := cos(orbit_pitch)
	var offset := Vector3(
		sin(orbit_yaw) * cos_p * dist,
		sin(orbit_pitch) * dist,
		cos(orbit_yaw) * cos_p * dist
	)
	return _enforce_terrain_clearance(target_pos + offset, 0.55)


func _pick_clear_focus_yaw(target_pos: Vector3, dist: float, orbit_pitch: float, preferred_yaw: float) -> float:
	## 噴出孔・気泡柱・岩塊・急斜面による遮蔽を避けて、最も視界が開けた観測方位を選定
	var vents: PackedVector3Array = PackedVector3Array()
	if _height_query_script != null and _height_query_script.has_method("get_vent_positions"):
		var raw_vents: Variant = _height_query_script.call("get_vent_positions")
		if raw_vents is PackedVector3Array:
			vents = raw_vents

	var space_state: PhysicsDirectSpaceState3D = null
	if is_inside_tree():
		var w3d := get_world_3d()
		if w3d != null:
			space_state = w3d.direct_space_state

	var best_yaw := preferred_yaw
	var best_penalty := INF

	for i in range(8):
		var cand_yaw := preferred_yaw + float(i) * (TAU / 8.0)
		var cos_p := cos(orbit_pitch)
		var raw_pos := target_pos + Vector3(
			sin(cand_yaw) * cos_p * dist,
			sin(orbit_pitch) * dist,
			cos(cand_yaw) * cos_p * dist
		)
		var cam_pos := _enforce_terrain_clearance(raw_pos, 0.55)
		var penalty := absf(_wrap_angle(cand_yaw - preferred_yaw)) * 0.15

		# 急斜面で大きく持ち上げられる方位は避ける
		penalty += maxf(0.0, cam_pos.y - raw_pos.y) * 1.4

		# 噴出孔チムニー・気泡柱がカメラ〜被写体の視線間に入る方位に強いペナルティ
		var seg := target_pos - cam_pos
		var seg_len_sq := maxf(0.001, seg.length_squared())
		for v in vents:
			var v_xz := Vector2(v.x, v.z)
			var cam_xz := Vector2(cam_pos.x, cam_pos.z)
			var tgt_xz := Vector2(target_pos.x, target_pos.z)
			var d_cam := v_xz.distance_to(cam_xz)
			if d_cam < 2.2:
				penalty += (2.2 - d_cam) * 4.0
			var ab := tgt_xz - cam_xz
			var ab_sq := maxf(0.001, ab.length_squared())
			var proj := clampf((v_xz - cam_xz).dot(ab) / ab_sq, 0.0, 1.0)
			var closest_xz := cam_xz + ab * proj
			var d_line := v_xz.distance_to(closest_xz)
			if proj > 0.05 and proj < 0.95 and d_line < 1.85:
				penalty += (1.85 - d_line) * 6.5

		# 物理レイキャストで岩塊・地形の遮蔽を検査
		if space_state != null and seg_len_sq > 0.04:
			var dir := seg.normalized()
			var ray_end := target_pos - dir * 0.25
			if cam_pos.distance_to(ray_end) > 0.2:
				var q := PhysicsRayQueryParameters3D.create(cam_pos, ray_end, 1)
				var hit := space_state.intersect_ray(q)
				if not hit.is_empty():
					penalty += 18.0

		if penalty < best_penalty:
			best_penalty = penalty
			best_yaw = cand_yaw
			if penalty < 0.05:
				break

	return best_yaw


func _enforce_terrain_clearance(pos: Vector3, min_clearance: float) -> Vector3:
	if _height_query.is_valid():
		var h: float = float(_height_query.call(pos.x, pos.z))
		if pos.y < h + min_clearance:
			pos.y = h + min_clearance
	elif _height_query_script != null and _height_query_script.has_method("get_height"):
		var h2: float = float(_height_query_script.call("get_height", pos.x, pos.z))
		if pos.y < h2 + min_clearance:
			pos.y = h2 + min_clearance
	return pos


func _find_focus_target(species_id: String) -> Dictionary:
	var alias: String = str(SPECIES_ALIASES.get(species_id, ""))
	for item in _focus_targets:
		var iid := str(item.get("id", ""))
		var iname := str(item.get("name", ""))
		if iid == species_id or iname == species_id:
			return item
		if not alias.is_empty() and iid == alias:
			return item
	return {}


func _eval_target_pos(target: Dictionary) -> Vector3:
	if target.has("get_pos") and target["get_pos"] is Callable:
		var fn: Callable = target["get_pos"]
		if fn.is_valid():
			return fn.call()
	if target.has("pos"):
		return target["pos"]
	return Vector3.ZERO


func _get_target_focus_dist(target: Dictionary) -> float:
	if target.has("focus_dist"):
		return clampf(float(target["focus_dist"]), 0.75, 14.0)
	if target.has("get_focus_dist"):
		var val = target["get_focus_dist"]
		if val is Callable and (val as Callable).is_valid():
			return clampf(float((val as Callable).call()), 0.75, 14.0)
		return clampf(float(val), 0.75, 14.0)
	return 2.8


static func _angles_towards(from_pos: Vector3, to_pos: Vector3) -> Vector2:
	var dir := to_pos - from_pos
	if dir.length_squared() < 1e-6:
		return Vector2.ZERO
	dir = dir.normalized()
	# Godot Camera3D は -Z が正面
	var yaw := atan2(-dir.x, -dir.z)
	var horiz := sqrt(dir.x * dir.x + dir.z * dir.z)
	var pitch := atan2(dir.y, maxf(1e-5, horiz))
	return Vector2(yaw, pitch)


static func _wrap_angle(a: float) -> float:
	return fposmod(a + PI, TAU) - PI


static func _lerp_angle_step(from_a: float, to_a: float, weight: float) -> float:
	return from_a + _wrap_angle(to_a - from_a) * weight


static func _smoothstep01(x: float) -> float:
	var t := clampf(x, 0.0, 1.0)
	return t * t * (3.0 - 2.0 * t)
