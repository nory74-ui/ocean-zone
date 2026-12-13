class_name GiantIsopodRig
extends Node3D

## オオグソクムシ (Bathynomus doederleini) 7甲羅プレート＋触角＋14本歩脚メタクロナル波リグ

const CREATURE_SHADER := preload("res://shaders/creature_3d.gdshader")
const N_ISOPODS := 10

var _head_mm: MultiMesh
var _tergite_mm: MultiMesh
var _telson_mm: MultiMesh
var _ant_mm: MultiMesh
var _leg_mm: MultiMesh
var _isopods: Array[Dictionary] = []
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


static func _build_arched_plate(z_len: float, w_scale: float, u0: float, u1: float) -> ArrayMesh:
	# 背甲アーチプレート (+Z が前方, X幅 = 0.22*w_scale, Yアーチ高さ = 0.11*w_scale*0.45)
	var seg_a := 12
	var rx := 0.11 * w_scale
	var ry := rx * 0.45
	var pos := PackedVector3Array()
	var uv := PackedVector2Array()
	var cols := PackedColorArray()
	var idx := PackedInt32Array()

	for iz in range(2):
		var fz := float(iz)
		var z := lerpf(-z_len * 0.5, z_len * 0.5, fz)
		var u := clampf(lerpf(u0, u1, fz), 0.04, 0.80)
		for ia in range(seg_a + 1):
			# th: 0 (+X) -> PI (-X) で上側 (+Y) アーチ
			var th := (float(ia) / float(seg_a)) * PI
			var x := cos(th) * rx
			var y := sin(th) * ry
			pos.append(Vector3(x, y, z))
			var v_th := clampf(0.50 + x * 2.2, 0.22, 0.78)
			uv.append(Vector2(u, 1.0 - v_th))
			cols.append(Color.WHITE)

	var st := seg_a + 1
	for ia in range(seg_a):
		var a := ia
		var b := ia + 1
		var c := st + ia
		var d := st + ia + 1
		# 外向き (上向き) CW
		idx.append_array([a, c, b, b, c, d])

	var nrm := MeshBuilder.compute_smooth_normals(pos, idx)
	return MeshBuilder._make_custom_mesh(pos, nrm, uv, idx, PackedFloat32Array(), PackedFloat32Array(), PackedFloat32Array(), cols)


func setup(iso_tex: Texture2D, terrain: TerrainGrid, seep_rocks: Array, rng: SeededRNG, env_cfg: Dictionary) -> void:
	_terrain = terrain

	var head_mesh := _build_arched_plate(0.075, 0.88, 0.66, 0.78)
	var tergite_mesh := _build_arched_plate(0.058, 1.0, 0.32, 0.65)
	var telson_mesh := _build_arched_plate(0.11, 0.94, 0.05, 0.28)

	var ant_cyl := CylinderMesh.new()
	ant_cyl.bottom_radius = 0.0038
	ant_cyl.top_radius = 0.0018
	ant_cyl.height = 0.16
	ant_cyl.radial_segments = 5
	var ant_mesh := MeshBuilder.make_colored_mesh_from_primitive(
		ant_cyl, Transform3D(Basis(Vector3.RIGHT, PI * 0.5), Vector3(0.0, 0.0, 0.08)),
		func(_p: Vector3, _uv: Vector2) -> Color: return Color("#d6cfc8"),
		func(_p: Vector3, _uv: Vector2) -> Vector2: return Vector2(0.55, 0.50)
	)

	var leg_cyl := CylinderMesh.new()
	leg_cyl.bottom_radius = 0.007
	leg_cyl.top_radius = 0.004
	leg_cyl.height = 0.078
	leg_cyl.radial_segments = 5
	var leg_mesh := MeshBuilder.make_colored_mesh_from_primitive(
		leg_cyl, Transform3D(Basis(Vector3.BACK, PI * 0.38), Vector3(0.024, -0.018, 0.0)),
		func(_p: Vector3, _uv: Vector2) -> Color: return Color("#d8cfc2"),
		func(_p: Vector3, _uv: Vector2) -> Vector2: return Vector2(0.46, 0.50)
	)

	var mat := ShaderMaterial.new()
	mat.shader = CREATURE_SHADER
	mat.set_shader_parameter("u_map", iso_tex)
	mat.set_shader_parameter("u_use_map", 1.0)
	mat.set_shader_parameter("u_sun", env_cfg.get("sun_dir", Vector3(-0.18, 1.0, -0.22).normalized()))
	mat.set_shader_parameter("u_surf", float(env_cfg.get("surf", 28.0)))
	mat.set_shader_parameter("u_rim_col", Vector3(0.64, 0.78, 0.95))
	mat.set_shader_parameter("u_rim_strength", 0.22)
	mat.set_shader_parameter("u_seep_light_pos", env_cfg.get("seep_light_pos", Vector3(12.2, 2.0, -1.8)))

	_head_mm = _add_mm("HeadMM", head_mesh, mat, N_ISOPODS)
	_tergite_mm = _add_mm("TergiteMM", tergite_mesh, mat, N_ISOPODS * 7)
	_telson_mm = _add_mm("TelsonMM", telson_mesh, mat, N_ISOPODS)
	_ant_mm = _add_mm("AntMM", ant_mesh, mat, N_ISOPODS * 2)
	_leg_mm = _add_mm("LegMM", leg_mesh, mat, N_ISOPODS * 14)

	_isopods.clear()
	for i in range(N_ISOPODS):
		var s := _terrain.sample_rock_surface(rng, 12.2 + rng.r(-3.6, 3.6), -1.8 + rng.r(-4.2, 4.2), 4.5, 0.01, 0.62, seep_rocks)
		var p: Vector3 = s["pos"]
		_isopods.append({
			"cx": p.x,
			"cz": p.z,
			"rad": rng.r(0.65, 1.55),
			"ang": rng.r(0.0, TAU),
			"speed": rng.r(0.16, 0.28),
			"scale": 1.45 if i == 0 else rng.r(1.05, 1.45),
			"phase": rng.next_float() * TAU,
			"live_pos": p,
		})

	update_rig(0.0)


