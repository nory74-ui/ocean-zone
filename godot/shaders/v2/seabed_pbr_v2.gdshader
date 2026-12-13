shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

// Suruga Bay Deep-Sea V2 — Photorealistic Lit PBR Matte Seabed & Cold-Seep Mudstone Shader
// Tuned for authentic NHK Deep Ocean marine silt (matte porous sediment, zero chrome glare).

#include "res://shaders/v2/beer_lambert_v2.gdshaderinc"

uniform vec3 mud_albedo : source_color = vec3(0.145, 0.148, 0.128);
uniform vec3 mud_deep_albedo : source_color = vec3(0.105, 0.114, 0.106);
uniform vec3 rock_albedo : source_color = vec3(0.115, 0.122, 0.128);
uniform vec3 shell_hash_albedo : source_color = vec3(0.32, 0.30, 0.26);
uniform vec3 bacterial_mat_albedo : source_color = vec3(0.54, 0.52, 0.44);
uniform vec3 bacterial_sulfur_albedo : source_color = vec3(0.46, 0.43, 0.28);
uniform float caustic_intensity : hint_range(0.0, 1.5) = 0.48;
uniform float micro_bump_strength : hint_range(0.0, 2.0) = 0.36;

varying vec3 v_world_pos;
varying vec3 v_world_normal;

void vertex() {
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_world_normal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

float seabed_height_detail(vec3 wp, float rock_m, float mat_m, float shell_m) {
	// Subtle current-carved marine silt ripples & bioturbation micro-mounds
	float ripple = sin(wp.x * 2.2 + wp.z * 0.75 + v2_noise2(wp.xz * 0.45) * 3.2) * 0.5 + 0.5;
	float mud_grain = v2_fbm2(wp.xz * 2.0) * 0.55 + ripple * 0.22 + v2_noise2(wp.xz * 12.0) * 0.23;

	// Stratified horizontal mudstone bedding planes on steep slopes
	float strata = sin(wp.y * 5.4 + v2_fbm2(wp.xz * 0.75) * 3.8) * 0.5 + 0.5;
	float rock_crag = strata * 0.55 + v2_fbm2(wp.xz * 1.3 + wp.y * 1.1) * 0.45;

	// Fibrous bacterial mat & coarse shell gravel
	float mat_fibers = v2_fbm2(wp.xz * 4.2) * 0.65 + v2_noise2(wp.xz * 15.0) * 0.35;
	float gravel = v2_noise2(wp.xz * 14.0) * 0.6 + v2_noise2(wp.xz * 28.0) * 0.4;

	float h = mix(mud_grain, rock_crag, rock_m);
	h = mix(h, gravel, shell_m * 0.65);
	h = mix(h, mat_fibers * 0.55, mat_m * 0.65);
	return h;
}

void fragment() {
	vec3 wp = v_world_pos;
	vec3 wn = normalize(v_world_normal);

	float slope = clamp(1.0 - wn.y, 0.0, 1.0);
	float macro_n = v2_fbm2(wp.xz * 0.16);
	float detail_n = v2_fbm2(wp.xz * 1.65);
	float fine_n = v2_noise2(wp.xz * 9.0);

	float rock_mask = clamp(COLOR.r + smoothstep(0.28, 0.62, slope) * 0.85 + (macro_n - 0.5) * 0.18, 0.0, 1.0);
	float mat_edge = v2_fbm2(wp.xz * 1.05 + vec2(3.4, -1.8));
	float mat_mask = smoothstep(0.24, 0.76, COLOR.g * (0.68 + mat_edge * 0.65));
	float shell_mask = clamp(COLOR.b * (0.55 + fine_n * 0.9), 0.0, 1.0) * (1.0 - rock_mask * 0.8);

	// Gentle analytical normal perturbation (prevents grazing specular chrome artifacts)
	float eps = 0.08;
	float h0 = seabed_height_detail(wp, rock_mask, mat_mask, shell_mask);
	float hx = seabed_height_detail(wp + vec3(eps, 0.0, 0.0), rock_mask, mat_mask, shell_mask);
	float hz = seabed_height_detail(wp + vec3(0.0, 0.0, eps), rock_mask, mat_mask, shell_mask);
	vec3 grad_w = clamp(vec3((h0 - hx) / eps, 0.0, (h0 - hz) / eps) * 0.075 * micro_bump_strength, vec3(-0.35), vec3(0.35));
	vec3 perturbed_wn = normalize(wn + grad_w);
	NORMAL = normalize((VIEW_MATRIX * vec4(perturbed_wn, 0.0)).xyz);

	// Layered authentic Suruga deep-sea seabed albedo
	float depth_mix = smoothstep(3.0, -8.5, wp.y);
	vec3 base_mud = mix(mud_albedo, mud_deep_albedo, depth_mix);
	base_mud *= mix(0.78, 1.22, detail_n * 0.65 + fine_n * 0.35);

	// Sedimentary banding on exposed mudstone rock
	float strata_band = sin(wp.y * 4.5 + macro_n * 3.5) * 0.5 + 0.5;
	vec3 rock_col = rock_albedo * mix(0.72, 1.28, strata_band * 0.60 + detail_n * 0.40);

	vec3 col = mix(base_mud, rock_col, rock_mask);

	// Calyptogena shell hash flecks near seep rims
	float shell_speck = smoothstep(0.56, 0.82, fine_n) * shell_mask;
	col = mix(col, shell_hash_albedo, shell_speck * 0.72);

	// Beggiatoa cold-seep bacterial mats (filmy matte ivory & pale sulfur)
	vec3 mat_col = mix(bacterial_mat_albedo, bacterial_sulfur_albedo, smoothstep(0.35, 0.8, detail_n));
	col = mix(col, mat_col, mat_mask * 0.78);

	// Depth-attenuated optical caustics on upper slope
	float twilight = depth_twilight_factor(wp.y);
	float up_facing = smoothstep(0.15, 0.82, perturbed_wn.y);
	float caust = caustic_pattern(wp.xz, TIME) * twilight * up_facing * caustic_intensity;
	vec3 caustic_light = vec3(0.14, 0.40, 0.58) * caust;

	float ao = clamp(COLOR.a * mix(0.82, 1.04, h0), 0.35, 1.0);

	ALBEDO = col;
	// Authentic matte deep-sea silt & mudstone (no wet-chrome glare!)
	ROUGHNESS = mix(mix(0.88, 0.72, rock_mask), 0.92, mat_mask);
	METALLIC = 0.0;
	SPECULAR = mix(0.18, 0.28, rock_mask);
	CLEARCOAT = rock_mask * 0.06;
	CLEARCOAT_ROUGHNESS = 0.45;
	AO = ao;
	AO_LIGHT_AFFECT = 0.60;
	EMISSION = caustic_light * (0.24 + col * 1.25);
}
