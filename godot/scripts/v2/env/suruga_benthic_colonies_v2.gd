class_name SurugaBenthicColoniesV2
extends Node3D

## Photorealistic Forward+ Lit PBR Suruga Bay Cold-Seep & Canyon Benthic Ecology:
##   - Calyptogena giant white clams (シロウリガイ) half-buried in cold-seep mud fissures
##   - Vestimentiferan tubeworms (ハオリムシ) slender ivory chitinous tubes + fine crimson gill crowns
##   - Deep-sea glass sponges (ガラス海綿) latticed silica vases on canyon rock ledges
##   - Deep-sea sea pens (ウミエラ) gently swaying along soft continental slope sediment

const COLONY_SHADER := preload("res://shaders/v2/benthic_colony_v2.gdshader")


func _ready() -> void:
	_build_clam_beds()
	_build_tubeworm_clusters()
	_build_glass_sponges()
	_build_sea_pens()


static func _basis_align_y(up_dir: Vector3, yaw: float) -> Basis:
	var y: Vector3 = up_dir.normalized()
	var ref := Vector3(cos(yaw), 0.0, sin(yaw))
	var x: Vector3 = y.cross(ref)
	if x.length_squared() < 0.0001:
		x = y.cross(Vector3.RIGHT)
	x = x.normalized()
	var z: Vector3 = x.cross(y).normalized()
	return Basis(x, y, z)


func _build_clam_beds() -> void:
	var clam_mesh: ArrayMesh = _create_clam_mesh()
	var clam_mat := StandardMaterial3D.new()
	clam_mat.vertex_color_use_as_albedo = true
	clam_mat.albedo_color = Color(0.86, 0.84, 0.78)
	clam_mat.roughness = 0.82 # Chalky calcified matte shell (never plastic/Tic-Tac glossy)
	clam_mat.metallic = 0.0
	clam_mat.clearcoat_enabled = false

	var rng := RandomNumberGenerator.new()
	rng.seed = 481516

	var vents: PackedVector3Array = SurugaHeightQuery.get_vent_positions()
	var transforms: Array[Transform3D] = []

	for vi in range(vents.size()):
		var vp: Vector3 = vents[vi]
		var count: int = 56 if vi == 0 else 32
		for _c in range(count):
			var ang: float = rng.randf_range(0.0, TAU)
			var rad: float = rng.randf_range(0.75, 3.2 if vi == 0 else 2.2)
			var cx: float = vp.x + cos(ang) * rad + rng.randf_range(-0.22, 0.22)
			var cz: float = vp.z + sin(ang) * rad + rng.randf_range(-0.22, 0.22)
			var cy: float = SurugaHeightQuery.get_height(cx, cz)
			var n: Vector3 = SurugaHeightQuery.get_normal(cx, cz)
			var sc: float = rng.randf_range(0.72, 1.32)
			var b: Basis = _basis_align_y(n, rng.randf_range(0.0, TAU))
			# Half-buried oblique resting angles (real Calyptogena nestle snugly in mud)
			b = b * Basis.from_euler(Vector3(rng.randf_range(-0.48, 0.48), 0.0, rng.randf_range(-0.32, 0.32)))
			b = b.scaled(Vector3(sc, sc * rng.randf_range(0.85, 1.12), sc))
			transforms.append(Transform3D(b, Vector3(cx, cy - 0.022 * sc, cz)))

	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = clam_mesh
	mm.instance_count = transforms.size()
	for i in range(transforms.size()):
		mm.set_instance_transform(i, transforms[i])

	var mmi := MultiMeshInstance3D.new()
	mmi.name = "ClamBeds"
	mmi.multimesh = mm
	mmi.material_override = clam_mat
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mmi)


