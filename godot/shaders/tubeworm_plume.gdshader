shader_type spatial;
render_mode unshaded, cull_back, fog_disabled;

#include "res://shaders/underwater_common.gdshaderinc"

uniform vec3 u_sun = vec3(-0.172, 0.958, -0.211);

varying vec3 v_world;
varying vec3 v_n;

void vertex() {
	vec3 anchor = (MODEL_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
	VERTEX.x += sin(TIME * 1.8 + anchor.x * 3.0 + anchor.z * 2.0) * 0.025;
	v_world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_n = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	vec3 sun_n = normalize(u_sun);
	float d = 0.5 + 0.5 * dot(normalize(v_n), sun_n);
	vec3 col = vec3(0.95, 0.18, 0.24) * (0.68 + 0.45 * d);
	ALBEDO = suruga_optical_scatter(col, v_world, CAMERA_POSITION_WORLD, sun_n);
}
