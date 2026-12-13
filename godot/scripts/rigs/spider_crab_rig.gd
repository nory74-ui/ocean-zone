class_name SpiderCrabRig
extends Node3D

## タカアシガニ (Macrocheira kaempferi) 3D関節骨格 + 解析的2ボーン上凸IK + 対角4脚交互接地歩行

const CREATURE_SHADER := preload("res://shaders/creature_3d.gdshader")
const N_CRABS := 7
const L1 := 0.54
const L2 := 0.68

var _cara_mm: MultiMesh
var _claw_arm_mm: MultiMesh
var _claw_fore_mm: MultiMesh
var _palm_mm: MultiMesh
var _dactyl_mm: MultiMesh
var _merus_mm: MultiMesh
var _lower_leg_mm: MultiMesh

var _crabs: Array[Dictionary] = []
var _terrain: TerrainGrid

static func _quat_from_to(from_dir: Vector3, to_dir: Vector3) -> Quaternion:
	var a := from_dir.normalized()
	var b := to_dir.normalized()
	var d := a.dot(b)
	if d > 0.99999:
		return Quaternion.IDENTITY
	if d < -0.99999:
		var ortho := Vector3.UP if absf(a.y) < 0.9 else Vector3.RIGHT
		return Quaternion(a.cross(ortho).normalized(), PI)
	return Quaternion(a, b)


static func solve_crab_leg_ik(hip: Vector3, foot: Vector3, l1: float, l2: float) -> Dictionary:
	var diff := foot - hip
	var r_horiz := maxf(Vector2(diff.x, diff.z).length(), 0.02)
	var ux := diff.x / r_horiz
	var uz := diff.z / r_horiz
	var min_d := absf(l1 - l2) + 0.012
	var max_d := (l1 + l2) - 0.012
	var d := clampf(Vector2(r_horiz, diff.y).length(), min_d, max_d)
	var base_elev := atan2(diff.y, r_horiz)
	var cos_a := clampf((l1 * l1 + d * d - l2 * l2) / (2.0 * l1 * d), -1.0, 1.0)
	var elev1 := base_elev + acos(cos_a) # 膝を上方 (+Y) へアーチ
	var dir1 := Vector3(ux * cos(elev1), sin(elev1), uz * cos(elev1)).normalized()
	var knee := hip + dir1 * l1
	var dir2 := foot - knee
	if dir2.length_squared() > 1e-8:
		dir2 = dir2.normalized()
	else:
		dir2 = Vector3(ux, -1.0, uz).normalized()
	return {"dir1": dir1, "dir2": dir2}


