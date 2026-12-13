shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

// Suruga Bay Deep-Sea V2 — Lit PBR Matte Stratified Mudstone & Carbonate Vent Chimney Shader

#include "res://shaders/v2/beer_lambert_v2.gdshaderinc"

uniform vec3 rock_dark : source_color = vec3(0.105, 0.114, 0.120);
uniform vec3 rock_light : source_color = vec3(0.215, 0.222, 0.212);
uniform vec3 silt_dust : source_color = vec3(0.165, 0.164, 0.142);
uniform vec3 mineral_crust : source_color = vec3(0.42, 0.39, 0.31);
uniform float mineral_amount : hint_range(0.0, 1.0) = 0.0;
uniform float caustic_strength : hint_range(0.0, 1.0) = 0.42;

varying vec3 v_world_pos;
varying vec3 v_world_normal;

void vertex() {
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_world_normal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

float triplanar_rock(vec3 wp, vec3 wn) {
	vec3 w = pow(abs(wn), vec3(4.0));
	w /= max(w.x + w.y + w.z, 0.001);
	float n_xy = v2_fbm2(wp.xy * vec2(0.85, 2.4));
	float n_zy = v2_fbm2(wp.zy * vec2(0.85, 2.4));
	float n_xz = v2_fbm2(wp.xz * 1.1);
	return n_xy * w.z + n_zy * w.x + n_xz * w.y;
}

void fragment() {
	vec3 wp = v_world_pos;
	vec3 wn = normalize(v_world_normal);

	float tri = triplanar_rock(wp, wn);
	float strata = sin(wp.y * 6.0 + tri * 4.2) * 0.5 + 0.5;
	float micro = v2_noise2(wp.xz * 8.5 + wp.y * 5.5);

	float eps = 0.06;
	float hx = triplanar_rock(wp + vec3(eps, 0.0, 0.0), wn);
	float hy = triplanar_rock(wp + vec3(0.0, eps, 0.0), wn);
	float hz = triplanar_rock(wp + vec3(0.0, 0.0, eps), wn);
	vec3 g = clamp(vec3(tri - hx, tri - hy, tri - hz) / eps * 0.085, vec3(-0.32), vec3(0.32));
	vec3 pwn = normalize(wn + g);
	NORMAL = normalize((VIEW_MATRIX * vec4(pwn, 0.0)).xyz);

	vec3 col = mix(rock_dark, rock_light, strata * 0.55 + tri * 0.45);
	col *= mix(0.84, 1.16, micro);

	// Fine marine silt settled on top-facing rock shelves
	float silt_mask = smoothstep(0.42, 0.85, pwn.y) * smoothstep(0.22, 0.78, tri);
	col = mix(col, silt_dust, silt_mask * 0.74);

	// Porous carbonate mineral crust on cold-seep vent chimneys
	if (mineral_amount > 0.01) {
		float crust = smoothstep(0.30, 0.76, tri * 0.65 + micro * 0.35) * mineral_amount;
		col = mix(col, mineral_crust, crust * 0.82);
	}

	float caust = caustic_pattern(wp.xz, TIME) * depth_twilight_factor(wp.y) * smoothstep(0.2, 0.8, pwn.y) * caustic_strength;

	ALBEDO = col;
	ROUGHNESS = mix(0.74, 0.90, silt_mask);
	METALLIC = 0.0;
	SPECULAR = 0.24;
	CLEARCOAT = 0.05 * (1.0 - silt_mask);
	CLEARCOAT_ROUGHNESS = 0.42;
	AO = mix(0.62, 1.0, tri);
	EMISSION = vec3(0.12, 0.38, 0.56) * caust * (0.25 + col * 1.15);
}
