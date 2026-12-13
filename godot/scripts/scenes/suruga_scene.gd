extends Node3D

## Vol.04 駿河湾 (SURUGA BAY ABYSS) — Godot 4.8 Compatibility 3D 深海生態系シーン

const SURF := 28.0
const SUN_DIR := Vector3(-0.18, 1.0, -0.22)

const SKY_SHADER := preload("res://shaders/sky_dome.gdshader")
const WATER_SHADER := preload("res://shaders/water_surface.gdshader")
const GOD_RAY_SHADER := preload("res://shaders/god_ray.gdshader")
const SEABED_SHADER := preload("res://shaders/seabed_pbr.gdshader")
const CREATURE_SHADER := preload("res://shaders/creature_3d.gdshader")
const COMB_JELLY_SHADER := preload("res://shaders/comb_jelly.gdshader")
const TUBEWORM_PLUME_SHADER := preload("res://shaders/tubeworm_plume.gdshader")
const SEA_PEN_SHADER := preload("res://shaders/sea_pen.gdshader")
const METHANE_BUBBLE_SHADER := preload("res://shaders/methane_bubble.gdshader")
const MARINE_SNOW_SHADER := preload("res://shaders/marine_snow.gdshader")

const ZONE_DESCRIPTIONS := {
	"auto": "▶ 駿河湾 — 日本一深い湾の薄明帯から駿河トラフの大陸棚斜面・冷水湧出帯へ潜航する深海世界",
	"twilight": "◈ 中層トワイライト — 薄明の蒼光が消えゆく中層で、サクラエビ大群・ハダカイワシ・リュウグウノツカイ・発光クシクラゲが舞う",
	"canyon": "▲ 大陸棚斜面 — 急峻な駿河トラフの岩棚をタカアシガニが闊歩し、ラブカ・キンメダイ・サクラダイ・ガラス海綿が息づく",
	"seep": "✦ 生物発光帯 — 深海冷水湧出帯のシロウリガイ・ハオリムシ群落の上でメンダコ・オオグソクムシ・チョウチンアンコウが輝く",
}

const ZONE_YAWS := {"auto": 0.25, "twilight": 0.18, "canyon": -0.46, "seep": -0.62}
const ZONE_PITCHES := {"auto": -0.08, "twilight": 0.05, "canyon": -0.18, "seep": -0.22}

var _rng: SeededRNG
var _terrain: TerrainGrid
var _sun_n: Vector3
var _seep_light_pos: Vector3
var _time: float = 0.0

var _camera: OceanCameraRig
var _sky_mesh: MeshInstance3D
var _audio: UnderwaterAudio
var _guide: GuideOverlay

# 動的エンティティ
var _fish_schools: Dictionary = {}
var _spider_crabs: SpiderCrabRig
var _sakura_shrimps: SakuraShrimpRig
var _mendakos: MendakoRig
var _isopods: GiantIsopodRig
var _comb_mm: MultiMesh
var _comb_jellies: Array[Dictionary] = []
var _seep_anchors: Dictionary = {}

# HUD参照
var _hud_layer: CanvasLayer
var _zone_info_panel: PanelContainer
var _zone_info_label: Label
var _bottom_bar: Control
var _intro_overlay: CenterContainer
var _mode_buttons: Dictionary = {}
var _guide_btn: Button
var _sound_btn: Button
var _idle_timer: float = 0.0
var _hud_faded: bool = false


static func _gauss2(x: float, z: float, cx: float, cz: float, sx: float, sz: float) -> float:
	var dx := (x - cx) / sx
	var dz := (z - cz) / sz
	return exp(-(dx * dx + dz * dz))


static func floor_h(x: float, z: float) -> float:
	var r := Vector2(x, z).length()
	var mud_wave := (
		0.55 * sin(x * 0.052 + 0.3) * cos(z * 0.048)
		+ 0.26 * sin((x * 0.65 - z) * 0.11)
		+ 0.09 * sin(x * 0.24 + z * 0.21)
	)
	var shelf_upper := 5.4 * _gauss2(x, z, -10.5, -2.5, 11.0, 14.0)
	var canyon_terrace := 2.8 * _gauss2(x, z, 0.5, 0.5, 7.5, 12.0)
	var trough_drop := -8.2 * (0.5 + 0.5 * tanh((x - 7.8 + sin(z * 0.18) * 1.4) * 0.42))
	var seep_basin := 1.4 * _gauss2(x, z, 12.5, -1.8, 5.5, 6.2)
	var outer_rim := 0.0 if x > 10.0 else maxf(0.0, r - 68.0) * 0.12
	return -0.8 + mud_wave + shelf_upper + canyon_terrace + trough_drop + seep_basin + outer_rim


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


func _ready() -> void:
	_rng = SeededRNG.new(20261201)
	_sun_n = SUN_DIR.normalized()
	_seep_light_pos = Vector3(12.2, floor_h(12.2, -1.8) + 4.5, -1.8)
	_terrain = TerrainGrid.new(Callable(self, "floor_h"))

	_setup_environment()
	_setup_sky_and_surface()
	_setup_seabed_and_rocks()
	_setup_comb_jellies()
	_setup_cold_seep_ecosystem()
	_setup_bubbles_and_marine_snow()
	_setup_fauna_and_fish()
	_setup_camera_and_audio()
	_setup_hud()

	var init_mode := SeasData.launch_mode
	if not ZONE_DESCRIPTIONS.has(init_mode):
		init_mode = "auto"
	set_mode(init_mode, true)
	_fade_intro_after_delay()


func _process(delta: float) -> void:
	var dt := minf(delta, 0.1)
	_time += dt

	if _camera != null:
		_camera.step_camera(_time, dt)
	if _sky_mesh != null and _camera != null:
		_sky_mesh.global_position = _camera.global_position

	_update_comb_jellies(_time)
	if _spider_crabs != null:
		_spider_crabs.update_rig(_time, dt)
	if _sakura_shrimps != null:
		_sakura_shrimps.update_rig(_time, dt)
	if _mendakos != null:
		_mendakos.update_rig(_time)
	if _isopods != null:
		_isopods.update_rig(_time)
	for school in _fish_schools.values():
		(school as RiggedSchool).update_school(_time, dt)

	if _guide != null and _camera != null:
		_guide.update_overlay(_camera)

	# アイドル時のHUD緩やかフェード (操作で即復帰)
	_idle_timer += dt
	if _idle_timer > 12.0 and not _hud_faded:
		_set_hud_alpha(0.45)
		_hud_faded = true


func _setup_environment() -> void:
	var we := WorldEnvironment.new()
	we.name = "WorldEnvironment"
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color("#030a1a")
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_exposure = 1.06
	env.glow_enabled = true
	env.glow_intensity = 0.42
	env.glow_strength = 0.88
	env.glow_bloom = 0.22
	env.glow_hdr_threshold = 0.88
	env.glow_blend_mode = Environment.GLOW_BLEND_MODE_ADDITIVE
	we.environment = env
	add_child(we)