func _build_tubeworm_clusters() -> void:
	var cluster_root := Node3D.new()
	cluster_root.name = "TubewormClusters"
	add_child(cluster_root)

	var tube_mesh: ArrayMesh = _create_tubeworm_tube_mesh()
	var plume_mesh: ArrayMesh = _create_tubeworm_plume_mesh()

	# Authentic chalky parchment-ivory chitinous tube (matte, not plastic green sticks!)
	var tube_mat := StandardMaterial3D.new()
	tube_mat.vertex_color_use_as_albedo = true
	tube_mat.albedo_color = Color(0.82, 0.78, 0.68)
	tube_mat.roughness = 0.78
	tube_mat.metallic = 0.0
	tube_mat.clearcoat_enabled = false

	# Deep organic burgundy-crimson hemoglobin gill crown
	var plume_mat := ShaderMaterial.new()
	plume_mat.shader = COLONY_SHADER
	plume_mat.set_shader_parameter("base_color", Vector3(0.24, 0.028, 0.032))
	plume_mat.set_shader_parameter("tip_color", Vector3(0.56, 0.085, 0.075))
	plume_mat.set_shader_parameter("roughness_val", 0.56)
	plume_mat.set_shader_parameter("clearcoat_val", 0.22)
	plume_mat.set_shader_parameter("sss_strength", 0.52)
	plume_mat.set_shader_parameter("backlight_tint", Vector3(0.28, 0.04, 0.035))
	plume_mat.set_shader_parameter("sway_amp", 0.024)
	plume_mat.set_shader_parameter("sway_freq", 1.25)
	plume_mat.set_shader_parameter("biolum_energy", 0.0)

	var rng := RandomNumberGenerator.new()
	rng.seed = 2342108

	var vents: PackedVector3Array = SurugaHeightQuery.get_vent_positions()
	var tube_xfs: Array[Transform3D] = []
	var plume_xfs: Array[Transform3D] = []

	for vi in range(vents.size()):
		var vp: Vector3 = vents[vi]
		var bouquets: int = 5 if vi == 0 else 3
		for bq in range(bouquets):
			var bang: float = float(bq) * TAU / float(bouquets) + float(vi) * 0.7
			var brad: float = rng.randf_range(0.58, 1.32)
			var bx: float = vp.x + cos(bang) * brad
			var bz: float = vp.z + sin(bang) * brad
			var worms_in_bq: int = rng.randi_range(9, 15)

			for _w in range(worms_in_bq):
				var ox: float = bx + rng.randf_range(-0.18, 0.18)
				var oz: float = bz + rng.randf_range(-0.18, 0.18)
				var oy: float = SurugaHeightQuery.get_height(ox, oz) - 0.05
				var h_sc: float = rng.randf_range(0.42, 1.05)
				var r_sc: float = rng.randf_range(0.75, 1.15)
				var lean_ang: float = rng.randf_range(0.0, TAU)
				var lean_tilt: float = rng.randf_range(0.12, 0.48)
				var basis := Basis.from_euler(Vector3(cos(lean_ang) * lean_tilt, rng.randf_range(0.0, TAU), sin(lean_ang) * lean_tilt))
				var tube_xf := Transform3D(basis.scaled(Vector3(r_sc, h_sc, r_sc)), Vector3(ox, oy, oz))
				tube_xfs.append(tube_xf)

				var tip_local := Vector3(0.042 * r_sc, 0.64 * h_sc, 0.018 * r_sc)
				var plume_pos: Vector3 = tube_xf.origin + basis * tip_local
				var plume_sc: float = rng.randf_range(0.72, 1.08) * clampf(h_sc, 0.62, 1.05)
				var plume_xf := Transform3D(basis.scaled(Vector3(plume_sc, plume_sc, plume_sc)), plume_pos)
				plume_xfs.append(plume_xf)

	var mm_tubes := MultiMesh.new()
	mm_tubes.transform_format = MultiMesh.TRANSFORM_3D
	mm_tubes.mesh = tube_mesh
	mm_tubes.instance_count = tube_xfs.size()
	for i in range(tube_xfs.size()):
		mm_tubes.set_instance_transform(i, tube_xfs[i])

	var mmi_tubes := MultiMeshInstance3D.new()
	mmi_tubes.name = "TubewormTubes"
	mmi_tubes.multimesh = mm_tubes
	mmi_tubes.material_override = tube_mat
	mmi_tubes.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	cluster_root.add_child(mmi_tubes)

	var mm_plumes := MultiMesh.new()
	mm_plumes.transform_format = MultiMesh.TRANSFORM_3D
	mm_plumes.mesh = plume_mesh
	mm_plumes.instance_count = plume_xfs.size()
	for i in range(plume_xfs.size()):
		mm_plumes.set_instance_transform(i, plume_xfs[i])

	var mmi_plumes := MultiMeshInstance3D.new()
	mmi_plumes.name = "TubewormPlumes"
	mmi_plumes.multimesh = mm_plumes
	mmi_plumes.material_override = plume_mat
	mmi_plumes.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	cluster_root.add_child(mmi_plumes)


