shader_type spatial;
render_mode unshaded, cull_disabled, blend_add, depth_draw_never, fog_disabled;

varying float v_a;
varying float v_bio;
varying float v_pulse;

void vertex() {
	float seed = INSTANCE_CUSTOM.r;
	vec3 base_pos = (MODEL_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
	vec3 box = vec3(36.0);
	vec3 p = base_pos + vec3(
		sin(TIME * 0.08 + seed * 6.0) * 0.35,
		-TIME * (0.035 + seed * 0.045),
		cos(TIME * 0.11 + seed * 5.0) * 0.35
	);
	vec3 wrapped = mod(p - CAMERA_POSITION_WORLD + box * 0.5, box) - box * 0.5 + CAMERA_POSITION_WORLD;
	float sz = 0.016 + seed * 0.028;

	// カメラ向きのビルボード四角形を直接クリップ空間へ展開
	vec4 mv_center = VIEW_MATRIX * vec4(wrapped, 1.0);
	mv_center.xy += VERTEX.xy * sz;
	POSITION = PROJECTION_MATRIX * mv_center;

	float d = max(0.01, -mv_center.z);
	v_bio = step(0.76, fract(seed * 23.7));
	v_pulse = 0.45 + 0.75 * pow(0.5 + 0.5 * sin(TIME * 2.2 + seed * 42.0), 3.0);
	v_a = smoothstep(18.0, 4.5, length(wrapped - CAMERA_POSITION_WORLD)) * smoothstep(0.65, 1.6, d) * (0.14 + seed * 0.20);
}

void fragment() {
	float d = length(UV - vec2(0.5));
	if (d > 0.5) {
		discard;
	}
	float soft = smoothstep(0.5, 0.08, d);
	vec3 snow_col = vec3(0.62, 0.74, 0.92);
	vec3 bio_col = vec3(0.32, 0.92, 1.38) * v_pulse;
	ALBEDO = mix(snow_col, bio_col, v_bio);
	ALPHA = soft * v_a * mix(1.0, 1.45, v_bio);
}