func _setup_sky_and_surface() -> void:
	# 1. 深海トワイライト天球 (カメラ追従)
	var sky_s := SphereMesh.new()
	sky_s.radius = 650.0
	sky_s.height = 1300.0
	sky_s.radial_segments = 32
	sky_s.rings = 16
	var sky_mat := ShaderMaterial.new()
	sky_mat.shader = SKY_SHADER
	sky_mat.set_shader_parameter("u_sun", _sun_n)
	_sky_mesh = MeshInstance3D.new()
	_sky_mesh.name = "SkyDome"
	_sky_mesh.mesh = sky_s
	_sky_mesh.material_override = sky_mat
	_sky_mesh.custom_aabb = AABB(Vector3(-900, -900, -900), Vector3(1800, 1800, 1800))
	add_child(_sky_mesh)

	# 2. 遙か頭上の薄明水面 (y = 28m)
	var surf_p := PlaneMesh.new()
	surf_p.size = Vector2(420.0, 420.0)
	surf_p.subdivide_width = 72
	surf_p.subdivide_depth = 72
	var surf_mat := ShaderMaterial.new()
	surf_mat.shader = WATER_SHADER
	surf_mat.set_shader_parameter("u_sun", _sun_n)
	var surf_mi := MeshInstance3D.new()
	surf_mi.name = "WaterSurface"
	surf_mi.mesh = surf_p
	surf_mi.material_override = surf_mat
	surf_mi.position = Vector3(0.0, SURF, 0.0)
	add_child(surf_mi)

	# 3. 18本の薄明ゴッドレイ光柱
	var ray_h := 34.0
	var ray_cyl := CylinderMesh.new()
	ray_cyl.top_radius = 0.45
	ray_cyl.bottom_radius = 3.6
	ray_cyl.height = ray_h
	ray_cyl.radial_segments = 14
	ray_cyl.cap_top = false
	ray_cyl.cap_bottom = false
	var ray_mesh := MeshBuilder.make_colored_mesh_from_primitive(ray_cyl, Transform3D(Basis.IDENTITY, Vector3(0.0, -ray_h * 0.5, 0.0)))
	var ray_q := _quat_from_to(Vector3.UP, _sun_n)
	var rays_root := Node3D.new()
	rays_root.name = "GodRays"
	add_child(rays_root)
	for i in range(18):
		var rmat := ShaderMaterial.new()
		rmat.shader = GOD_RAY_SHADER
		rmat.set_shader_parameter("u_seed", _rng.r(0.0, 100.0))
		rmat.set_shader_parameter("u_opacity", _rng.r(0.045, 0.095))
		var rmi := MeshInstance3D.new()
		rmi.mesh = ray_mesh
		rmi.material_override = rmat
		var rs := _rng.r(0.7, 1.4)
		rmi.position = Vector3(_rng.r(-12.0, 8.0), SURF + 0.3, _rng.r(-10.0, 10.0))
		rmi.quaternion = ray_q
		rmi.scale = Vector3(rs, 1.0, rs)
		rays_root.add_child(rmi)


var _slope_rocks: Array = []
var _seep_rocks: Array = []

func _setup_seabed_and_rocks() -> void:
	var sand_diff := load("res://assets/tex/coast_sand_04_diff.jpg") as Texture2D
	var sand_nor := load("res://assets/tex/coast_sand_04_nor_gl.jpg") as Texture2D
	var rock_diff := load("res://assets/tex/aerial_rocks_02_diff.jpg") as Texture2D
	var rock_nor := load("res://assets/tex/aerial_rocks_02_nor_gl.jpg") as Texture2D

	# 1. 深海火山灰・シルト海底メッシュ (200x200 グリッド)
	var segs := 180
	var extent := 420.0
	var half := extent * 0.5
	var pos := PackedVector3Array()
	var uv := PackedVector2Array()
	var idx := PackedInt32Array()
	pos.resize((segs + 1) * (segs + 1))
	uv.resize((segs + 1) * (segs + 1))
	for iz in range(segs + 1):
		var fz := float(iz) / float(segs)
		var z := lerpf(-half, half, fz)
		for ix in range(segs + 1):
			var fx := float(ix) / float(segs)
			var x := lerpf(-half, half, fx)
			var k := iz * (segs + 1) + ix
			pos[k] = Vector3(x, floor_h(x, z), z)
			uv[k] = Vector2(fx, fz)
	var st := segs + 1
	idx.resize(segs * segs * 6)
	var ptr := 0
	for iz in range(segs):
		for ix in range(segs):
			var a := iz * st + ix
			var b := a + 1
			var c := a + st
			var d := c + 1
			# CW 上向き法線 (+Y): (a, b, c) -> (c - a) x (b - a) = (0,0,dz) x (dx,0,0) = (0, +dx*dz, 0)!
			idx[ptr] = a; idx[ptr + 1] = b; idx[ptr + 2] = c
			idx[ptr + 3] = b; idx[ptr + 4] = d; idx[ptr + 5] = c
			ptr += 6
	var nrm := MeshBuilder.compute_smooth_normals(pos, idx)
	var sand_mesh := MeshBuilder._make_custom_mesh(pos, nrm, uv, idx)

	var sand_mat := ShaderMaterial.new()
	sand_mat.shader = SEABED_SHADER
	sand_mat.set_shader_parameter("u_diff", sand_diff)
	sand_mat.set_shader_parameter("u_nor", sand_nor)
	sand_mat.set_shader_parameter("u_uv_scale", Vector2(44.0, 44.0))
	sand_mat.set_shader_parameter("u_sun", _sun_n)
	sand_mat.set_shader_parameter("u_surf", SURF)
	sand_mat.set_shader_parameter("u_is_rock", 0.0)
	sand_mat.set_shader_parameter("u_ripple", 1.0)
	sand_mat.set_shader_parameter("u_seep_light_pos", _seep_light_pos)

	var sand_mi := MeshInstance3D.new()
	sand_mi.name = "SeabedMesh"
	sand_mi.mesh = sand_mesh
	sand_mi.material_override = sand_mat
	add_child(sand_mi)

	# 2. 駿河トラフ泥岩段丘 & 冷水湧出帯の炭酸塩岩 (MultiMesh + TerrainGrid 登録)
	var rock_sphere := SphereMesh.new()
	rock_sphere.radius = 1.0
	rock_sphere.height = 2.0
	rock_sphere.radial_segments = 28
	rock_sphere.rings = 18
	var r_arr := rock_sphere.get_mesh_arrays()
	var rp: PackedVector3Array = r_arr[Mesh.ARRAY_VERTEX]
	var ri: PackedInt32Array = r_arr[Mesh.ARRAY_INDEX]
	var ruv := PackedVector2Array()
	ruv.resize(rp.size())
	for i in range(rp.size()):
		var dir := rp[i].normalized()
		var v := dir * TerrainGrid.rock_displacement(dir)
		rp[i] = v
		ruv[i] = Vector2(0.5 + v.x * 0.5, 0.5 + v.z * 0.5)
	var rn := MeshBuilder.compute_smooth_normals(rp, ri)
	var rock_mesh := MeshBuilder._make_custom_mesh(rp, rn, ruv, ri)

	var rock_mat := ShaderMaterial.new()
	rock_mat.shader = SEABED_SHADER
	rock_mat.set_shader_parameter("u_diff", rock_diff)
	rock_mat.set_shader_parameter("u_nor", rock_nor)
	rock_mat.set_shader_parameter("u_uv_scale", Vector2(2.0, 2.0))
	rock_mat.set_shader_parameter("u_sun", _sun_n)
	rock_mat.set_shader_parameter("u_surf", SURF)
	rock_mat.set_shader_parameter("u_is_rock", 1.0)
	rock_mat.set_shader_parameter("u_ripple", 0.0)
	rock_mat.set_shader_parameter("u_seep_light_pos", _seep_light_pos)

	var cam_anchors := [Vector2(-1.0, 3.8), Vector2(-3.8, 3.8), Vector2(8.8, 3.4)]
	var near_cam := func(x: float, z: float) -> bool:
		for c in cam_anchors:
			if Vector2(x, z).distance_to(c) < 3.4:
				return true
		return false

	var rock_specs: Array[Dictionary] = []
	_slope_rocks.clear()
	_seep_rocks.clear()
	for _i in range(28):
		var x := _rng.r(-8.5, 6.2)
		var z := _rng.r(-11.5, 9.5)
		if near_cam.call(x, z):
			continue
		var sx := _rng.r(2.0, 4.2)
		var sy := _rng.r(0.9, 2.2)
		var sz := _rng.r(1.8, 3.8)
		var rk := {"x": x, "y": floor_h(x, z) - sy * 0.18, "z": z, "sx": sx, "sy": sy, "sz": sz}
		rock_specs.append(rk)
		_slope_rocks.append(rk)

	for _i in range(18):
		var x := _rng.r(9.2, 17.5)
		var z := _rng.r(-8.5, 5.5)
		if near_cam.call(x, z):
			continue
		var sx := _rng.r(1.2, 2.8)
		var sy := _rng.r(0.6, 1.5)
		var sz := _rng.r(1.2, 2.6)
		var rk := {"x": x, "y": floor_h(x, z) - sy * 0.20, "z": z, "sx": sx, "sy": sy, "sz": sz}
		rock_specs.append(rk)
		_seep_rocks.append(rk)

	for _i in range(20):
		var a := _rng.r(0.0, TAU)
		var rad := _rng.r(24.0, 56.0)
		var x := cos(a) * rad
		var z := sin(a) * rad
		var s := _rng.r(1.8, 4.5)
		rock_specs.append({
			"x": x, "y": floor_h(x, z) - s * 0.22, "z": z,
			"sx": s * _rng.r(0.9, 1.4), "sy": s * _rng.r(0.5, 1.1), "sz": s * _rng.r(0.9, 1.4),
		})

	var rock_mm := MultiMesh.new()
	rock_mm.transform_format = MultiMesh.TRANSFORM_3D
	rock_mm.mesh = rock_mesh
	rock_mm.instance_count = rock_specs.size()
	for i in range(rock_specs.size()):
		var rk: Dictionary = rock_specs[i]
		var rpos := Vector3(rk["x"], rk["y"], rk["z"])
		var rrot := Vector3(_rng.r(-0.18, 0.18), _rng.r(0.0, TAU), _rng.r(-0.18, 0.18))
		var rsc := Vector3(rk["sx"], rk["sy"], rk["sz"])
		_terrain.register_rock(rpos, rrot, rsc)
		rock_mm.set_instance_transform(i, Transform3D(Basis.from_euler(rrot).scaled(rsc), rpos))

	var rock_inst := MultiMeshInstance3D.new()
	rock_inst.name = "MudstoneRocksMM"
	rock_inst.multimesh = rock_mm
	rock_inst.material_override = rock_mat
	rock_inst.custom_aabb = AABB(Vector3(-90, -30, -90), Vector3(180, 60, 180))
	add_child(rock_inst)

	# 3. 斜面岩礁の深海ベントス: ガラス海綿 (28体) + 紅ヤギサンゴ (22体)
	_setup_deep_slope_flora()


