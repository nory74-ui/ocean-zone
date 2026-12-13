shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, fog_disabled;

#include "res://shaders/underwater_common.gdshaderinc"

uniform sampler2D u_map : source_color, filter_linear_mipmap;
uniform vec3 u_sun = vec3(-0.172, 0.958, -0.211);

varying vec3 v_world;
varying vec3 v_n;
varying vec4 v_part;
varying float v_seed;

void vertex() {
	v_part = CUSTOM0;
	float ph = INSTANCE_CUSTOM.r;
	v_seed = INSTANCE_CUSTOM.g;
	float amp = INSTANCE_CUSTOM.b;

	vec3 p = VERTEX;
	if (CUSTOM0.x < 0.75) {
		float tail01 = CUSTOM0.y;
		p.y += sin(ph - tail01 * 2.8) * 0.048 * tail01 * amp;
		p.x += cos(ph * 0.7 + v_seed * 6.0) * 0.012 * tail01;
	} else if (CUSTOM0.x < 2.5) {
		float tip01 = CUSTOM0.y;
		p.x += sin(ph * 0.55 - tip01 * 3.5) * 0.052 * tip01;
		p.y += cos(ph * 0.48 - tip01 * 3.0) * 0.036 * tip01;
	} else if (CUSTOM0.x < 3.5) {
		float sw = sin(ph * 1.45 - CUSTOM0.y) * 0.032;
		p.z += sw * smoothstep(-0.01, -0.07, p.y);
	}
	VERTEX = p;
	vec4 wp = MODEL_MATRIX * vec4(VERTEX, 1.0);
	v_world = wp.xyz;
	v_n = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	vec4 texel = texture(u_map, UV);
	vec3 n = normalize(v_n);
	if (!FRONT_FACING) {
		n = -n;
	}
	vec3 v_dir = normalize(CAMERA_POSITION_WORLD - v_world);
	float rim = pow(1.0 - clamp(dot(n, v_dir), 0.0, 1.0), 2.1);
	vec3 lit;
	float alpha;
	if (v_part.x > 3.5) {
		float bio = 0.78 + 0.35 * sin(TIME * 3.2 + v_seed * 25.0);
		lit = vec3(1.15, 0.36, 0.56) * bio + vec3(0.30, 0.78, 1.15) * 0.34 * bio;
		alpha = 0.90;
	} else if (v_part.x > 0.75 && v_part.x < 2.5) {
		lit = vec3(0.98, 0.26, 0.36) * (0.76 + 0.35 * rim);
		alpha = 0.86;
	} else {
		lit = mix(texel.rgb, vec3(1.0, 0.56, 0.72), rim * 0.45) * 0.94;
		lit += vec3(0.34, 0.72, 1.10) * rim * 0.50;
		alpha = clamp(0.28 + rim * 0.52 + texel.a * 0.42, 0.22, 0.90);
	}
	ALBEDO = suruga_optical_scatter(lit, v_world, CAMERA_POSITION_WORLD, normalize(u_sun));
	ALPHA = alpha;
}