func setup(crab_tex: Texture2D, terrain: TerrainGrid, slope_rocks: Array, rng: SeededRNG, env_cfg: Dictionary) -> void:
	_terrain = terrain

	# 1. 洋梨型の棘付き甲羅メッシュ (+Z が前方, UV.y は Godot 上下反転済み)
	var cara_sphere := SphereMesh.new()
	cara_sphere.radius = 0.17
	cara_sphere.height = 0.34
	cara_sphere.radial_segments = 24
	cara_sphere.rings = 14
	var cara_arr := cara_sphere.get_mesh_arrays()
	var cp: PackedVector3Array = cara_arr[Mesh.ARRAY_VERTEX]
	var c_idx: PackedInt32Array = cara_arr[Mesh.ARRAY_INDEX]
	var c_uv := PackedVector2Array()
	var c_col := PackedColorArray()
	c_uv.resize(cp.size())
	c_col.resize(cp.size())
	for i in range(cp.size()):
		var p := cp[i]
		var zn := clampf((p.z + 0.17) / 0.34, 0.0, 1.0)
		var pear_w := lerpf(1.06, 0.58, pow(zn, 1.35))
		p.x *= pear_w
		p.z *= 1.18
		if p.y > 0.0:
			var bump := 0.012 * sin(p.x * 36.0) * cos(p.z * 32.0)
			p.y = p.y * 0.44 + 0.014 + bump
		else:
			p.y = p.y * 0.16 - 0.008
		cp[i] = p
		var u := clampf(0.385 + p.z * 0.62, 0.25, 0.52)
		var v_three := clampf(0.50 + p.x * 0.85, 0.34, 0.66)
		c_uv[i] = Vector2(u, 1.0 - v_three)
		c_col[i] = Color.WHITE
	var c_nrm := MeshBuilder.compute_smooth_normals(cp, c_idx)
	var cara_parts: Array[ArrayMesh] = [
		MeshBuilder._make_custom_mesh(cp, c_nrm, c_uv, c_idx, PackedFloat32Array(), PackedFloat32Array(), PackedFloat32Array(), c_col)
	]

	# 2本の額角 (rostrum horns) + 複眼
	for sgn in [-1.0, 1.0]:
		var horn := CylinderMesh.new()
		horn.top_radius = 0.001
		horn.bottom_radius = 0.012
		horn.height = 0.055
		horn.radial_segments = 6
		var horn_xf := Transform3D(Basis(Vector3.UP, sgn * 0.16) * Basis(Vector3.RIGHT, PI * 0.5), Vector3(sgn * 0.018, 0.015, 0.205))
		cara_parts.append(MeshBuilder.make_colored_mesh_from_primitive(
			horn, horn_xf,
			func(_p: Vector3, _uv: Vector2) -> Color: return Color("#e85a22"),
			func(_p: Vector3, _uv: Vector2) -> Vector2: return Vector2(0.45, 0.50)
		))
		var eye := SphereMesh.new()
		eye.radius = 0.011
		eye.height = 0.022
		eye.radial_segments = 8
		eye.rings = 6
		cara_parts.append(MeshBuilder.make_colored_mesh_from_primitive(
			eye, Transform3D(Basis.IDENTITY, Vector3(sgn * 0.030, 0.032, 0.178)),
			func(_p: Vector3, _uv: Vector2) -> Color: return Color("#161214"),
			func(_p: Vector3, _uv: Vector2) -> Vector2: return Vector2(0.45, 0.50)
		))
	var cara_mesh := MeshBuilder.merge_colored_meshes(cara_parts)

	# 2. 細長い紅白縞模様の歩脚・鉗脚セグメント (+Z 方向 0 -> L, UVは甲羅オレンジ点 (0.40, 0.50) に固定!)
	var mk_seg := func(r0: float, r1: float, seg_len: float, is_tip: bool) -> ArrayMesh:
		var cyl := CylinderMesh.new()
		cyl.bottom_radius = r0
		cyl.top_radius = r1
		cyl.height = seg_len
		cyl.radial_segments = 8
		cyl.rings = 6
		var xf := Transform3D(Basis(Vector3.RIGHT, PI * 0.5), Vector3(0.0, 0.0, seg_len * 0.5))
		return MeshBuilder.make_colored_mesh_from_primitive(
			cyl, xf,
			func(p: Vector3, _uv: Vector2) -> Color:
				var band := 0.5 + 0.5 * sin((p.z / seg_len) * 18.0)
				if is_tip and p.z > seg_len * 0.84:
					return Color("#b85020")
				return Color(lerpf(1.0, 0.96, band), lerpf(0.88, 0.42, band), lerpf(0.76, 0.22, band), 1.0),
			func(_p: Vector3, _uv: Vector2) -> Vector2: return Vector2(0.40, 0.50)
		)

	var merus_mesh: ArrayMesh = mk_seg.call(0.019, 0.015, L1, false)
	var lower_leg_mesh: ArrayMesh = mk_seg.call(0.014, 0.005, L2, true)
	var claw_arm_mesh: ArrayMesh = mk_seg.call(0.018, 0.016, 0.36, false)
	var claw_fore_mesh: ArrayMesh = mk_seg.call(0.016, 0.015, 0.30, false)

	var palm_cyl := CylinderMesh.new()
	palm_cyl.bottom_radius = 0.015
	palm_cyl.top_radius = 0.018
	palm_cyl.height = 0.16
	palm_cyl.radial_segments = 8
	palm_cyl.rings = 2
	var palm_mesh := MeshBuilder.make_colored_mesh_from_primitive(
		palm_cyl, Transform3D(Basis(Vector3.RIGHT, PI * 0.5), Vector3(0.0, 0.0, 0.08)),
		func(_p: Vector3, _uv: Vector2) -> Color: return Color("#f2b086"),
		func(_p: Vector3, _uv: Vector2) -> Vector2: return Vector2(0.40, 0.50)
	)

	var dac_cone := CylinderMesh.new()
	dac_cone.bottom_radius = 0.009
	dac_cone.top_radius = 0.001
	dac_cone.height = 0.09
	dac_cone.radial_segments = 6
	var dactyl_mesh := MeshBuilder.make_colored_mesh_from_primitive(
		dac_cone, Transform3D(Basis(Vector3.RIGHT, PI * 0.5), Vector3(0.0, 0.010, 0.045)),
		func(_p: Vector3, _uv: Vector2) -> Color: return Color("#fff0e2"),
		func(_p: Vector3, _uv: Vector2) -> Vector2: return Vector2(0.40, 0.50)
	)

	var mat := ShaderMaterial.new()
	mat.shader = CREATURE_SHADER
	mat.set_shader_parameter("u_map", crab_tex)
	mat.set_shader_parameter("u_use_map", 1.0)
	mat.set_shader_parameter("u_sun", env_cfg.get("sun_dir", Vector3(-0.18, 1.0, -0.22).normalized()))
	mat.set_shader_parameter("u_surf", float(env_cfg.get("surf", 28.0)))
	mat.set_shader_parameter("u_rim_col", Vector3(0.85, 0.44, 0.24))
	mat.set_shader_parameter("u_rim_strength", 0.22)
	mat.set_shader_parameter("u_seep_light_pos", env_cfg.get("seep_light_pos", Vector3(12.2, 2.0, -1.8)))

	_cara_mm = _add_mm("CarapaceMM", cara_mesh, mat, N_CRABS)
	_claw_arm_mm = _add_mm("ClawArmMM", claw_arm_mesh, mat, N_CRABS * 2)
	_claw_fore_mm = _add_mm("ClawForeMM", claw_fore_mesh, mat, N_CRABS * 2)
	_palm_mm = _add_mm("PalmMM", palm_mesh, mat, N_CRABS * 2)
	_dactyl_mm = _add_mm("DactylMM", dactyl_mesh, mat, N_CRABS * 2)
	_merus_mm = _add_mm("MerusMM", merus_mesh, mat, N_CRABS * 8)
	_lower_leg_mm = _add_mm("LowerLegMM", lower_leg_mesh, mat, N_CRABS * 8)

	# 8本の歩脚設定 (左右各4本)
	var leg_cfgs: Array[Dictionary] = []
	var hip_angles := [0.58, 0.22, -0.18, -0.58]
	var hip_z_off := [0.08, 0.02, -0.04, -0.10]
	for side in range(2):
		var sgn := 1.0 if side == 0 else -1.0
		for p in range(4):
			leg_cfgs.append({
				"side": sgn,
				"pair_idx": p,
				"tripod": (side + p) % 2,
				"hip": Vector3(sgn * 0.11, 0.01, hip_z_off[p]),
				"rest_x": sgn * (0.82 - float(p) * 0.04),
				"rest_z": hip_z_off[p] + sin(hip_angles[p]) * 0.72,
			})

	_crabs.clear()
	for i in range(N_CRABS):
		var surf: Dictionary
		if i < 3:
			surf = _terrain.sample_rock_surface(rng, -1.8, -1.5, 4.5, 0.06, 0.56, slope_rocks)
		elif i < 5:
			surf = _terrain.sample_rock_surface(rng, 3.2, 2.2, 4.8, 0.05, 0.55, slope_rocks)
		else:
			surf = _terrain.sample_rock_surface(rng, 10.5, -2.5, 5.2, 0.04, 0.58, slope_rocks)

		var w0: Vector3 = surf["pos"]
		var w1 := _pick_way(rng, w0, w0, 0.8, 2.1)
		var w2 := _pick_way(rng, w0, w1, 0.8, 2.1)
		var seg01 := w0.distance_to(w1)
		var seg12 := w1.distance_to(w2)
		var seg20 := w2.distance_to(w0)
		var total_len := seg01 + seg12 + seg20
		var sc := 1.48 if i == 0 else rng.r(1.12, 1.56)

		var legs: Array[Dictionary] = []
		for cfg in leg_cfgs:
			var fx := w0.x + float(cfg["rest_x"]) * sc
			var fz := w0.z + float(cfg["rest_z"]) * sc
			var init_foot := Vector3(fx, _terrain.ray_height(fx, fz), fz)
			legs.append({
				"hip": cfg["hip"],
				"rest_x": cfg["rest_x"],
				"rest_z": cfg["rest_z"],
				"tripod": cfg["tripod"],
				"planted": init_foot,
				"step_start": init_foot,
				"step_target": init_foot,
				"stepping": false,
				"step_prog": 0.0,
			})

		var init_a := rng.r(0.0, TAU)
		_crabs.append({
			"scale": sc,
			"wps": [w0, w1, w2],
			"seg_lens": [seg01, seg12, seg20],
			"total_len": total_len,
			"path_s": rng.r(0.0, maxf(total_len, 0.01)),
			"walk_speed": rng.r(0.14, 0.22),
			"walk_dur": rng.r(5.2, 8.0),
			"pause_dur": rng.r(3.8, 6.5),
			"cyc_off": rng.next_float(),
			"diag_bias": rng.r(-0.18, 0.18),
			"walk_blend": 1.0 if total_len > 0.2 else 0.0,
			"claw_phase": rng.r(0.0, TAU),
			"smooth_nrm": surf["nrm"],
			"head_dir": Vector3(sin(init_a), 0.0, cos(init_a)),
			"live_pos": w0,
			"legs": legs,
		})

	update_rig(0.0, 0.016)


