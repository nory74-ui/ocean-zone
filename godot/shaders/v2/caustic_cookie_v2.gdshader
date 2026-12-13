shader_type canvas_item;

// Animated optical caustic light-cookie texture for Forward+ twilight SpotLight3D projector.

uniform float speed : hint_range(0.1, 2.0) = 0.55;
uniform float scale : hint_range(2.0, 16.0) = 6.5;
uniform vec3 caustic_tint : source_color = vec3(0.42, 0.84, 1.0);

vec2 hash22_tile(vec2 p, float period) {
	p = mod(p, period);
	vec3 p3 = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.xx + p3.yz) * p3.zy);
}

float voronoi_tile(vec2 uv, float period, float t) {
	vec2 p = uv * period;
	vec2 g = floor(p);
	vec2 f = fract(p);
	float d1 = 8.0;
	float d2 = 8.0;
	for (int j = -1; j <= 1; j++) {
		for (int i = -1; i <= 1; i++) {
			vec2 cell = vec2(float(i), float(j));
			vec2 rnd = hash22_tile(g + cell, period);
			vec2 pt = cell + 0.5 + 0.42 * sin(t + 6.28318 * rnd);
			float d = length(pt - f);
			if (d < d1) {
				d2 = d1;
				d1 = d;
			} else if (d < d2) {
				d2 = d;
			}
		}
	}
	float ridge = clamp(1.0 - (d2 - d1) * 2.15, 0.0, 1.0);
	return pow(ridge, 3.0);
}

void fragment() {
	float t = TIME * speed;
	float c1 = voronoi_tile(UV + vec2(t * 0.03, -t * 0.02), scale, t * 1.1);
	float c2 = voronoi_tile(UV * 1.0 + vec2(-t * 0.022, t * 0.035), scale + 3.0, t * 1.35 + 2.1);
	float net = clamp(c1 * 0.62 + c2 * 0.52 + c1 * c2 * 0.85, 0.0, 1.0);

	// Soft vignette so projected spotlight cookie edges are seamless
	float rad = length(UV - vec2(0.5)) * 2.0;
	float vig = 1.0 - smoothstep(0.55, 1.0, rad);
	vec3 col = caustic_tint * (0.14 + net * 0.95) * vig;
	COLOR = vec4(col, 1.0);
}
