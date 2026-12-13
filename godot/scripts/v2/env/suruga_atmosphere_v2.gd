class_name SurugaAtmosphereV2
extends Node3D

## Godot 4.8 Forward+ Photorealistic Deep-Sea Atmosphere, Pelagic Sky Gradient,
## Volumetric Fog, Depth-Reactive Beer-Lambert Optics, Twilight Caustic Projectors & Seep Bounce.

const FOG_SHADER := preload("res://shaders/v2/underwater_fog_v2.gdshader")
const PELAGIC_SKY_SHADER := preload("res://shaders/v2/pelagic_sky_v2.gdshader")

const SUN_DIR := Vector3(-0.22, 0.94, -0.25)

var world_env: WorldEnvironment
var env: Environment
var sky_mat: ShaderMaterial
var twilight_sun: DirectionalLight3D
var abyssal_fill: DirectionalLight3D
var caustic_projector: SpotLight3D
var caustic_projector_b: SpotLight3D
var seep_lights: Array[OmniLight3D] = []
var _seep_base_energies: PackedFloat32Array = PackedFloat32Array()
var _time: float = 0.0

var lighting_root: Node3D


func _ready() -> void:
	if lighting_root == null:
		var root_node: Node = get_parent().get_parent() if get_parent() != null else null
		if root_node != null and root_node.has_node("LightingRoot"):
			lighting_root = root_node.get_node("LightingRoot")
		else:
			lighting_root = self
	_build_world_environment()
	_build_fog_volumes()
	_build_lighting()


func _process(delta: float) -> void:
	_time += delta

	# Modulate deep-sea atmosphere smoothly across 220 m (twilight) -> 840 m (cold-seep abyss)
	var cam: Camera3D = get_viewport().get_camera_3d()
	var cam_y: float = cam.global_position.y if cam != null else 8.0
	var depth_t: float = clampf((20.0 - cam_y) / 28.0, 0.0, 1.0)

	if sky_mat != null:
		sky_mat.set_shader_parameter("depth_t", depth_t)

	if env != null:
		# Rich deep-ocean pelagic indigo-blue in twilight -> moody dark midnight abyss in cold-seep basin
		env.ambient_light_color = Color(0.068, 0.175, 0.310).lerp(Color(0.018, 0.044, 0.078), depth_t)
		env.ambient_light_energy = lerpf(0.72, 0.24, depth_t)
		env.volumetric_fog_albedo = Color(0.135, 0.355, 0.560).lerp(Color(0.032, 0.082, 0.132), depth_t)
		env.volumetric_fog_emission = Color(0.016, 0.056, 0.112).lerp(Color(0.002, 0.006, 0.012), depth_t)
		env.volumetric_fog_density = lerpf(0.013, 0.021, depth_t)

	if twilight_sun != null:
		# Clearly illuminates oarfish, schools & twilight shafts from above even with ROV LED OFF
		twilight_sun.light_energy = lerpf(1.65, 0.22, pow(depth_t, 0.72))

	if caustic_projector != null:
		caustic_projector.light_energy = lerpf(3.4, 0.40, pow(depth_t, 0.72))
		var drift_a := Vector3(sin(_time * 0.24) * 1.8, 0.0, cos(_time * 0.19) * 1.8)
		caustic_projector.position = Vector3(-4.5, 29.0, -2.5) + drift_a
		caustic_projector.rotation.z = _time * 0.045

	if caustic_projector_b != null:
		caustic_projector_b.light_energy = lerpf(2.5, 0.28, pow(depth_t, 0.75))
		var drift_b := Vector3(cos(_time * 0.21) * 2.1, 0.0, sin(_time * 0.27) * 1.9)
		caustic_projector_b.position = Vector3(-1.5, 29.5, 1.5) + drift_b
		caustic_projector_b.rotation.z = -_time * 0.038

	for i in range(seep_lights.size()):
		var l: OmniLight3D = seep_lights[i]
		if l != null:
			var base_e: float = _seep_base_energies[i]
			l.light_energy = base_e * (0.86 + 0.14 * sin(_time * (1.1 + float(i) * 0.37) + float(i) * 2.1))


