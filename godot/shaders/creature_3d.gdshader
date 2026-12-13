shader_type spatial;
render_mode unshaded, cull_disabled, fog_disabled;

#include "res://shaders/underwater_common.gdshaderinc"

uniform sampler2D u_map : source_color, filter_linear_mipmap;
uniform float u_use_map = 1.0;
uniform vec3 u_base_color = vec3(1.0, 1.0, 1.0);
uniform vec3 u_sun = vec3(-0.172, 0.958, -0.211);
uniform float u_surf = 28.0;
uniform vec3 u_rim_col = vec3(0.85, 0.44, 0.24);
uniform float u_rim_strength = 0.22;
uniform vec3 u_seep_light_pos = vec3(12.2, 2.0, -1.8);
uniform vec3 u_seep_light_col = vec3(0.58, 0.80, 1.0);
uniform float u_seep_light_power = 1.65;
uniform float u_alpha = 1.0;

varying vec3 v_world;
varying vec3 v_n;
varying vec3 v_vcol;

void vertex() {
	vec4 wp = MODEL_MATRIX * vec4(VERTEX, 1.0);
	v_world = wp.xyz;
	v_n = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	v_vcol = COLOR.rgb;
}

void fragment() {
	vec3 tex_rgb = vec3(1.0);
	if (u_use_map > 0.5) {
		vec4 tex = texture(u_map, UV);
		if (tex.a < 0.85) {
			vec4 fb = texture(u_map, vec2(0.40, 0.45));
			tex_rgb = mix(fb.rgb, tex.rgb / max(tex.a, 0.1), smoothstep(0.25, 0.85, tex.a));
		} else {
			tex_rgb = tex.rgb;
		}
	}
	vec3 base_col = tex_rgb * u_base_color * v_vcol;
	vec3 n = normalize(v_n);
	if (!FRONT_FACING) {
		n = -n;
	}
	vec3 sun_n = normalize(u_sun);
	vec3 v_dir = normalize(CAMERA_POSITION_WORLD - v_world);
	float diff = clamp(dot(n, sun_n) * 0.62 + 0.38, 0.0, 1.0);
	float depth_fac = exp(-max(u_surf - v_world.y, 0.0) * 0.048);

	vec3 lit = base_col * (vec3(0.28, 0.42, 0.68) * (0.58 + 0.42 * (0.5 + 0.5 * n.y)) + vec3(0.85, 0.96, 1.0) * diff * 0.88 * depth_fac);

	// 冷水湧出帯ローカル発光ライト
	vec3 ld = u_seep_light_pos - v_world;
	float ldist = length(ld);
	float atten = 1.0 / (1.0 + ldist * ldist * 0.025);
	float ndl = max(dot(n, ld / max(ldist, 0.001)), 0.0);
	lit += base_col * u_seep_light_col * ndl * atten * u_seep_light_power;

	// 表層コースティクス
	float sun_face = smoothstep(-0.18, 0.65, n.y);
	if (sun_face > 0.01 && depth_fac > 0.04) {
		vec3 ca = caustic_rgb(v_world.xz * 0.065, TIME * 0.44);
		lit += base_col * vec3(0.28, 0.56, 0.96) * ca * sun_face * depth_fac * 0.38;
	}

	// リム発光＆スペキュラ
	float fres = pow(1.0 - clamp(abs(dot(n, v_dir)), 0.0, 1.0), 2.4);
	lit += base_col * u_rim_col * fres * u_rim_strength * (0.55 + 0.45 * depth_fac);
	vec3 h_vec = normalize(sun_n + v_dir);
	lit += vec3(0.65, 0.85, 1.0) * pow(max(dot(n, h_vec), 0.0), 32.0) * 0.25 * depth_fac;

	ALBEDO = suruga_optical_scatter(lit, v_world, CAMERA_POSITION_WORLD, sun_n);
	ALPHA = u_alpha;
}
