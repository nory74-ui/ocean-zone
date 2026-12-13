// OCEAN ZONE 共通海中光学散乱＆4反復コースティクス (GL Compatibility / WebGL 2 互換)

float caustic_ridge(vec2 uv, float t) {
	vec2 p = mod(uv * 6.28318, 6.28318) - 250.0;
	vec2 i = p;
	float c = 1.0;
	float inten = 0.0044;
	for (int n = 0; n < 4; n++) {
		float tt = t * (1.0 - (3.4 / float(n + 1)));
		i = p + vec2(cos(tt - i.x) + sin(tt + i.y), sin(tt - i.y) + cos(tt + i.x));
		c += 1.0 / max(0.001, length(vec2(p.x / (sin(i.x + tt) / inten), p.y / (cos(i.y + tt) / inten))));
	}
	c /= 4.0;
	c = max(0.0, 1.15 - pow(max(c, 0.0), 1.42));
	return clamp(pow(c, 9.5) * 1.35, 0.0, 2.2);
}

vec3 caustic_rgb(vec2 uv, float t) {
	vec2 d = vec2(0.008, 0.005);
	float hi = caustic_ridge(uv * 1.9, t * 1.3) * 0.24;
	return vec3(
		caustic_ridge(uv + d, t) * 0.72 + hi,
		caustic_ridge(uv, t) * 0.72 + hi,
		caustic_ridge(uv - d, t) * 0.72 + hi
	);
}

vec3 suruga_sky_at(vec3 d, vec3 sun_dir) {
	vec3 up_scatter = vec3(0.07, 0.22, 0.48);
	vec3 mid_scatter = vec3(0.020, 0.085, 0.22);
	vec3 deep_scatter = vec3(0.005, 0.018, 0.065);
	vec3 col = mix(mid_scatter, up_scatter, smoothstep(-0.04, 0.52, d.y));
	col = mix(col, deep_scatter, smoothstep(-0.02, -0.38, d.y));
	float cos_t = dot(d, sun_dir);
	float g = 0.68;
	float hg = (1.0 - g * g) / (4.0 * 3.14159 * pow(max(1.0 + g * g - 2.0 * g * cos_t, 0.06), 1.5));
	col += vec3(0.18, 0.42, 0.85) * clamp(hg * 0.85, 0.0, 1.5) * 0.30;
	return col;
}

vec3 suruga_optical_scatter(vec3 col, vec3 world_pos, vec3 cam_pos, vec3 sun_dir) {
	vec3 dv = world_pos - cam_pos;
	float dist = length(dv);
	vec3 v_dir = dv / max(dist, 0.0001);
	vec3 att = exp(-dist * vec3(0.072, 0.032, 0.015));
	float depth_att = exp(-max(28.0 - mix(cam_pos.y, world_pos.y, 0.45), 0.0) * 0.024);
	vec3 horizon = suruga_sky_at(v_dir, sun_dir);
	vec3 local_deep = vec3(0.006, 0.022, 0.075);
	float local_deep_mix = smoothstep(4.0, -7.0, world_pos.y) * smoothstep(135.0, 42.0, dist);
	vec3 fog_target = mix(horizon, local_deep, local_deep_mix * (1.0 - smoothstep(-0.05, 0.48, v_dir.y) * 0.82)) * depth_att;
	float scatter_fac = 1.0 - exp(-dist * 0.016);
	float far_fade = smoothstep(95.0, 180.0, dist);
	vec3 scattered = mix(col * att + fog_target * (1.0 - att.b) * 0.18, fog_target, scatter_fac);
	return mix(scattered, horizon, far_fade);
}