func _setup_deep_slope_flora() -> void:
	if _slope_rocks.is_empty():
		return
	# ガラス海綿
	var sg_parts: Array[ArrayMesh] = []
	for k in range(2):
		var c := CylinderMesh.new()
		c.top_radius = 0.055
		c.bottom_radius = 0.036
		c.height = 0.52
		c.radial_segments = 10
		c.rings = 4
		c.cap_top = false
		c.cap_bottom = false
		var rot_z := 0.08 if k == 0 else -0.14
		var xf := Transform3D(Basis(Vector3.BACK, rot_z), Vector3(float(k) * 0.04, 0.26, float(k) * 0.03))
		sg_parts.append(MeshBuilder.make_colored_mesh_from_primitive(c, xf))
	var sponge_mesh := MeshBuilder.merge_colored_meshes(sg_parts)
	var sponge_mat := ShaderMaterial.new()
	sponge_mat.shader = CREATURE_SHADER
	sponge_mat.set_shader_parameter("u_use_map", 0.0)
	sponge_mat.set_shader_parameter("u_base_color", Color("#b8d8f4"))
	sponge_mat.set_shader_parameter("u_rim_col", Vector3(0.45, 0.80, 1.2))
	sponge_mat.set_shader_parameter("u_rim_strength", 0.55)
	sponge_mat.set_shader_parameter("u_seep_light_pos", _seep_light_pos)

	var n_sponges := 28
	var sp_mm := MultiMesh.new()
	sp_mm.transform_format = MultiMesh.TRANSFORM_3D
	sp_mm.mesh = sponge_mesh
	sp_mm.instance_count = n_sponges
	for i in range(n_sponges):
		var rk: Dictionary = _slope_rocks[i % _slope_rocks.size()]
		var x: float = float(rk["x"]) + _rng.r(-0.5, 0.5) * float(rk["sx"])
		var z: float = float(rk["z"]) + _rng.r(-0.5, 0.5) * float(rk["sz"])
		var s := _terrain.surface_at(x, z)
		var q := _quat_from_to(Vector3.UP, s["nrm"]) * Quaternion(Vector3.UP, _rng.r(0.0, TAU))
		sp_mm.set_instance_transform(i, Transform3D(Basis(q).scaled(Vector3.ONE * _rng.r(0.75, 1.45)), s["pos"]))
	var sp_inst := MultiMeshInstance3D.new()
	sp_inst.name = "GlassSpongesMM"
	sp_inst.multimesh = sp_mm
	sp_inst.material_override = sponge_mat
	sp_inst.custom_aabb = AABB(Vector3(-40, -20, -40), Vector3(80, 50, 80))
	add_child(sp_inst)

	# 紅ヤギサンゴ (22体)
	var fan_parts: Array[ArrayMesh] = []
	for b in range(-3, 4):
		var br := CylinderMesh.new()
		br.top_radius = 0.006
		br.bottom_radius = 0.014
		br.height = 0.56 - absf(float(b)) * 0.05
		br.radial_segments = 5
		var xf := Transform3D(Basis(Vector3.BACK, float(b) * 0.22), Vector3(0.0, 0.28, 0.0))
		fan_parts.append(MeshBuilder.make_colored_mesh_from_primitive(br, xf))
	var fan_mesh := MeshBuilder.merge_colored_meshes(fan_parts)
	var fan_mat := ShaderMaterial.new()
	fan_mat.shader = CREATURE_SHADER
	fan_mat.set_shader_parameter("u_use_map", 0.0)
	fan_mat.set_shader_parameter("u_base_color", Color("#e26478"))
	fan_mat.set_shader_parameter("u_rim_col", Vector3(1.0, 0.45, 0.55))
	fan_mat.set_shader_parameter("u_rim_strength", 0.28)
	fan_mat.set_shader_parameter("u_seep_light_pos", _seep_light_pos)

	var n_fans := 22
	var fan_mm := MultiMesh.new()
	fan_mm.transform_format = MultiMesh.TRANSFORM_3D
	fan_mm.mesh = fan_mesh
	fan_mm.instance_count = n_fans
	for i in range(n_fans):
		var rk: Dictionary = _slope_rocks[(i * 3) % _slope_rocks.size()]
		var x: float = float(rk["x"]) + _rng.r(-0.5, 0.5) * float(rk["sx"])
		var z: float = float(rk["z"]) + _rng.r(-0.5, 0.5) * float(rk["sz"])
		var s := _terrain.surface_at(x, z)
		var rot := Vector3(_rng.r(-0.2, 0.2), _rng.r(0.0, TAU), _rng.r(-0.2, 0.2))
		fan_mm.set_instance_transform(i, Transform3D(Basis.from_euler(rot).scaled(Vector3.ONE * _rng.r(0.7, 1.35)), s["pos"]))
	var fan_inst := MultiMeshInstance3D.new()
	fan_inst.name = "DeepGorgoniansMM"
	fan_inst.multimesh = fan_mm
	fan_inst.material_override = fan_mat
	fan_inst.custom_aabb = AABB(Vector3(-40, -20, -40), Vector3(80, 50, 80))
	add_child(fan_inst)