func _build_world_environment() -> void:
	sky_mat = ShaderMaterial.new()
	sky_mat.shader = PELAGIC_SKY_SHADER
	sky_mat.set_shader_parameter("depth_t", 0.35)
	sky_mat.set_shader_parameter("sun_dir", SUN_DIR.normalized())

	var sky := Sky.new()
	sky.sky_material = sky_mat
	sky.radiance_size = Sky.RADIANCE_SIZE_128

	env = Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = sky

	# Balanced deep-sea ambient lighting (readable twilight blue -> dramatic dark abyss)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.045, 0.115, 0.205)
	env.ambient_light_energy = 0.45
	# Subtle sky reflections allow metallic guanine fish scales (Oarfish/Kinmedai) to shimmer realistically!
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY

	# ACES Filmic documentary tonemapping
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_exposure = 1.08
	env.tonemap_white = 6.0

	# True Godot 4.8 Forward+ Volumetric Fog with strong forward Mie anisotropy
	env.volumetric_fog_enabled = true
	env.volumetric_fog_density = 0.016
	env.volumetric_fog_albedo = Color(0.085, 0.225, 0.360)
	env.volumetric_fog_emission = Color(0.008, 0.028, 0.056)
	env.volumetric_fog_emission_energy = 1.0
	env.volumetric_fog_gi_inject = 0.25
	env.volumetric_fog_anisotropy = 0.72
	env.volumetric_fog_length = 72.0
	env.volumetric_fog_detail_spread = 1.45
	env.volumetric_fog_ambient_inject = 0.16
	env.volumetric_fog_temporal_reprojection_enabled = true
	env.volumetric_fog_temporal_reprojection_amount = 0.88

	# SSAO enabled for crisp benthic grounding; SSIL disabled for 45-60 FPS on Apple M1
	env.ssao_enabled = true
	env.ssao_radius = 1.4
	env.ssao_intensity = 1.9
	env.ssao_power = 1.4
	env.ssao_detail = 0.55
	env.ssao_horizon = 0.08
	env.ssao_light_affect = 0.25

	env.ssil_enabled = false

	# Subtle HDR Glow STRICTLY reserved for true bioluminescence (HDR threshold > 1.15)
	env.glow_enabled = true
	env.glow_normalized = true
	env.glow_intensity = 0.45
	env.glow_strength = 0.90
	env.glow_bloom = 0.08
	env.glow_blend_mode = Environment.GLOW_BLEND_MODE_ADDITIVE
	env.glow_hdr_threshold = 1.18
	env.glow_hdr_scale = 2.0
	env.glow_hdr_luminance_cap = 12.0

	env.adjustment_enabled = true
	env.adjustment_brightness = 1.02
	env.adjustment_contrast = 1.06
	env.adjustment_saturation = 1.05

	world_env = WorldEnvironment.new()
	world_env.name = "WorldEnvironment"
	world_env.environment = env
	add_child(world_env)


