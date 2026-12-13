class_name OceanCameraRig
extends Camera3D

## 全海域共通 3D海中カメラリグ (ゾーン滑らか補間・マウスドラッグ見回し・自動回遊・アイドルUIフェード)

signal activity_detected

var mode: String = "auto"
var yaw: float = 0.25
var pitch: float = -0.08
var target_yaw: float = 0.25
var target_pitch: float = -0.08

var _zones: Dictionary = {}
var _zone_yaws: Dictionary = {}
var _zone_pitches: Dictionary = {}
var _dragging: bool = false
var _last_interact: float = -100.0
var _elapsed: float = 0.0

func _ready() -> void:
	rotation_order = EULER_ORDER_YXZ
	fov = 58.0
	near = 0.12
	far = 950.0


func configure(zones: Dictionary, zone_yaws: Dictionary, zone_pitches: Dictionary, initial_pos: Vector3, initial_mode: String = "auto") -> void:
	_zones = zones
	_zone_yaws = zone_yaws
	_zone_pitches = zone_pitches
	global_position = initial_pos
	set_mode(initial_mode, true)


func set_mode(mode_id: String, snap: bool = false) -> void:
	if not _zones.has(mode_id):
		return
	mode = mode_id
	if _zone_yaws.has(mode_id):
		target_yaw = float(_zone_yaws[mode_id])
	if _zone_pitches.has(mode_id):
		target_pitch = float(_zone_pitches[mode_id])
	if mode_id != "auto":
		_last_interact = _elapsed
	if snap:
		yaw = target_yaw
		pitch = target_pitch
		var fn: Callable = _zones[mode_id]
		global_position = fn.call(_elapsed)
		rotation = Vector3(pitch, yaw, 0.0)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT:
			_dragging = mb.pressed
			if mb.pressed:
				_last_interact = _elapsed
				activity_detected.emit()
	elif event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		activity_detected.emit()
		if _dragging:
			target_yaw += mm.relative.x * 0.0035
			target_pitch = clampf(target_pitch + mm.relative.y * 0.0035, -1.15, 1.32)
			_last_interact = _elapsed
	elif event is InputEventKey and event.pressed:
		activity_detected.emit()


func _input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT and not mb.pressed:
			_dragging = false


func step_camera(t: float, dt: float) -> void:
	_elapsed = t
	if _zones.has(mode):
		var fn: Callable = _zones[mode]
		var cam_target: Vector3 = fn.call(t)
		var pos_k := 1.0 - exp(-dt * (1.3 if mode == "auto" else 2.2))
		global_position = global_position.lerp(cam_target, pos_k)

	if t - _last_interact > 8.0 and not _dragging:
		if mode == "auto":
			target_yaw += dt * 0.022
			target_pitch += (-0.08 - target_pitch) * dt * 0.15
		else:
			target_yaw += sin(t * 0.14) * dt * 0.012

	var rot_k := 1.0 - exp(-dt * 4.0)
	yaw += (target_yaw - yaw) * rot_k
	pitch += (target_pitch - pitch) * rot_k
	rotation = Vector3(
		pitch + sin(t * 0.21) * 0.014,
		yaw + sin(t * 0.13) * 0.018,
		sin(t * 0.28) * 0.01
	)