func _setup_comb_jellies() -> void:
	var n := 26
	var sph := SphereMesh.new()
	sph.radius = 0.18
	sph.height = 0.36
	sph.radial_segments = 16
	sph.rings = 14
	var arr := sph.get_mesh_arrays()
	var bp: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var bi: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
	var buv: PackedVector2Array = arr[Mesh.ARRAY_TEX_UV]
	for i in range(bp.size()):
		var p := bp[i]
		var f := (p.y + 0.18) / 0.36
		var lobe := 1.0 + 0.12 * cos(atan2(p.x, p.z) * 4.0)
		p.y *= 1.38
		if f < 0.25:
			p.x *= 1.12
			p.z *= 1.12
		bp[i] = Vector3(p.x * lobe, p.y, p.z * lobe)
	var bn := MeshBuilder.compute_smooth_normals(bp, bi)
	var bell_mesh := MeshBuilder._make_custom_mesh(bp, bn, buv, bi)

	var mat := ShaderMaterial.new()
	mat.shader = COMB_JELLY_SHADER
	mat.set_shader_parameter("u_sun", _sun_n)

	_comb_mm = MultiMesh.new()
	_comb_mm.transform_format = MultiMesh.TRANSFORM_3D
	_comb_mm.use_custom_data = true
	_comb_mm.mesh = bell_mesh
	_comb_mm.instance_count = n

	_comb_jellies.clear()
	for i in range(n):
		var sd := _rng.next_float()
		_comb_mm.set_instance_custom_data(i, Color(sd, 0.0, 0.0, 0.0))
		_comb_jellies.append({
			"cx": _rng.r(-5.5, 3.5) if i < 10 else _rng.r(-11.0, 11.0),
			"cz": _rng.r(-4.5, 5.5) if i < 10 else _rng.r(-10.0, 10.0),
			"base_y": _rng.r(13.8, 19.0) if i < 10 else _rng.r(9.5, 20.5),
			"rad": _rng.r(0.6, 2.2),
			"sp": _rng.r(0.12, 0.26),
			"ph": _rng.r(0.0, TAU),
			"scale": _rng.r(0.75, 1.45),
			"live_pos": Vector3.ZERO,
		})

	var inst := MultiMeshInstance3D.new()
	inst.name = "CombJelliesMM"
	inst.multimesh = _comb_mm
	inst.material_override = mat
	inst.custom_aabb = AABB(Vector3(-40, 0, -40), Vector3(80, 40, 80))
	add_child(inst)
	_update_comb_jellies(0.0)


func _update_comb_jellies(t: float) -> void:
	for i in range(_comb_jellies.size()):
		var jl: Dictionary = _comb_jellies[i]
		var ph: float = jl["ph"]
		var a := ph + t * float(jl["sp"])
		var p := Vector3(
			float(jl["cx"]) + cos(a) * float(jl["rad"]),
			float(jl["base_y"]) + sin(t * 0.55 + ph) * 0.65,
			float(jl["cz"]) + sin(a) * float(jl["rad"])
		)
		var rot := Vector3(sin(t * 0.4 + ph) * 0.22, a, cos(t * 0.35 + ph) * 0.18)
		_comb_mm.set_instance_transform(i, Transform3D(Basis.from_euler(rot).scaled(Vector3.ONE * float(jl["scale"])), p))
		jl["live_pos"] = p


