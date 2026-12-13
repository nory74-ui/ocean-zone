class_name SurugaParticlesV2
extends Node3D

## Photorealistic Forward+ GPUParticles3D Underwater Particle Systems:
##   1. MarineSnowFine: dense micro-detritus catching ROV SpotLight3D beams
##   2. MarineSnowFlocs: larger irregular sinking organic flocs with depth-faded soft bokeh
##   3. MethanePlumes: delicate rising 1–2.5 cm shimmering oblate methane bubble streams

const MARINE_SNOW_SHADER := preload("res://shaders/v2/marine_snow_v2.gdshader")
const BUBBLE_SHADER := preload("res://shaders/v2/methane_bubble_v2.gdshader")

var _snow_fine: GPUParticles3D
var _snow_flocs: GPUParticles3D
var _plumes_root: Node3D


func _ready() -> void:
	_build_marine_snow()
	_build_methane_plumes()


func _process(_delta: float) -> void:
	var cam: Camera3D = get_viewport().get_camera_3d()
	if cam != null:
		var target_pos: Vector3 = cam.global_position
		if _snow_fine != null:
			_snow_fine.global_position = target_pos
		if _snow_flocs != null:
			_snow_flocs.global_position = target_pos


func _build_marine_snow() -> void:
	var grad := Gradient.new()
	grad.offsets = PackedFloat32Array([0.0, 0.14, 0.84, 1.0])
	grad.colors = PackedColorArray([
		Color(0.85, 0.90, 0.92, 0.0),
		Color(0.92, 0.95, 0.96, 1.0),
		Color(0.88, 0.92, 0.94, 0.95),
		Color(0.80, 0.86, 0.90, 0.0),
	])
	var grad_tex := GradientTexture1D.new()
	grad_tex.gradient = grad

	# 1. Fine suspended micro-detritus
	var fine_proc := ParticleProcessMaterial.new()
	fine_proc.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	fine_proc.emission_box_extents = Vector3(15.0, 10.0, 15.0)
	fine_proc.direction = Vector3(0.18, -1.0, 0.12)
	fine_proc.spread = 28.0
	fine_proc.gravity = Vector3(0.015, -0.028, 0.008)
	fine_proc.initial_velocity_min = 0.02
	fine_proc.initial_velocity_max = 0.08
	fine_proc.turbulence_enabled = true
	fine_proc.turbulence_noise_strength = 0.14
	fine_proc.turbulence_noise_scale = 3.2
	fine_proc.turbulence_noise_speed_random = 0.25
	fine_proc.scale_min = 0.014
	fine_proc.scale_max = 0.036
	fine_proc.color_ramp = grad_tex

	var fine_mat := ShaderMaterial.new()
	fine_mat.shader = MARINE_SNOW_SHADER
	fine_mat.set_shader_parameter("opacity", 0.52)
	fine_mat.set_shader_parameter("near_fade_start", 0.55)
	fine_mat.set_shader_parameter("near_fade_end", 1.75)
	fine_mat.set_shader_parameter("far_fade_start", 12.0)
	fine_mat.set_shader_parameter("far_fade_end", 24.0)

	var quad_fine := QuadMesh.new()
	quad_fine.size = Vector2(1.0, 1.0)
	quad_fine.material = fine_mat

	_snow_fine = GPUParticles3D.new()
	_snow_fine.name = "MarineSnowFine"
	_snow_fine.amount = 1400
	_snow_fine.lifetime = 14.0
	_snow_fine.preprocess = 14.0
	_snow_fine.process_material = fine_proc
	_snow_fine.draw_pass_1 = quad_fine
	_snow_fine.visibility_aabb = AABB(Vector3(-22, -16, -22), Vector3(44, 32, 44))
	_snow_fine.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_snow_fine)

	# 2. Larger organic marine-snow flocs
	var floc_proc := ParticleProcessMaterial.new()
	floc_proc.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	floc_proc.emission_box_extents = Vector3(12.0, 8.5, 12.0)
	floc_proc.direction = Vector3(0.22, -1.0, -0.08)
	floc_proc.spread = 22.0
	floc_proc.gravity = Vector3(0.012, -0.048, 0.006)
	floc_proc.initial_velocity_min = 0.03
	floc_proc.initial_velocity_max = 0.10
	floc_proc.turbulence_enabled = true
	floc_proc.turbulence_noise_strength = 0.20
	floc_proc.turbulence_noise_scale = 2.4
	floc_proc.scale_min = 0.038
	floc_proc.scale_max = 0.082
	floc_proc.color_ramp = grad_tex

	var floc_mat := ShaderMaterial.new()
	floc_mat.shader = MARINE_SNOW_SHADER
	floc_mat.set_shader_parameter("snow_albedo", Vector3(0.76, 0.77, 0.70))
	floc_mat.set_shader_parameter("snow_backlight", Vector3(0.46, 0.56, 0.62))
	floc_mat.set_shader_parameter("opacity", 0.38)
	floc_mat.set_shader_parameter("near_fade_start", 0.85)
	floc_mat.set_shader_parameter("near_fade_end", 2.2)
	floc_mat.set_shader_parameter("far_fade_start", 10.0)
	floc_mat.set_shader_parameter("far_fade_end", 20.0)

	var quad_floc := QuadMesh.new()
	quad_floc.size = Vector2(1.0, 1.0)
	quad_floc.material = floc_mat

	_snow_flocs = GPUParticles3D.new()
	_snow_flocs.name = "MarineSnowFlocs"
	_snow_flocs.amount = 340
	_snow_flocs.lifetime = 16.0
	_snow_flocs.preprocess = 16.0
	_snow_flocs.process_material = floc_proc
	_snow_flocs.draw_pass_1 = quad_floc
	_snow_flocs.visibility_aabb = AABB(Vector3(-18, -12, -18), Vector3(36, 24, 36))
	_snow_flocs.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_snow_flocs)


