class_name MeshBuilder
extends RefCounted

## Godot 4 CW 前面ワインディング準拠の共通3Dプロシージャルメッシュビルダー

static func s01(a: float, b: float, x: float) -> float:
	var denom := b - a
	if absf(denom) < 1e-6:
		denom = 1e-6
	var v := clampf((x - a) / denom, 0.0, 1.0)
	return v * v * (3.0 - 2.0 * v)

static func sample_arr(arr: Array, u: float) -> float:
	var f := clampf(u, 0.0, 1.0) * float(arr.size() - 1)
	var i0 := int(floor(f))
	var i1 := mini(i0 + 1, arr.size() - 1)
	return lerpf(float(arr[i0]), float(arr[i1]), f - float(i0))

static func get_fish_bone_z(skel: Dictionary) -> PackedFloat32Array:
	# Godot 前方 = -Z: z = 0.5 - u (頭 u=1 -> -0.5, 尾 u=0 -> +0.5)
	var p := float(skel["pedU"])
	var h := float(skel["headU"])
	return PackedFloat32Array([
		0.5 - h,
		0.5 - lerpf(p, h, 0.78),
		0.5 - lerpf(p, h, 0.52),
		0.5 - lerpf(p, h, 0.26),
		0.5 - p,
		0.5 - p * 0.52,
		0.5 - p * 0.14,
	])

static func _compute_bw(z: float, bone_z: PackedFloat32Array) -> Vector4:
	# bone_z[0] (頭・最小z) -> bone_z[6] (尾・最大z) へ単調増加
	if z <= bone_z[0]:
		return Vector4(0.0, 0.0, 1.0, 0.0)
	if z >= bone_z[6]:
		return Vector4(6.0, 6.0, 1.0, 0.0)
	for k in range(6):
		if z >= bone_z[k] and z <= bone_z[k + 1]:
			var w1 := s01(bone_z[k], bone_z[k + 1], z)
			return Vector4(float(k), float(k + 1), 1.0 - w1, w1)
	return Vector4(3.0, 4.0, 0.5, 0.5)