func _setup_cold_seep_ecosystem() -> void:
	# 1. シロウリガイ群落 (130個体)
	var clam_s := SphereMesh.new()
	clam_s.radius = 0.11
	clam_s.height = 0.22
	clam_s.radial_segments = 10
	clam_s.rings = 8
	var clam_mesh := MeshBuilder.make_colored_mesh_from_primitive(clam_s, Transform3D(Basis.from_scale(Vector3(1.35, 0.62, 0.78)), Vector3.ZERO))
	var clam_mat := ShaderMaterial.new()
	clam_mat.shader = CREATURE_SHADER
	clam_mat.set_shader_parameter("u_use_map", 0.0)
	clam_mat.set_shader_parameter("u_base_color", Color("#e6eaf0"))
	clam_mat.set_shader_parameter("u_rim_col", Vector3(0.45, 0.75, 1.0))
	clam_mat.set_shader_parameter("u_rim_strength", 0.18)
	clam_mat.set_shader_parameter("u_seep_light_pos", _seep_light_pos)

	var n_clams := 130
	var clam_mm := MultiMesh.new()
	clam_mm.transform_format = MultiMesh.TRANSFORM_3D
	clam_mm.mesh = clam_mesh
	clam_mm.instance_count = n_clams
	var clam_anchor := Vector3(12.4, floor_h(12.4, -1.4) + 0.1, -1.4)
	for i in range(n_clams):
		var clus := i % 5
		var cx := 11.4 + float(clus % 3) * 1.4 + _rng.r(-0.85, 0.85)
		var cz := -3.4 + float(floori(float(clus) / 3.0)) * 2.2 + _rng.r(-0.85, 0.85)
		var s := _terrain.surface_at(cx, cz)
		if i == 0:
			clam_anchor = s["pos"]
		var p: Vector3 = s["pos"] + (s["nrm"] as Vector3) * 0.03
		var rot := Vector3(_rng.r(-0.3, 0.3), _rng.r(0.0, TAU), _rng.r(-0.3, 0.3))
		clam_mm.set_instance_transform(i, Transform3D(Basis.from_euler(rot).scaled(Vector3.ONE * _rng.r(0.7, 1.45)), p))
	var clam_inst := MultiMeshInstance3D.new()
	clam_inst.name = "CalyptogenaClamsMM"
	clam_inst.multimesh = clam_mm
	clam_inst.material_override = clam_mat
	clam_inst.custom_aabb = AABB(Vector3(4, -16, -12), Vector3(18, 18, 20))
	add_child(clam_inst)

	# 2. サツマハオリムシ (白い棲管68本 + 深紅鰓冠68本)
	var tube_c := CylinderMesh.new()
	tube_c.top_radius = 0.014
	tube_c.bottom_radius = 0.018
	tube_c.height = 0.55
	tube_c.radial_segments = 7
	var tube_mesh := MeshBuilder.make_colored_mesh_from_primitive(tube_c, Transform3D(Basis.IDENTITY, Vector3(0.0, 0.275, 0.0)))
	var tube_mat := ShaderMaterial.new()
	tube_mat.shader = CREATURE_SHADER
	tube_mat.set_shader_parameter("u_use_map", 0.0)
	tube_mat.set_shader_parameter("u_base_color", Color("#d8dcd6"))
	tube_mat.set_shader_parameter("u_seep_light_pos", _seep_light_pos)

	var plume_c := CylinderMesh.new()
	plume_c.top_radius = 0.038
	plume_c.bottom_radius = 0.002
	plume_c.height = 0.11
	plume_c.radial_segments = 8
	var plume_mesh := MeshBuilder.make_colored_mesh_from_primitive(plume_c, Transform3D(Basis.IDENTITY, Vector3(0.0, 0.58, 0.0)))
	var plume_mat := ShaderMaterial.new()
	plume_mat.shader = TUBEWORM_PLUME_SHADER
	plume_mat.set_shader_parameter("u_sun", _sun_n)

	var n_worms := 68
	var tube_mm := MultiMesh.new()
	tube_mm.transform_format = MultiMesh.TRANSFORM_3D
	tube_mm.mesh = tube_mesh
	tube_mm.instance_count = n_worms
	var plume_mm := MultiMesh.new()
	plume_mm.transform_format = MultiMesh.TRANSFORM_3D
	plume_mm.mesh = plume_mesh
	plume_mm.instance_count = n_worms
	var worm_anchor := Vector3(13.4, floor_h(13.4, -2.5) + 0.3, -2.5)
	for i in range(n_worms):
		var gx := 13.0 + float(i % 3) * 1.1 + _rng.r(-0.45, 0.45)
		var gz := -2.8 + float(floori(float(i % 9) / 3.0)) * 1.3 + _rng.r(-0.45, 0.45)
		var s := _terrain.surface_at(gx, gz)
		if i == 0:
			worm_anchor = (s["pos"] as Vector3) + Vector3(0.0, 0.4, 0.0)
		var rot := Vector3(_rng.r(-0.28, 0.28), _rng.r(0.0, TAU), _rng.r(-0.28, 0.28))
		var xf := Transform3D(Basis.from_euler(rot).scaled(Vector3.ONE * _rng.r(0.75, 1.35)), s["pos"])
		tube_mm.set_instance_transform(i, xf)
		plume_mm.set_instance_transform(i, xf)

	var tube_inst := MultiMeshInstance3D.new()
	tube_inst.name = "TubewormStemsMM"
	tube_inst.multimesh = tube_mm
	tube_inst.material_override = tube_mat
	tube_inst.custom_aabb = AABB(Vector3(6, -16, -10), Vector3(16, 18, 18))
	add_child(tube_inst)

	var plume_inst := MultiMeshInstance3D.new()
	plume_inst.name = "TubewormPlumesMM"
	plume_inst.multimesh = plume_mm
	plume_inst.material_override = plume_mat
	plume_inst.custom_aabb = AABB(Vector3(6, -16, -10), Vector3(16, 18, 18))
	add_child(plume_inst)

	# 3. 発光ウミエラ (28体)
	var pen_parts: Array[ArrayMesh] = []
	var rachis := CylinderMesh.new()
	rachis.top_radius = 0.008
	rachis.bottom_radius = 0.014
	rachis.height = 0.60
	rachis.radial_segments = 6
	pen_parts.append(MeshBuilder.make_colored_mesh_from_primitive(rachis, Transform3D(Basis.IDENTITY, Vector3(0.0, 0.30, 0.0))))
	for lv in range(7):
		var f := float(lv) / 6.0
		var w := sin((0.15 + f * 0.82) * PI) * 0.14 + 0.025
		var leaf := BoxMesh.new()
		leaf.size = Vector3(w, 0.042, 0.012)
		pen_parts.append(MeshBuilder.make_colored_mesh_from_primitive(leaf, Transform3D(Basis.IDENTITY, Vector3(0.0, 0.18 + f * 0.38, 0.0))))
	var pen_mesh := MeshBuilder.merge_colored_meshes(pen_parts)
	var pen_mat := ShaderMaterial.new()
	pen_mat.shader = SEA_PEN_SHADER
	pen_mat.set_shader_parameter("u_sun", _sun_n)

	var n_pens := 28
	var pen_mm := MultiMesh.new()
	pen_mm.transform_format = MultiMesh.TRANSFORM_3D
	pen_mm.use_custom_data = true
	pen_mm.mesh = pen_mesh
	pen_mm.instance_count = n_pens
	var pen_anchor := Vector3(11.6, floor_h(11.6, -0.5) + 0.3, -0.5)
	for i in range(n_pens):
		var px := 10.2 + _rng.r(0.0, 6.2)
		var pz := -4.5 + _rng.r(0.0, 7.2)
		var s := _terrain.surface_at(px, pz)
		if i == 0:
			pen_anchor = (s["pos"] as Vector3) + Vector3(0.0, 0.3, 0.0)
		var rot := Vector3(_rng.r(-0.12, 0.12), _rng.r(0.0, TAU), _rng.r(-0.12, 0.12))
		pen_mm.set_instance_transform(i, Transform3D(Basis.from_euler(rot).scaled(Vector3.ONE * _rng.r(0.8, 1.35)), s["pos"]))
		pen_mm.set_instance_custom_data(i, Color(_rng.next_float(), 0.0, 0.0, 0.0))
	var pen_inst := MultiMeshInstance3D.new()
	pen_inst.name = "SeaPensMM"
	pen_inst.multimesh = pen_mm
	pen_inst.material_override = pen_mat
	pen_inst.custom_aabb = AABB(Vector3(6, -16, -10), Vector3(16, 18, 18))
	add_child(pen_inst)

	_seep_anchors = {
		"clam": clam_anchor,
		"worm": worm_anchor,
		"pen": pen_anchor,
	}


