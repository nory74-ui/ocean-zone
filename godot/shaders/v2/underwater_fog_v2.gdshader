shader_type fog;

// Suruga Bay Deep-Sea V2 — Native Godot 4.8 Forward+ Volumetric Fog Volume Shader
// Modes:
//   0 = Global pelagic Beer-Lambert depth-stratified water medium + bottom nepheloid layer
//   1 = Twilight zone animated volumetric caustic light curtains (crepuscular rays)
//   2 = Cold-seep turbid methane/mineral plume haze

uniform int volume_mode : hint_range(0, 2) = 0;
uniform float base_density : hint_range(0.0, 0.35) = 0.014;
uniform vec3 shallow_albedo : source_color = vec3(0.12, 0.34, 0.56);
uniform vec3 deep_albedo : source_color = vec3(0.024, 0.062, 0.105);
uniform vec3 shaft_tint : source_color = vec3(0.24, 0.64, 0.95);
uniform float shaft_emission_strength : hint_range(0.0, 0.8) = 0.165;
uniform vec3 sun_dir = vec3(-0.22, 0.94, -0.25);
uniform float time_scale : hint_range(0.0, 2.0) = 0.45;
uniform float edge_fade : hint_range(0.05, 0.5) = 0.22;

float hash31(vec3 p) {
	p = fract(p * 0.1031);
	p += dot(p, p.yzx + 33.33);
	return fract((p.x + p.y) * p.z);
}

float noise3(vec3 p) {
	vec3 i = floor(p);
	vec3 f = fract(p);
	vec3 u = f * f * (3.0 - 2.0 * f);
	float n000 = hash31(i + vec3(0.0, 0.0, 0.0));
	float n100 = hash31(i + vec3(1.0, 0.0, 0.0));
	float n010 = hash31(i + vec3(0.0, 1.0, 0.0));
	float n110 = hash31(i + vec3(1.0, 1.0, 0.0));
	float n001 = hash31(i + vec3(0.0, 0.0, 1.0));
	float n101 = hash31(i + vec3(1.0, 0.0, 1.0));
	float n011 = hash31(i + vec3(0.0, 1.0, 1.0));
	float n111 = hash31(i + vec3(1.0, 1.0, 1.0));
	float nx00 = mix(n000, n100, u.x);
	float nx10 = mix(n010, n110, u.x);
	float nx01 = mix(n001, n101, u.x);
	float nx11 = mix(n011, n111, u.x);
	float nxy0 = mix(nx00, nx10, u.y);
	float nxy1 = mix(nx01, nx11, u.y);
	return mix(nxy0, nxy1, u.z);
}

void fog() {
	vec3 edge_d = min(UVW, 1.0 - UVW);
	float box_fade = smoothstep(0.0, edge_fade, min(edge_d.x, min(edge_d.y, edge_d.z)));
	float t = TIME * time_scale;

	if (volume_mode == 0) {
		float depth_t = clamp((28.0 - WORLD_POSITION.y) / 38.0, 0.0, 1.0);
		float n1 = noise3(WORLD_POSITION * 0.08 + vec3(t * 0.14, -t * 0.05, t * 0.09));
		float n2 = noise3(WORLD_POSITION * 0.18 - vec3(t * 0.08, t * 0.06, -t * 0.11));
		float plume_tex = mix(0.78, 1.28, n1 * 0.65 + n2 * 0.35);

		float bottom_haze = smoothstep(-2.0, -10.0, WORLD_POSITION.y) * 0.35;
		DENSITY = base_density * (0.72 + depth_t * 0.45 + bottom_haze) * plume_tex * box_fade;
		ALBEDO = mix(shallow_albedo, deep_albedo, pow(depth_t, 0.85));
		// Luminous deep pelagic blue inscatter in upper mesopelagic twilight water
		float upper_glow = pow(clamp((WORLD_POSITION.y - 3.0) / 25.0, 0.0, 1.0), 1.45);
		EMISSION = shallow_albedo * upper_glow * 0.16 * box_fade;
	} else if (volume_mode == 1) {
		// Distinct animated crepuscular twilight sunbeams slanting through upper water column
		vec3 sdir = normalize(sun_dir);
		vec2 proj_xz = WORLD_POSITION.xz - WORLD_POSITION.y * (sdir.xz / max(sdir.y, 0.25));
		float w1 = noise3(vec3(proj_xz * 0.12 + vec2(t * 0.20, -t * 0.14), t * 0.15));
		float w2 = noise3(vec3(proj_xz * 0.26 - vec2(t * 0.16, t * 0.21), -t * 0.11));
		float ribbon = pow(clamp(w1 * 0.58 + w2 * 0.58, 0.0, 1.0), 2.1);
		float height_fade = smoothstep(3.5, 25.5, WORLD_POSITION.y);
		float radial_fade = 1.0 - smoothstep(0.22, 0.5, length(UVW.xz - vec2(0.5)));
		float mask = ribbon * height_fade * radial_fade * box_fade;

		DENSITY = base_density * mask;
		ALBEDO = shaft_tint;
		EMISSION = shaft_tint * shaft_emission_strength * mask;
	} else {
		// Subtle cold-seep mineral/methane shimmer haze
		float rad = length((UVW - vec3(0.5, 0.35, 0.5)) * vec3(2.0, 2.2, 2.0));
		float sphere_fade = 1.0 - smoothstep(0.25, 1.0, rad);
		float drift = noise3(WORLD_POSITION * 0.36 - vec3(0.0, t * 0.60, 0.0));
		float mask = sphere_fade * mix(0.55, 1.30, drift) * box_fade;

		DENSITY = base_density * mask;
		ALBEDO = mix(deep_albedo, vec3(0.08, 0.15, 0.18), 0.55);
		EMISSION = vec3(0.006, 0.018, 0.026) * mask;
	}
}