static func build_rigged_fish_meshes(skel: Dictionary, detail: String = "high") -> Dictionary:
	var aspect := float(skel["aspect"])
	var ped_u := float(skel["pedU"])
	var head_u := float(skel["headU"])
	var thickness := float(skel["thickness"])
	var sil_bot: Array = skel["silBot"]
	var sil_top: Array = skel["silTop"]
	var body_bot: Array = skel["bodyBot"]
	var body_top: Array = skel["bodyTop"]

	var cfg := {"segU": 26, "segTh": 16, "dU": 20, "dV": 4, "aU": 18, "aV": 4, "cU": 8, "cV": 8, "pU": 5, "pV": 4}
	if detail == "med":
		cfg = {"segU": 20, "segTh": 12, "dU": 14, "dV": 3, "aU": 12, "aV": 3, "cU": 6, "cV": 7, "pU": 4, "pV": 3}
	elif detail == "low":
		cfg = {"segU": 14, "segTh": 10, "dU": 10, "dV": 2, "aU": 8, "aV": 2, "cU": 5, "cV": 6, "pU": 3, "pV": 3}

	var bone_z := get_fish_bone_z(skel)

	var mid_sum := 0.0
	var mid_cnt := 0
	for i in range(body_bot.size()):
		var u := float(i) / float(body_bot.size() - 1)
		if u >= ped_u + 0.05 and u <= 0.88:
			mid_sum += float(body_top[i]) - float(body_bot[i])
			mid_cnt += 1
	var avg_mid_span := maxf(0.12, mid_sum / float(maxi(1, mid_cnt)))

	var w_half_at := func(u: float) -> float:
		if u <= ped_u:
			return 0.008 * thickness
		var t_u := clampf((u - ped_u) / (0.985 - ped_u), 0.0, 1.0)
		var env_w := sin(pow(t_u, 0.56) * PI)
		var h_rel := clampf((sample_arr(body_top, u) - sample_arr(body_bot, u)) / avg_mid_span, 0.25, 1.3)
		return thickness * 0.5 * env_w * lerpf(0.55, 1.15, h_rel * 0.72)

	# --- Part A: Watertight 360° volumetric trunk (body_mesh, CW front-face)
	var pos_b := PackedVector3Array()
	var nrm_b := PackedVector3Array()
	var uv_b := PackedVector2Array()
	var c0_b := PackedFloat32Array() # aBone
	var c1_b := PackedFloat32Array() # aPart
	var idx_b := PackedInt32Array()

	var seg_u: int = cfg["segU"]
	var seg_th: int = cfg["segTh"]
	for iu in range(seg_u + 1):
		var t := float(iu) / float(seg_u)
		var u := lerpf(ped_u, 0.985, t)
		var z := 0.5 - u # 尾(+Z) -> 頭(-Z) へ減少!
		var b_b := sample_arr(body_bot, u)
		var b_t := sample_arr(body_top, u)
		var v_mid := 0.5 * (b_b + b_t)
		var v_half := maxf(0.012, 0.5 * (b_t - b_b))
		var y_mid := (v_mid - 0.5) * aspect
		var y_half := v_half * aspect
		var w_half := maxf(0.002 if (iu == 0 or iu == seg_u) else 0.006, float(w_half_at.call(u)))
		var bw := _compute_bw(z, bone_z)
		var gill_zone := s01(head_u - 0.05, head_u - 0.01, u) * s01(head_u + 0.08, head_u + 0.03, u)

		for ia in range(seg_th + 1):
			var th := (float(ia) / float(seg_th)) * TAU
			var c := cos(th)
			var s := sin(th)
			var x := w_half * c * (1.0 - 0.12 * s)
			var y := y_mid + y_half * s
			var u_clamp := clampf(u, ped_u + 0.006, 0.96)
			var bb2 := sample_arr(body_bot, u_clamp)
			var bt2 := sample_arr(body_top, u_clamp)
			var vm2 := 0.5 * (bb2 + bt2)
			var vh2 := maxf(0.008, 0.5 * (bt2 - bb2))
			var v_three := clampf(vm2 + vh2 * 0.90 * s, bb2 + 0.006, bt2 - 0.006)
			var gill_mask := gill_zone * s01(-0.6, -0.1, s) * s01(0.45, 0.05, s)
			var nv := Vector3(c / maxf(w_half, 0.02), s / maxf(y_half, 0.02), -(t - 0.5) * 0.6).normalized()
			pos_b.append(Vector3(x, y, z))
			nrm_b.append(nv)
			uv_b.append(Vector2(u_clamp, 1.0 - v_three)) # Godot UV.y 反転!
			c0_b.append_array([bw.x, bw.y, bw.z, bw.w])
			c1_b.append_array([0.0, 0.0, 1.0 if c >= 0.0 else -1.0, gill_mask])

	var stride_a := seg_th + 1
	# z は iu に伴って減少するため CW 外向きは (a, b, c), (b, d, c)
	for iu in range(seg_u):
		for ia in range(seg_th):
			var a := iu * stride_a + ia
			var b := a + 1
			var c := a + stride_a
			var d := c + 1
			idx_b.append_array([a, b, c, b, d, c])

	# Rear (+Z) and Snout (-Z) caps (CW from outside)
	var c_rear_idx := pos_b.size()
	var b_br := sample_arr(body_bot, ped_u)
	var b_tr := sample_arr(body_top, ped_u)
	var bw_r := _compute_bw(0.5 - ped_u, bone_z)
	pos_b.append(Vector3(0.0, (0.5 * (b_br + b_tr) - 0.5) * aspect, 0.5 - ped_u))
	nrm_b.append(Vector3(0, 0, 1))
	uv_b.append(Vector2(ped_u + 0.01, 1.0 - 0.5 * (b_br + b_tr)))
	c0_b.append_array([bw_r.x, bw_r.y, bw_r.z, bw_r.w])
	c1_b.append_array([0.0, 0.0, 0.0, 0.0])
	for ia in range(seg_th):
		idx_b.append_array([c_rear_idx, ia + 1, ia])

	var c_front_idx := pos_b.size()
	var b_bf := sample_arr(body_bot, 0.985)
	var b_tf := sample_arr(body_top, 0.985)
	var bw_f := _compute_bw(0.5 - 0.985, bone_z)
	var base_f := seg_u * stride_a
	pos_b.append(Vector3(0.0, (0.5 * (b_bf + b_tf) - 0.5) * aspect, 0.5 - 0.985))
	nrm_b.append(Vector3(0, 0, -1))
	uv_b.append(Vector2(0.96, 1.0 - 0.5 * (b_bf + b_tf)))
	c0_b.append_array([bw_f.x, bw_f.y, bw_f.z, bw_f.w])
	c1_b.append_array([0.0, 0.0, 0.0, 0.0])
	for ia in range(seg_th):
		idx_b.append_array([c_front_idx, base_f + ia, base_f + ia + 1])

	var body_mesh := _make_custom_mesh(pos_b, nrm_b, uv_b, idx_b, c0_b, c1_b)

	# --- Parts B & C: Median fins, Caudal fin, Pectoral fins (fin_mesh, cull_disabled)
	var pos_f := PackedVector3Array()
	var nrm_f := PackedVector3Array()
	var uv_f := PackedVector2Array()
	var c0_f := PackedFloat32Array() # aBone
	var c1_f := PackedFloat32Array() # aPart
	var c2_f := PackedFloat32Array() # aPivot
	var idx_f := PackedInt32Array()

	var add_median_fin := func(u0: float, u1: float, nx_seg: int, ny_seg: int, is_top: bool, part_code: float) -> void:
		var v_base := pos_f.size()
		for iy in range(ny_seg + 1):
			var fy := float(iy) / float(ny_seg)
			for ix in range(nx_seg + 1):
				var u := lerpf(u0, u1, float(ix) / float(nx_seg))
				var z := 0.5 - u
				var b_b := sample_arr(body_bot, u)
				var b_t := sample_arr(body_top, u)
				var s_b := sample_arr(sil_bot, u)
				var s_t := sample_arr(sil_top, u)
				var v_th := lerpf(b_t - 0.025, s_t + 0.015, fy) if is_top else lerpf(b_b + 0.025, s_b - 0.015, fy)
				var y := (v_th - 0.5) * aspect
				var bw := _compute_bw(z, bone_z)
				pos_f.append(Vector3(0.0, y, z))
				nrm_f.append(Vector3(1, 0, 0))
				uv_f.append(Vector2(clampf(u, 0.0, 1.0), 1.0 - clampf(v_th, 0.0, 1.0)))
				c0_f.append_array([bw.x, bw.y, bw.z, bw.w])
				c1_f.append_array([part_code, u * 12.0 + (0.0 if is_top else 1.5), 0.0, fy])
				c2_f.append_array([0.0, 0.0, 0.0, 0.0])
		var st := nx_seg + 1
		for iy in range(ny_seg):
			for ix in range(nx_seg):
				var a := v_base + iy * st + ix
				var b := a + 1
				var c := a + st
				var d := c + 1
				idx_f.append_array([a, c, b, b, c, d])

	add_median_fin.call(ped_u, 0.93, int(cfg["dU"]), int(cfg["dV"]), true, 1.0)
	add_median_fin.call(ped_u, 0.87, int(cfg["aU"]), int(cfg["aV"]), false, 1.0)

	# Caudal (tail) fin fan
	var c_nx: int = cfg["cU"]
	var c_ny: int = cfg["cV"]
	var c_base := pos_f.size()
	for iy in range(c_ny + 1):
		var fy := float(iy) / float(c_ny)
		for ix in range(c_nx + 1):
			var fx := float(ix) / float(c_nx)
			var u := lerpf(0.0, ped_u + 0.045, fx)
			var z := 0.5 - u
			var s_b := sample_arr(sil_bot, u)
			var s_t := sample_arr(sil_top, u)
			var v_th := lerpf(s_b - 0.014, s_t + 0.014, fy)
			var y := (v_th - 0.5) * aspect
			var bw := _compute_bw(z, bone_z)
			pos_f.append(Vector3(0.0, y, z))
			nrm_f.append(Vector3(1, 0, 0))
			uv_f.append(Vector2(clampf(u, 0.0, 1.0), 1.0 - clampf(v_th, 0.0, 1.0)))
			c0_f.append_array([bw.x, bw.y, bw.z, bw.w])
			c1_f.append_array([0.5, 0.0, 0.0, 1.0 - fx])
			c2_f.append_array([0.0, 0.0, 0.0, 0.0])
	var c_st := c_nx + 1
	for iy in range(c_ny):
		for ix in range(c_nx):
			var a := c_base + iy * c_st + ix
			var b := a + 1
			var c := a + c_st
			var d := c + 1
			idx_f.append_array([a, c, b, b, c, d])

	# Left & Right 3D Pectoral fins
	var seg_pu: int = cfg["pU"]
	var seg_pv: int = cfg["pV"]
	var u_pec := head_u - 0.03
	var b_bp := sample_arr(body_bot, u_pec)
	var b_tp := sample_arr(body_top, u_pec)
	var v_mid_p := 0.5 * (b_bp + b_tp)
	var v_half_p := 0.5 * (b_tp - b_bp)
	var v_pec := v_mid_p - 0.14 * v_half_p
	var x_wall: float = float(w_half_at.call(u_pec)) * 0.94
	var bw_p := _compute_bw(0.5 - u_pec, bone_z)
	for s_i in range(2):
		var sgn := 1.0 if s_i == 0 else -1.0
		var p_base := pos_f.size()
		var piv := Vector3(sgn * x_wall, (v_pec - 0.5) * aspect, 0.5 - u_pec)
		for ipv in range(seg_pv + 1):
			var py := (float(ipv) / float(seg_pv)) * 2.0 - 1.0
			for ipu in range(seg_pu + 1):
				var px := float(ipu) / float(seg_pu)
				var dv := (0.022 + 0.048 * sin(px * PI * 0.78)) * sqrt(maxf(0.14, 1.0 - pow(px * 0.5, 2.0)))
				var u_fin := u_pec - px * 0.145 * (0.74 + 0.26 * cos(py * PI * 0.5)) + py * 0.010 * px
				var v_fin := v_pec - px * 0.020 + py * dv
				var camber := sin(px * PI) * 0.012 * aspect
				var x := sgn * (x_wall + px * 0.095 * aspect + camber)
				var y := (v_fin - 0.5) * aspect
				var z := 0.5 - u_fin
				var radial := Vector2((px - 0.38) / 0.68, py).length()
				pos_f.append(Vector3(x, y, z))
				nrm_f.append(Vector3(sgn * 0.94, py * 0.20, -0.26).normalized())
				uv_f.append(Vector2(clampf(u_fin, 0.0, 1.0), 1.0 - clampf(v_fin, 0.0, 1.0)))
				c0_f.append_array([bw_p.x, bw_p.y, bw_p.z, bw_p.w])
				c1_f.append_array([2.0, radial, sgn, px])
				c2_f.append_array([piv.x, piv.y, piv.z, 0.0])
		var p_st := seg_pu + 1
		for ipv in range(seg_pv):
			for ipu in range(seg_pu):
				var a := p_base + ipv * p_st + ipu
				var b := a + 1
				var c := a + p_st
				var d := c + 1
				idx_f.append_array([a, b, c, b, d, c])

	var fin_mesh := _make_custom_mesh(pos_f, nrm_f, uv_f, idx_f, c0_f, c1_f, c2_f)
	return {"body_mesh": body_mesh, "fin_mesh": fin_mesh}

