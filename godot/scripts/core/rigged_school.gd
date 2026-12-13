class_name RiggedSchool
extends Node3D

## 360度立体体幹 + 7ボーン剛体連結FK脊椎 + 独立肩関節3D胸鰭 魚類群泳コントローラ (全海域共通)

const GAIT_PRESETS := {
	"thunniform": {
		"w": [0.03, 0.02, 0.05, 0.16, 0.44, 0.80, 1.00],
		"turn": [0.18, 0.05, 0.0, 0.10, 0.25, 0.42, 0.62],
		"pec_gain": 0.72, "lag": 0.85,
	},
	"carangiform": {
		"w": [0.06, 0.03, 0.12, 0.30, 0.62, 0.88, 1.00],
		"turn": [0.22, 0.06, 0.0, 0.14, 0.32, 0.52, 0.72],
		"pec_gain": 0.95, "lag": 0.88,
	},
	"subcarangiform": {
		"w": [0.10, 0.05, 0.22, 0.46, 0.74, 0.92, 1.00],
		"turn": [0.24, 0.08, 0.0, 0.18, 0.38, 0.58, 0.78],
		"pec_gain": 1.15, "lag": 0.92,
	},
	"labriform": {
		"w": [0.04, 0.02, 0.08, 0.18, 0.38, 0.64, 0.85],
		"turn": [0.22, 0.06, 0.0, 0.16, 0.36, 0.56, 0.75],
		"pec_gain": 1.65, "lag": 0.85,
	},
	"lumpfish": {
		"w": [0.02, 0.01, 0.04, 0.10, 0.26, 0.52, 0.78],
		"turn": [0.12, 0.03, 0.0, 0.08, 0.20, 0.35, 0.50],
		"pec_gain": 1.85, "lag": 0.78,
	},
	"anguilliform": {
		"w": [0.14, 0.22, 0.42, 0.64, 0.82, 0.94, 1.00],
		"turn": [0.28, 0.08, 0.0, 0.22, 0.46, 0.70, 0.92],
		"pec_gain": 0.65, "lag": 1.18,
	},
}

const BODY_SHADER := preload("res://shaders/fish_body.gdshader")
const FIN_SHADER := preload("res://shaders/fish_fin.gdshader")

var _body_mm: MultiMesh
var _fin_mm: MultiMesh
var _fish: Array[Dictionary] = []
var _skel: Dictionary
var _path_fn: Callable
var _floor_fn: Callable
var _surf_y: float = 28.0
var _speed: float = 1.0
var _wob_amp: float = 0.35
var _base_wiggle: float = 9.0
var _stationary: bool = false
var _stationary_mode: String = ""