func _add_mm(node_name: String, mesh: Mesh, mat: Material, count: int) -> MultiMesh:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = count
	var inst := MultiMeshInstance3D.new()
	inst.name = node_name
	inst.multimesh = mm
	inst.material_override = mat
	inst.custom_aabb = AABB(Vector3(-80, -30, -80), Vector3(160, 60, 160))
	add_child(inst)
	return mm


func update_rig(t: float) -> void:
	for idx in range(_isopods.size()):
		var iso: Dictionary = _isopods[idx]
		var ph: float = iso["phase"]
		var cyc := fposmod(t * 0.08 + ph * 0.1, 1.0)
		var move_scale := 1.0 if cyc < 0.72 else 0.08
		var a0 := float(iso["ang"]) + t * float(iso["speed"]) * 0.35
		var rad: float = iso["rad"]
		var px := float(iso["cx"]) + cos(a0) * rad
		var pz := float(iso["cz"]) + sin(a0) * rad
		var nx := float(iso["cx"]) + cos(a0 + 0.08) * rad
		var nz := float(iso["cz"]) + sin(a0 + 0.08) * rad

		var surf := _terrain.surface_at(px, pz)
		var sc: float = iso["scale"]
		var root_pos: Vector3 = surf["pos"] + (surf["nrm"] as Vector3) * (0.036 * sc)
		var dm := Vector3(nx - px, 0.0, nz - pz).normalized()
		var iq := _quat_from_to(Vector3.UP, surf["nrm"])
		var yq := Quaternion(Vector3.UP, atan2(dm.x, dm.z))
		var root_xf := Transform3D(Basis((iq * yq).normalized()).scaled(Vector3.ONE * sc), root_pos)
		iso["live_pos"] = root_pos

		var body_flex := sin(t * 2.2 + ph) * 0.06
		_head_mm.set_instance_transform(idx, root_xf * Transform3D(Basis.from_euler(Vector3(0.08, body_flex * 0.6, 0.0)), Vector3(0.0, 0.004, 0.21)))
		_telson_mm.set_instance_transform(idx, root_xf * Transform3D(Basis.from_euler(Vector3(-0.08, -body_flex * 0.5, 0.0)), Vector3(0.0, 0.002, -0.22)))

		for ai in range(2):
			var sgn := -1.0 if ai == 0 else 1.0
			var ant_xf := root_xf * Transform3D(
				Basis.from_euler(Vector3(0.08 + sin(t * 3.8 + ph + float(ai)) * 0.14, sgn * (0.35 + cos(t * 2.8 + ph + float(ai)) * 0.22), 0.0)),
				Vector3(sgn * 0.032, 0.014, 0.23)
			)
			_ant_mm.set_instance_transform(idx * 2 + ai, ant_xf)

		for ti in range(7):
			var tg_xf := root_xf * Transform3D(
				Basis.from_euler(Vector3(0.0, body_flex * float(ti - 3) * 0.22, 0.0)),
				Vector3(sin(body_flex * float(ti) * 0.3) * 0.008, 0.008 - absf(float(ti - 3)) * 0.001, 0.14 - float(ti) * 0.050)
			)
			_tergite_mm.set_instance_transform(idx * 7 + ti, tg_xf)

		for p in range(7):
			for s in range(2):
				var sgn := 1.0 if s == 0 else -1.0
				var li := p * 2 + s
				var m_ph := t * 7.5 * move_scale + ph - float(p) * 0.68 + float(s) * PI * 0.5
				var lg_xf := root_xf * Transform3D(
					Basis.from_euler(Vector3(sin(m_ph) * 0.34 * move_scale, PI if sgn < 0.0 else 0.0, maxf(0.0, cos(m_ph)) * 0.22 * move_scale)),
					Vector3(sgn * 0.085, 0.002, 0.14 - float(p) * 0.050)
				)
				_leg_mm.set_instance_transform(idx * 14 + li, lg_xf)


func get_anchor_pos() -> Vector3:
	if _isopods.is_empty():
		return Vector3.ZERO
	return _isopods[0]["live_pos"]