static func _make_custom_mesh(
	pos: PackedVector3Array, nrm: PackedVector3Array, uv: PackedVector2Array, idx: PackedInt32Array,
	c0: PackedFloat32Array = PackedFloat32Array(),
	c1: PackedFloat32Array = PackedFloat32Array(),
	c2: PackedFloat32Array = PackedFloat32Array(),
	cols: PackedColorArray = PackedColorArray()
) -> ArrayMesh:
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = pos
	arrays[Mesh.ARRAY_NORMAL] = nrm
	arrays[Mesh.ARRAY_TEX_UV] = uv
	arrays[Mesh.ARRAY_INDEX] = idx
	if cols.size() > 0:
		arrays[Mesh.ARRAY_COLOR] = cols
	var flags := 0
	if c0.size() > 0:
		arrays[Mesh.ARRAY_CUSTOM0] = c0
		flags |= Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT
	if c1.size() > 0:
		arrays[Mesh.ARRAY_CUSTOM1] = c1
		flags |= Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM1_SHIFT
	if c2.size() > 0:
		arrays[Mesh.ARRAY_CUSTOM2] = c2
		flags |= Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM2_SHIFT
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {}, flags)
	return mesh

static func build_lofted_tube_data(rings: Array, radial_segs: int = 12, cap_start: bool = true, cap_end: bool = true) -> Dictionary:
	# rings: Array of {"cx", "cy", "cz", "rx", "ry"}
	var n_rings := rings.size()
	var pos := PackedVector3Array()
	var uv := PackedVector2Array()
	var idx := PackedInt32Array()
	for ir in range(n_rings):
		var rg: Dictionary = rings[ir]
		var u := float(ir) / float(maxi(1, n_rings - 1))
		for ia in range(radial_segs + 1):
			var th := (float(ia) / float(radial_segs)) * TAU
			pos.append(Vector3(float(rg["cx"]) + cos(th) * float(rg["rx"]), float(rg["cy"]) + sin(th) * float(rg["ry"]), float(rg["cz"])))
			uv.append(Vector2(u, float(ia) / float(radial_segs)))
	var z_dec := float(rings[n_rings - 1]["cz"]) < float(rings[0]["cz"])
	var stride := radial_segs + 1
	for ir in range(n_rings - 1):
		for ia in range(radial_segs):
			var a := ir * stride + ia
			var b := a + 1
			var c := a + stride
			var d := c + 1
			if z_dec:
				idx.append_array([a, b, c, b, d, c])
			else:
				idx.append_array([a, c, b, b, c, d])
	if cap_start:
		var ci := pos.size()
		var r0: Dictionary = rings[0]
		pos.append(Vector3(float(r0["cx"]), float(r0["cy"]), float(r0["cz"])))
		uv.append(Vector2(0.0, 0.5))
		for ia in range(radial_segs):
			if z_dec:
				idx.append_array([ci, ia + 1, ia])
			else:
				idx.append_array([ci, ia, ia + 1])
	if cap_end:
		var ci := pos.size()
		var rn: Dictionary = rings[n_rings - 1]
		var base := (n_rings - 1) * stride
		pos.append(Vector3(float(rn["cx"]), float(rn["cy"]), float(rn["cz"])))
		uv.append(Vector2(1.0, 0.5))
		for ia in range(radial_segs):
			if z_dec:
				idx.append_array([ci, base + ia, base + ia + 1])
			else:
				idx.append_array([ci, base + ia + 1, base + ia])
	var nrm := compute_smooth_normals(pos, idx)
	return {"pos": pos, "nrm": nrm, "uv": uv, "idx": idx}

