class_name SurugaTerrainV2
extends Node3D

## High-detail Sculpted Suruga Trough 3D Canyon/Terrace Terrain, Stratified Mudstone
## Overhangs, Boulders, and Cold-Seep Carbonate Vent Chimneys (Forward+ Lit PBR).

const SEABED_SHADER := preload("res://shaders/v2/seabed_pbr_v2.gdshader")
const ROCK_SHADER := preload("res://shaders/v2/rock_mudstone_v2.gdshader")

const GRID_RES: int = 128
const HALF_EXTENT: float = 58.0
const COLLISION_RES: int = 84
const COLLISION_HALF: float = 30.0

var seabed_mesh_instance: MeshInstance3D
var seabed_body: StaticBody3D
var rock_formations: Node3D
var seep_fissures: Node3D


func _ready() -> void:
	_build_seabed()
	_build_rock_formations()
	_build_seep_chimneys()


# Non-linear coordinate mapping concentrates high vertex resolution in the central hero
# canyon [-22..+24] while extending smoothly to ±58m so no horizon cut-off ever appears.
static func _remap_coord(u: float) -> float:
	var s: float = u * 2.0 - 1.0 # [-1 .. 1]
	var abs_s: float = absf(s)
	var mapped: float = signf(s) * (0.44 * abs_s + 0.56 * pow(abs_s, 2.15))
	return mapped * HALF_EXTENT


func _build_seabed() -> void:
	seabed_mesh_instance = MeshInstance3D.new()
	seabed_mesh_instance.name = "SeabedMesh"
	add_child(seabed_mesh_instance)

	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var uvs := PackedVector2Array()
	var colors := PackedColorArray()
	var indices := PackedInt32Array()

	var n_side: int = GRID_RES + 1
	verts.resize(n_side * n_side)
	normals.resize(n_side * n_side)
	uvs.resize(n_side * n_side)
	colors.resize(n_side * n_side)

	for iz in range(n_side):
		var vz: float = float(iz) / float(GRID_RES)
		var z: float = _remap_coord(vz)
		for ix in range(n_side):
			var ux: float = float(ix) / float(GRID_RES)
			var x: float = _remap_coord(ux)
			var idx: int = iz * n_side + ix

			var y: float = SurugaHeightQuery.get_height(x, z)
			var n: Vector3 = SurugaHeightQuery.get_normal(x, z)
			var slope: float = acos(clampf(n.y, -1.0, 1.0))
			var seep: float = SurugaHeightQuery.get_seep_intensity(x, z)

			# Vertex masks: R=rock exposure, G=bacterial mat, B=shell hash, A=macro AO
			var rock_m: float = clampf((slope - 0.22) * 2.3, 0.0, 1.0)
			if x > 5.0 and x < 10.2:
				rock_m = clampf(rock_m + 0.35, 0.0, 1.0)
			var mat_m: float = clampf(seep * 1.15, 0.0, 1.0)
			var shell_ring: float = clampf(smoothstep(0.08, 0.42, seep) * (1.0 - smoothstep(0.65, 0.95, seep)) * 1.25, 0.0, 1.0)

			var avg_h: float = 0.25 * (
				SurugaHeightQuery.get_height(x - 1.2, z)
				+ SurugaHeightQuery.get_height(x + 1.2, z)
				+ SurugaHeightQuery.get_height(x, z - 1.2)
				+ SurugaHeightQuery.get_height(x, z + 1.2)
			)
			var ao: float = clampf(0.86 + (y - avg_h) * 0.42, 0.42, 1.0)

			verts[idx] = Vector3(x, y, z)
			normals[idx] = n
			uvs[idx] = Vector2(x * 0.1, z * 0.1)
			colors[idx] = Color(rock_m, mat_m, shell_ring, ao)

	indices.resize(GRID_RES * GRID_RES * 6)
	var p: int = 0
	for iz in range(GRID_RES):
		for ix in range(GRID_RES):
			var i00: int = iz * n_side + ix
			var i10: int = i00 + 1
			var i01: int = i00 + n_side
			var i11: int = i01 + 1
			indices[p] = i00
			indices[p + 1] = i10
			indices[p + 2] = i01
			indices[p + 3] = i10
			indices[p + 4] = i11
			indices[p + 5] = i01
			p += 6

	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_INDEX] = indices

	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	seabed_mesh_instance.mesh = mesh

	var mat := ShaderMaterial.new()
	mat.shader = SEABED_SHADER
	seabed_mesh_instance.material_override = mat
	seabed_mesh_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON

	# Build matching StaticBody3D + ConcavePolygonShape3D for hero canyon physics raycasts
	seabed_body = StaticBody3D.new()
	seabed_body.name = "SeabedCollider"
	seabed_body.collision_layer = 1
	seabed_body.collision_mask = 0
	seabed_mesh_instance.add_child(seabed_body)

	var col_faces := PackedVector3Array()
	col_faces.resize(COLLISION_RES * COLLISION_RES * 6)
	var fp: int = 0
	var step: float = (COLLISION_HALF * 2.0) / float(COLLISION_RES)
	for iz in range(COLLISION_RES):
		var z0: float = -COLLISION_HALF + float(iz) * step
		var z1: float = z0 + step
		for ix in range(COLLISION_RES):
			var x0: float = -COLLISION_HALF + float(ix) * step
			var x1: float = x0 + step
			var v00 := Vector3(x0, SurugaHeightQuery.get_height(x0, z0), z0)
			var v10 := Vector3(x1, SurugaHeightQuery.get_height(x1, z0), z0)
			var v01 := Vector3(x0, SurugaHeightQuery.get_height(x0, z1), z1)
			var v11 := Vector3(x1, SurugaHeightQuery.get_height(x1, z1), z1)
			col_faces[fp] = v00
			col_faces[fp + 1] = v10
			col_faces[fp + 2] = v01
			col_faces[fp + 3] = v10
			col_faces[fp + 4] = v11
			col_faces[fp + 5] = v01
			fp += 6

	var shape := ConcavePolygonShape3D.new()
	shape.set_faces(col_faces)
	var col_node := CollisionShape3D.new()
	col_node.shape = shape
	seabed_body.add_child(col_node)