func _add_mm(node_name: String, mesh: Mesh, mat: Material, count: int) -> MultiMesh:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = count
	var inst := MultiMeshInstance3D.new()
	inst.name = node_name
	inst.multimesh = mm
	inst.material_override = mat
	inst.custom_aabb = AABB(Vector3(-120, -40, -120), Vector3(240, 80, 240))
	add_child(inst)
	return mm


func _pick_way(rng: SeededRNG, origin: Vector3, prev_pos: Vector3, r_min: float, r_max: float) -> Vector3:
	for _t in range(36):
		var a := rng.r(0.0, TAU)
		var rad := rng.r(r_min, r_max)
		var s := _terrain.surface_at(origin.x + cos(a) * rad, origin.z + sin(a) * rad)
		var p: Vector3 = s["pos"]
		var n: Vector3 = s["nrm"]
		if n.y < 0.50 or absf(p.y - prev_pos.y) > 0.70:
			continue
		return p
	return prev_pos


func update_rig(t: float, dt: float) -> void:
	var step_dt := clampf(dt, 0.0, 0.1)
	var z_fwd := Vector3(0.0, 0.0, 1.0)

	for ci in range(_crabs.size()):
		var cr: Dictionary = _crabs[ci]
		var walk_dur: float = cr["walk_dur"]
		var cyc_dur: float = walk_dur + float(cr["pause_dur"])
		var u_cyc := fposmod(t / cyc_dur + float(cr["cyc_off"]), 1.0)
		var total_len: float = cr["total_len"]
		var is_walking := total_len > 0.2 and u_cyc < (walk_dur / cyc_dur)
		var walk_blend := lerpf(float(cr["walk_blend"]), 1.0 if is_walking else 0.0, 1.0 - exp(-step_dt * 4.5))
		cr["walk_blend"] = walk_blend
		var claw_phase := float(cr["claw_phase"]) + step_dt * (1.1 if is_walking else 2.1)
		cr["claw_phase"] = claw_phase

		var sc: float = cr["scale"]
		var wps: Array = cr["wps"]
		var seg_lens: Array = cr["seg_lens"]
		var smooth_nrm: Vector3 = cr["smooth_nrm"]
		var head_dir: Vector3 = cr["head_dir"]
		var root_pos: Vector3

		if total_len > 0.2:
			var path_s := fposmod(float(cr["path_s"]) + step_dt * float(cr["walk_speed"]) * walk_blend, total_len)
			cr["path_s"] = path_s
			var s := path_s
			var idx_seg := 0
			if s >= float(seg_lens[0]):
				s -= float(seg_lens[0])
				idx_seg = 1
				if s >= float(seg_lens[1]):
					s -= float(seg_lens[1])
					idx_seg = 2
			var pa: Vector3 = wps[idx_seg]
			var pb: Vector3 = wps[(idx_seg + 1) % 3]
			var f := clampf(s / maxf(float(seg_lens[idx_seg]), 0.001), 0.0, 1.0)
			var surf := _terrain.surface_at(lerpf(pa.x, pb.x, f), lerpf(pa.z, pb.z, f))
			smooth_nrm = smooth_nrm.lerp(surf["nrm"], 1.0 - exp(-step_dt * 5.0)).normalized()
			cr["smooth_nrm"] = smooth_nrm
			root_pos = surf["pos"] + smooth_nrm * (0.34 * sc)

			var mv := Vector3(pb.x - pa.x, 0.0, pb.z - pa.z)
			if mv.length_squared() > 1e-6:
				mv = mv.normalized()
				var diag_ang: float = float(cr["diag_bias"]) + (0.0 if is_walking else sin(claw_phase * 0.4) * 0.14)
				var ca := cos(diag_ang)
				var sa := sin(diag_ang)
				var desired := Vector3(mv.x * ca - mv.z * sa, 0.0, mv.x * sa + mv.z * ca)
				head_dir = head_dir.lerp(desired, 1.0 - exp(-step_dt * 2.5)).normalized()
				cr["head_dir"] = head_dir
		else:
			var surf := _terrain.surface_at(wps[0].x, wps[0].z)
			smooth_nrm = smooth_nrm.lerp(surf["nrm"], 1.0 - exp(-step_dt * 4.0)).normalized()
			cr["smooth_nrm"] = smooth_nrm
			root_pos = surf["pos"] + smooth_nrm * (0.34 * sc)

		var iq := _quat_from_to(Vector3.UP, smooth_nrm).slerp(Quaternion.IDENTITY, 0.45)
		var yaw_q := Quaternion(Vector3.UP, atan2(head_dir.x, head_dir.z))
		var root_q := (iq * yaw_q).normalized()
		var root_xf := Transform3D(Basis(root_q).scaled(Vector3.ONE * sc), root_pos)
		var inv_root := root_xf.affine_inverse()
		cr["live_pos"] = root_pos

		var body_xf := root_xf * Transform3D(Basis.IDENTITY, Vector3(0.0, sin(claw_phase * 1.1) * 0.008, 0.0))
		_cara_mm.set_instance_transform(ci, body_xf)

		# 左右の長い鉗脚 (4節 FK)
		var probe_amt := 0.25 + 0.75 * (1.0 - walk_blend)
		for ki in range(2):
			var sgn := -1.0 if ki == 0 else 1.0
			var ph := claw_phase + sgn * 1.0
			var sh_local := Transform3D(
				Basis.from_euler(Vector3(0.18 + sin(ph) * 0.16 * probe_amt, -sgn * (0.28 + cos(ph * 0.7) * 0.14 * probe_amt), 0.0)),
				Vector3(sgn * 0.095, 0.005, 0.13)
			)
			var sh_w := body_xf * sh_local
			var elb_w := sh_w * Transform3D(
				Basis.from_euler(Vector3(0.32 + cos(ph) * 0.12 * probe_amt, -sgn * 0.35, 0.0)),
				Vector3(0.0, 0.0, 0.36)
			)
			var wr_w := elb_w * Transform3D(
				Basis.from_euler(Vector3(0.18 * probe_amt, -sgn * 0.24, 0.0)),
				Vector3(0.0, 0.0, 0.30)
			)
			var pin_w := wr_w * Transform3D(
				Basis.from_euler(Vector3(-0.05 - maxf(0.0, sin(ph * 1.4)) * 0.36 * probe_amt, 0.0, 0.0)),
				Vector3(0.0, 0.010, 0.08)
			)
			var c_idx := ci * 2 + ki
			_claw_arm_mm.set_instance_transform(c_idx, sh_w)
			_claw_fore_mm.set_instance_transform(c_idx, elb_w)
			_palm_mm.set_instance_transform(c_idx, wr_w)
			_dactyl_mm.set_instance_transform(c_idx, pin_w)

		# 8本歩脚の対角4脚交互ステップ判定 & 解析的2ボーンIK
		var legs: Array = cr["legs"]
		var any_stepping := false
		for l in legs:
			if bool(l["stepping"]):
				any_stepping = true
				break

		if not any_stepping:
			var max_stretch := 0.0
			var need_tripod := -1
			for l in legs:
				var ideal := root_xf * Vector3(float(l["rest_x"]), -0.34, float(l["rest_z"]))
				ideal.y = _terrain.ray_height(ideal.x, ideal.z)
				var dist := ideal.distance_to(l["planted"])
				if dist > max_stretch:
					max_stretch = dist
					need_tripod = int(l["tripod"])
			if max_stretch > 0.24 * sc and need_tripod >= 0:
				for l in legs:
					if int(l["tripod"]) == need_tripod:
						l["stepping"] = true
						l["step_prog"] = 0.0
						l["step_start"] = l["planted"]
						var ideal := root_xf * Vector3(float(l["rest_x"]), -0.34, float(l["rest_z"]))
						ideal.x += head_dir.x * float(cr["walk_speed"]) * walk_blend * 0.42
						ideal.z += head_dir.z * float(cr["walk_speed"]) * walk_blend * 0.42
						ideal.y = _terrain.ray_height(ideal.x, ideal.z)
						l["step_target"] = ideal

		for li in range(legs.size()):
			var l: Dictionary = legs[li]
			var foot_world: Vector3
			if bool(l["stepping"]):
				var prog := minf(1.0, float(l["step_prog"]) + step_dt * 2.8)
				l["step_prog"] = prog
				var ease_v := MeshBuilder.s01(0.0, 1.0, prog)
				foot_world = (l["step_start"] as Vector3).lerp(l["step_target"], ease_v)
				foot_world.y += sin(ease_v * PI) * 0.18 * sc
				if prog >= 1.0:
					l["stepping"] = false
					l["planted"] = l["step_target"]
			else:
				foot_world = l["planted"]

			var local_foot := inv_root * foot_world
			var hip: Vector3 = l["hip"]
			var ik := solve_crab_leg_ik(hip, local_foot, L1, L2)
			var q_hip := _quat_from_to(z_fwd, ik["dir1"])
			var q_knee_world := _quat_from_to(z_fwd, ik["dir2"])
			var q_knee_local := q_hip.inverse() * q_knee_world

			var hip_w := root_xf * Transform3D(Basis(q_hip), hip)
			var knee_w := hip_w * Transform3D(Basis(q_knee_local), Vector3(0.0, 0.0, L1))
			var m_idx := ci * 8 + li
			_merus_mm.set_instance_transform(m_idx, hip_w)
			_lower_leg_mm.set_instance_transform(m_idx, knee_w)


func get_anchor_pos() -> Vector3:
	if _crabs.is_empty():
		return Vector3.ZERO
	return _crabs[0]["live_pos"]
