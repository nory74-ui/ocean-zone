shader_type spatial;
render_mode unshaded, cull_back, fog_disabled;

#include "res://shaders/underwater_common.gdshaderinc"

uniform sampler2D u_map : source_color, filter_linear_mipmap;
uniform vec3 u_sun = vec3(-0.172, 0.958, -0.211);
uniform float u_surf = 28.0;
uniform float u_spec = 0.32;
uniform float u_lag = 0.88;
uniform float u_ang_gain = 0.52;
uniform float u_biolum_mode = 0.0;
uniform vec3 u_biolum_col = vec3(0.42, 0.88, 1.0);
uniform float u_bone_z[7];
uniform float u_gait_w[7];
uniform float u_turn_w[7];
uniform vec3 u_caustics_tint = vec3(0.28, 0.56, 0.96);
uniform vec3 u_bounce_tint = vec3(0.06, 0.14, 0.30);
uniform vec3 u_ambient_tint = vec3(0.22, 0.36, 0.62);
uniform float u_depth_decay = 0.048;

varying vec3 v_world;
varying vec3 v_n;
varying vec3 v_tan;
varying float v_tint;

void get_bone_state(int idx, float bx[7], float bzp[7], float ba[7], out float bz, out float bxo, out float bzpo, out float bao) {
	if (idx == 0) { bz = u_bone_z[0]; bxo = bx[0]; bzpo = bzp[0]; bao = ba[0]; }
	else if (idx == 1) { bz = u_bone_z[1]; bxo = bx[1]; bzpo = bzp[1]; bao = ba[1]; }
	else if (idx == 2) { bz = u_bone_z[2]; bxo = bx[2]; bzpo = bzp[2]; bao = ba[2]; }
	else if (idx == 3) { bz = u_bone_z[3]; bxo = bx[3]; bzpo = bzp[3]; bao = ba[3]; }
	else if (idx == 4) { bz = u_bone_z[4]; bxo = bx[4]; bzpo = bzp[4]; bao = ba[4]; }
	else if (idx == 5) { bz = u_bone_z[5]; bxo = bx[5]; bzpo = bzp[5]; bao = ba[5]; }
	else { bz = u_bone_z[6]; bxo = bx[6]; bzpo = bzp[6]; bao = ba[6]; }
}

void apply_bone(vec3 q, vec3 n_in, float bz, float bxo, float bzpo, float bao, out vec3 out_p, out vec3 out_n) {
	float dz = q.z - bz;
	float c = cos(bao);
	float s = sin(bao);
	out_p = vec3(bxo + q.x * c - dz * s, q.y, bzpo + q.x * s + dz * c);
	out_n = vec3(n_in.x * c - n_in.z * s, n_in.y, n_in.x * s + n_in.z * c);
}

void vertex() {
	float a_phase = COLOR.r;
	v_tint = COLOR.g * 2.0 - 1.0;
	float a_swim_phase = INSTANCE_CUSTOM.r;
	float a_swim_amp = INSTANCE_CUSTOM.g;
	float a_turn_curv = INSTANCE_CUSTOM.b;

	vec3 p = VERTEX;
	vec3 n_local = NORMAL;

	// 鰓蓋 (オペルクラム) 呼吸フレア
	if (CUSTOM1.x < 0.25 && CUSTOM1.w > 0.005) {
		float gill = 0.5 + 0.5 * sin(TIME * 2.5 + a_phase * 6.28318);
		p.x += CUSTOM1.z * gill * 0.022 * CUSTOM1.w;
	}

	// 7ボーン剛体連結 FK 脊椎 (頭=-Z, 尾=+Z)
	float bx[7];
	float bzp[7];
	float ba[7];
	ba[1] = 0.0; bx[1] = 0.0; bzp[1] = u_bone_z[1];
	float w0 = sin(a_swim_phase + 0.65) * u_gait_w[0] * a_swim_amp + a_turn_curv * u_turn_w[0];
	ba[0] = clamp(w0 * 0.36, -0.55, 0.55);
	float len01 = u_bone_z[1] - u_bone_z[0];
	bx[0] = bx[1] + sin(ba[0] * 0.5) * len01;
	bzp[0] = bzp[1] - cos(ba[0] * 0.5) * len01;

	for (int k = 2; k <= 6; k++) {
		float lag = float(k - 1) * u_lag;
		float sw = sin(a_swim_phase - lag) * u_gait_w[k] * a_swim_amp;
		float tr = a_turn_curv * u_turn_w[k];
		ba[k] = clamp((sw + tr) * u_ang_gain, -0.95, 0.95);
		float d_z = u_bone_z[k] - u_bone_z[k - 1];
		float mid_a = 0.5 * (ba[k - 1] + ba[k]);
		bx[k] = bx[k - 1] + sin(mid_a) * d_z;
		bzp[k] = bzp[k - 1] + cos(mid_a) * d_z;
	}

	int i0 = int(clamp(floor(CUSTOM0.x + 0.5), 0.0, 6.0));
	int i1 = int(clamp(floor(CUSTOM0.y + 0.5), 0.0, 6.0));
	float bw0 = CUSTOM0.z;
	float bw1 = CUSTOM0.w;
	float bz0, bx0, bzp0, ba0, bz1, bx1, bzp1, ba1;
	get_bone_state(i0, bx, bzp, ba, bz0, bx0, bzp0, ba0);
	get_bone_state(i1, bx, bzp, ba, bz1, bx1, bzp1, ba1);

	vec3 p0, n0, p1, n1;
	apply_bone(p, n_local, bz0, bx0, bzp0, ba0, p0, n0);
	apply_bone(p, n_local, bz1, bx1, bzp1, ba1, p1, n1);
	VERTEX = p0 * bw0 + p1 * bw1;
	NORMAL = normalize(n0 * bw0 + n1 * bw1);

	vec4 wp = MODEL_MATRIX * vec4(VERTEX, 1.0);
	v_world = wp.xyz;
	v_n = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	float tan_ang = ba0 * bw0 + ba1 * bw1;
	v_tan = normalize((MODEL_MATRIX * vec4(sin(tan_ang), 0.0, -cos(tan_ang), 0.0)).xyz);
}