func _build_rock_formations() -> void:
	rock_formations = Node3D.new()
	rock_formations.name = "RockFormations"
	add_child(rock_formations)

	var rock_mat := ShaderMaterial.new()
	rock_mat.shader = ROCK_SHADER
	rock_mat.set_shader_parameter("mineral_amount", 0.12)

	var rng := RandomNumberGenerator.new()
	rng.seed = 20260401

	# Curated dramatic Suruga Trough mudstone outcrops & canyon overhangs:
	# [x, z, scale_xyz, yaw, tilt_x, tilt_z, seed_offset]
	var hero_outcrops: Array[Array] = [
		[-12.5, -5.8, Vector3(4.0, 2.7, 3.4), 0.45, 0.08, -0.18, 11],
		[-10.2, 4.6, Vector3(3.6, 2.2, 3.0), -0.62, -0.05, -0.12, 23],
		[-7.0, -7.6, Vector3(3.2, 2.4, 2.8), 1.15, 0.12, -0.15, 37],
		[5.2, -5.5, Vector3(3.0, 3.2, 3.5), 0.25, 0.06, -0.24, 41],
		[6.4, 4.8, Vector3(3.2, 3.4, 3.2), -0.48, -0.08, -0.22, 53],
		[4.6, -11.2, Vector3(4.2, 3.8, 3.8), 0.88, 0.04, -0.20, 67],
		[6.8, 10.5, Vector3(3.8, 3.6, 4.0), -1.05, -0.06, -0.18, 79],
		[-3.8, -3.4, Vector3(1.45, 0.85, 1.25), 0.72, 0.05, -0.08, 83],
		[1.4, 3.2, Vector3(1.3, 0.78, 1.1), -0.84, -0.04, -0.10, 97],
		[-1.8, 6.2, Vector3(1.65, 0.98, 1.4), 1.42, 0.06, -0.06, 101],
		[10.2, -5.6, Vector3(2.2, 1.35, 1.9), 0.36, 0.08, 0.12, 109],
		[18.8, -1.2, Vector3(2.9, 1.9, 2.6), -0.52, -0.04, 0.15, 113],
		[17.6, 5.4, Vector3(2.6, 1.7, 2.3), 1.24, 0.06, 0.10, 127],
		[9.5, 6.4, Vector3(2.0, 1.3, 1.9), -1.12, -0.08, -0.14, 131],
	]

	for i in range(hero_outcrops.size()):
		var spec: Array = hero_outcrops[i]
		var rx: float = float(spec[0])
		var rz: float = float(spec[1])
		var scl: Vector3 = spec[2]
		var ry: float = SurugaHeightQuery.get_height(rx, rz) - scl.y * 0.32
		var rock_mesh: ArrayMesh = _create_stratified_rock_mesh(int(spec[6]), 20, 14)

		var mi := MeshInstance3D.new()
		mi.name = "MudstoneOutcrop_%02d" % i
		mi.mesh = rock_mesh
		mi.material_override = rock_mat
		mi.position = Vector3(rx, ry, rz)
		mi.rotation = Vector3(float(spec[4]), float(spec[3]), float(spec[5]))
		mi.scale = scl
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		rock_formations.add_child(mi)

		var body := StaticBody3D.new()
		body.collision_layer = 1
		body.collision_mask = 0
		mi.add_child(body)
		var cshape := CollisionShape3D.new()
		cshape.shape = rock_mesh.create_convex_shape(true, true)
		body.add_child(cshape)

	# Scattered smaller benthic cobbles & mudstone talus via MultiMeshInstance3D (SSAO grounded, shadow off for FPS)
	var talus_mesh: ArrayMesh = _create_stratified_rock_mesh(991, 12, 8)
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = talus_mesh
	var talus_count: int = 84
	mm.instance_count = talus_count

	for i in range(talus_count):
		var tx: float = rng.randf_range(-17.0, 21.0)
		var tz: float = rng.randf_range(-14.0, 14.0)
		if SurugaHeightQuery.get_seep_intensity(tx, tz) > 0.72:
			tx -= 3.2
		var ty: float = SurugaHeightQuery.get_height(tx, tz)
		var n: Vector3 = SurugaHeightQuery.get_normal(tx, tz)
		var sc := Vector3(
			rng.randf_range(0.18, 0.65),
			rng.randf_range(0.10, 0.38),
			rng.randf_range(0.16, 0.58)
		)
		var basis := Basis.from_euler(Vector3(
			rng.randf_range(-0.35, 0.35),
			rng.randf_range(0.0, TAU),
			rng.randf_range(-0.35, 0.35)
		)).scaled(sc)
		var xf := Transform3D(basis, Vector3(tx, ty - sc.y * 0.28, tz) + n * 0.03)
		mm.set_instance_transform(i, xf)

	var talus_mmi := MultiMeshInstance3D.new()
	talus_mmi.name = "BenthicTalusCobbles"
	talus_mmi.multimesh = mm
	talus_mmi.material_override = rock_mat
	talus_mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	rock_formations.add_child(talus_mmi)