func _build_fog_volumes() -> void:
	# 1. Global depth-stratified Beer-Lambert pelagic water volume
	var pelagic_mat := ShaderMaterial.new()
	pelagic_mat.shader = FOG_SHADER
	pelagic_mat.set_shader_parameter("volume_mode", 0)
	pelagic_mat.set_shader_parameter("base_density", 0.010)
	pelagic_mat.set_shader_parameter("shallow_albedo", Vector3(0.12, 0.34, 0.56))
	pelagic_mat.set_shader_parameter("deep_albedo", Vector3(0.024, 0.062, 0.105))
	pelagic_mat.set_shader_parameter("time_scale", 0.35)

	var pelagic_vol := FogVolume.new()
	pelagic_vol.name = "PelagicFogVolume"
	pelagic_vol.shape = RenderingServer.FOG_VOLUME_SHAPE_BOX
	pelagic_vol.size = Vector3(110.0, 56.0, 110.0)
	pelagic_vol.position = Vector3(2.0, 8.0, 0.0)
	pelagic_vol.material = pelagic_mat
	add_child(pelagic_vol)

	# 2. Animated volumetric twilight downwelling light curtains (crepuscular rays)
	var shaft_mat := ShaderMaterial.new()
	shaft_mat.shader = FOG_SHADER
	shaft_mat.set_shader_parameter("volume_mode", 1)
	shaft_mat.set_shader_parameter("base_density", 0.032)
	shaft_mat.set_shader_parameter("shaft_tint", Vector3(0.24, 0.64, 0.95))
	shaft_mat.set_shader_parameter("shaft_emission_strength", 0.165)
	shaft_mat.set_shader_parameter("sun_dir", SUN_DIR.normalized())
	shaft_mat.set_shader_parameter("time_scale", 0.50)

	var shaft_vol := FogVolume.new()
	shaft_vol.name = "TwilightCausticFogVolume"
	shaft_vol.shape = RenderingServer.FOG_VOLUME_SHAPE_BOX
	shaft_vol.size = Vector3(44.0, 28.0, 40.0)
	shaft_vol.position = Vector3(-3.0, 16.5, 0.0)
	shaft_vol.material = shaft_mat
	add_child(shaft_vol)

	# 3. Localized cold-seep methane / mineral turbid haze over the trough vents
	var seep_mat := ShaderMaterial.new()
	seep_mat.shader = FOG_SHADER
	seep_mat.set_shader_parameter("volume_mode", 2)
	seep_mat.set_shader_parameter("base_density", 0.030)
	seep_mat.set_shader_parameter("deep_albedo", Vector3(0.024, 0.058, 0.082))
	seep_mat.set_shader_parameter("time_scale", 0.60)

	var seep_vol := FogVolume.new()
	seep_vol.name = "SeepHazeFogVolume"
	seep_vol.shape = RenderingServer.FOG_VOLUME_SHAPE_BOX
	seep_vol.size = Vector3(15.0, 9.0, 13.0)
	seep_vol.position = Vector3(14.0, -5.0, -1.2)
	seep_vol.material = seep_mat
	add_child(seep_vol)


func _build_lighting() -> void:
	# 1. Real downwelling twilight sunlight from above (sole directional shadow caster)
	twilight_sun = DirectionalLight3D.new()
	twilight_sun.name = "TwilightSunLight"
	twilight_sun.light_color = Color(0.42, 0.78, 1.0)
	twilight_sun.light_energy = 1.15
	twilight_sun.light_volumetric_fog_energy = 2.4
	twilight_sun.shadow_enabled = true
	twilight_sun.shadow_bias = 0.06
	twilight_sun.shadow_normal_bias = 1.2
	twilight_sun.shadow_blur = 2.0
	twilight_sun.directional_shadow_max_distance = 58.0
	twilight_sun.directional_shadow_blend_splits = true
	lighting_root.add_child(twilight_sun)
	twilight_sun.look_at_from_position(SUN_DIR.normalized() * 25.0, Vector3.ZERO, Vector3.UP)

	# 2. Soft pelagic upward scatter fill (shadow OFF)
	abyssal_fill = DirectionalLight3D.new()
	abyssal_fill.name = "AbyssalFillLight"
	abyssal_fill.light_color = Color(0.14, 0.34, 0.52)
	abyssal_fill.light_energy = 0.16
	abyssal_fill.light_volumetric_fog_energy = 0.25
	abyssal_fill.shadow_enabled = false
	lighting_root.add_child(abyssal_fill)
	abyssal_fill.look_at_from_position(Vector3(6.0, -18.0, 8.0), Vector3.ZERO, Vector3.UP)

	# 3. Dual counter-drifting procedural Voronoi optical caustic light projectors (shadow OFF)
	var cookie_tex_a: ImageTexture = _create_caustic_cookie_texture(128, 7, 101)
	var cookie_tex_b: ImageTexture = _create_caustic_cookie_texture(128, 10, 307)

	caustic_projector = SpotLight3D.new()
	caustic_projector.name = "TwilightCausticProjectorA"
	caustic_projector.light_color = Color(0.42, 0.84, 1.0)
	caustic_projector.light_energy = 2.6
	caustic_projector.light_volumetric_fog_energy = 1.4
	caustic_projector.spot_range = 52.0
	caustic_projector.spot_angle = 46.0
	caustic_projector.spot_angle_attenuation = 0.65
	caustic_projector.spot_attenuation = 1.15
	caustic_projector.shadow_enabled = false
	lighting_root.add_child(caustic_projector)
	caustic_projector.light_projector = cookie_tex_a
	caustic_projector.look_at_from_position(Vector3(-4.5, 29.0, -2.5), Vector3(-2.5, 2.0, 0.5), Vector3.FORWARD)

	caustic_projector_b = SpotLight3D.new()
	caustic_projector_b.name = "TwilightCausticProjectorB"
	caustic_projector_b.light_color = Color(0.32, 0.74, 0.98)
	caustic_projector_b.light_energy = 1.9
	caustic_projector_b.light_volumetric_fog_energy = 1.0
	caustic_projector_b.spot_range = 48.0
	caustic_projector_b.spot_angle = 44.0
	caustic_projector_b.spot_angle_attenuation = 0.70
	caustic_projector_b.spot_attenuation = 1.20
	caustic_projector_b.shadow_enabled = false
	lighting_root.add_child(caustic_projector_b)
	caustic_projector_b.light_projector = cookie_tex_b
	caustic_projector_b.look_at_from_position(Vector3(-1.5, 29.5, 1.5), Vector3(-1.0, 2.0, 0.0), Vector3.FORWARD)

	# 4. Subtle cold-seep bioluminescent/chemosynthetic bounce accents (all shadow OFF for FPS)
	var bounce_root := Node3D.new()
	bounce_root.name = "SeepBounceLights"
	lighting_root.add_child(bounce_root)

	var vents: PackedVector3Array = SurugaHeightQuery.get_vent_positions()
	var bounce_colors: Array[Color] = [
		Color(0.24, 0.72, 0.88),
		Color(0.30, 0.66, 0.78),
		Color(0.42, 0.68, 0.82),
	]
	var bounce_energies: Array[float] = [0.75, 0.45, 0.48]

	for i in range(mini(vents.size(), bounce_colors.size())):
		var omni := OmniLight3D.new()
		omni.name = "SeepBounceLight_%02d" % i
		omni.position = vents[i] + Vector3(0.0, 1.55, 0.0)
		omni.light_color = bounce_colors[i]
		omni.light_energy = bounce_energies[i]
		omni.light_volumetric_fog_energy = 2.0
		omni.omni_range = 10.0 if i == 0 else 7.5
		omni.omni_attenuation = 1.55
		omni.shadow_enabled = false
		bounce_root.add_child(omni)
		seep_lights.append(omni)
		_seep_base_energies.append(bounce_energies[i])


