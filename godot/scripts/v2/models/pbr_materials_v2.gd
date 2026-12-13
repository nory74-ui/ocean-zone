class_name CreaturePBRMaterialsV2
extends RefCounted
## Forward+ PBR Material Library for Suruga Bay V2 Deep-Sea Creatures.
##
## Strictly obeys architecture_spec.md & biomechanics_spec.md:
## - NEVER uses `unshaded` — every tissue, chitin shell, fin, cornea, and ctene strip responds
##   to real DirectionalLight3D, ROV SpotLight3D, shadows, SSAO, SSIL, and Volumetric Fog.
## - Keeps standard albedo luminance < 1.0 (ACES Filmic + Glow HDR threshold 1.18).
## - Reserves HDR EMISSION (> 1.5) strictly for genuine bioluminescent organs.
## - Comb jelly ctene rows separate light-driven structural rainbow diffraction (in `void light()`)
##   from true 490 nm blue-green bioluminescence (`biolum_pulse`).

const TEX_DIR := "res://assets/models/textures/"

static var _tex_cache: Dictionary = {}
static var _mat_cache: Dictionary = {}
static var _glass_shader: Shader = null
static var _ctene_shader: Shader = null


static func _load_tex(filename: String) -> Texture2D:
	if _tex_cache.has(filename):
		return _tex_cache[filename]
	var path := TEX_DIR + filename
	var tex: Texture2D = null
	if ResourceLoader.exists(path):
		tex = load(path) as Texture2D
	_tex_cache[filename] = tex
	return tex


static func clear_cache() -> void:
	_tex_cache.clear()
	_mat_cache.clear()
	_glass_shader = null
	_ctene_shader = null


static func _std_base(
	albedo: Color,
	roughness: float,
	metallic: float = 0.0,
	clearcoat: float = 0.75,
	cc_rough: float = 0.14
) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_PER_PIXEL
	m.albedo_color = albedo
	m.roughness = roughness
	m.metallic = metallic
	m.metallic_specular = 0.65
	if clearcoat > 0.01:
		m.clearcoat_enabled = true
		m.clearcoat = clearcoat
		m.clearcoat_roughness = cc_rough
	return m


static func _apply_maps(m: StandardMaterial3D, alb_file: String, nor_file: String = "", rough_file: String = "", normal_scale: float = 1.0) -> void:
	if not alb_file.is_empty():
		var ta := _load_tex(alb_file)
		if ta != null:
			m.albedo_texture = ta
	if not nor_file.is_empty():
		var tn := _load_tex(nor_file)
		if tn != null:
			m.normal_enabled = true
			m.normal_texture = tn
			m.normal_scale = normal_scale
	if not rough_file.is_empty():
		var tr := _load_tex(rough_file)
		if tr != null:
			m.roughness_texture = tr
			m.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_RED


static func _apply_sss(m: StandardMaterial3D, strength: float, backlight_col: Color = Color(0, 0, 0, 0)) -> void:
	m.subsurf_scatter_enabled = true
	m.subsurf_scatter_strength = strength
	m.subsurf_scatter_skin_mode = false
	if backlight_col.a > 0.01:
		m.backlight_enabled = true
		m.backlight = Color(backlight_col.r, backlight_col.g, backlight_col.b, 1.0)


static func _make_fin_mat(tint: Color, alpha: float, backlight: Color, sss: float = 0.40) -> StandardMaterial3D:
	var m := _std_base(Color(tint.r, tint.g, tint.b, alpha), 0.28, 0.02, 0.45, 0.20)
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	var ta := _load_tex("fin_rays_rgba.png")
	if ta != null:
		m.albedo_texture = ta
	var tn := _load_tex("fin_rays_normal.png")
	if tn != null:
		m.normal_enabled = true
		m.normal_texture = tn
		m.normal_scale = 0.55
	_apply_sss(m, sss, backlight)
	m.rim_enabled = true
	m.rim = 0.16
	m.rim_tint = 0.35
	return m