func setup(cfg: Dictionary, rng: SeededRNG, floor_fn: Callable, env_cfg: Dictionary = {}) -> void:
	_skel = cfg["skel"]
	var tex: Texture2D = cfg["tex"]
	var count: int = int(cfg["count"])
	var scale_val: float = float(cfg["scale"])
	var scale_var: float = float(cfg.get("scale_var", 0.24))
	var spec: float = float(cfg.get("spec", 0.32))
	var spread: Vector3 = cfg.get("spread", Vector3(3.0, 1.0, 3.0))
	_path_fn = cfg.get("path_fn", Callable())
	_floor_fn = floor_fn
	_speed = float(cfg.get("speed", 1.0))
	_base_wiggle = float(cfg.get("wiggle", 9.0))
	var lag_max: float = float(cfg.get("lag", 1.5))
	_wob_amp = float(cfg.get("wob", 0.35))
	_stationary = bool(cfg.get("stationary", false))
	_stationary_mode = str(cfg.get("stationary_mode", "anemoneDart" if _stationary else ""))
	var places: Array = cfg.get("places", [])
	var biolum_mode: float = float(cfg.get("biolum_mode", 0.0))
	var biolum_col: Vector3 = cfg.get("biolum_col", Vector3(0.42, 0.88, 1.0))
	_surf_y = float(env_cfg.get("surf", 28.0))

	var detail := "med"
	if scale_val >= 0.45 or count <= 12:
		detail = "high"
	elif count >= 40 and scale_val < 0.45:
		detail = "low"

	var meshes := MeshBuilder.build_rigged_fish_meshes(_skel, detail)
	var body_mesh: ArrayMesh = meshes["body_mesh"]
	var fin_mesh: ArrayMesh = meshes["fin_mesh"]

	var gait_name: String = str(_skel.get("gait", "carangiform"))
	var gait: Dictionary = GAIT_PRESETS.get(gait_name, GAIT_PRESETS["carangiform"])
	var bone_z := MeshBuilder.get_fish_bone_z(_skel)
	var gait_w := PackedFloat32Array(gait["w"])
	var turn_w := PackedFloat32Array(gait["turn"])
	var ang_gain := 0.72 if gait_name == "anguilliform" else (0.36 if gait_name == "lumpfish" else 0.52)

	var body_mat := _create_mat(BODY_SHADER, tex, spec, bone_z, gait_w, turn_w, float(gait["lag"]), ang_gain, float(gait["pec_gain"]), biolum_mode, biolum_col, env_cfg, false)
	var fin_mat := _create_mat(FIN_SHADER, tex, spec, bone_z, gait_w, turn_w, float(gait["lag"]), ang_gain, float(gait["pec_gain"]), biolum_mode, biolum_col, env_cfg, true)

	_body_mm = _make_multimesh(body_mesh, count)
	_fin_mm = _make_multimesh(fin_mesh, count)

	var big_aabb := AABB(Vector3(-180.0, -80.0, -180.0), Vector3(360.0, 160.0, 360.0))
	var body_inst := MultiMeshInstance3D.new()
	body_inst.name = "BodyMultiMesh"
	body_inst.multimesh = _body_mm
	body_inst.material_override = body_mat
	body_inst.custom_aabb = big_aabb
	add_child(body_inst)

	var fin_inst := MultiMeshInstance3D.new()
	fin_inst.name = "FinMultiMesh"
	fin_inst.multimesh = _fin_mm
	fin_inst.material_override = fin_mat
	fin_inst.custom_aabb = big_aabb
	add_child(fin_inst)

	_fish.clear()
	for i in range(count):
		var s := scale_val * (1.0 + rng.r(-0.5, 0.5) * scale_var)
		var phase := rng.next_float()
		var tint01 := rng.next_float()
		var static_col := Color(phase, tint01, 0.0, 1.0)
		_body_mm.set_instance_color(i, static_col)
		_fin_mm.set_instance_color(i, static_col)

		if _stationary and places.size() > 0:
			var pl: Variant = places[i % places.size()]
			var home: Vector3 = pl if pl is Vector3 else Vector3(float(pl["x"]), float(pl["y"]), float(pl["z"]))
			home += Vector3(rng.r(-0.22, 0.22), 0.12, rng.r(-0.22, 0.22))
			_fish.append({
				"perch_a": home,
				"ry": rng.r(0.0, TAU),
				"hover_phase": rng.r(0.0, TAU),
				"swim_phase": rng.r(0.0, TAU),
				"pec_phase": rng.r(0.0, TAU),
				"live_pos": home,
				"s": s,
			})
		else:
			var gx := (rng.next_float() + rng.next_float() + rng.next_float() - 1.5) / 1.5
			var gy := (rng.next_float() + rng.next_float() + rng.next_float() - 1.5) / 1.5
			var gz := (rng.next_float() + rng.next_float() + rng.next_float() - 1.5) / 1.5
			_fish.append({
				"off": Vector3(gx * spread.x, gy * spread.y, gz * spread.z),
				"lag": rng.r(0.0, lag_max),
				"wp": rng.r(0.0, TAU),
				"wf": rng.r(0.28, 0.72),
				"s": s,
				"tau": 0.0,
				"initialized": false,
				"burst_dur": rng.r(4.2, 7.2),
				"burst_off": rng.next_float(),
				"swim_phase": rng.r(0.0, TAU),
				"pec_phase": rng.r(0.0, TAU),
				"swim_amp": 0.7,
				"turn_curv": 0.0,
				"dir": Vector3(1.0, 0.0, 0.0),
				"live_pos": Vector3.ZERO,
			})

	update_school(0.0, 0.016)