func _setup_bubbles_and_marine_snow() -> void:
	# 1. 冷水湧出帯の立ち昇るメタン気泡 (180個)
	var b_sph := SphereMesh.new()
	b_sph.radius = 1.0
	b_sph.height = 2.0
	b_sph.radial_segments = 10
	b_sph.rings = 6
	var b_mat := ShaderMaterial.new()
	b_mat.shader = METHANE_BUBBLE_SHADER
	b_mat.set_shader_parameter("u_sun", _sun_n)

	var n_bub := 180
	var b_mm := MultiMesh.new()
	b_mm.transform_format = MultiMesh.TRANSFORM_3D
	b_mm.use_custom_data = true
	b_mm.mesh = b_sph
	b_mm.instance_count = n_bub
	var vents := [
		Vector3(12.2, floor_h(12.2, -1.8), -1.8),
		Vector3(13.8, floor_h(13.8, -2.5), -2.5),
		Vector3(11.5, floor_h(11.5, -0.6), -0.6),
		Vector3(14.4, floor_h(14.4, -0.8), -0.8),
	]
	for i in range(n_bub):
		var vt: Vector3 = vents[i % vents.size()]
		var orig := vt + Vector3(_rng.r(-0.32, 0.32), 0.05, _rng.r(-0.32, 0.32))
		b_mm.set_instance_transform(i, Transform3D(Basis.IDENTITY, orig))
		b_mm.set_instance_custom_data(i, Color(_rng.next_float(), _rng.r(0.010, 0.032), _rng.r(0.22, 0.48), 0.0))
	var b_inst := MultiMeshInstance3D.new()
	b_inst.name = "MethaneBubblesMM"
	b_inst.multimesh = b_mm
	b_inst.material_override = b_mat
	b_inst.custom_aabb = AABB(Vector3(6, -14, -8), Vector3(16, 26, 16))
	add_child(b_inst)

	# 2. 深海マリンスノー＋青白い発光プランクトン (1,600個, カメラ追従ボックスラップ)
	var quad := QuadMesh.new()
	quad.size = Vector2(1.0, 1.0)
	var snow_mat := ShaderMaterial.new()
	snow_mat.shader = MARINE_SNOW_SHADER
	var n_snow := 1600
	var snow_mm := MultiMesh.new()
	snow_mm.transform_format = MultiMesh.TRANSFORM_3D
	snow_mm.use_custom_data = true
	snow_mm.mesh = quad
	snow_mm.instance_count = n_snow
	for i in range(n_snow):
		var p := Vector3(_rng.r(-18.0, 18.0), _rng.r(-18.0, 18.0), _rng.r(-18.0, 18.0))
		snow_mm.set_instance_transform(i, Transform3D(Basis.IDENTITY, p))
		snow_mm.set_instance_custom_data(i, Color(_rng.next_float(), 0.0, 0.0, 0.0))
	var snow_inst := MultiMeshInstance3D.new()
	snow_inst.name = "MarineSnowMM"
	snow_inst.multimesh = snow_mm
	snow_inst.material_override = snow_mat
	snow_inst.custom_aabb = AABB(Vector3(-400, -400, -400), Vector3(800, 800, 800))
	add_child(snow_inst)


func _setup_fauna_and_fish() -> void:
	var skel_txt := FileAccess.get_file_as_string("res://assets/suruga/skeletons.json")
	var skeletons: Dictionary = JSON.parse_string(skel_txt)

	var env_cfg := {
		"sun_dir": _sun_n,
		"surf": SURF,
		"seep_light_pos": _seep_light_pos,
		"caustics_tint": Vector3(0.28, 0.56, 0.96),
		"bounce_tint": Vector3(0.06, 0.14, 0.30),
		"ambient_tint": Vector3(0.22, 0.36, 0.62),
		"depth_decay": 0.048,
	}

	# 専用3D骨格リグ4種
	_spider_crabs = SpiderCrabRig.new()
	_spider_crabs.name = "SpiderCrabs"
	add_child(_spider_crabs)
	_spider_crabs.setup(load("res://assets/suruga/takaashigani.png"), _terrain, _slope_rocks, _rng, env_cfg)

	_sakura_shrimps = SakuraShrimpRig.new()
	_sakura_shrimps.name = "SakuraShrimps"
	add_child(_sakura_shrimps)
	_sakura_shrimps.setup(load("res://assets/suruga/sakuraebi.png"), _rng, env_cfg)

	_mendakos = MendakoRig.new()
	_mendakos.name = "Mendakos"
	add_child(_mendakos)
	_mendakos.setup(load("res://assets/suruga/mendako.png"), _terrain, _seep_rocks, _rng, env_cfg)

	_isopods = GiantIsopodRig.new()
	_isopods.name = "GiantIsopods"
	add_child(_isopods)
	_isopods.setup(load("res://assets/suruga/oogusokumushi.png"), _terrain, _seep_rocks, _rng, env_cfg)

	# 魚類6種 (7ボーンFK脊椎 + 3D胸鰭 + 深海生物発光)
	var floor_cb := Callable(self, "floor_h")
	var fish_defs := [
		{
			"id": "hadakaiwashi", "count": 150, "scale": 0.28, "scale_var": 0.22, "spec": 0.64,
			"spread": Vector3(4.8, 1.8, 5.2), "wiggle": 13.5, "lag": 1.4, "wob": 0.36, "speed": 1.05,
			"biolum_mode": 1.0, "biolum_col": Vector3(0.34, 0.90, 1.38),
			"path_fn": func(tv: float) -> Vector3:
				return Vector3(-2.5 + sin(tv * 0.055) * 5.8, 15.8 + sin(tv * 0.11) * 1.8, -1.5 + cos(tv * 0.048) * 6.5),
		},
		{
			"id": "ryuuguu", "count": 3, "scale": 2.35, "scale_var": 0.16, "spec": 0.72,
			"spread": Vector3(2.2, 1.4, 3.2), "wiggle": 3.8, "lag": 3.4, "wob": 0.14, "speed": 0.28,
			"path_fn": func(tv: float) -> Vector3:
				return Vector3(-1.5 + sin(tv * 0.036) * 4.5, 16.5 + sin(tv * 0.068) * 1.4, -2.8 + cos(tv * 0.032) * 5.5),
		},
		{
			"id": "kinmedai", "count": 65, "scale": 0.42, "scale_var": 0.20, "spec": 0.56,
			"spread": Vector3(4.2, 1.5, 4.8), "wiggle": 9.8, "lag": 1.6, "wob": 0.30, "speed": 0.78,
			"path_fn": func(tv: float) -> Vector3:
				return Vector3(0.5 + sin(tv * 0.046) * 4.8, 6.2 + sin(tv * 0.09) * 1.4, -1.5 + cos(tv * 0.040) * 5.8),
		},
		{
			"id": "sakuradai", "count": 52, "scale": 0.30, "scale_var": 0.22, "spec": 0.44,
			"spread": Vector3(3.2, 1.2, 3.4), "wiggle": 8.6, "lag": 1.5, "wob": 0.28, "speed": 0.72,
			"path_fn": func(tv: float) -> Vector3:
				return Vector3(-5.2 + sin(tv * 0.05) * 3.5, 7.6 + sin(tv * 0.11) * 0.9, 1.5 + cos(tv * 0.044) * 3.8),
		},
		{
			"id": "rabuka", "count": 3, "scale": 1.85, "scale_var": 0.18, "spec": 0.22,
			"spread": Vector3(2.4, 0.9, 3.2), "wiggle": 4.5, "lag": 3.2, "wob": 0.18, "speed": 0.32,
			"path_fn": func(tv: float) -> Vector3:
				return Vector3(2.8 + sin(tv * 0.038) * 5.2, 4.8 + sin(tv * 0.07) * 1.0, -2.5 + cos(tv * 0.034) * 7.5),
		},
		{
			"id": "chouchinankou", "count": 4, "scale": 0.68, "scale_var": 0.18, "spec": 0.20,
			"spread": Vector3(2.2, 1.0, 2.8), "wiggle": 3.8, "lag": 2.0, "wob": 0.14, "speed": 0.18,
			"biolum_mode": 2.0, "biolum_col": Vector3(0.42, 0.98, 1.45),
			"path_fn": func(tv: float) -> Vector3:
				return Vector3(13.2 + sin(tv * 0.032) * 2.4, floor_h(13.2, -1.8) + 2.4 + sin(tv * 0.08) * 0.55, -1.8 + cos(tv * 0.028) * 3.2),
		},
	]

	for fd in fish_defs:
		var fid: String = fd["id"]
		var school := RiggedSchool.new()
		school.name = "School_" + fid
		add_child(school)
		fd["skel"] = skeletons[fid]
		fd["tex"] = load("res://assets/suruga/%s.png" % fid)
		school.setup(fd, _rng, floor_cb, env_cfg)
		_fish_schools[fid] = school


