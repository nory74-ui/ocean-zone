class_name MendakoRig
extends Node3D

## メンダコ (Opisthoteuthis depressa) 21ボーン Skeleton3D スキニングリグ (耳鰭羽ばたき＋8腕傘膜パラシュート遊泳＆着底)

const CREATURE_SHADER := preload("res://shaders/creature_3d.gdshader")
const N_MENDAKO := 5
const BONE_COUNT := 21

var _mendakos: Array[Dictionary] = []

func setup(mendako_tex: Texture2D, terrain: TerrainGrid, seep_rocks: Array, rng: SeededRNG, env_cfg: Dictionary) -> void:
	var men_mesh := _build_skinned_mendako_mesh()
	var men_mat := ShaderMaterial.new()
	men_mat.shader = CREATURE_SHADER
	men_mat.set_shader_parameter("u_map", mendako_tex)
	men_mat.set_shader_parameter("u_use_map", 1.0)
	men_mat.set_shader_parameter("u_base_color", Color(1.12, 0.86, 0.72))
	men_mat.set_shader_parameter("u_sun", env_cfg.get("sun_dir", Vector3(-0.18, 1.0, -0.22).normalized()))
	men_mat.set_shader_parameter("u_surf", float(env_cfg.get("surf", 28.0)))
	men_mat.set_shader_parameter("u_rim_col", Vector3(1.20, 0.58, 0.34))
	men_mat.set_shader_parameter("u_rim_strength", 0.45)
	men_mat.set_shader_parameter("u_seep_light_pos", env_cfg.get("seep_light_pos", Vector3(12.2, 2.0, -1.8)))

	_mendakos.clear()
	for i in range(N_MENDAKO):
		var sa := terrain.sample_rock_surface(rng, 12.4 + rng.r(-2.8, 2.8), -1.8 + rng.r(-3.2, 3.2), 3.6, 0.02, 0.62, seep_rocks)
		var sb := terrain.sample_rock_surface(rng, 12.4 + rng.r(-2.8, 2.8), -1.8 + rng.r(-3.2, 3.2), 3.6, 0.02, 0.62, seep_rocks)
		var skel := _build_skeleton_instance(i, men_mesh, men_mat)
		add_child(skel)
		_mendakos.append({
			"p_a": sa["pos"],
			"p_b": sb["pos"],
			"yaw_a": rng.r(0.0, TAU),
			"yaw_b": rng.r(0.0, TAU),
			"scale": 1.32 if i == 0 else rng.r(0.95, 1.35),
			"cyc_len": rng.r(14.0, 20.0),
			"cyc_off": 0.56 if i == 0 else rng.next_float(),
			"live_pos": sa["pos"],
			"skel": skel,
		})

	update_rig(0.0)


func _build_skeleton_instance(idx: int, men_mesh: ArrayMesh, men_mat: ShaderMaterial) -> Skeleton3D:
	var skel := Skeleton3D.new()
	skel.name = "MendakoSkel_%d" % idx

	# B0: Dome Head
	var b0 := skel.add_bone("Dome")
	skel.set_bone_rest(b0, Transform3D.IDENTITY)

	# B1..B2: Left Ear Fin
	var b1 := skel.add_bone("EarL_Base")
	skel.set_bone_parent(b1, b0)
	skel.set_bone_rest(b1, Transform3D(Basis.IDENTITY, Vector3(0.105, 0.125, -0.02)))
	var b2 := skel.add_bone("EarL_Tip")
	skel.set_bone_parent(b2, b1)
	skel.set_bone_rest(b2, Transform3D(Basis.IDENTITY, Vector3(0.06, 0.0, 0.0)))

	# B3..B4: Right Ear Fin
	var b3 := skel.add_bone("EarR_Base")
	skel.set_bone_parent(b3, b0)
	skel.set_bone_rest(b3, Transform3D(Basis.IDENTITY, Vector3(-0.105, 0.125, -0.02)))
	var b4 := skel.add_bone("EarR_Tip")
	skel.set_bone_parent(b4, b3)
	skel.set_bone_rest(b4, Transform3D(Basis.IDENTITY, Vector3(-0.06, 0.0, 0.0)))

	# B5..B20: 8 Radial Arm + Umbrella Skirt chains (2 bones each)
	for a in range(8):
		var th := (float(a) / 8.0) * TAU
		var ba := skel.add_bone("Arm%d_Base" % a)
		skel.set_bone_parent(ba, b0)
		skel.set_bone_rest(ba, Transform3D(Basis.IDENTITY, Vector3(sin(th) * 0.11, 0.03, cos(th) * 0.11)))
		var bt := skel.add_bone("Arm%d_Tip" % a)
		skel.set_bone_parent(bt, ba)
		skel.set_bone_rest(bt, Transform3D(Basis.IDENTITY, Vector3(sin(th) * 0.10, -0.03, cos(th) * 0.10)))

	skel.reset_bone_poses()

	var skin := Skin.new()
	for b in range(BONE_COUNT):
		skin.add_bind(b, skel.get_bone_global_rest(b).affine_inverse())

	var mi := MeshInstance3D.new()
	mi.name = "MendakoMesh"
	mi.mesh = men_mesh
	mi.skin = skin
	mi.skeleton = NodePath("..")
	mi.material_override = men_mat
	mi.custom_aabb = AABB(Vector3(-0.8, -0.5, -0.8), Vector3(1.6, 1.2, 1.6))
	skel.add_child(mi)
	return skel