func _build_glass_sponges() -> void:
	var sponge_mesh: ArrayMesh = _create_glass_sponge_mesh()
	var sponge_mat := ShaderMaterial.new()
	sponge_mat.shader = COLONY_SHADER
	sponge_mat.set_shader_parameter("base_color", Vector3(0.55, 0.62, 0.66))
	sponge_mat.set_shader_parameter("tip_color", Vector3(0.84, 0.88, 0.90))
	sponge_mat.set_shader_parameter("roughness_val", 0.34)
	sponge_mat.set_shader_parameter("clearcoat_val", 0.45)
	sponge_mat.set_shader_parameter("sss_strength", 0.72)
	sponge_mat.set_shader_parameter("backlight_tint", Vector3(0.35, 0.50, 0.58))
	sponge_mat.set_shader_parameter("sway_amp", 0.014)
	sponge_mat.set_shader_parameter("sway_freq", 0.65)
	sponge_mat.set_shader_parameter("lattice_grid", 1.0)
	sponge_mat.set_shader_parameter("biolum_energy", 0.0)

	var rng := RandomNumberGenerator.new()
	rng.seed = 771122

	var spots: Array[Vector2] = [
		Vector2(-8.8, -3.5), Vector2(-7.4, -1.2), Vector2(-5.5, 4.1), Vector2(-3.2, -5.2),
		Vector2(-1.4, 2.8), Vector2(0.8, -3.8), Vector2(2.6, 1.6), Vector2(4.2, -2.5),
		Vector2(4.8, 3.6), Vector2(-6.1, -6.4), Vector2(-9.5, 2.2), Vector2(3.1, -6.8),
		Vector2(5.4, -0.4), Vector2(-2.2, 5.8), Vector2(1.9, -0.9), Vector2(-4.8, 0.4),
		Vector2(10.6, -4.8), Vector2(17.2, 2.8), Vector2(9.8, 5.2), Vector2(-11.2, -0.8),
	]

	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = sponge_mesh
	mm.instance_count = spots.size()

	for i in range(spots.size()):
		var pt: Vector2 = spots[i]
		var y: float = SurugaHeightQuery.get_height(pt.x, pt.y) - 0.04
		var n: Vector3 = SurugaHeightQuery.get_normal(pt.x, pt.y)
		var up: Vector3 = n.lerp(Vector3.UP, 0.55).normalized()
		var b: Basis = _basis_align_y(up, rng.randf_range(0.0, TAU))
		var sc: float = rng.randf_range(0.68, 1.32)
		mm.set_instance_transform(i, Transform3D(b.scaled(Vector3(sc, sc * rng.randf_range(0.88, 1.25), sc)), Vector3(pt.x, y, pt.y)))

	var mmi := MultiMeshInstance3D.new()
	mmi.name = "GlassSponges"
	mmi.multimesh = mm
	mmi.material_override = sponge_mat
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	add_child(mmi)


func _build_sea_pens() -> void:
	var pen_mesh: ArrayMesh = _create_sea_pen_mesh()
	var pen_mat := ShaderMaterial.new()
	pen_mat.shader = COLONY_SHADER
	pen_mat.set_shader_parameter("base_color", Vector3(0.46, 0.22, 0.16))
	pen_mat.set_shader_parameter("tip_color", Vector3(0.74, 0.42, 0.32))
	pen_mat.set_shader_parameter("roughness_val", 0.52)
	pen_mat.set_shader_parameter("clearcoat_val", 0.25)
	pen_mat.set_shader_parameter("sss_strength", 0.58)
	pen_mat.set_shader_parameter("backlight_tint", Vector3(0.32, 0.16, 0.12))
	pen_mat.set_shader_parameter("sway_amp", 0.060)
	pen_mat.set_shader_parameter("sway_freq", 0.90)
	pen_mat.set_shader_parameter("biolum_color", Vector3(0.18, 0.72, 0.96))
	pen_mat.set_shader_parameter("biolum_energy", 0.20)

	var rng := RandomNumberGenerator.new()
	rng.seed = 909192
	var xfs: Array[Transform3D] = []

	for _i in range(40):
		var px: float = rng.randf_range(-13.5, 16.5)
		var pz: float = rng.randf_range(-10.5, 10.5)
		if SurugaHeightQuery.get_slope_angle(px, pz) > 0.36:
			continue
		if SurugaHeightQuery.get_seep_intensity(px, pz) > 0.55:
			continue
		var py: float = SurugaHeightQuery.get_height(px, pz) - 0.03
		var sc: float = rng.randf_range(0.55, 1.22)
		var b := Basis.from_euler(Vector3(rng.randf_range(-0.14, 0.14), rng.randf_range(0.0, TAU), rng.randf_range(-0.14, 0.14)))
		xfs.append(Transform3D(b.scaled(Vector3(sc, sc * rng.randf_range(0.85, 1.25), sc)), Vector3(px, py, pz)))

	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = pen_mesh
	mm.instance_count = xfs.size()
	for i in range(xfs.size()):
		mm.set_instance_transform(i, xfs[i])

	var mmi := MultiMeshInstance3D.new()
	mmi.name = "DeepSeaPens"
	mmi.multimesh = mm
	mmi.material_override = pen_mat
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mmi)


