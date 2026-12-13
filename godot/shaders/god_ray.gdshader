shader_type spatial;
render_mode unshaded, cull_disabled, blend_add, depth_draw_never, fog_disabled;

uniform float u_seed = 0.0;
uniform float u_opacity = 0.075;
uniform vec3 u_ray_color = vec3(0.22, 0.52, 0.98);

varying vec3 v_world;
varying vec3 v_n;
varying float v_dist;

void vertex() {
	vec4 wp = MODEL_MATRIX * vec4(VERTEX, 1.0);
	v_world = wp.xyz;
	v_n = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	vec4 mv = VIEW_MATRIX * wp;
	v_dist = -mv.z;
}

void fragment() {
	vec3 n = normalize(v_n);
	vec3 view_d = normalize(CAMERA_POSITION_WORLD - v_world);
	float edge_soft = pow(abs(dot(n, view_d)), 1.7);
	float ang = UV.x * 6.28318;
	float streak = 0.60 + 0.40 * sin(ang * 4.0 + TIME * 0.5 + u_seed);
	float vert = pow(smoothstep(0.0, 0.85, 1.0 - UV.y), 1.55) * smoothstep(1.0, 0.90, 1.0 - UV.y);
	float near_fade = smoothstep(2.0, 7.5, v_dist) * exp(-v_dist * 0.025);
	float a = edge_soft * streak * vert * near_fade * u_opacity;
	ALBEDO = u_ray_color * a;
	ALPHA = 1.0;
}
