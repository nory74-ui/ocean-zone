shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, diffuse_burley, specular_disabled;

// Suruga Bay Deep-Sea V2 — Lit Organic Marine Snow (GPUParticles3D)
// NEVER unshaded: particles stay subtly dim in dark pelagic water and brighten
// naturally with soft organic bokeh inside the ROV SpotLight3D beam!

uniform vec3 snow_albedo : source_color = vec3(0.74, 0.78, 0.76);
uniform vec3 snow_backlight : source_color = vec3(0.52, 0.62, 0.68);
uniform float near_fade_start : hint_range(0.1, 2.0) = 0.45;
uniform float near_fade_end : hint_range(0.5, 4.0) = 1.6;
uniform float far_fade_start : hint_range(6.0, 30.0) = 15.0;
uniform float far_fade_end : hint_range(12.0, 50.0) = 29.0;
uniform float opacity : hint_range(0.05, 1.0) = 0.62;

varying float v_cam_dist;
varying float v_seed;

void vertex() {
	// Camera-facing billboard preserving particle scale
	vec3 scale_xyz = vec3(length(MODEL_MATRIX[0].xyz), length(MODEL_MATRIX[1].xyz), length(MODEL_MATRIX[2].xyz));
	mat4 bb = VIEW_MATRIX * MODEL_MATRIX;
	bb[0] = vec4(scale_xyz.x, 0.0, 0.0, 0.0);
	bb[1] = vec4(0.0, scale_xyz.y, 0.0, 0.0);
	bb[2] = vec4(0.0, 0.0, scale_xyz.z, 0.0);
	MODELVIEW_MATRIX = bb;
	MODELVIEW_NORMAL_MATRIX = mat3(MODELVIEW_MATRIX);
	NORMAL = vec3(0.0, 0.0, 1.0);

	vec3 world_origin = (MODEL_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
	v_cam_dist = length(CAMERA_POSITION_WORLD - world_origin);
	v_seed = INSTANCE_CUSTOM.x * 17.3 + dot(world_origin.xz, vec2(0.31, 0.47));
}

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	// Slightly irregular organic detritus floc shape (not a uniform geometric disk)
	float ang = atan(p.y, p.x);
	float wobble = 1.0 + 0.22 * sin(ang * 3.0 + v_seed) + 0.14 * cos(ang * 5.0 - v_seed * 1.7);
	float r = length(p) / wobble;
	float soft_floc = exp(-r * r * 3.8) * smoothstep(1.0, 0.28, r);

	float near_f = smoothstep(near_fade_start, near_fade_end, v_cam_dist);
	float far_f = 1.0 - smoothstep(far_fade_start, far_fade_end, v_cam_dist);
	float alpha = soft_floc * near_f * far_f * opacity * COLOR.a;

	ALBEDO = snow_albedo * COLOR.rgb;
	ROUGHNESS = 0.88;
	BACKLIGHT = snow_backlight;
	ALPHA = clamp(alpha, 0.0, 0.92);
}
