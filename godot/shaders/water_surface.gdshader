shader_type spatial;
render_mode unshaded, cull_disabled, fog_disabled;

#include "res://shaders/underwater_common.gdshaderinc"

uniform vec3 u_sun = vec3(-0.172, 0.958, -0.211);
varying vec3 v_world;

void vertex() {
	vec3 wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wp.y += sin(wp.x * 0.25 + TIME * 0.9) * 0.14 + cos(wp.z * 0.22 - TIME * 0.8) * 0.12;
	VERTEX.y += sin(wp.x * 0.25 + TIME * 0.9) * 0.14 + cos(wp.z * 0.22 - TIME * 0.8) * 0.12;
	v_world = wp;
}

void fragment() {
	vec3 sun_n = normalize(u_sun);
	vec3 v_dir = normalize(v_world - CAMERA_POSITION_WORLD);
	float snell = smoothstep(0.18, 0.72, v_dir.y);
	vec3 base = mix(vec3(0.02, 0.09, 0.22), vec3(0.16, 0.42, 0.85), snell);
	float glint = pow(max(dot(v_dir, sun_n), 0.0), 14.0) * 0.45;
	ALBEDO = suruga_optical_scatter(base + vec3(0.24, 0.56, 1.0) * glint, v_world, CAMERA_POSITION_WORLD, sun_n);
}