func _build_seep_chimneys() -> void:
	seep_fissures = Node3D.new()
	seep_fissures.name = "SeepFissures"
	add_child(seep_fissures)

	var chimney_mat := ShaderMaterial.new()
	chimney_mat.shader = ROCK_SHADER
	chimney_mat.set_shader_parameter("rock_dark", Vector3(0.11, 0.115, 0.105))
	chimney_mat.set_shader_parameter("rock_light", Vector3(0.24, 0.23, 0.20))
	chimney_mat.set_shader_parameter("mineral_crust", Vector3(0.46, 0.42, 0.33))
	chimney_mat.set_shader_parameter("mineral_amount", 0.85)
	chimney_mat.set_shader_parameter("caustic_strength", 0.04)

	var vents: PackedVector3Array = SurugaHeightQuery.get_vent_positions()
	for i in range(vents.size()):
		var vp: Vector3 = vents[i]
		var cluster := Node3D.new()
		cluster.name = "ColdSeepVent_%02d" % i
		cluster.position = vp
		seep_fissures.add_child(cluster)

		# Authentic low-profile porous carbonate cold-seep mound / crust (Suruga Bay has carbonate pavements & low chimneys)
		var h_main: float = 0.62 if i == 0 else (0.42 + float(i % 2) * 0.12)
		var r_main: float = 0.52 if i == 0 else 0.36
		var main_mesh: ArrayMesh = _create_carbonate_chimney_mesh(r_main, h_main, 200 + i * 17)
		var mi := MeshInstance3D.new()
		mi.mesh = main_mesh
		mi.material_override = chimney_mat
		mi.position = Vector3(0.0, -0.14, 0.0)
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		cluster.add_child(mi)

		for s in range(3):
			var ang: float = float(s) * TAU / 3.0 + float(i) * 0.9
			var dist: float = r_main * 1.1 + 0.15
			var sub_mesh: ArrayMesh = _create_carbonate_chimney_mesh(r_main * 0.48, h_main * 0.52, 310 + i * 29 + s * 7)
			var sub := MeshInstance3D.new()
			sub.mesh = sub_mesh
			sub.material_override = chimney_mat
			sub.position = Vector3(cos(ang) * dist, -0.12, sin(ang) * dist)
			sub.rotation.y = ang * 1.7
			sub.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			cluster.add_child(sub)


