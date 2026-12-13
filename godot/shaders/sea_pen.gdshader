shader_type spatial;
render_mode unshaded, cull_back, fog_disabled;

#include "res://shaders/underwater_common.gdshaderinc"

uniform vec3 u_sun = vec3(-0.172, 0.958, -0.211);

varying vec3 v_world;
varying float v_h;
varying float v_seed;

void vertex() {
	v_seed = INSTANCE_CUSTOM.r;
	v_h = clamp(VERTEX.y / 0.60, 0.0, 1.0);
	VERTEX.x += sin(TIME * 1.3 + v_seed * 10.0 + v_h * 2.5) * 0.035 * v_h;
	v_world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	float pulse = 0.55 + 0.65 * sin(TIME * 2.2 - v_h * 6.0 + v_seed * 18.0);
	vec3 base = vec3(0.14, 0.22, 0.48);
	vec3 glow = mix(vec3(0.26, 0.84, 1.35), vec3(0.68, 0.42, 1.32), v_seed) * smoothstep(0.22, 0.88, v_h) * pulse * 1.10;
	ALBEDO = suruga_optical_scatter(base + glow, v_world, CAMERA_POSITION_WORLD, normalize(u_sun));
}