func _make_multimesh(mesh: Mesh, count: int) -> MultiMesh:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.use_custom_data = true
	mm.mesh = mesh
	mm.instance_count = count
	return mm


func _create_mat(
	shader: Shader, tex: Texture2D, spec: float,
	bone_z: PackedFloat32Array, gait_w: PackedFloat32Array, turn_w: PackedFloat32Array,
	lag: float, ang_gain: float, pec_gain: float,
	biolum_mode: float, biolum_col: Vector3, env_cfg: Dictionary, is_fin: bool
) -> ShaderMaterial:
	var mat := ShaderMaterial.new()
	mat.shader = shader
	mat.set_shader_parameter("u_map", tex)
	mat.set_shader_parameter("u_sun", env_cfg.get("sun_dir", Vector3(-0.18, 1.0, -0.22).normalized()))
	mat.set_shader_parameter("u_surf", _surf_y)
	mat.set_shader_parameter("u_spec", spec)
	mat.set_shader_parameter("u_lag", lag)
	mat.set_shader_parameter("u_ang_gain", ang_gain)
	if is_fin:
		mat.set_shader_parameter("u_pec_gain", pec_gain)
	mat.set_shader_parameter("u_biolum_mode", biolum_mode)
	mat.set_shader_parameter("u_biolum_col", biolum_col)
	mat.set_shader_parameter("u_bone_z", bone_z)
	mat.set_shader_parameter("u_gait_w", gait_w)
	mat.set_shader_parameter("u_turn_w", turn_w)
	mat.set_shader_parameter("u_caustics_tint", env_cfg.get("caustics_tint", Vector3(0.28, 0.56, 0.96)))
	mat.set_shader_parameter("u_bounce_tint", env_cfg.get("bounce_tint", Vector3(0.06, 0.14, 0.30)))
	mat.set_shader_parameter("u_ambient_tint", env_cfg.get("ambient_tint", Vector3(0.22, 0.36, 0.62)))
	mat.set_shader_parameter("u_depth_decay", float(env_cfg.get("depth_decay", 0.048)))
	return mat


func _sample_pos(f: Dictionary, t_val: float) -> Vector3:
	var p: Vector3 = _path_fn.call(t_val * _speed - float(f["lag"]))
	var br := 1.0 + 0.16 * sin(t_val * 0.22 + float(f["wp"]))
	var off: Vector3 = f["off"]
	p += off * br
	var wf: float = f["wf"]
	var wp: float = f["wp"]
	p.x += sin(t_val * wf + wp) * _wob_amp
	p.y += sin(t_val * wf * 1.25 + wp * 2.0) * _wob_amp * 0.45
	p.z += cos(t_val * wf * 0.9 + wp) * _wob_amp
	var min_y: float = float(_floor_fn.call(p.x, p.z)) + 0.55 + float(f["s"]) * 0.35
	p.y = minf(_surf_y - 3.6, maxf(p.y, min_y))
	return p


