shader_type sky;

// Suruga Bay Deep-Sea V2 — Depth-Reactive Pelagic Water Column Sky Shader
// Renders a physically inspired Beer-Lambert mesopelagic-to-abyssal vertical gradient
// with soft overhead downwelling Snell's-window glow in the twilight zone.

uniform float depth_t : hint_range(0.0, 1.0) = 0.25;
uniform vec3 sun_dir = vec3(-0.22, 0.94, -0.25);

void sky() {
	vec3 d = normalize(EYEDIR);
	float up = clamp(d.y * 0.5 + 0.5, 0.0, 1.0);

	// Twilight zone (~240m): rich deep ocean blue overhead -> dark royal navy horizon -> abyss below
	vec3 twi_zenith = vec3(0.075, 0.265, 0.485);
	vec3 twi_horizon = vec3(0.018, 0.075, 0.160);
	vec3 twi_nadir = vec3(0.004, 0.014, 0.034);

	// Abyssal cold-seep zone (~800m): deep moody midnight slate-indigo overhead -> near-black nadir
	vec3 deep_zenith = vec3(0.012, 0.036, 0.068);
	vec3 deep_horizon = vec3(0.005, 0.015, 0.030);
	vec3 deep_nadir = vec3(0.002, 0.005, 0.011);

	vec3 zenith = mix(twi_zenith, deep_zenith, depth_t);
	vec3 horizon = mix(twi_horizon, deep_horizon, depth_t);
	vec3 nadir = mix(twi_nadir, deep_nadir, depth_t);

	vec3 col = up >= 0.5
		? mix(horizon, zenith, pow((up - 0.5) * 2.0, 0.82))
		: mix(nadir, horizon, pow(up * 2.0, 1.15));

	// Soft diffuse downwelling mesopelagic halo aligned to sun_dir (stronger in twilight, gone in abyss)
	float sun_align = max(dot(d, normalize(sun_dir)), 0.0);
	float window_glow = pow(sun_align, 5.0) * (1.0 - depth_t * 0.92);
	col += vec3(0.085, 0.275, 0.440) * window_glow * 0.55;

	COLOR = col;
}