static func compute_smooth_normals(pos: PackedVector3Array, idx: PackedInt32Array) -> PackedVector3Array:
	var nrm := PackedVector3Array()
	nrm.resize(pos.size())
	nrm.fill(Vector3.ZERO)
	for i in range(0, idx.size(), 3):
		var i0 := idx[i]
		var i1 := idx[i + 1]
		var i2 := idx[i + 2]
		# Godot CW front-face outward normal = (v2 - v0) x (v1 - v0)
		var fn := (pos[i2] - pos[i0]).cross(pos[i1] - pos[i0])
		nrm[i0] += fn
		nrm[i1] += fn
		nrm[i2] += fn
	for i in range(nrm.size()):
		nrm[i] = nrm[i].normalized() if nrm[i].length_squared() > 1e-10 else Vector3.UP
	return nrm

static func make_colored_mesh_from_primitive(prim: PrimitiveMesh, xform: Transform3D = Transform3D.IDENTITY, color_fn: Callable = Callable(), uv_fn: Callable = Callable()) -> ArrayMesh:
	var arr := prim.get_mesh_arrays()
	var pos: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var nrm: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
	var uv: PackedVector2Array = arr[Mesh.ARRAY_TEX_UV]
	var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
	var basis_n := xform.basis.inverse().transposed()
	var cols := PackedColorArray()
	cols.resize(pos.size())
	for i in range(pos.size()):
		var p := xform * pos[i]
		var n := (basis_n * nrm[i]).normalized()
		pos[i] = p
		nrm[i] = n
		if uv_fn.is_valid():
			uv[i] = uv_fn.call(p, uv[i])
		cols[i] = color_fn.call(p, uv[i]) if color_fn.is_valid() else Color.WHITE
	return _make_custom_mesh(pos, nrm, uv, idx, PackedFloat32Array(), PackedFloat32Array(), PackedFloat32Array(), cols)

static func merge_colored_meshes(meshes: Array[ArrayMesh]) -> ArrayMesh:
	var pos := PackedVector3Array()
	var nrm := PackedVector3Array()
	var uv := PackedVector2Array()
	var cols := PackedColorArray()
	var idx := PackedInt32Array()
	for m in meshes:
		var a := m.surface_get_arrays(0)
		var base := pos.size()
		var mp: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
		var mn: PackedVector3Array = a[Mesh.ARRAY_NORMAL]
		var mu: PackedVector2Array = a[Mesh.ARRAY_TEX_UV]
		var mc: PackedColorArray = a[Mesh.ARRAY_COLOR] if a[Mesh.ARRAY_COLOR] != null else PackedColorArray()
		var mi: PackedInt32Array = a[Mesh.ARRAY_INDEX]
		pos.append_array(mp)
		nrm.append_array(mn)
		uv.append_array(mu)
		if mc.size() == mp.size():
			cols.append_array(mc)
		else:
			for _k in range(mp.size()):
				cols.append(Color.WHITE)
		for ii in mi:
			idx.append(base + ii)
	return _make_custom_mesh(pos, nrm, uv, idx, PackedFloat32Array(), PackedFloat32Array(), PackedFloat32Array(), cols)
