shader_type spatial;
render_mode unshaded, cull_back, fog_disabled;

#include "res://shaders/underwater_common.gdshaderinc"

uniform sampler2D u_diff : source_color, repeat_enable;
uniform sampler2D u_nor : hint_normal, repeat_enable;
uniform vec2 u_uv_scale = vec2(1.0, 1.0);
uniform vec3 u_sun = vec3(-0.172, 0.958, -0.211);
uniform float u_surf = 28.0;
uniform float u_is_rock = 0.0;
uniform float u_ripple = 0.0;
uniform vec3 u_seep_light_pos = vec3(12.2, 2.0, -1.8);
uniform vec3 u_seep_light_col = vec3(0.28, 0.62, 1.0);
uniform float u_seep_light_power = 1.65;

varying vec3 v_world;
varying vec3 v_n;

void vertex() {
	vec4 wp = MODEL_MATRIX * vec4(VERTEX, 1.0);
	v_world = wp.xyz;
	v_n = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	vec2 uv_s = UV * u_uv_scale;
	vec3 tex_col = texture(u_diff, uv_s).rgb;
	vec3 n_map = texture(u_nor, uv_s).rgb * 2.0 - 1.0;
	vec3 n = normalize(v_n + vec3(n_map.x * 0.24, 0.0, n_map.y * 0.24));
	vec3 sun_n = normalize(u_sun);

	vec3 base_col = tex_col;
	if (u_is_rock > 0.5) {
		float strata = 0.5 + 0.5 * sin(v_world.y * 5.2 + sin(v_world.x * 0.9) * 1.4);
		base_col *= mix(vec3(0.32, 0.36, 0.44), vec3(0.52, 0.56, 0.64), strata);
		float silt_top = smoothstep(0.45, 0.85, n.y);
		base_col = mix(base_col, vec3(0.36, 0.40, 0.46), silt_top * 0.42);
	} else {
		base_col *= vec3(0.36, 0.40, 0.48);
	}

	float diff = clamp(dot(n, sun_n) * 0.65 + 0.35, 0.0, 1.0);
	float depth_fac = exp(-max(u_surf - v_world.y, 0.0) * 0.048);
	vec3 lit = base_col * (vec3(0.24, 0.38, 0.64) * (0.52 + 0.48 * (0.5 + 0.5 * n.y)) + vec3(0.75, 0.90, 1.0) * diff * 0.95 * depth_fac);

	// 冷水湧出帯ローカル発光ライト
	vec3 ld = u_seep_light_pos - v_world;
	float ldist = length(ld);
	float atten = 1.0 / (1.0 + ldist * ldist * 0.025);
	float ndl = max(dot(n, ld / max(ldist, 0.001)), 0.0);
	lit += base_col * u_seep_light_col * ndl * atten * u_seep_light_power;

	// 表層側のみ残る4反復コースティクス
	float sun_face = smoothstep(-0.15, 0.70, n.y);
	if (sun_face > 0.01 && depth_fac > 0.03) {
		vec2 cuv = v_world.xz * 0.06 + sun_n.xz * (u_surf - v_world.y) * 0.025;
		vec3 ca_rgb = caustic_rgb(cuv, TIME * 0.36);
		lit += base_col * vec3(0.24, 0.48, 0.92) * ca_rgb * sun_face * depth_fac * 0.30;
	}
	if (u_ripple > 0.5) {
		float rip = 0.5 + 0.5 * sin(v_world.x * 1.6 + sin(v_world.z * 0.7) * 1.8);
		lit *= (0.90 + 0.14 * rip);
	}
	lit += base_col * vec3(0.08, 0.16, 0.32) * max(n.y, 0.0) * 0.26;
	ALBEDO = suruga_optical_scatter(lit, v_world, CAMERA_POSITION_WORLD, sun_n);
}
