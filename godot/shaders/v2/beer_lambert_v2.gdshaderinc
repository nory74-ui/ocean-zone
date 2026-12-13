// Suruga Bay Deep-Sea V2 — Shared Physical Underwater Optics & Procedural Helpers
// Included by lit Forward+ PBR spatial shaders (NEVER unshaded).

const float SURUGA_SURF_Y = 30.0;

// Physical Beer-Lambert spectral transmittance in clear-to-mesopelagic coastal water.
// Red attenuates rapidly, green moderately, blue penetrates deepest.
vec3 beer_lambert_transmittance(float dist_m) {
	float d = max(dist_m, 0.0);
	return exp(-d * vec3(0.145, 0.044, 0.019));
}

// Smooth downwelling twilight sunlight factor [0.0 .. 1.0] across the vertical dive column.
// y = +28 (upper twilight ~240m) -> ~0.95, y = 0 (canyon ~580m) -> ~0.16, y = -9 (seep ~800m) -> ~0.015.
float depth_twilight_factor(float world_y) {
	float depth_below_ceil = max(0.0, SURUGA_SURF_Y - world_y);
	return exp(-depth_below_ceil * 0.072);
}

float v2_hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

vec2 v2_hash22(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.xx + p3.yz) * p3.zy);
}

float v2_noise2(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	float a = v2_hash21(i);
	float b = v2_hash21(i + vec2(1.0, 0.0));
	float c = v2_hash21(i + vec2(0.0, 1.0));
	float d = v2_hash21(i + vec2(1.0, 1.0));
	return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

float v2_fbm2(vec2 p) {
	float v = 0.0;
	float amp = 0.5;
	mat2 rot = mat2(vec2(0.80, -0.60), vec2(0.60, 0.80));
	for (int i = 0; i < 4; i++) {
		v += amp * v2_noise2(p);
		p = rot * p * 2.03 + vec2(17.1, 31.7);
		amp *= 0.5;
	}
	return v;
}

// Sharp Voronoi-edge optical water caustic network (dual-layer interference).
float v2_voronoi_caustic(vec2 uv, float t) {
	vec2 g = floor(uv);
	vec2 f = fract(uv);
	float d1 = 8.0;
	float d2 = 8.0;
	for (int j = -1; j <= 1; j++) {
		for (int i = -1; i <= 1; i++) {
			vec2 cell = vec2(float(i), float(j));
			vec2 rnd = v2_hash22(g + cell);
			vec2 pt = cell + 0.5 + 0.42 * sin(t * 0.85 + 6.28318 * rnd);
			float dist = length(pt - f);
			if (dist < d1) {
				d2 = d1;
				d1 = dist;
			} else if (dist < d2) {
				d2 = dist;
			}
		}
	}
	float edge = clamp(1.0 - (d2 - d1) * 2.2, 0.0, 1.0);
	return pow(edge, 3.2);
}

float caustic_pattern(vec2 xz, float t) {
	vec2 p1 = xz * 0.24 + vec2(t * 0.09, -t * 0.06);
	vec2 p2 = xz * 0.37 + vec2(-t * 0.07, t * 0.11);
	float c1 = v2_voronoi_caustic(p1, t);
	float c2 = v2_voronoi_caustic(p2 + vec2(4.3, 1.9), t * 1.18);
	return clamp(c1 * 0.65 + c2 * 0.55 + c1 * c2 * 0.7, 0.0, 1.0);
}