func _setup_camera_and_audio() -> void:
	_camera = OceanCameraRig.new()
	_camera.name = "OceanCamera"
	add_child(_camera)
	_camera.current = true
	_camera.activity_detected.connect(_on_user_activity)

	var zones := {
		"auto": func(tv: float) -> Vector3:
			var x := sin(tv * 0.022) * 10.5 + 3.0
			var z := cos(tv * 0.019) * 8.5 - 0.5
			var safe_y := maxf(floor_h(x, z) + 3.4, maxf(_terrain.ray_height(x, z) + 2.2, 2.2))
			return Vector3(x, safe_y + sin(tv * 0.11) * 0.6 + 3.0, z),
		"twilight": func(tv: float) -> Vector3:
			return Vector3(-1.0 + sin(tv * 0.038) * 1.1, 15.8 + sin(tv * 0.13) * 0.35, 3.8 + cos(tv * 0.034) * 1.1),
		"canyon": func(tv: float) -> Vector3:
			var x := -3.8 + sin(tv * 0.042) * 1.0
			var z := 3.8 + cos(tv * 0.038) * 1.0
			var safe_y := maxf(floor_h(x, z) + 3.0, maxf(_terrain.ray_height(x, z) + 2.1, 4.5))
			return Vector3(x, safe_y + sin(tv * 0.14) * 0.25, z),
		"seep": func(tv: float) -> Vector3:
			var x := 8.8 + sin(tv * 0.040) * 0.8
			var z := 3.4 + cos(tv * 0.036) * 0.9
			var safe_y := maxf(floor_h(x, z) + 2.2, _terrain.ray_height(x, z) + 1.8)
			return Vector3(x, safe_y + sin(tv * 0.12) * 0.22, z),
	}
	_camera.configure(zones, ZONE_YAWS, ZONE_PITCHES, Vector3(-1.0, 12.0, 3.8), "auto")

	_audio = UnderwaterAudio.new()
	_audio.name = "UnderwaterAudio"
	add_child(_audio)