func _build_skinned_mendako_mesh() -> ArrayMesh:
	var pos := PackedVector3Array()
	var nrm := PackedVector3Array()
	var uv := PackedVector2Array()
	var cols := PackedColorArray()
	var bones := PackedInt32Array()
	var weights := PackedFloat32Array()
	var idx := PackedInt32Array()

	var append_skinned := func(
		mp: PackedVector3Array, mn: PackedVector3Array, mi: PackedInt32Array,
		uv_fn: Callable, col_fn: Callable, skin_fn: Callable
	) -> void:
		var base := pos.size()
		for i in range(mp.size()):
			var p := mp[i]
			pos.append(p)
			nrm.append(mn[i])
			uv.append(uv_fn.call(p))
			cols.append(col_fn.call(p) if col_fn.is_valid() else Color.WHITE)
			var bw: Array = skin_fn.call(p)
			var w0 := float(bw[1])
			var w1 := float(bw[3]) if bw.size() >= 4 else 0.0
			var w_sum := maxf(1e-6, w0 + w1)
			bones.append_array([int(bw[0]), int(bw[2]) if bw.size() >= 4 else 0, 0, 0])
			weights.append_array([w0 / w_sum, w1 / w_sum, 0.0, 0.0])
		for ii in mi:
			idx.append(base + ii)

	# 1) 頭部ドーム (B0)
	var dome := SphereMesh.new()
	dome.radius = 0.14
	dome.height = 0.28
	dome.radial_segments = 18
	dome.rings = 12
	var d_arr := dome.get_mesh_arrays()
	var dp: PackedVector3Array = d_arr[Mesh.ARRAY_VERTEX]
	var dn: PackedVector3Array = d_arr[Mesh.ARRAY_NORMAL]
	var di: PackedInt32Array = d_arr[Mesh.ARRAY_INDEX]
	for i in range(dp.size()):
		dp[i] = Vector3(dp[i].x * 1.04, dp[i].y * 0.78 + 0.085, dp[i].z * 1.08)
		dn[i] = Vector3(dn[i].x / 1.04, dn[i].y / 0.78, dn[i].z / 1.08).normalized()
	append_skinned.call(
		dp, dn, di,
		func(p: Vector3) -> Vector2:
			# mendako.png 左側〜中央の純粋なオレンジ表皮領域 (目の描き込みや背景縁を避ける)
			var u := clampf(0.36 + p.z * 0.65, 0.25, 0.48)
			var v := clampf(0.34 - (p.y - 0.085) * 0.90 + p.x * 0.22, 0.20, 0.48)
			return Vector2(u, v),
		Callable(),
		func(_p: Vector3) -> Array: return [0, 1.0]
	)

	# 2) 大きな黒目 (B0)
	for sgn in [-1.0, 1.0]:
		var eye := SphereMesh.new()
		eye.radius = 0.025
		eye.height = 0.050
		eye.radial_segments = 10
		eye.rings = 8
		var e_arr := eye.get_mesh_arrays()
		var ep: PackedVector3Array = e_arr[Mesh.ARRAY_VERTEX]
		var en: PackedVector3Array = e_arr[Mesh.ARRAY_NORMAL]
		var ei: PackedInt32Array = e_arr[Mesh.ARRAY_INDEX]
		var off := Vector3(sgn * 0.072, 0.098, 0.092)
		for i in range(ep.size()):
			ep[i] += off
		append_skinned.call(
			ep, en, ei,
			func(_p: Vector3) -> Vector2: return Vector2(0.58, 1.0 - 0.72),
			func(_p: Vector3) -> Color: return Color("#0c0b0e"),
			func(_p: Vector3) -> Array: return [0, 1.0]
		)

	# 3) 左右の愛らしい耳鰭 (B1..2 左, B3..4 右)
	for s in range(2):
		var sgn := 1.0 if s == 0 else -1.0
		var b_root := 1 if s == 0 else 3
		var box := BoxMesh.new()
		box.size = Vector3(0.12, 0.016, 0.075)
		box.subdivide_width = 6
		box.subdivide_depth = 3
		var f_arr := box.get_mesh_arrays()
		var fp: PackedVector3Array = f_arr[Mesh.ARRAY_VERTEX]
		var fi: PackedInt32Array = f_arr[Mesh.ARRAY_INDEX]
		for i in range(fp.size()):
			var lx := fp[i].x
			var y0 := fp[i].y
			var z0 := fp[i].z
			var f := clampf((lx + 0.06) / 0.12, 0.0, 1.0) if sgn > 0.0 else clampf((0.06 - lx) / 0.12, 0.0, 1.0)
			var chord := sin(clampf(0.18 + f * 0.80, 0.0, 1.0) * PI)
			fp[i] = Vector3(sgn * (0.105 + f * 0.12), 0.125 + y0 * (1.0 - f * 0.4), -0.02 + z0 * chord)
		var fn := MeshBuilder.compute_smooth_normals(fp, fi)
		append_skinned.call(
			fp, fn, fi,
			func(p: Vector3) -> Vector2:
				var u := clampf(0.36 + p.z * 0.7, 0.28, 0.44)
				var v := clampf(0.26 + absf(p.x) * 0.25, 0.20, 0.36)
				return Vector2(u, v),
			Callable(),
			func(p: Vector3) -> Array:
				var f := clampf((absf(p.x) - 0.105) / 0.12, 0.0, 1.0)
				var w := MeshBuilder.s01(0.25, 0.85, f)
				return [b_root, 1.0 - w, b_root + 1, w]
		)

	# 4) 連続した8腕＋傘膜スカート (B5..B20)
	var n_rad := 32
	var n_ring := 10
	var sk_pos := PackedVector3Array()
	var sk_idx := PackedInt32Array()
	for ir in range(n_ring + 1):
		var fr := float(ir) / float(n_ring)
		for ia in range(n_rad + 1):
			var th := (float(ia) / float(n_rad)) * TAU
			var lobe := 0.036 * maxf(0.0, cos(th * 4.0)) * pow(fr, 1.5)
			var rad := lerpf(0.10, 0.30, fr) + lobe
			var y := lerpf(0.055, -0.032, pow(fr, 0.85)) + sin(fr * PI) * 0.014
			sk_pos.append(Vector3(sin(th) * rad, y, cos(th) * rad))
	var st := n_rad + 1
	for ir in range(n_ring):
		for ia in range(n_rad):
			var a := ir * st + ia
			var b := a + 1
			var c := a + st
			var d := c + 1
			# CW 上向き面
			sk_idx.append_array([a, b, c, b, d, c])
	var sk_nrm := MeshBuilder.compute_smooth_normals(sk_pos, sk_idx)
	append_skinned.call(
		sk_pos, sk_nrm, sk_idx,
		func(p: Vector3) -> Vector2:
			var r := Vector2(p.x, p.z).length()
			var fr := clampf((r - 0.10) / 0.22, 0.0, 1.0)
			var th := atan2(p.x, p.z)
			# 傘膜の温かみのあるオレンジ〜ピーチ表皮領域 (不透明領域内)
			var u := clampf(0.56 + cos(th) * fr * 0.16, 0.36, 0.74)
			var v := clampf(0.52 + fr * 0.20, 0.48, 0.74)
			return Vector2(u, v),
		Callable(),
		func(p: Vector3) -> Array:
			var r := Vector2(p.x, p.z).length()
			var fr := clampf((r - 0.10) / 0.22, 0.0, 1.0)
			if fr < 0.08:
				return [0, 1.0]
			var ang := atan2(p.x, p.z)
			if ang < 0.0:
				ang += TAU
			var arm_f := (ang / TAU) * 8.0
			var a0 := int(floorf(arm_f)) % 8
			var a1 := (a0 + 1) % 8
			var blend_a: float = arm_f - floorf(arm_f)
			var off := 1 if fr > 0.52 else 0
			return [5 + a0 * 2 + off, 1.0 - blend_a, 5 + a1 * 2 + off, blend_a]
	)

	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = pos
	arrays[Mesh.ARRAY_NORMAL] = nrm
	arrays[Mesh.ARRAY_TEX_UV] = uv
	arrays[Mesh.ARRAY_COLOR] = cols
	arrays[Mesh.ARRAY_BONES] = bones
	arrays[Mesh.ARRAY_WEIGHTS] = weights
	arrays[Mesh.ARRAY_INDEX] = idx
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