# Generates a stratified, angular deep-sea mudstone rock mesh with guaranteed OUTWARD CW normals.
func _create_stratified_rock_mesh(seed_val: int, seg_u: int, seg_v: int) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	var p1: float = float(seed_val) * 1.17
	var p2: float = float(seed_val) * 2.31
	var verts_grid: Array[Array] = []

	for iv in range(seg_v + 1):
		var v: float = float(iv) / float(seg_v)
		var phi: float = clampf(v * PI, 0.002, PI - 0.002)
		var row: Array[Vector3] = []
		for iu in range(seg_u + 1):
			var u: float = float(iu) / float(seg_u)
			var theta: float = u * TAU
			var dir := Vector3(sin(phi) * cos(theta), cos(phi), sin(phi) * sin(theta))

			var y_step: float = dir.y + 0.06 * sin(dir.y * 12.0 + p1)
			var crag: float = (
				1.0
				+ 0.18 * sin(dir.x * 3.1 + p1) * cos(dir.z * 2.7 + p2)
				+ 0.12 * sin(dir.y * 7.0 + dir.x * 2.2 - p2)
				+ 0.06 * cos((dir.x + dir.z) * 5.8 + p1)
			)
			var pt := Vector3(dir.x * crag, y_step * (0.76 if dir.y < 0.0 else 1.0) * crag, dir.z * crag)
			row.append(pt)
		verts_grid.append(row)

	# Outward CW winding: (v00, v01, v10) and (v10, v01, v11)
	for iv in range(seg_v):
		for iu in range(seg_u):
			var v00: Vector3 = verts_grid[iv][iu]
			var v10: Vector3 = verts_grid[iv][iu + 1]
			var v01: Vector3 = verts_grid[iv + 1][iu]
			var v11: Vector3 = verts_grid[iv + 1][iu + 1]

			var uv00 := Vector2(float(iu) / float(seg_u), float(iv) / float(seg_v))
			var uv10 := Vector2(float(iu + 1) / float(seg_u), float(iv) / float(seg_v))
			var uv01 := Vector2(float(iu) / float(seg_u), float(iv + 1) / float(seg_v))
			var uv11 := Vector2(float(iu + 1) / float(seg_u), float(iv + 1) / float(seg_v))

			st.set_uv(uv00); st.add_vertex(v00)
			st.set_uv(uv01); st.add_vertex(v01)
			st.set_uv(uv10); st.add_vertex(v10)

			st.set_uv(uv10); st.add_vertex(v10)
			st.set_uv(uv01); st.add_vertex(v01)
			st.set_uv(uv11); st.add_vertex(v11)

	st.generate_normals()
	return st.commit()


# Generates a rugged hollow-lipped cold-seep carbonate chimney mound with guaranteed OUTWARD CW normals.
func _create_carbonate_chimney_mesh(base_radius: float, height: float, seed_val: int) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	var seg_u: int = 20
	var seg_v: int = 12
	var ph: float = float(seed_val) * 0.73
	var rings: Array[Array] = []

	for iv in range(seg_v + 1):
		var t: float = float(iv) / float(seg_v)
		var ring: Array[Vector3] = []
		var r_prof: float
		var y_val: float
		if t < 0.80:
			var k: float = t / 0.80
			r_prof = lerpf(base_radius, base_radius * 0.42, pow(k, 0.78))
			y_val = k * height
		else:
			var k2: float = (t - 0.80) / 0.20
			r_prof = lerpf(base_radius * 0.42, base_radius * 0.14, k2)
			y_val = height * (1.0 - 0.30 * k2)

		for iu in range(seg_u + 1):
			var u: float = float(iu) / float(seg_u)
			var ang: float = u * TAU
			var rough: float = 1.0 + 0.16 * sin(ang * 3.0 + ph) + 0.10 * cos(ang * 5.0 - t * 5.5 + ph)
			var rr: float = r_prof * rough
			ring.append(Vector3(cos(ang) * rr, y_val + 0.03 * sin(ang * 4.0 + ph) * t, sin(ang) * rr))
		rings.append(ring)

	# Outward CW winding: (v00, v10, v01) and (v10, v11, v01)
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