func _build_methane_plumes() -> void:
	_plumes_root = Node3D.new()
	_plumes_root.name = "MethanePlumes"
	add_child(_plumes_root)

	var bubble_mat := ShaderMaterial.new()
	bubble_mat.shader = BUBBLE_SHADER

	# Delicate 1–2.5 cm realistic cold-seep methane bubbles (never huge opaque soap-balls!)
	var sphere := SphereMesh.new()
	sphere.radius = 0.010
	sphere.height = 0.020
	sphere.radial_segments = 10
	sphere.rings = 6
	sphere.material = bubble_mat

	var fade_grad := Gradient.new()
	fade_grad.offsets = PackedFloat32Array([0.0, 0.05, 0.76, 1.0])
	fade_grad.colors = PackedColorArray([
		Color(1.0, 1.0, 1.0, 0.0),
		Color(1.0, 1.0, 1.0, 1.0),
		Color(1.0, 1.0, 1.0, 0.80),
		Color(1.0, 1.0, 1.0, 0.0),
	])
	var fade_tex := GradientTexture1D.new()
	fade_tex.gradient = fade_grad

	var vents: PackedVector3Array = SurugaHeightQuery.get_vent_positions()
	for i in range(vents.size()):
		var vp: Vector3 = vents[i]
		var proc := ParticleProcessMaterial.new()
		proc.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
		proc.emission_sphere_radius = 0.12 if i == 0 else 0.08
		proc.direction = Vector3(0.05, 1.0, -0.03)
		proc.spread = 8.0
		proc.gravity = Vector3(0.03, 0.24, -0.02)
		proc.initial_velocity_min = 0.45
		proc.initial_velocity_max = 0.88
		proc.damping_min = 0.10
		proc.damping_max = 0.22
		proc.turbulence_enabled = true
		proc.turbulence_noise_strength = 0.18
		proc.turbulence_noise_scale = 2.4
		proc.scale_min = 0.45
		proc.scale_max = 1.25 if i == 0 else 1.05
		proc.color_ramp = fade_tex

		var plume := GPUParticles3D.new()
		plume.name = "MethanePlume_%02d" % i
		plume.position = vp + Vector3(0.0, 0.44 if i == 0 else 0.28, 0.0)
		plume.amount = 56 if i == 0 else 32
		plume.lifetime = 8.0
		plume.preprocess = 8.0
		plume.process_material = proc
		plume.draw_pass_1 = sphere
		plume.visibility_aabb = AABB(Vector3(-3.0, -0.5, -3.0), Vector3(6.0, 14.0, 6.0))
		plume.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_plumes_root.add_child(plume)