func update_rig(t: float) -> void:
	for i in range(_mendakos.size()):
		var md: Dictionary = _mendakos[i]
		var u := fposmod(t / float(md["cyc_len"]) + float(md["cyc_off"]), 1.0)
		var sc: float = md["scale"]
		var px: float
		var py: float
		var pz: float
		var ry: float
		var bell_pulse := 0.0
		var ear_amp := 0.25

		if u < 0.42 or (u >= 0.54 and u < 0.92):
			var is_a := u < 0.42
			var p: Vector3 = md["p_a"] if is_a else md["p_b"]
			px = p.x
			py = p.y + 0.04 * sc
			pz = p.z
			ry = (float(md["yaw_a"]) if is_a else float(md["yaw_b"])) + sin(t * 0.35 + float(i)) * 0.18
			ear_amp = 0.28
		else:
			var is_go := u < 0.54
			var p_s: Vector3 = md["p_a"] if is_go else md["p_b"]
			var p_e: Vector3 = md["p_b"] if is_go else md["p_a"]
			var h := (u - (0.42 if is_go else 0.92)) / (0.12 if is_go else 0.08)
			var ease_v := MeshBuilder.s01(0.0, 1.0, h)
			px = lerpf(p_s.x, p_e.x, ease_v)
			pz = lerpf(p_s.z, p_e.z, ease_v)
			py = lerpf(p_s.y, p_e.y, ease_v) + 0.04 * sc + sin(ease_v * PI) * 1.15
			ry = atan2(p_e.x - p_s.x, p_e.z - p_s.z)
			bell_pulse = sin(h * PI * 5.0)
			ear_amp = 0.72

		var skel: Skeleton3D = md["skel"]
		skel.position = Vector3(px, py, pz)
		skel.rotation = Vector3(bell_pulse * 0.06, ry, 0.0)
		skel.scale = Vector3.ONE * sc
		md["live_pos"] = skel.position

		var ear_flap := sin(t * 4.2 + float(i) * 1.7) * ear_amp
		skel.set_bone_pose_rotation(1, Quaternion.from_euler(Vector3(0.0, 0.0, ear_flap)))
		skel.set_bone_pose_rotation(2, Quaternion.from_euler(Vector3(0.0, 0.0, ear_flap * 0.55)))
		skel.set_bone_pose_rotation(3, Quaternion.from_euler(Vector3(0.0, 0.0, -ear_flap)))
		skel.set_bone_pose_rotation(4, Quaternion.from_euler(Vector3(0.0, 0.0, -ear_flap * 0.55)))

		for a in range(8):
			var th := (float(a) / 8.0) * TAU
			var curl := bell_pulse * 0.32 + sin(t * 1.6 + float(a) * 0.5 + float(i)) * 0.05
			skel.set_bone_pose_rotation(5 + a * 2, Quaternion.from_euler(Vector3(cos(th) * curl, 0.0, -sin(th) * curl)))
			skel.set_bone_pose_rotation(6 + a * 2, Quaternion.from_euler(Vector3(cos(th) * curl * 0.7, 0.0, -sin(th) * curl * 0.7)))


func get_anchor_pos() -> Vector3:
	if _mendakos.is_empty():
		return Vector3.ZERO
	return _mendakos[0]["live_pos"]