void fragment() {
	vec4 texel = texture(u_map, UV);
	// 細長い鰭や腹縁の透過ピクセル混入を防ぎ、体幹を確実に不透明体色で保つ
	if (texel.a < 0.92) {
		vec4 mid1 = texture(u_map, vec2(UV.x, mix(UV.y, 0.50, 0.28)));
		vec4 mid2 = texture(u_map, vec2(UV.x, mix(UV.y, 0.50, 0.58)));
		vec3 safe_rgb = mid1.a > 0.85 ? mid1.rgb : (mid2.a > 0.60 ? mid2.rgb : vec3(0.72, 0.78, 0.86));
		texel.rgb = mix(safe_rgb, texel.rgb / max(texel.a, 0.08), smoothstep(0.35, 0.92, texel.a));
	}
	float eps = 0.0022;
	float l_c = dot(texel.rgb, vec3(0.3, 0.59, 0.11));
	float l_x = dot(texture(u_map, UV + vec2(eps, 0.0)).rgb, vec3(0.3, 0.59, 0.11));
	float l_y = dot(texture(u_map, UV + vec2(0.0, eps)).rgb, vec3(0.3, 0.59, 0.11));
	vec3 n = normalize(v_n);
	n = normalize(n + vec3(0.0, (l_y - l_c) * 0.55, (l_x - l_c) * 0.55));

	vec3 sun_n = normalize(u_sun);
	vec3 v_dir = normalize(CAMERA_POSITION_WORLD - v_world);
	float diff = clamp(dot(n, sun_n) * 0.62 + 0.38, 0.0, 1.0);
	float sky_wrap = 0.5 + 0.5 * n.y;
	float depth_fac = exp(-max(u_surf - v_world.y, 0.0) * u_depth_decay);
	vec3 col = texel.rgb * (0.94 + v_tint * 0.12);
	vec3 bounce_col = u_bounce_tint * max(-n.y, 0.0) * (0.55 + 0.45 * depth_fac);
	vec3 lit = col * (u_ambient_tint * (0.58 + 0.42 * sky_wrap) + vec3(0.88, 1.0, 1.0) * diff * 0.90 * depth_fac + bounce_col);

	float sun_face = smoothstep(-0.18, 0.65, n.y);
	if (sun_face > 0.01 && depth_fac > 0.04) {
		vec3 ca = caustic_rgb(v_world.xz * 0.065, TIME * 0.46);
		lit += col * u_caustics_tint * ca * sun_face * depth_fac * 0.44;
	}

	vec3 h_vec = normalize(sun_n + v_dir);
	float ndh = max(dot(n, h_vec), 0.0);
	float fres = pow(1.0 - max(dot(n, v_dir), 0.0), 3.0);
	vec3 t_axis = normalize(v_tan);
	float aniso_band = pow(clamp(1.0 - dot(t_axis, h_vec) * dot(t_axis, h_vec), 0.0, 1.0), 3.5);
	float scale_glint = pow(ndh, 14.0) * aniso_band * (0.30 + u_spec * 1.15) * depth_fac;
	float clearcoat = pow(ndh, 88.0) * 1.05 * mix(0.35, 1.0, diff) * (0.35 + u_spec) * depth_fac;
	lit += vec3(0.72, 0.96, 1.0) * (scale_glint * 0.72 + clearcoat * (0.65 + 0.55 * fres));

	// 深海生物発光 (Godot UV.y=0が上, 1が下)
	if (u_biolum_mode > 0.5 && u_biolum_mode < 1.5) {
		float belly_mask = smoothstep(0.54, 0.76, UV.y) * smoothstep(0.18, 0.34, UV.x) * smoothstep(0.86, 0.72, UV.x);
		float cyan_dots = smoothstep(0.05, 0.28, texel.b - texel.r * 0.65) * smoothstep(0.32, 0.72, texel.b);
		float pulse = 0.65 + 0.35 * sin(TIME * 2.8 + v_tint * 18.0 + UV.x * 16.0);
		lit += u_biolum_col * belly_mask * cyan_dots * pulse * 1.55;
	} else if (u_biolum_mode > 1.5) {
		float lure_area = smoothstep(0.68, 0.80, UV.x) * smoothstep(0.46, 0.32, UV.y);
		float lum = dot(texel.rgb, vec3(0.3, 0.59, 0.11));
		float glow_mask = lure_area * smoothstep(0.46, 0.82, lum);
		float lure_pulse = 0.82 + 0.28 * sin(TIME * 2.2 + v_tint * 12.0);
		lit += u_biolum_col * glow_mask * lure_pulse * 2.35;
	}

	ALBEDO = suruga_optical_scatter(lit, v_world, CAMERA_POSITION_WORLD, sun_n);
}