static func _get_comb_glass_shader() -> Shader:
	if _glass_shader != null:
		return _glass_shader
	_glass_shader = Shader.new()
	_glass_shader.code = """shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_disabled;

uniform vec4 body_tint : source_color = vec4(0.76, 0.90, 1.0, 1.0);
uniform float base_alpha : hint_range(0.02, 0.45) = 0.08;
uniform float rim_alpha : hint_range(0.2, 0.95) = 0.62;
uniform float biolum_glow : hint_range(0.0, 1.0) = 0.0;

void fragment() {
	float ndotv = clamp(abs(dot(normalize(NORMAL), normalize(VIEW))), 0.0, 1.0);
	float fresnel = pow(1.0 - ndotv, 2.4);
	ALBEDO = mix(body_tint.rgb * 0.72, vec3(0.86, 0.95, 1.0), fresnel);
	ROUGHNESS = 0.05;
	METALLIC = 0.0;
	SPECULAR = 0.85;
	CLEARCOAT = 1.0;
	CLEARCOAT_ROUGHNESS = 0.04;
	ALPHA = clamp(mix(base_alpha, rim_alpha, fresnel), 0.04, 0.82);
	// Subtle internal scatter from meridional canal bioluminescence during defense wave
	EMISSION = vec3(0.06, 0.72, 0.68) * (biolum_glow * 0.55 * (0.35 + 0.65 * fresnel));
}
"""
	return _glass_shader


static func _get_comb_ctene_shader() -> Shader:
	if _ctene_shader != null:
		return _ctene_shader
	_ctene_shader = Shader.new()
	_ctene_shader.code = """shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_disabled;

uniform float wave_phase = 0.0;
uniform float wave_freq = 2.4;
uniform float biolum_pulse : hint_range(0.0, 1.0) = 0.0;
uniform float biolum_wave_pos : hint_range(-0.5, 1.5) = 0.5;

varying vec2 v_uv;

vec3 spectral_rainbow(float t) {
	// Smooth diffraction-grating spectrum: violet -> blue -> cyan -> green -> gold -> crimson
	vec3 a = vec3(0.50, 0.50, 0.50);
	vec3 b = vec3(0.50, 0.50, 0.50);
	vec3 c = vec3(1.00, 1.00, 1.00);
	vec3 d = vec3(0.00, 0.33, 0.67);
	return clamp(a + b * cos(6.2831853 * (c * t + d)), 0.0, 1.0);
}

void vertex() {
	v_uv = UV;
}

void fragment() {
	// Discrete comb plate striations along longitudinal UV.y (aboral 0 -> oral 1)
	float plate_stripe = 0.5 + 0.5 * sin(v_uv.y * 190.0);
	float edge_fade = sin(clamp(v_uv.x, 0.0, 1.0) * 3.14159265);
	float wave = sin(v_uv.y * wave_freq * 6.2831853 - wave_phase);

	ALBEDO = vec3(0.42, 0.56, 0.66) * (0.65 + 0.35 * plate_stripe);
	ROUGHNESS = 0.14;
	METALLIC = 0.25;
	SPECULAR = 0.85;
	CLEARCOAT = 1.0;
	CLEARCOAT_ROUGHNESS = 0.06;
	ALPHA = clamp(edge_fade * (0.34 + 0.42 * plate_stripe + 0.24 * max(0.0, wave) + biolum_pulse * 0.32), 0.0, 0.95);

	// TRUE BIOLUMINESCENCE CHANNEL ONLY: 490 nm blue-green photoprotein defense wave!
	float dist_wave = abs(v_uv.y - biolum_wave_pos);
	float wave_env = exp(-dist_wave * dist_wave * 10.0) * 0.75 + 0.25;
	float bio_band = (0.55 + 0.45 * (0.5 + 0.5 * wave)) * wave_env * biolum_pulse;
	EMISSION = vec3(0.08, 0.92, 0.85) * (bio_band * 3.4 * edge_fade);
}

void light() {
	// Standard lit response + STRICTLY LIGHT-REACTIVE structural rainbow diffraction!
	// Vanishes completely to zero when ATTENUATION * LIGHT_COLOR is zero (pitch dark water).
	vec3 n = normalize(NORMAL);
	vec3 l = normalize(LIGHT);
	vec3 v = normalize(VIEW);
	float ndotl = abs(dot(n, l));
	vec3 h = normalize(l + v);
	float ndoth = max(dot(n, h), 0.0);

	float wave_phase_local = v_uv.y * wave_freq * 6.2831853 - wave_phase;
	float cilia_tilt = 0.5 + 0.5 * sin(wave_phase_local);
	float plate_mask = 0.55 + 0.45 * sin(v_uv.y * 190.0);
	float edge_fade = sin(clamp(v_uv.x, 0.0, 1.0) * 3.14159265);

	// Grating phase shifts with viewing angle + metachronal cilia tilt
	float grating_t = fract(v_uv.y * wave_freq - wave_phase / 6.2831853 + dot(n, v) * 0.45 + dot(n, l) * 0.35);
	vec3 rainbow = spectral_rainbow(grating_t);

	vec3 light_energy = LIGHT_COLOR * ATTENUATION;
	DIFFUSE_LIGHT += ALBEDO * light_energy * (0.35 + 0.65 * ndotl) / 3.14159265;
	// Prismatic specular diffraction flash driven purely by incident light!
	float diff_spec = pow(ndoth, 10.0) * 1.45 + ndotl * 0.75;
	SPECULAR_LIGHT += rainbow * light_energy * diff_spec * (0.35 + 0.95 * cilia_tilt) * plate_mask * edge_fade * 2.2;
}
"""
	return _ctene_shader


