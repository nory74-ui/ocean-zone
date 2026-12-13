shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_disabled, diffuse_burley, specular_schlick_ggx;

// Suruga Bay Deep-Sea V2 — Lit PBR Benthic Fauna Shader
// Used for Vestimentiferan tubeworm plumes, deep-sea glass sponges, and swaying sea pens.

uniform vec3 base_color : source_color = vec3(0.58, 0.09, 0.08);
uniform vec3 tip_color : source_color = vec3(0.82, 0.16, 0.14);
uniform float roughness_val : hint_range(0.05, 1.0) = 0.34;
uniform float clearcoat_val : hint_range(0.0, 1.0) = 0.55;
uniform float sss_strength : hint_range(0.0, 1.0) = 0.55;
uniform vec3 backlight_tint : source_color = vec3(0.32, 0.06, 0.05);
uniform float sway_amp : hint_range(0.0, 0.35) = 0.06;
uniform float sway_freq : hint_range(0.1, 4.0) = 1.25;
uniform vec3 biolum_color : source_color = vec3(0.15, 0.65, 0.95);
uniform float biolum_energy : hint_range(0.0, 3.0) = 0.0;
uniform float lattice_grid : hint_range(0.0, 1.0) = 0.0;

varying vec2 v_uv;
varying float v_inst_phase;

void vertex() {
	v_uv = UV;
	// Per-instance phase variation from world transform origin
	vec3 origin = (MODEL_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
	v_inst_phase = dot(origin.xz, vec2(1.73, 2.41));

	// Gentle deep-sea bottom current sway anchored at UV.y = 0
	float flex = clamp(UV.y, 0.0, 1.0);
	flex = flex * flex;
	float t = TIME * sway_freq + v_inst_phase;
	VERTEX.x += (sin(t + VERTEX.y * 2.2) * 0.7 + sin(t * 1.9) * 0.3) * sway_amp * flex;
	VERTEX.z += (cos(t * 0.82 + VERTEX.y * 1.8) * 0.7) * sway_amp * 0.65 * flex;
}

void fragment() {
	float tip = smoothstep(0.15, 0.95, v_uv.y);
	vec3 col = mix(base_color, tip_color, tip);

	// Optional Euplectella-style silica lattice micro-pattern for glass sponges
	float alpha_out = 1.0;
	if (lattice_grid > 0.05) {
		vec2 guv = v_uv * vec2(26.0, 36.0);
		float d1 = abs(fract(guv.x + guv.y) - 0.5);
		float d2 = abs(fract(guv.x - guv.y) - 0.5);
		float rib = smoothstep(0.16, 0.06, min(d1, d2));
		float ring = smoothstep(0.18, 0.07, abs(fract(guv.y * 0.5) - 0.5));
		float strut = clamp(max(rib, ring * 0.75), 0.0, 1.0);
		col = mix(col * 0.55, col * 1.25, strut);
		alpha_out = mix(0.32, 0.94, strut);
	}

	ALBEDO = col;
	ROUGHNESS = roughness_val;
	METALLIC = 0.02;
	SPECULAR = 0.52;
	CLEARCOAT = clearcoat_val;
	CLEARCOAT_ROUGHNESS = 0.18;
	SSS_STRENGTH = sss_strength;
	BACKLIGHT = backlight_tint;
	ALPHA = alpha_out;

	if (biolum_energy > 0.01) {
		float pulse = 0.65 + 0.35 * sin(TIME * 1.6 + v_inst_phase + v_uv.y * 4.0);
		EMISSION = biolum_color * biolum_energy * pow(tip, 1.8) * pulse;
	}
}
