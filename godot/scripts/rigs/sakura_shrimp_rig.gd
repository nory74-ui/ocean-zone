class_name SakuraShrimpRig
extends Node3D

## サクラエビ (Lucensosergia lucens) 140尾の半透明ガラス殻＋体内発光コア＋紅触角＋遊泳肢群泳リグ

const SHRIMP_SHADER := preload("res://shaders/sakura_shrimp.gdshader")
const N_SHRIMPS := 140

var _mm: MultiMesh
var _shrimps: Array[Dictionary] = []

func setup(shrimp_tex: Texture2D, rng: SeededRNG, env_cfg: Dictionary) -> void:
	# 前方 = -Z (頭額角 -0.24 -> 尾扇 +0.32): Basis.looking_at(dir, UP) でそのまま前向き!
	var pos := PackedVector3Array()
	var nrm := PackedVector3Array()
	var uv := PackedVector2Array()
	var c0 := PackedFloat32Array() # aPart
	var idx := PackedInt32Array()

	var append_arrays := func(mp: PackedVector3Array, mn: PackedVector3Array, mi: PackedInt32Array, uv_fn: Callable, part_fn: Callable) -> void:
		var base := pos.size()
		for i in range(mp.size()):
			var p := mp[i]
			pos.append(p)
			nrm.append(mn[i])
			uv.append(uv_fn.call(p))
			var p4: Vector4 = part_fn.call(p)
			c0.append_array([p4.x, p4.y, p4.z, p4.w])
		for ii in mi:
			idx.append(base + ii)

	var append_prim := func(prim: PrimitiveMesh, xform: Transform3D, uv_fn: Callable, part_fn: Callable) -> void:
		var arr := prim.get_mesh_arrays()
		var mp: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var mn: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
		var mi: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
		var bn := xform.basis.inverse().transposed()
		for i in range(mp.size()):
			mp[i] = xform * mp[i]
			mn[i] = (bn * mn[i]).normalized()
		append_arrays.call(mp, mn, mi, uv_fn, part_fn)

	# 1) 体内桜色肝膵臓＆青白発光器コア (Part = 4) を最初に描画 (半透明ガラス殻の内側)
	var core := SphereMesh.new()
	core.radius = 0.032
	core.height = 0.064
	core.radial_segments = 10
	core.rings = 8
	append_prim.call(
		core,
		Transform3D(Basis.from_scale(Vector3(0.85, 0.92, 2.2)), Vector3(0.0, 0.01, -0.06)),
		func(_p: Vector3) -> Vector2: return Vector2(0.64, 0.50),
		func(_p: Vector3) -> Vector4: return Vector4(4.0, 0.0, 0.0, 0.0)
	)

	# 2) 長くたなびく2本の紅触角 (Part = 1 / 2)
	for s in range(2):
		var sgn := 1.0 if s == 0 else -1.0
		var a_rings: Array = []
		for k in range(11):
			var f := float(k) / 10.0
			var az := -0.22 + f * 0.62 # 額角 (-0.22) から後方 (+0.40) へなびく
			var ay := 0.02 + sin(f * PI * 0.85) * 0.14
			var ax := sgn * (0.014 + f * 0.065)
			var r := 0.0028 * (1.0 - f * 0.7)
			a_rings.append({"cx": ax, "cy": ay, "cz": az, "rx": r, "ry": r})
		var tube := MeshBuilder.build_lofted_tube_data(a_rings, 5, false, true)
		append_arrays.call(
			tube["pos"], tube["nrm"], tube["idx"],
			func(p: Vector3) -> Vector2:
				return Vector2(clampf(0.45 - p.z * 0.65, 0.14, 0.84), 1.0 - 0.76),
			func(p: Vector3) -> Vector4:
				return Vector4(1.0 if sgn > 0.0 else 2.0, clampf((p.z + 0.22) / 0.62, 0.0, 1.0), sgn, 0.0)
		)

	# 3) 5対の遊泳肢プレオポッド (Part = 3)
	for p_i in range(5):
		var pz := float(p_i) * 0.045
		for sgn in [-1.0, 1.0]:
			var pg := PlaneMesh.new()
			pg.size = Vector2(0.016, 0.065)
			pg.subdivide_depth = 2
			pg.orientation = PlaneMesh.FACE_Z
			var uv_u := 0.36 + float(4 - p_i) * 0.04
			var ph_off := float(p_i) * 0.85
			append_prim.call(
				pg,
				Transform3D(Basis.IDENTITY, Vector3(sgn * 0.018, -0.042, pz)),
				func(_p: Vector3) -> Vector2: return Vector2(uv_u, 1.0 - 0.28),
				func(_p: Vector3) -> Vector4: return Vector4(3.0, ph_off, sgn, 0.0)
			)

	# 4) 尾扇 (Part = 0.5)
	var fan := PlaneMesh.new()
	fan.size = Vector2(0.11, 0.12)
	fan.subdivide_width = 3
	fan.subdivide_depth = 2
	fan.orientation = PlaneMesh.FACE_Y
	append_prim.call(
		fan,
		Transform3D(Basis.IDENTITY, Vector3(0.0, -0.01, 0.32)),
		func(p: Vector3) -> Vector2:
			return Vector2(clampf(0.06 + (0.38 - p.z) * 0.85, 0.03, 0.18), 1.0 - clampf(0.42 + p.x * 1.4, 0.28, 0.56)),
		func(p: Vector3) -> Vector4:
			return Vector4(0.5, clampf((p.z + 0.24) / 0.56, 0.0, 1.0), 0.0, 1.0)
	)

	# 5) 外側の半透明ガラス殻 + 6節アーチ腹部 (Part = 0) を最後に描画
	var b_rings: Array = []
	for i in range(17):
		var f := float(i) / 16.0 # 0: 尾 (+0.27) -> 1: 額角 (-0.24)
		var z := lerpf(0.27, -0.24, f)
		var arch := sin(f * PI) * 0.028
		var r := 0.044 * sin(pow(clampf(f, 0.04, 0.96), 0.65) * PI)
		b_rings.append({"cx": 0.0, "cy": arch, "cz": z, "rx": maxf(0.005, r * 0.82), "ry": maxf(0.005, r * 1.05)})
	var body_tube := MeshBuilder.build_lofted_tube_data(b_rings, 12, true, true)
	append_arrays.call(
		body_tube["pos"], body_tube["nrm"], body_tube["idx"],
		func(p: Vector3) -> Vector2:
			return Vector2(clampf(0.14 + (0.27 - p.z) / 0.51 * 0.78, 0.12, 0.94), 1.0 - clampf(0.46 + p.y * 1.6, 0.30, 0.64)),
		func(p: Vector3) -> Vector4:
			return Vector4(0.0, clampf((p.z + 0.24) / 0.51, 0.0, 1.0), 0.0, 0.0)
	)

	var mesh := MeshBuilder._make_custom_mesh(pos, nrm, uv, idx, c0)
	var mat := ShaderMaterial.new()
	mat.shader = SHRIMP_SHADER
	mat.set_shader_parameter("u_map", shrimp_tex)
	mat.set_shader_parameter("u_sun", env_cfg.get("sun_dir", Vector3(-0.18, 1.0, -0.22).normalized()))

	_mm = MultiMesh.new()
	_mm.transform_format = MultiMesh.TRANSFORM_3D
	_mm.use_custom_data = true
	_mm.mesh = mesh
	_mm.instance_count = N_SHRIMPS

	var inst := MultiMeshInstance3D.new()
	inst.name = "SakuraShrimpMM"
	inst.multimesh = _mm
	inst.material_override = mat
	inst.custom_aabb = AABB(Vector3(-80, -20, -80), Vector3(160, 60, 160))
	add_child(inst)

	_shrimps.clear()
	for i in range(N_SHRIMPS):
		var is_hero := i < 24
		_shrimps.append({
			"cx": -2.2 if is_hero else -1.0,
			"cz": 2.5 if is_hero else 1.0,
			"rad": rng.r(1.2, 4.6) if is_hero else rng.r(3.5, 11.5),
			"ang": rng.r(0.0, TAU),
			"speed": rng.r(0.14, 0.28),
			"base_y": rng.r(14.5, 18.5) if is_hero else rng.r(12.2, 20.4),
			"y_amp": rng.r(0.45, 1.35),
			"y_freq": rng.r(0.18, 0.42),
			"seed": rng.next_float(),
			"ph": rng.r(0.0, TAU),
			"scale": rng.r(0.48, 0.68) if is_hero else rng.r(0.38, 0.62),
			"live_pos": Vector3.ZERO,
		})

	update_rig(0.0, 0.016)