static func get_material(mat_name: String, species_id: String, variant_seed: int = 0) -> Material:
	# Unique per-instance materials for dynamic bioluminescence / ctene shader control
	var is_dynamic := (
		mat_name.begins_with("mat_biolum")
		or mat_name == "mat_comb_ctene"
		or mat_name == "mat_comb_glass"
	)
	var is_sakuradai_female := (species_id == "sakuradai" and (variant_seed % 2 == 1) and mat_name == "mat_sakuradai_body")
	var cache_key := "%s::%s::%s" % [species_id, mat_name, "F" if is_sakuradai_female else "M"]

	if not is_dynamic and _mat_cache.has(cache_key):
		return _mat_cache[cache_key]

	var mat: Material = _build_material(mat_name, species_id, is_sakuradai_female)
	if not is_dynamic:
		_mat_cache[cache_key] = mat
	return mat


static func _build_material(mat_name: String, _species_id: String, is_sakuradai_female: bool) -> Material:
	match mat_name:
		# --- SHARED 3D EYE LAYERS ---
		"mat_eye_pupil":
			var m := _std_base(Color(0.012, 0.012, 0.018), 0.05, 0.0, 1.0, 0.04)
			return m
		"mat_eye_cornea":
			var m := _std_base(Color(0.95, 0.98, 1.0, 0.05), 0.02, 0.0, 1.0, 0.02)
			m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			m.metallic_specular = 1.0
			return m
		"mat_eye_iris_gold":
			var m := _std_base(Color(0.86, 0.68, 0.22), 0.14, 0.58, 0.90, 0.06)
			m.rim_enabled = true
			m.rim = 0.25
			m.rim_tint = 0.65
			return m
		"mat_eye_iris_silver":
			var m := _std_base(Color(0.76, 0.82, 0.88), 0.14, 0.52, 0.90, 0.06)
			return m
		"mat_eye_iris_emerald":
			var m := _std_base(Color(0.22, 0.54, 0.38), 0.16, 0.48, 0.90, 0.08)
			return m
		"mat_eye_iris_dark":
			# Realistic dark glossy deep-sea eye (Mendako / Anglerfish — zero cartoon white sclera!)
			var m := _std_base(Color(0.055, 0.052, 0.065), 0.08, 0.08, 1.0, 0.05)
			return m
		"mat_eye_iris_pale":
			var m := _std_base(Color(0.18, 0.20, 0.24), 0.14, 0.12, 0.95, 0.06)
			return m
		"mat_eye_compound":
			var m := _std_base(Color(0.022, 0.022, 0.032), 0.06, 0.15, 1.0, 0.05)
			return m

		# --- 1. OARFISH ---
		"mat_oarfish_body":
			# Gleaming silver-pearl guanine ribbon (moderate metallic so dark abyssal water doesn't reflect pure black!)
			var m := _std_base(Color(0.86, 0.91, 0.96), 0.15, 0.38, 1.0, 0.06)
			_apply_maps(m, "oarfish_albedo.png", "oarfish_normal.png", "oarfish_roughness.png", 0.24)
			m.metallic_specular = 0.92
			m.rim_enabled = true
			m.rim = 0.58
			m.rim_tint = 0.38
			return m
		"mat_oarfish_fin":
			return _make_fin_mat(Color(0.76, 0.14, 0.15), 0.64, Color(0.58, 0.14, 0.14, 1.0), 0.48)
		"mat_oarfish_crest":
			var m := _std_base(Color(0.80, 0.14, 0.15, 0.88), 0.24, 0.04, 0.72, 0.14)
			m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			_apply_sss(m, 0.45, Color(0.60, 0.14, 0.14, 1.0))
			return m

		# --- 2. FRILLED SHARK ---
		"mat_frilled_body":
			var m := _std_base(Color(0.88, 0.84, 0.82), 0.40, 0.04, 0.58, 0.22)
			_apply_maps(m, "frilled_shark_albedo.png", "frilled_shark_normal.png", "frilled_shark_roughness.png", 1.15)
			return m
		"mat_frilled_fin":
			var m := _std_base(Color(0.24, 0.19, 0.18, 0.94), 0.36, 0.04, 0.62, 0.20)
			_apply_maps(m, "", "frilled_shark_normal.png", "", 0.8)
			_apply_sss(m, 0.30, Color(0.45, 0.26, 0.24, 1.0))
			return m
		"mat_frilled_gill":
			var m := _std_base(Color(0.62, 0.22, 0.24), 0.24, 0.0, 0.85, 0.12)
			_apply_sss(m, 0.65, Color(0.75, 0.28, 0.28, 1.0))
			return m
		"mat_mouth_inner":
			return _std_base(Color(0.26, 0.11, 0.13), 0.26, 0.0, 0.80, 0.14)
		"mat_teeth":
			# Translucent smoky-ivory glass deep-sea fangs (never bright white picket fence!)
			var m := _std_base(Color(0.62, 0.58, 0.52, 0.56), 0.14, 0.0, 0.85, 0.08)
			m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			_apply_sss(m, 0.45, Color(0.54, 0.50, 0.44, 1.0))
			return m

		# --- 3. KINMEDAI ---
		"mat_kinmedai_body":
			# Authentic ruby-crimson with fine silky scales & guanine sheen; NEVER faked with emission!
			var m := _std_base(Color(0.92, 0.90, 0.90), 0.22, 0.34, 0.82, 0.12)
			_apply_maps(m, "kinmedai_albedo.png", "kinmedai_normal.png", "kinmedai_roughness.png", 0.42)
			m.rim_enabled = true
			m.rim = 0.24
			m.rim_tint = 0.40
			return m
		"mat_kinmedai_fin":
			return _make_fin_mat(Color(0.72, 0.14, 0.16), 0.62, Color(0.45, 0.14, 0.14, 1.0), 0.38)

		# --- 4. LANTERNFISH ---
		"mat_lanternfish_body":
			var m := _std_base(Color(0.92, 0.95, 0.98), 0.18, 0.74, 0.92, 0.10)
			_apply_maps(m, "lanternfish_albedo.png", "lanternfish_normal.png", "lanternfish_roughness.png", 0.95)
			return m
		"mat_lanternfish_fin":
			return _make_fin_mat(Color(0.52, 0.62, 0.74), 0.52, Color(0.55, 0.72, 0.88, 1.0), 0.40)
		"mat_biolum_cyan":
			var m := _std_base(Color(0.28, 0.86, 1.0), 0.14, 0.0, 0.90, 0.08)
			m.emission_enabled = true
			m.emission = Color(0.18, 0.78, 1.0)
			m.emission_energy_multiplier = 2.6
			return m

		# --- 5. SAKURADAI (with Male/Female Sexual Dimorphism!) ---
		"mat_sakuradai_body":
			var m := _std_base(Color(0.92, 0.90, 0.90), 0.24, 0.26, 0.78, 0.14)
			var alb := "sakuradai_female_albedo.png" if is_sakuradai_female else "sakuradai_albedo.png"
			_apply_maps(m, alb, "sakuradai_normal.png", "sakuradai_roughness.png", 0.42)
			return m
		"mat_sakuradai_fin":
			# Soft delicate translucent rose fins that never blow out white-pink under ROV LED!
			return _make_fin_mat(Color(0.72, 0.34, 0.40), 0.56, Color(0.38, 0.20, 0.24, 1.0), 0.34)

		# --- 6. ANGLERFISH ---
		"mat_angler_body":
			var m := _std_base(Color(0.86, 0.84, 0.86), 0.34, 0.04, 0.72, 0.18)
			_apply_maps(m, "anglerfish_albedo.png", "anglerfish_normal.png", "anglerfish_roughness.png", 1.35)
			return m
		"mat_angler_fin":
			return _make_fin_mat(Color(0.22, 0.18, 0.22), 0.66, Color(0.32, 0.28, 0.36, 1.0), 0.45)
		"mat_biolum_esca":
			var m := _std_base(Color(0.42, 0.94, 0.98), 0.12, 0.0, 0.92, 0.08)
			_apply_sss(m, 0.75, Color(0.35, 0.96, 1.0, 1.0))
			m.emission_enabled = true
			m.emission = Color(0.22, 0.92, 1.0)
			m.emission_energy_multiplier = 3.2
			return m

		# --- 7. JAPANESE SPIDER CRAB ---
		"mat_crab_carapace":
			var m := _std_base(Color(0.92, 0.90, 0.88), 0.42, 0.02, 0.48, 0.24)
			_apply_maps(m, "spider_crab_carapace_albedo.png", "spider_crab_carapace_normal.png", "spider_crab_roughness.png", 0.95)
			return m
		"mat_crab_leg":
			var m := _std_base(Color(0.92, 0.90, 0.88), 0.40, 0.02, 0.50, 0.22)
			_apply_maps(m, "spider_crab_leg_albedo.png", "spider_crab_leg_normal.png", "spider_crab_roughness.png", 0.85)
			return m
		"mat_crab_joint":
			# Muted calcified ochre-tan joint membrane (blends organically with rust/ochre legs — no white pearls!)
			var m := _std_base(Color(0.54, 0.34, 0.22), 0.48, 0.0, 0.36, 0.28)
			return m
		"mat_crab_claw_tip":
			var m := _std_base(Color(0.76, 0.66, 0.54), 0.34, 0.02, 0.58, 0.20)
			return m

		# --- 8. MENDAKO ---
		"mat_mendako_skin":
			# Soft translucent dusty salmon-peach gelatinous dome (#e6967a, velvety wet glow, never candy-apple red!)
			var m := _std_base(Color(0.94, 0.90, 0.88), 0.28, 0.0, 0.42, 0.22)
			_apply_maps(m, "mendako_albedo.png", "mendako_normal.png", "mendako_roughness.png", 0.35)
			_apply_sss(m, 0.80, Color(0.88, 0.56, 0.44, 1.0))
			m.rim_enabled = true
			m.rim = 0.32
			m.rim_tint = 0.42
			return m
		"mat_mendako_web":
			var m := _std_base(Color(0.94, 0.90, 0.88, 0.78), 0.26, 0.0, 0.42, 0.22)
			m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_DEPTH_PRE_PASS
			_apply_maps(m, "mendako_albedo.png", "mendako_normal.png", "mendako_roughness.png", 0.30)
			_apply_sss(m, 0.85, Color(0.90, 0.58, 0.46, 1.0))
			m.rim_enabled = true
			m.rim = 0.34
			m.rim_tint = 0.44
			return m
		"mat_mendako_sucker":
			var m := _std_base(Color(0.90, 0.74, 0.66), 0.20, 0.0, 0.88, 0.12)
			_apply_sss(m, 0.72, Color(0.94, 0.64, 0.54, 1.0))
			return m

		# --- 9. GIANT ISOPOD ---
		"mat_isopod_armor":
			var m := _std_base(Color(0.94, 0.92, 0.92), 0.34, 0.04, 0.68, 0.18)
			_apply_maps(m, "isopod_albedo.png", "isopod_normal.png", "isopod_roughness.png", 1.15)
			return m
		"mat_isopod_under":
			var m := _std_base(Color(0.56, 0.48, 0.45), 0.44, 0.0, 0.48, 0.26)
			return m
		"mat_isopod_leg":
			var m := _std_base(Color(0.68, 0.58, 0.54), 0.34, 0.02, 0.66, 0.20)
			_apply_maps(m, "", "isopod_normal.png", "", 0.85)
			return m
		"mat_isopod_pleopod":
			var m := _std_base(Color(0.76, 0.64, 0.60, 0.88), 0.26, 0.0, 0.76, 0.14)
			m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_DEPTH_PRE_PASS
			m.cull_mode = BaseMaterial3D.CULL_DISABLED
			_apply_sss(m, 0.62, Color(0.84, 0.62, 0.58, 1.0))
			return m

		# --- 10. SAKURA SHRIMP ---
		"mat_shrimp_glass":
			var m := _std_base(Color(0.96, 0.82, 0.86, 0.54), 0.10, 0.04, 0.98, 0.05)
			m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_DEPTH_PRE_PASS
			_apply_maps(m, "sakura_shrimp_albedo.png", "sakura_shrimp_normal.png", "", 0.65)
			_apply_sss(m, 0.85, Color(0.96, 0.48, 0.56, 1.0))
			m.rim_enabled = true
			m.rim = 0.45
			m.rim_tint = 0.60
			return m
		"mat_shrimp_organ":
			var m := _std_base(Color(0.90, 0.34, 0.22, 0.90), 0.20, 0.0, 0.80, 0.12)
			m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			_apply_sss(m, 0.78, Color(0.96, 0.42, 0.24, 1.0))
			return m
		"mat_shrimp_antenna":
			# Delicate glassy translucent rose-pink filaments (never thick opaque laser-red!)
			var m := _std_base(Color(0.90, 0.48, 0.56, 0.56), 0.16, 0.02, 0.75, 0.10)
			m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			_apply_sss(m, 0.55, Color(0.86, 0.42, 0.50, 1.0))
			return m
		"mat_shrimp_pleopod":
			return _make_fin_mat(Color(0.95, 0.58, 0.66), 0.62, Color(0.96, 0.52, 0.60, 1.0), 0.65)
		"mat_biolum_shrimp":
			var m := _std_base(Color(0.24, 0.86, 1.0), 0.12, 0.0, 0.90, 0.06)
			m.emission_enabled = true
			m.emission = Color(0.18, 0.82, 1.0)
			m.emission_energy_multiplier = 2.4
			return m

		# --- 11. COMB JELLY ---
		"mat_comb_glass":
			var sm := ShaderMaterial.new()
			sm.shader = _get_comb_glass_shader()
			return sm
		"mat_comb_gut":
			var m := _std_base(Color(0.86, 0.54, 0.60, 0.36), 0.18, 0.0, 0.85, 0.10)
			m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			_apply_sss(m, 0.75, Color(0.90, 0.58, 0.64, 1.0))
			return m
		"mat_comb_ctene":
			var sm := ShaderMaterial.new()
			sm.shader = _get_comb_ctene_shader()
			return sm

		_:
			return _std_base(Color(0.55, 0.58, 0.62), 0.30, 0.05, 0.70, 0.16)
