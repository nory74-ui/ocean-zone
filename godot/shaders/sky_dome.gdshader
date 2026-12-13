shader_type spatial;
render_mode unshaded, cull_front, depth_draw_never, fog_disabled;

#include "res://shaders/underwater_common.gdshaderinc"

uniform vec3 u_sun = vec3(-0.172, 0.958, -0.211);
varying vec3 v_dir;

void vertex() {
	v_dir = normalize(VERTEX);
}

void fragment() {
	ALBEDO = suruga_sky_at(normalize(v_dir), normalize(u_sun));
}