# Sculpted plump Calyptogena giant white clam with muddy-brown base & stained chalky-ivory valves
func _create_clam_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	var seg_u: int = 12
	var seg_v: int = 8

	for side in [-1.0, 1.0]:
		var grid: Array[Array] = []
		var cols: Array[Array] = []
		for iv in range(seg_v + 1):
			var v: float = float(iv) / float(seg_v) # 0 = buried umbo/hinge, 1 = shell lip
			var row: Array[Vector3] = []
			var crow: Array[Color] = []
			for iu in range(seg_u + 1):
				var u: float = float(iu) / float(seg_u)
				var su: float = (u - 0.5) * 2.0 # -1..1
				var len_x: float = su * 0.135
				var arch: float = sqrt(maxf(0.0, 1.0 - su * su * 0.88))
				var height_y: float = v * 0.082 * (0.35 + 0.65 * arch)
				# Plump convex shell profile closing softly toward hinge and slightly agape at lip
				var dome: float = sin(v * PI * 0.92) * 0.056 * arch
				var bulge_z: float = side * (0.004 + dome + v * 0.005)
				bulge_z += side * 0.0028 * sin(v * 26.0) * arch
				row.append(Vector3(len_x, height_y, bulge_z))

				# Natural benthic staining: muddy olive-brown near base -> chalky ivory -> dark periostracum lip
				var col: Color
				if v < 0.35:
					col = Color(0.32, 0.30, 0.25).lerp(Color(0.76, 0.74, 0.67), v / 0.35)
				elif v < 0.86:
					col = Color(0.76, 0.74, 0.67).lerp(Color(0.68, 0.65, 0.58), (v - 0.35) / 0.51)
				else:
					col = Color(0.68, 0.65, 0.58).lerp(Color(0.24, 0.21, 0.17), (v - 0.86) / 0.14)
				crow.append(col)
			grid.append(row)
			cols.append(crow)

		for iv in range(seg_v):
			for iu in range(seg_u):
				var v00: Vector3 = grid[iv][iu]
				var v10: Vector3 = grid[iv][iu + 1]
				var v01: Vector3 = grid[iv + 1][iu]
				var v11: Vector3 = grid[iv + 1][iu + 1]
				var c00: Color = cols[iv][iu]
				var c10: Color = cols[iv][iu + 1]
				var c01: Color = cols[iv + 1][iu]
				var c11: Color = cols[iv + 1][iu + 1]
				if side > 0.0:
					st.set_color(c00); st.add_vertex(v00)
					st.set_color(c01); st.add_vertex(v01)
					st.set_color(c10); st.add_vertex(v10)
					st.set_color(c10); st.add_vertex(v10)
					st.set_color(c01); st.add_vertex(v01)
					st.set_color(c11); st.add_vertex(v11)
				else:
					st.set_color(c00); st.add_vertex(v00)
					st.set_color(c10); st.add_vertex(v10)
					st.set_color(c01); st.add_vertex(v01)
					st.set_color(c10); st.add_vertex(v10)
					st.set_color(c11); st.add_vertex(v11)
					st.set_color(c01); st.add_vertex(v01)

	st.generate_normals()
	return st.commit()


