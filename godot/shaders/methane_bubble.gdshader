shader_type spatial;
render_mode unshaded, cull_back, depth_draw_never, fog_disabled;

#include "res://shaders/underwater_common.gdshaderinc"

uniform vec3 u_sun = vec3(-0.172, 0.958, -0.211);

varying vec3 v_world;
varying vec3 v_n;

void vertex() {
	// INSTANCE_CUSTOM: r=phase, g=radius, b=speed
	float h = fract(INSTANCE_CUSTOM.r + TIME * INSTANCE_CUSTOM.b * 0.085) * 11.0;
	vec3 wob = vec3(
		sin(TIME * 2.1 + h * 1.4 + INSTANCE_CUSTOM.r * 12.0),
		0.0,
		cos(TIME * 1.8 + h * 1.3 + INSTANCE_CUSTOM.r * 9.0)
	) * (0.08 + h * 0.015);
	vec3 origin = (MODEL_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
	vec3 world_pos = origin + vec3(0.0, h, 0.0) + wob + VERTEX * INSTANCE_CUSTOM.g;
	v_world = world_pos;
	v_n = normalize(NORMAL);
	// Override vertex in local space back from world offset
	VERTEX = VERTEX * INSTANCE_CUSTOM.g + vec3(0.0, h, 0.0) + wob;
}

void fragment() {
	vec3 n = normalize(v_n);
	vec3 v_dir = normalize(CAMERA_POSITION_WORLD - v_world);
	float fres = pow(1.0 - max(dot(n, v_dir), 0.0), 2.2);
	vec3 col = mix(vec3(0.14, 0.36, 0.72), vec3(0.65, 0.88, 1.18), fres);
	ALBEDO = suruga_optical_scatter(col, v_world, CAMERA_POSITION_WORLD, normalize(u_sun));
	ALPHA = clamp(0.18 + fres * 0.58, 0.0, 0.86);
}