func update_school(t: float, dt: float) -> void:
	var step_dt := clampf(dt, 0.0, 0.1)
	if _stationary:
		for i in range(_fish.size()):
			var f: Dictionary = _fish[i]
			var hp: float = f["hover_phase"]
			var p: Vector3 = f["perch_a"]
			var pos := Vector3(
				p.x + cos(t * 1.15 + hp) * 0.16,
				p.y + sin(t * 1.65 + hp) * 0.08,
				p.z + sin(t * 1.15 + hp) * 0.16
			)
			var ang: float = float(f["ry"]) + sin(t * 0.95 + hp) * 0.55
			var xf_basis := Basis.from_euler(Vector3(sin(t * 1.4 + hp) * 0.10, ang, 0.0)).scaled(Vector3.ONE * float(f["s"]))
			var xf := Transform3D(xf_basis, pos)
			f["swim_phase"] = float(f["swim_phase"]) + step_dt * _base_wiggle * 0.95
			f["pec_phase"] = float(f["pec_phase"]) + step_dt * 7.8
			f["live_pos"] = pos
			var custom := Color(float(f["swim_phase"]), 0.45, cos(t * 0.95 + hp) * 0.38, float(f["pec_phase"]))
			_body_mm.set_instance_transform(i, xf)
			_fin_mm.set_instance_transform(i, xf)
			_body_mm.set_instance_custom_data(i, custom)
			_fin_mm.set_instance_custom_data(i, custom)
		return

	var gait_name: String = str(_skel.get("gait", "carangiform"))
	var is_lab := gait_name == "labriform"
	var is_thu := gait_name == "thunniform"
	var amp_gain := 1.15 if gait_name == "anguilliform" else (0.48 if is_lab else 0.78)
	var k_amp := 1.0 - exp(-step_dt * 4.5)
	var k_dir := 1.0 - exp(-step_dt * 7.5)
	var k_curv := 1.0 - exp(-step_dt * 5.0)

	for i in range(_fish.size()):
		var f: Dictionary = _fish[i]
		if not bool(f["initialized"]):
			f["tau"] = t
			f["initialized"] = true
		var b_u := fposmod(t / float(f["burst_dur"]) + float(f["burst_off"]), 1.0)
		var is_burst := b_u < (0.58 if is_thu else 0.46)
		var speed_mult := (1.18 if is_thu else 1.14) if is_burst else (0.86 if is_thu else 0.88)
		var tau := float(f["tau"]) + step_dt * speed_mult
		f["tau"] = tau

		var target_amp := (1.05 if is_burst else 0.34) * amp_gain
		var swim_amp := lerpf(float(f["swim_amp"]), target_amp, k_amp)
		var swim_phase := float(f["swim_phase"]) + step_dt * _base_wiggle * (1.25 if is_burst else 0.52)
		var pec_phase := float(f["pec_phase"]) + step_dt * (7.8 if is_lab else (3.5 if is_burst else 5.6))
		f["swim_amp"] = swim_amp
		f["swim_phase"] = swim_phase
		f["pec_phase"] = pec_phase

		var p_a := _sample_pos(f, tau)
		var p_b := _sample_pos(f, tau + 0.14)
		var p_c := _sample_pos(f, tau + 0.28)
		var d_now := p_b - p_a
		var d_next := p_c - p_b
		var dir: Vector3 = f["dir"]
		if d_now.length_squared() > 1e-8:
			dir = dir.lerp(d_now.normalized(), k_dir).normalized()
			f["dir"] = dir

		var turn_curv: float = f["turn_curv"]
		if d_next.length_squared() > 1e-8:
			var delta_d := d_next.normalized() - dir
			var right_v := dir.cross(Vector3.UP)
			if right_v.length_squared() > 1e-6:
				right_v = right_v.normalized()
				var raw_curv := clampf(right_v.dot(delta_d) * 9.0, -1.0, 1.0)
				turn_curv = lerpf(turn_curv, raw_curv, k_curv)
				f["turn_curv"] = turn_curv

		# Godot 前方=-Z: Basis.looking_at(dir, UP) で頭(-Z)が進行方向を向く
		var safe_dir := dir if absf(dir.y) < 0.98 else Vector3(dir.x + 0.05, dir.y, dir.z).normalized()
		var xf_basis := Basis.looking_at(safe_dir, Vector3.UP)
		xf_basis = xf_basis * Basis(Vector3(0.0, 0.0, 1.0), -turn_curv * 0.26)
		xf_basis = xf_basis.scaled(Vector3.ONE * float(f["s"]))
		var xf := Transform3D(xf_basis, p_a)
		f["live_pos"] = p_a

		var custom := Color(swim_phase, swim_amp, turn_curv, pec_phase)
		_body_mm.set_instance_transform(i, xf)
		_fin_mm.set_instance_transform(i, xf)
		_body_mm.set_instance_custom_data(i, custom)
		_fin_mm.set_instance_custom_data(i, custom)


func get_anchor_pos() -> Vector3:
	if _fish.is_empty():
		return Vector3.ZERO
	return _fish[0]["live_pos"]