func update_rig(t: float, dt: float) -> void:
	var step_dt := clampf(dt, 0.0, 0.1)
	for i in range(_shrimps.size()):
		var sh: Dictionary = _shrimps[i]
		var seed_v: float = sh["seed"]
		var a0 := float(sh["ang"]) + t * float(sh["speed"]) * 0.24
		var a1 := a0 + 0.06
		var y0 := float(sh["base_y"]) + sin(t * float(sh["y_freq"]) + seed_v * TAU) * float(sh["y_amp"])
		var y1 := float(sh["base_y"]) + sin((t + 0.15) * float(sh["y_freq"]) + seed_v * TAU) * float(sh["y_amp"])
		var p0 := Vector3(float(sh["cx"]) + cos(a0) * float(sh["rad"]), y0, float(sh["cz"]) + sin(a0) * float(sh["rad"]))
		var p1 := Vector3(float(sh["cx"]) + cos(a1) * float(sh["rad"]), y1, float(sh["cz"]) + sin(a1) * float(sh["rad"]))

		var ph := float(sh["ph"]) + step_dt * (7.2 + sin(t * 0.8 + seed_v * 12.0) * 2.2)
		sh["ph"] = ph
		sh["live_pos"] = p0

		var dir := (p1 - p0).normalized()
		var xf_basis := Basis.looking_at(dir, Vector3.UP).scaled(Vector3.ONE * float(sh["scale"]))
		_mm.set_instance_transform(i, Transform3D(xf_basis, p0))
		_mm.set_instance_custom_data(i, Color(ph, seed_v, 0.85 + 0.35 * sin(t * 1.4 + seed_v * 9.0), 0.0))


func get_anchor_pos() -> Vector3:
	if _shrimps.is_empty():
		return Vector3.ZERO
	return _shrimps[0]["live_pos"]
