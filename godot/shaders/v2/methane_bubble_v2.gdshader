shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_back, diffuse_burley, specular_schlick_ggx;

// Suruga Bay Deep-Sea V2 — Delicate Translucent Rising Methane Gas Bubble Shader
// Crystal-thin silvery Fresnel gas-water interface reflection (no opaque cyan soap-balls).

uniform vec3 bubble_tint : source_color = vec3(0.84, 0.93, 0.98);
uniform float wobble_amp : hint_range(0.0, 0.25) = 0.09;
uniform float fresnel_power : hint_range(1.0, 6.0) = 3.2;

varying float v_phase;

void vertex() {
	vec3 origin = (MODEL_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
	v_phase = dot(origin, vec3(3.1, 1.7, 2.3)) + INSTANCE_CUSTOM.x * 12.0;

	float t = TIME * 6.2 + v_phase;
	vec3 pos = VERTEX;
	pos.y *= 0.80 + 0.09 * sin(t);
	pos.x *= 1.10 + wobble_amp * sin(t + pos.y * 6.0);
	pos.z *= 1.10 + wobble_amp * cos(t * 0.92 + pos.y * 6.0);
	VERTEX = pos;
}

void fragment() {
	float ndotv = clamp(dot(normalize(NORMAL), normalize(VIEW)), 0.0, 1.0);
	float fres = pow(1.0 - ndotv, fresnel_power);

	// Delicate liquid-silver rim glint, nearly transparent center
	ALBEDO = mix(bubble_tint * 0.35, bubble_tint, fres);
	ROUGHNESS = 0.04;
	METALLIC = 0.12;
	SPECULAR = 1.0;
	CLEARCOAT = 1.0;
	CLEARCOAT_ROUGHNESS = 0.02;
	BACKLIGHT = bubble_tint * 0.28;
	ALPHA = clamp(0.05 + fres * 0.56, 0.04, 0.62) * COLOR.a;
}