func _create_caustic_cookie_texture(tex_size: int, cells: int, seed_val: int) -> ImageTexture:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_val
	var pts := PackedVector2Array()
	pts.resize(cells * cells)
	for cy in range(cells):
		for cx in range(cells):
			pts[cy * cells + cx] = Vector2(
				float(cx) + rng.randf_range(0.14, 0.86),
				float(cy) + rng.randf_range(0.14, 0.86)
			)

	var img := Image.create(tex_size, tex_size, false, Image.FORMAT_RGB8)
	var inv_size: float = 1.0 / float(tex_size)
	for py in range(tex_size):
		var v: float = (float(py) + 0.5) * inv_size
		var gy: float = v * float(cells)
		var icy: int = int(floor(gy))
		for px in range(tex_size):
			var u: float = (float(px) + 0.5) * inv_size
			var gx: float = u * float(cells)
			var icx: int = int(floor(gx))

			var d1: float = 8.0
			var d2: float = 8.0
			for oy in range(-1, 2):
				var ny: int = posmod(icy + oy, cells)
				var wrap_y: float = float(icy + oy - ny)
				for ox in range(-1, 2):
					var nx: int = posmod(icx + ox, cells)
					var wrap_x: float = float(icx + ox - nx)
					var pt: Vector2 = pts[ny * cells + nx] + Vector2(wrap_x, wrap_y)
					var dist: float = Vector2(gx - pt.x, gy - pt.y).length()
					if dist < d1:
						d2 = d1
						d1 = dist
					elif dist < d2:
						d2 = dist

			var edge: float = clampf(1.0 - (d2 - d1) * 2.15, 0.0, 1.0)
			var ridge: float = pow(edge, 2.8)
			var rad: float = Vector2(u - 0.5, v - 0.5).length() * 2.0
			var vig: float = 1.0 - smoothstep(0.55, 1.0, rad)
			var lum: float = (0.12 + ridge * 0.88) * vig
			img.set_pixel(px, py, Color(lum * 0.54, lum * 0.88, lum, 1.0))

	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)
