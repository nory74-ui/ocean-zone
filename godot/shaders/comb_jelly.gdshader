shader_type spatial;
render_mode unshaded, cull_disabled, blend_add, depth_draw_never, fog_disabled;

#include "res://shaders/underwater_common.gdshaderinc"

uniform vec3 u_sun = vec3(-0.172, 0.958, -0.211);

varying vec3 v_world;
varying vec3 v_n;
varying vec3 v_local;
varying float v_seed;

void vertex() {
	v_seed = INSTANCE_CUSTOM.r;
	v_local = VERTEX;
	float pulse = sin(TIME * 1.6 + v_seed * 12.0 + VERTEX.y * 5.0) * 0.04;
	VERTEX.xz *= 1.0 + pulse;
	vec4 wp = MODEL_MATRIX * vec4(VERTEX, 1.0);
	v_world = wp.xyz;
	v_n = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	vec3 n = normalize(v_n);
	if (!FRONT_FACING) {
		n = -n;
	}
	vec3 v_dir = normalize(CAMERA_POSITION_WORLD - v_world);
	float rim = pow(1.0 - clamp(dot(n, v_dir), 0.0, 1.0), 2.0);
	float ang = atan(v_local.x, v_local.z);
	float comb_row = pow(max(0.0, cos(ang * 4.0)), 14.0);
	float wave = 0.5 + 0.5 * sin(v_local.y * 24.0 - TIME * 4.5 + v_seed * 18.0);
	vec3 rainbow = 0.5 + 0.5 * cos(vec3(0.0, 2.1, 4.2) + v_local.y * 9.0 - TIME * 3.4 + v_seed * 6.0);
	vec3 body_col = vec3(0.18, 0.52, 0.96) * rim * 0.55;
	vec3 comb_col = mix(vec3(0.24, 0.92, 1.25), rainbow * 1.35, 0.65) * comb_row * (0.45 + 0.85 * wave);
	vec3 lit = suruga_optical_scatter(body_col + comb_col, v_world, CAMERA_POSITION_WORLD, normalize(u_sun));
	ALBEDO = lit;
	ALPHA = clamp(rim * 0.42 + comb_row * 0.65, 0.08, 0.92);
}