# Slender organically sinuous parchment-ivory chitinous tubeworm casing (OUTWARD CW winding)
func _create_tubeworm_tube_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var seg_u: int = 10
	var seg_v: int = 14
	var rings: Array[Array] = []
	var ring_cols: Array[Color] = []

	for iv in range(seg_v + 1):
		var t: float = float(iv) / float(seg_v)
		var cx: float = sin(t * 2.6) * 0.042 * t
		var cz: float = cos(t * 2.1) * 0.026 * t
		var collar: float = 1.0 + 0.12 * sin(t * 34.0)
		var rad: float = lerpf(0.007, 0.014, pow(t, 0.65)) * collar
		var ring: Array[Vector3] = []
		for iu in range(seg_u + 1):
			var ang: float = (float(iu) / float(seg_u)) * TAU
			ring.append(Vector3(cx + cos(ang) * rad, t * 0.64, cz + sin(ang) * rad))
		rings.append(ring)
		ring_cols.append(Color(0.32, 0.29, 0.24).lerp(Color(0.76, 0.72, 0.63), smoothstep(0.05, 0.85, t)))

	for iv in range(seg_v):
		for iu in range(seg_u):
			var v00: Vector3 = rings[iv][iu]
			var v10: Vector3 = rings[iv][iu + 1]
			var v01: Vector3 = rings[iv + 1][iu]
			var v11: Vector3 = rings[iv + 1][iu + 1]
			var c0: Color = ring_cols[iv]
			var c1: Color = ring_cols[iv + 1]
			st.set_color(c0); st.set_uv(Vector2(float(iu) / seg_u, float(iv) / seg_v)); st.add_vertex(v00)
			st.set_color(c0); st.set_uv(Vector2(float(iu + 1) / seg_u, float(iv) / seg_v)); st.add_vertex(v10)
			st.set_color(c1); st.set_uv(Vector2(float(iu) / seg_u, float(iv + 1) / seg_v)); st.add_vertex(v01)

			st.set_color(c0); st.set_uv(Vector2(float(iu + 1) / seg_u, float(iv) / seg_v)); st.add_vertex(v10)
			st.set_color(c1); st.set_uv(Vector2(float(iu + 1) / seg_u, float(iv + 1) / seg_v)); st.add_vertex(v11)
			st.set_color(c1); st.set_uv(Vector2(float(iu) / seg_u, float(iv + 1) / seg_v)); st.add_vertex(v01)

	st.generate_normals()
	return st.commit()


# Delicate multi-tiered feathery crimson branchial gill crown (slender fine filaments)
func _create_tubeworm_plume_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var tiers: Array[Array] = [
		[14, 0.026, 0.088, 0.0045], # Outer delicate ring
		[10, 0.015, 0.068, 0.0040], # Inner denser tuft
	]
	for tier in tiers:
		var fronds: int = int(tier[0])
		var max_r: float = float(tier[1])
		var max_h: float = float(tier[2])
		var base_w: float = float(tier[3])
		for f in range(fronds):
			var ang: float = (float(f) / float(fronds)) * TAU + max_r * 11.0
			var dir := Vector3(cos(ang), 0.0, sin(ang))
			var side := Vector3(-sin(ang), 0.0, cos(ang))
			var segs: int = 4
			for s in range(segs):
				var t0: float = float(s) / float(segs)
				var t1: float = float(s + 1) / float(segs)
				var r0: float = 0.006 + pow(t0, 0.72) * max_r
				var r1: float = 0.006 + pow(t1, 0.72) * max_r
				var w0: float = base_w * (1.0 - t0 * 0.82)
				var w1: float = base_w * (1.0 - t1 * 0.82)
				var p0: Vector3 = dir * r0 + Vector3(0.0, t0 * max_h, 0.0)
				var p1: Vector3 = dir * r1 + Vector3(0.0, t1 * max_h, 0.0)

				st.set_uv(Vector2(0.0, t0)); st.add_vertex(p0 - side * w0)
				st.set_uv(Vector2(1.0, t0)); st.add_vertex(p0 + side * w0)
				st.set_uv(Vector2(0.0, t1)); st.add_vertex(p1 - side * w1)

				st.set_uv(Vector2(1.0, t0)); st.add_vertex(p0 + side * w0)
				st.set_uv(Vector2(1.0, t1)); st.add_vertex(p1 + side * w1)
				st.set_uv(Vector2(0.0, t1)); st.add_vertex(p1 - side * w1)

	st.generate_normals()
	return st.commit()


