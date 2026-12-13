shader_type spatial;
render_mode unshaded, cull_disabled, fog_disabled;

#include "res://shaders/underwater_common.gdshaderinc"

uniform sampler2D u_map : source_color, filter_linear_mipmap;
uniform vec3 u_sun = vec3(-0.172, 0.958, -0.211);
uniform float u_surf = 28.0;
uniform float u_spec = 0.32;
uniform float u_lag = 0.88;
uniform float u_ang_gain = 0.52;
uniform float u_pec_gain = 0.95;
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
varying vec4 v_part;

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
	v_tint = COLOR.g * 2.0 - 1.0;
	v_part = CUSTOM1;
	float a_swim_phase = INSTANCE_CUSTOM.r;
	float a_swim_amp = INSTANCE_CUSTOM.g;
	float a_turn_curv = INSTANCE_CUSTOM.b;
	float a_pec_phase = INSTANCE_CUSTOM.a;

	vec3 p = VERTEX;
	vec3 n_local = NORMAL;

	// 背鰭・臀鰭の軟条進行波
	if (CUSTOM1.x > 0.75 && CUSTOM1.x < 1.25) {
		float fin_w = sin(a_swim_phase * 1.35 - CUSTOM1.y);
		p.x += fin_w * 0.030 * CUSTOM1.w;
	}
	// 独立肩関節 (CUSTOM2.xyz) まわりの 3D 胸鰭ローイング
	if (CUSTOM1.x > 1.5) {
		float p_sign = CUSTOM1.z;
		float tip01 = CUSTOM1.w;
		float turn_brake = clamp(-a_turn_curv * p_sign, -0.35, 1.0);
		float scull_ang = sin(a_pec_phase + p_sign * 0.25) * (0.42 * u_pec_gain) + turn_brake * 0.45 + 0.14;
		float pitch_ang = cos(a_pec_phase + p_sign * 0.25) * 0.26;
		vec3 piv = CUSTOM2.xyz;
		vec3 rel = p - piv;
		float cp = cos(pitch_ang), sp = sin(pitch_ang);
		rel = vec3(rel.x, rel.y * cp - rel.z * sp, rel.y * sp + rel.z * cp);
		n_local = vec3(n_local.x, n_local.y * cp - n_local.z * sp, n_local.y * sp + n_local.z * cp);
		float cy = cos(p_sign * scull_ang), sy = sin(p_sign * scull_ang);
		rel = vec3(rel.x * cy - rel.z * sy, rel.y, rel.x * sy + rel.z * cy);
		n_local = vec3(n_local.x * cy - n_local.z * sy, n_local.y, n_local.x * sy + n_local.z * cy);
		p = piv + rel * mix(1.0, 1.08, tip01 * clamp(turn_brake, 0.0, 1.0));
	}

	float bx[7]; float bzp[7]; float ba[7];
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
	float bw0 = CUSTOM0.z; float bw1 = CUSTOM0.w;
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
	float alpha;
	if (v_part.x > 1.5) {
		alpha = smoothstep(0.14, 0.56, texel.a) * smoothstep(1.02, 0.42, v_part.y) * smoothstep(0.0, 0.18, v_part.w) * 0.78;
	} else {
		alpha = smoothstep(0.16, 0.62, texel.a);
	}
	if (alpha < 0.12) {
		discard;
	}

	vec3 n = normalize(v_n);
	if (!FRONT_FACING) {
		n = -n;
	}
	vec3 sun_n = normalize(u_sun);
	vec3 v_dir = normalize(CAMERA_POSITION_WORLD - v_world);
	float diff = clamp(dot(n, sun_n) * 0.62 + 0.38, 0.0, 1.0);
	float sky_wrap = 0.5 + 0.5 * n.y;
	float depth_fac = exp(-max(u_surf - v_world.y, 0.0) * u_depth_decay);
	vec3 col = texel.rgb * (0.94 + v_tint * 0.12);
	vec3 lit = col * (u_ambient_tint * (0.58 + 0.42 * sky_wrap) + vec3(0.88, 1.0, 1.0) * diff * 0.90 * depth_fac);

	float fin_back = pow(clamp(dot(-v_dir, sun_n), 0.0, 1.0), 2.2);
	lit += col * vec3(0.85, 0.96, 1.0) * fin_back * 0.36 * depth_fac;

	if (u_biolum_mode > 1.5) {
		float lure_area = smoothstep(0.68, 0.80, UV.x) * smoothstep(0.46, 0.32, UV.y);
		float lum = dot(texel.rgb, vec3(0.3, 0.59, 0.11));
		float glow_mask = lure_area * smoothstep(0.46, 0.82, lum);
		float lure_pulse = 0.82 + 0.28 * sin(TIME * 2.2 + v_tint * 12.0);
		lit += u_biolum_col * glow_mask * lure_pulse * 2.35;
	}

	ALBEDO = suruga_optical_scatter(lit, v_world, CAMERA_POSITION_WORLD, sun_n);
	ALPHA = 1.0;
}