func _setup_hud() -> void:
	_hud_layer = CanvasLayer.new()
	_hud_layer.name = "HUD"
	add_child(_hud_layer)

	var ui_root := Control.new()
	ui_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	ui_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui_root.theme = OceanTheme.create_theme(Color("#7ca8ff"))
	_hud_layer.add_child(ui_root)

	# 生き物ガイドオーバーレイ (14種登録)
	_guide = GuideOverlay.new()
	_guide.name = "GuideOverlay"
	ui_root.add_child(_guide)
	_guide.setup(Color("#7ca8ff"))
	_guide.register_target("タカアシガニ", "世界最大の節足動物。8本の超長脚を対角4脚歩容・IK接地で操り大陸棚斜面を闊歩する", func() -> Vector3: return _spider_crabs.get_anchor_pos())
	_guide.register_target("サクラエビ", "駿河湾固有の宝石。ガラス質の体と発光器・紅触角でトワイライト帯を群泳する", func() -> Vector3: return _sakura_shrimps.get_anchor_pos())
	_guide.register_target("リュウグウノツカイ", "鮮紅色の冠と長い腹鰭を持ち、銀の帯をくねらせ薄明帯を漂う深海魚", func() -> Vector3: return (_fish_schools["ryuuguu"] as RiggedSchool).get_anchor_pos())
	_guide.register_target("ハダカイワシ", "腹側の青白発光器（フォトフォア）を点滅させ、鉛直移動する中層大群魚", func() -> Vector3: return (_fish_schools["hadakaiwashi"] as RiggedSchool).get_anchor_pos())
	_guide.register_target("発光クシクラゲ", "8列の櫛板に沿って虹色の生物発光波が走る半透明の深海有櫛動物", func() -> Vector3: return _comb_jellies[0]["live_pos"] if not _comb_jellies.is_empty() else Vector3.ZERO)
	_guide.register_target("ラブカ", "6対のフリル状の鰓裂を残す「生きた化石」の原始的な深海ザメ", func() -> Vector3: return (_fish_schools["rabuka"] as RiggedSchool).get_anchor_pos())
	_guide.register_target("キンメダイ", "金色に光る大きな眼と鮮紅色の体表を持ち、大陸棚斜面を群泳する深海魚", func() -> Vector3: return (_fish_schools["kinmedai"] as RiggedSchool).get_anchor_pos())
	_guide.register_target("サクラダイ", "大瀬崎〜駿河湾の深場岩礁に棲む桜色の美しいハナダイ", func() -> Vector3: return (_fish_schools["sakuradai"] as RiggedSchool).get_anchor_pos())
	_guide.register_target("メンダコ", "耳鰭の羽ばたきと傘膜の収縮で舞い、泥床にぺたんと着底する深海のアイドル", func() -> Vector3: return _mendakos.get_anchor_pos())
	_guide.register_target("オオグソクムシ", "7枚の甲羅プレートと14本の歩脚の波状運動で冷水湧出帯を這う掃除屋", func() -> Vector3: return _isopods.get_anchor_pos())
	_guide.register_target("チョウチンアンコウ", "額から伸びる擬餌（エスカ）を青白く発光させて獲物を誘う深海魚", func() -> Vector3: return (_fish_schools["chouchinankou"] as RiggedSchool).get_anchor_pos())
	_guide.register_target("シロウリガイ群落", "メタンや硫化水素を利用する共生細菌と生きる冷水湧出帯の二枚貝", func() -> Vector3: return _seep_anchors.get("clam", Vector3.ZERO))
	_guide.register_target("サツマハオリムシ", "白い棲管から深紅の鰓冠を伸ばし、冷水湧出帯で揺れるチューブワーム", func() -> Vector3: return _seep_anchors.get("worm", Vector3.ZERO))
	_guide.register_target("発光ウミエラ", "深海泥底に直立し、青紫の発光波を放つ刺胞動物", func() -> Vector3: return _seep_anchors.get("pen", Vector3.ZERO))

	# 左上ゾーン説明パネル
	_zone_info_panel = PanelContainer.new()
	_zone_info_panel.position = Vector2(18, 16)
	_zone_info_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_zone_info_label = Label.new()
	_zone_info_label.text = ZONE_DESCRIPTIONS["auto"]
	_zone_info_label.add_theme_font_size_override("font_size", 12)
	_zone_info_label.custom_minimum_size = Vector2(360, 0)
	_zone_info_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_zone_info_panel.add_child(_zone_info_label)
	ui_root.add_child(_zone_info_panel)

	# 中央イントロタイトル (3.8秒後にフェードアウト)
	_intro_overlay = CenterContainer.new()
	_intro_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	_intro_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var intro_vb := VBoxContainer.new()
	intro_vb.alignment = BoxContainer.ALIGNMENT_CENTER
	intro_vb.add_theme_constant_override("separation", 8)
	var intro_h1 := Label.new()
	intro_h1.text = "駿  河  湾"
	intro_h1.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	intro_h1.add_theme_font_size_override("font_size", 52)
	intro_h1.add_theme_color_override("font_color", Color("#f2f7ff"))
	intro_h1.add_theme_color_override("font_shadow_color", Color(0.01, 0.04, 0.12, 0.9))
	intro_h1.add_theme_constant_override("shadow_offset_y", 3)
	var intro_sub := Label.new()
	intro_sub.text = "静岡県・駿河トラフ ／ トワイライトゾーン〜深海冷水湧出帯"
	intro_sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	intro_sub.add_theme_font_size_override("font_size", 14)
	intro_sub.add_theme_color_override("font_color", Color("#c2daff"))
	intro_vb.add_child(intro_h1)
	intro_vb.add_child(intro_sub)
	_intro_overlay.add_child(intro_vb)
	ui_root.add_child(_intro_overlay)

	# 下部コントロールバー
	var bottom_margin := MarginContainer.new()
	bottom_margin.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	bottom_margin.offset_top = -62
	bottom_margin.add_theme_constant_override("margin_left", 18)
	bottom_margin.add_theme_constant_override("margin_right", 18)
	bottom_margin.add_theme_constant_override("margin_bottom", 16)
	bottom_margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui_root.add_child(bottom_margin)
	_bottom_bar = bottom_margin

	var bar_hb := HBoxContainer.new()
	bar_hb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bottom_margin.add_child(bar_hb)

	var left_grp := HBoxContainer.new()
	left_grp.add_theme_constant_override("separation", 7)
	left_grp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar_hb.add_child(left_grp)

	var hint := Label.new()
	hint.text = "ドラッグで見回す"
	hint.add_theme_font_size_override("font_size", 11)
	hint.add_theme_color_override("font_color", Color(0.77, 0.86, 1.0, 0.72))
	left_grp.add_child(hint)

	var modes := [
		["auto", "▶ 自動遊泳"],
		["twilight", "◈ 中層トワイライト"],
		["canyon", "▲ 大陸棚斜面"],
		["seep", "✦ 生物発光帯"],
	]
	for md in modes:
		var mid: String = md[0]
		var btn := Button.new()
		btn.text = md[1]
		btn.pressed.connect(func() -> void:
			_on_user_activity()
			set_mode(mid, false)
		)
		left_grp.add_child(btn)
		_mode_buttons[mid] = btn

	var right_grp := HBoxContainer.new()
	right_grp.add_theme_constant_override("separation", 7)
	bar_hb.add_child(right_grp)

	_guide_btn = Button.new()
	_guide_btn.text = "◉ 生き物ガイド"
	_guide_btn.pressed.connect(func() -> void:
		_on_user_activity()
		set_guide_visible(not _guide.is_guide_enabled())
	)
	right_grp.add_child(_guide_btn)

	_sound_btn = Button.new()
	_sound_btn.text = "♪ サウンド OFF"
	_sound_btn.pressed.connect(func() -> void:
		_on_user_activity()
		var next_on := not _audio.is_sound_enabled()
		_audio.set_sound_enabled(next_on)
		_sound_btn.text = "♪ サウンド ON" if next_on else "♪ サウンド OFF"
		if next_on:
			_sound_btn.add_theme_stylebox_override("normal", OceanTheme.make_active_button_style(Color("#7ca8ff")))
		else:
			_sound_btn.remove_theme_stylebox_override("normal")
	)
	right_grp.add_child(_sound_btn)

	var fs_btn := Button.new()
	fs_btn.text = "⛶ 全画面"
	fs_btn.pressed.connect(func() -> void:
		_on_user_activity()
		var cur_mode := DisplayServer.window_get_mode()
		if cur_mode == DisplayServer.WINDOW_MODE_FULLSCREEN:
			DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
		else:
			DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
	)
	right_grp.add_child(fs_btn)

	var back_btn := Button.new()
	back_btn.text = "⊞ 海域選択"
	back_btn.pressed.connect(func() -> void:
		get_tree().change_scene_to_file("res://scenes/portal.tscn")
	)
	right_grp.add_child(back_btn)


func _fade_intro_after_delay() -> void:
	var tw := create_tween()
	tw.tween_interval(3.4)
	tw.tween_property(_intro_overlay, "modulate:a", 0.0, 2.2)
	tw.tween_callback(func() -> void: _intro_overlay.visible = false)


func hide_intro_now() -> void:
	if _intro_overlay != null:
		_intro_overlay.visible = false


func _on_user_activity() -> void:
	_idle_timer = 0.0
	if _hud_faded:
		_hud_faded = false
		if _zone_info_panel != null:
			_zone_info_panel.modulate.a = 1.0
		if _bottom_bar != null:
			_bottom_bar.modulate.a = 1.0


func _set_hud_alpha(a: float) -> void:
	var tw := create_tween()
	tw.set_parallel(true)
	if _zone_info_panel != null:
		tw.tween_property(_zone_info_panel, "modulate:a", a, 0.5)
	if _bottom_bar != null:
		tw.tween_property(_bottom_bar, "modulate:a", a, 0.5)


func set_mode(mode_id: String, snap: bool = false) -> void:
	if not ZONE_DESCRIPTIONS.has(mode_id):
		return
	if _camera != null:
		_camera.set_mode(mode_id, snap)
	if _zone_info_label != null:
		_zone_info_label.text = ZONE_DESCRIPTIONS[mode_id]
	for mid in _mode_buttons:
		var btn: Button = _mode_buttons[mid]
		if mid == mode_id:
			btn.add_theme_stylebox_override("normal", OceanTheme.make_active_button_style(Color("#7ca8ff")))
		else:
			btn.remove_theme_stylebox_override("normal")
	_on_user_activity()


func set_guide_visible(on: bool) -> void:
	if _guide != null:
		_guide.set_guide_enabled(on)
	if _guide_btn != null:
		if on:
			_guide_btn.add_theme_stylebox_override("normal", OceanTheme.make_active_button_style(Color("#7ca8ff")))
		else:
			_guide_btn.remove_theme_stylebox_override("normal")
	_on_user_activity()