# Sculpted Euplectella-inspired curved glass-sponge silica vase (OUTWARD CW winding)
func _create_glass_sponge_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var seg_u: int = 18
	var seg_v: int = 14
	var rings: Array[Array] = []

	for iv in range(seg_v + 1):
		var t: float = float(iv) / float(seg_v)
		var bend_x: float = sin(t * PI * 0.72) * 0.12
		var rad: float = (0.045 + sin(t * PI * 0.82) * 0.13 + pow(t, 3.0) * 0.055)
		rad *= 1.0 + 0.06 * sin(t * 24.0)
		var ring: Array[Vector3] = []
		for iu in range(seg_u + 1):
			var ang: float = (float(iu) / float(seg_u)) * TAU
			ring.append(Vector3(bend_x + cos(ang) * rad, t * 0.68, sin(ang) * rad))
		rings.append(ring)

	for iv in range(seg_v):
		for iu in range(seg_u):
			var v00: Vector3 = rings[iv][iu]
			var v10: Vector3 = rings[iv][iu + 1]
			var v01: Vector3 = rings[iv + 1][iu]
			var v11: Vector3 = rings[iv + 1][iu + 1]
			st.set_uv(Vector2(float(iu) / seg_u, float(iv) / seg_v)); st.add_vertex(v00)
			st.set_uv(Vector2(float(iu + 1) / seg_u, float(iv) / seg_v)); st.add_vertex(v10)
			st.set_uv(Vector2(float(iu) / seg_u, float(iv + 1) / seg_v)); st.add_vertex(v01)

			st.set_uv(Vector2(float(iu + 1) / seg_u, float(iv) / seg_v)); st.add_vertex(v10)
			st.set_uv(Vector2(float(iu + 1) / seg_u, float(iv + 1) / seg_v)); st.add_vertex(v11)
			st.set_uv(Vector2(float(iu) / seg_u, float(iv + 1) / seg_v)); st.add_vertex(v01)

	st.generate_normals()
	return st.commit()


# Pinnate deep-sea sea pen (central rachis stem + bilateral curved polyp fronds)
func _create_sea_pen_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var pairs: int = 12

	var stem_segs: int = 10
	for s in range(stem_segs):
		var t0: float = float(s) / float(stem_segs)
		var t1: float = float(s + 1) / float(stem_segs)
		var w0: float = lerpf(0.012, 0.004, t0)
		var w1: float = lerpf(0.012, 0.004, t1)
		var y0: float = t0 * 0.72
		var y1: float = t1 * 0.72
		st.set_uv(Vector2(0.5, t0)); st.add_vertex(Vector3(-w0, y0, 0.0))
		st.set_uv(Vector2(0.5, t0)); st.add_vertex(Vector3(w0, y0, 0.0))
		st.set_uv(Vector2(0.5, t1)); st.add_vertex(Vector3(-w1, y1, 0.0))

		st.set_uv(Vector2(0.5, t0)); st.add_vertex(Vector3(w0, y0, 0.0))
		st.set_uv(Vector2(0.5, t1)); st.add_vertex(Vector3(w1, y1, 0.0))
		st.set_uv(Vector2(0.5, t1)); st.add_vertex(Vector3(-w1, y1, 0.0))

	for p in range(pairs):
		var t: float = lerpf(0.24, 0.96, float(p) / float(pairs - 1))
		var env: float = sin(((t - 0.24) / 0.72) * PI)
		var leaf_len: float = 0.036 + env * 0.125
		var y_base: float = t * 0.72
		for side in [-1.0, 1.0]:
			var p0 := Vector3(side * 0.005, y_base, 0.0)
			var p1 := Vector3(side * (leaf_len * 0.55), y_base + 0.028, 0.016)
			var p2 := Vector3(side * leaf_len, y_base + 0.048, 0.032)
			var h_w: float = 0.019 * (0.4 + 0.6 * env)

			st.set_uv(Vector2(0.1, t)); st.add_vertex(p0 - Vector3(0.0, h_w * 0.5, 0.0))
			st.set_uv(Vector2(0.6, t)); st.add_vertex(p1 - Vector3(0.0, h_w, 0.0))
			st.set_uv(Vector2(0.1, t)); st.add_vertex(p0 + Vector3(0.0, h_w * 0.5, 0.0))

			st.set_uv(Vector2(0.6, t)); st.add_vertex(p1 - Vector3(0.0, h_w, 0.0))
			st.set_uv(Vector2(0.6, t)); st.add_vertex(p1 + Vector3(0.0, h_w, 0.0))
			st.set_uv(Vector2(0.1, t)); st.add_vertex(p0 + Vector3(0.0, h_w * 0.5, 0.0))

			st.set_uv(Vector2(0.6, t)); st.add_vertex(p1 - Vector3(0.0, h_w, 0.0))
			st.set_uv(Vector2(1.0, t)); st.add_vertex(p2)
			st.set_uv(Vector2(0.6, t)); st.add_vertex(p1 + Vector3(0.0, h_w, 0.0))

	st.generate_normals()
	return st.commit()
