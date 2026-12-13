class_name AmiiformRibbonV2
extends Node3D

## Elongated Deep-Sea Locomotion Controller (Godot 4.8 Forward+)
## Supports two fundamentally distinct real-world biomechanics modes:
## 1. OARFISH (リュウグウノツカイ / Regalecus russelii) — True Amiiform Locomotion:
##    - Authentic vertical/oblique head-up ROV posture (55..82 deg pitch) in mesopelagic water
##    - Semi-rigid silver ribbon body (Spine_0..15) with ONLY gentle slow flexural sway (never generic eel swimming!)
##    - Primary propulsion via traveling sinusoidal wave along all 24 dorsal-fin ribbon bones (Dorsal_0..23),
##      reversing wave direction cleanly for slow vertical ascent, descent, or bidirectional hovering!
##    - Flowing scarlet head crest rays (Crest_0..2) and long pelvic oar-filaments (PelvicL/R) trailing with fluid inertia
## 2. FRILLED SHARK (ラブカ / Chlamydoselachus anguineus) — True Anguilliform S-Wave:
##    - Slow stealthy benthic canyon cruising hugging mudstone slopes via HeightQuery
##    - Full-body lateral traveling S-wave across Spine_0..15 (wavelength ~0.72 BL, wave speed c/U ~ 1.55)
##    - Authentic slow respiratory pumping on Jaw & ruffled GillL/GillR, plus subtle pectoral/pelvic stabilization

enum Mode {
	OARFISH_AMIIFORM,
	FRILLED_SHARK_ANGUILLIFORM,
}

enum OarfishPosture {
	VERTICAL_HOVER,
	VERTICAL_ELEVATOR,
	OBLIQUE_GLIDE,
}

var _creatures: Array[Dictionary] = []
var _height_query: Callable = Callable()
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()
var _sim_time: float = 0.0

var _params: Dictionary = {
	# Oarfish defaults (biomechanics_spec.md §1 — Benfield et al. 2013 ROV kinematics)
	"oar_home_center": Vector3(-1.5, 14.5, -1.0),
	"oar_home_extents": Vector3(5.5, 3.8, 5.0),
	"oar_hover_pitch_deg": 80.0, # 68..88 deg head-up vertical spear posture
	"oar_oblique_pitch_deg": 66.0, # 62..74 deg oblique ascent/drift posture
	"oar_dorsal_hz": 2.45, # 1.8-3.8 Hz traveling amiiform wave
	"oar_dorsal_amp_rad": 0.62, # 28-42 deg lateral ribbon deflection
	"oar_dorsal_waves": 3.25, # 2.8-3.7 simultaneous wave crests along Dorsal_0..23
	"oar_body_sway_rad": 0.022, # nearly rigid straight silver spear!
	"oar_vertical_speed": 0.16, # empirical 14-18 cm/s
	"oar_glide_speed": 0.18,
	# Frilled shark defaults (biomechanics_spec.md §2)
	"shark_home_center": Vector3(1.5, -1.0, -1.0),
	"shark_home_extents": Vector3(10.0, 4.0, 9.5),
	"shark_min_alt": 1.6,
	"shark_max_alt": 4.4,
	"shark_cruise_speed": 0.46,
	"shark_wave_hz": 0.68, # slow hypnotic 0.55-0.85 Hz deep-sea anguilliform beat
	"shark_wave_cycles": 1.33, # 1.2-1.5 waves (lambda ~ 0.75 BL)
	"shark_head_amp_rad": 0.042, # ~2.5-3.5 deg subtle head recoil
	"shark_tail_amp_rad": 0.38, # ~22-28 deg distal tail amplitude
	"shark_nose_trim_rad": 0.09, # +5 deg slight negative-buoyancy nose-up trim
	"shark_gill_hz": 0.30,
	"shark_turn_rate": 0.50,
}


func setup(cfg: Dictionary, height_query: Callable = Callable(), seed_val: int = 20261216) -> void:
	_rng.seed = seed_val
	_height_query = height_query
	for k in cfg.keys():
		if _params.has(k):
			_params[k] = cfg[k]
	_creatures.clear()


func register_oarfish(rig_inst: Dictionary, start_pos: Vector3, scale_val: float = 1.0) -> int:
	var root: Node3D = rig_inst["root"]
	if root.get_parent() == null:
		add_child(root)

	var yaw := _rng.randf_range(0.0, TAU)
	var skel_info := _bind_skeleton(root, rig_inst, Mode.OARFISH_AMIIFORM)
	var pitch_rad := deg_to_rad(float(_params["oar_hover_pitch_deg"]))

	var entry := {
		"mode": Mode.OARFISH_AMIIFORM,
		"root": root,
		"skel_info": skel_info,
		"scale": scale_val,
		"pos": start_pos,
		"vel": Vector3.ZERO,
		"yaw": yaw,
		"target_yaw": yaw,
		"pitch": pitch_rad,
		"roll": 0.0,
		"posture": OarfishPosture.VERTICAL_HOVER,
		"state_timer": _rng.randf_range(6.0, 12.0),
		"dorsal_phase": _rng.randf_range(0.0, TAU),
		"wave_dir": 1.0, # +1 = head-to-tail (pushes head up), -1 = tail-to-head (descend)
		"wave_blend": 1.0,
		"body_phase": _rng.randf_range(0.0, TAU),
		"crest_lag": 0.0,
		"pelvic_lag": 0.0,
		"target_pos": start_pos,
		"live_pos": start_pos,
	}
	_creatures.append(entry)
	_update_oarfish(entry, 0.016)
	return _creatures.size() - 1


func register_frilled_shark(rig_inst: Dictionary, start_pos: Vector3, scale_val: float = 1.0) -> int:
	var root: Node3D = rig_inst["root"]
	if root.get_parent() == null:
		add_child(root)

	var surf := _sample_floor(start_pos.x, start_pos.z)
	var alt := clampf(start_pos.y - float(surf["height"]), float(_params["shark_min_alt"]), float(_params["shark_max_alt"]))
	var pos := Vector3(start_pos.x, float(surf["height"]) + alt, start_pos.z)
	var yaw := _rng.randf_range(0.0, TAU)
	var fwd := Vector3(sin(yaw), 0.0, cos(yaw)).normalized()
	var skel_info := _bind_skeleton(root, rig_inst, Mode.FRILLED_SHARK_ANGUILLIFORM)

	var entry := {
		"mode": Mode.FRILLED_SHARK_ANGUILLIFORM,
		"root": root,
		"skel_info": skel_info,
		"scale": scale_val,
		"pos": pos,
		"vel": fwd * float(_params["shark_cruise_speed"]),
		"fwd": fwd,
		"target_alt": _rng.randf_range(float(_params["shark_min_alt"]), float(_params["shark_max_alt"])),
		"wander_angle": yaw,
		"wander_timer": _rng.randf_range(4.0, 9.0),
		"wave_phase": _rng.randf_range(0.0, TAU),
		"gill_phase": _rng.randf_range(0.0, TAU),
		"turn_curv": 0.0,
		"bank_roll": 0.0,
		"live_pos": pos,
	}
	_creatures.append(entry)
	_update_frilled_shark(entry, 0.016)
	return _creatures.size() - 1


func update_all(dt: float) -> void:
	if _creatures.is_empty():
		return
	var step_dt := clampf(dt, 0.001, 0.06)
	_sim_time += step_dt

	for c in _creatures:
		if (c["mode"] as Mode) == Mode.OARFISH_AMIIFORM:
			_update_oarfish(c, step_dt)
		else:
			_update_frilled_shark(c, step_dt)


func get_creature_pos(index: int = 0) -> Vector3:
	if _creatures.is_empty():
		return Vector3.ZERO
	return _creatures[clampi(index, 0, _creatures.size() - 1)]["live_pos"]


func get_first_pos_by_mode(mode: Mode) -> Vector3:
	for c in _creatures:
		if (c["mode"] as Mode) == mode:
			return c["live_pos"]
	return Vector3.ZERO


func _update_oarfish(c: Dictionary, dt: float) -> void:
	var pos: Vector3 = c["pos"]
	var vel: Vector3 = c["vel"]
	var posture: OarfishPosture = c["posture"] as OarfishPosture
	var home_c: Vector3 = _params["oar_home_center"]
	var home_e: Vector3 = _params["oar_home_extents"]

	# 1. Posture & movement state machine
	var timer: float = float(c["state_timer"]) - dt
	if timer <= 0.0:
		var r := _rng.randf()
		if r < 0.45:
			posture = OarfishPosture.VERTICAL_HOVER
			timer = _rng.randf_range(7.0, 13.0)
			c["target_pos"] = home_c + Vector3(
				_rng.randf_range(-0.6, 0.6) * home_e.x,
				_rng.randf_range(-0.5, 0.5) * home_e.y,
				_rng.randf_range(-0.6, 0.6) * home_e.z
			)
		elif r < 0.78:
			posture = OarfishPosture.VERTICAL_ELEVATOR
			timer = _rng.randf_range(5.5, 10.0)
			var target_y := home_c.y + _rng.randf_range(-0.85, 0.85) * home_e.y
			c["target_pos"] = Vector3(
				pos.x + _rng.randf_range(-1.4, 1.4),
				target_y,
				pos.z + _rng.randf_range(-1.4, 1.4)
			)
		else:
			posture = OarfishPosture.OBLIQUE_GLIDE
			timer = _rng.randf_range(6.0, 11.0)
			c["target_pos"] = home_c + Vector3(
				_rng.randf_range(-0.85, 0.85) * home_e.x,
				_rng.randf_range(-0.55, 0.55) * home_e.y,
				_rng.randf_range(-0.85, 0.85) * home_e.z
			)
		c["posture"] = posture
	c["state_timer"] = timer

	var target_pos: Vector3 = c["target_pos"]
	var to_target := target_pos - pos
	var desired_vel := Vector3.ZERO
	var target_pitch := deg_to_rad(float(_params["oar_hover_pitch_deg"]))
	var target_wave_dir := 1.0 # +1 = head-to-tail (pushes head up/forward)

	match posture:
		OarfishPosture.VERTICAL_HOVER:
			target_pitch = deg_to_rad(float(_params["oar_hover_pitch_deg"]) + sin(_sim_time * 0.22 + float(c["body_phase"])) * 5.0)
			# Slow graceful station-keeping drift in the twilight column
			desired_vel = to_target.limit_length(0.10) + Vector3(
				sin(_sim_time * 0.24) * 0.04,
				sin(_sim_time * 0.31) * 0.035,
				cos(_sim_time * 0.21) * 0.04
			)
			# Subtle yaw rotation so viewer sees both silver flank and scarlet dorsal crest
			c["target_yaw"] = float(c["target_yaw"]) + dt * 0.06
			target_wave_dir = 0.25 if desired_vel.y >= 0.0 else -0.25 # near-bidirectional station keeping

		OarfishPosture.VERTICAL_ELEVATOR:
			target_pitch = deg_to_rad(clampf(float(_params["oar_hover_pitch_deg"]) + 6.0, 62.0, 84.0))
			var vert_spd: float = float(_params["oar_vertical_speed"])
			desired_vel = Vector3(
				clampf(to_target.x * 0.12, -0.09, 0.09),
				clampf(to_target.y * 0.35, -vert_spd, vert_spd),
				clampf(to_target.z * 0.12, -0.09, 0.09)
			)
			# Authentic amiiform direction reversal: ascending = head-to-tail wave (+1), descending = tail-to-head (-1)!
			target_wave_dir = 1.0 if desired_vel.y >= -0.02 else -1.0

		OarfishPosture.OBLIQUE_GLIDE:
			target_pitch = deg_to_rad(float(_params["oar_oblique_pitch_deg"]))
			var glide_spd: float = float(_params["oar_glide_speed"])
			if to_target.length() > 0.3:
				desired_vel = to_target.normalized() * glide_spd
				c["target_yaw"] = atan2(-desired_vel.x, -desired_vel.z)
			else:
				desired_vel = Vector3(0.0, 0.04, 0.0)
			target_wave_dir = 1.0

	vel = vel.lerp(desired_vel, 1.0 - exp(-dt * 1.4))
	pos += vel * dt

	# Keep safe clearance above canyon floor so the ~4.8m vertical tail never clips terrain
	var floor_info := _sample_floor(pos.x, pos.z)
	var min_center_y := float(floor_info["height"]) + 3.6 * float(c["scale"])
	pos.y = clampf(pos.y, min_center_y, 23.5)

	var yaw := lerp_angle(float(c["yaw"]), float(c["target_yaw"]), 1.0 - exp(-dt * 0.75))
	var pitch := lerpf(float(c["pitch"]), target_pitch, 1.0 - exp(-dt * 0.85))
	var roll := sin(_sim_time * 0.38 + float(c["body_phase"])) * 0.06

	c["pos"] = pos
	c["vel"] = vel
	c["yaw"] = yaw
	c["pitch"] = pitch
	c["roll"] = roll
	c["live_pos"] = pos

	var wave_blend := lerpf(float(c["wave_blend"]), target_wave_dir, 1.0 - exp(-dt * 2.0))
	c["wave_blend"] = wave_blend

	# Dorsal wave speed scales gently with propulsion demand
	var speed_mag := vel.length()
	var dorsal_hz := float(_params["oar_dorsal_hz"]) * (0.78 + 1.35 * clampf(speed_mag / 0.35, 0.0, 1.4))
	var dorsal_phase := fposmod(float(c["dorsal_phase"]) + dt * TAU * dorsal_hz, TAU * 64.0)
	var body_phase := fposmod(float(c["body_phase"]) + dt * 0.52, TAU * 64.0)
	c["dorsal_phase"] = dorsal_phase
	c["body_phase"] = body_phase

	# Secondary fluid-drag lag on scarlet head crest & long pelvic oar filaments
	c["crest_lag"] = lerpf(float(c["crest_lag"]), clampf(-vel.y * 0.55, -0.35, 0.35), 1.0 - exp(-dt * 2.2))
	c["pelvic_lag"] = lerpf(float(c["pelvic_lag"]), clampf(-vel.y * 0.75, -0.45, 0.45), 1.0 - exp(-dt * 1.8))

	# Root transform: Forward = -Z, positive X pitch tilts head (-Z) UP toward +Y!
	var root: Node3D = c["root"]
	var basis := Basis(Vector3.UP, yaw) * Basis(Vector3.RIGHT, pitch) * Basis(Vector3.BACK, roll)
	root.transform = Transform3D(basis.scaled(Vector3.ONE * float(c["scale"])), pos)

	# Drive Skeleton3D bones
	var skel_info: Dictionary = c["skel_info"]
	var skel: Skeleton3D = skel_info.get("skeleton", null)
	if skel == null:
		return
	var rest_rots: Array = skel_info["rest_rots"]

	# A. Semi-rigid silver body (Spine_0..15): ONLY slow gentle suspension curve — NEVER eel thrashing!
	var spine_bones: PackedInt32Array = skel_info["spine_bones"]
	var spine_yaw_axes: Array = skel_info["spine_yaw_axes"]
	var spine_pitch_axes: Array = skel_info["spine_pitch_axes"]
	var n_sp := spine_bones.size()
	var body_amp: float = float(_params["oar_body_sway_rad"])
	for i in range(n_sp):
		var bi := spine_bones[i]
		var u := float(i) / maxf(float(n_sp - 1), 1.0)
		# Gentle S-drape concentrated slightly toward tapered ribbon tail
		var sway_lat := sin(body_phase - u * 2.8) * body_amp * (0.15 + 0.85 * u * u)
		var sway_sag := sin(body_phase * 0.7 - u * 1.9) * (body_amp * 0.55) * u
		var q := Quaternion(spine_yaw_axes[i] as Vector3, sway_lat) * Quaternion(spine_pitch_axes[i] as Vector3, sway_sag)
		skel.set_bone_pose_rotation(bi, (rest_rots[bi] as Quaternion) * q)

	# B. True Amiiform Dorsal Fin Ribbon (Dorsal_0..23): crisp traveling sinusoidal wave!
	# During VERTICAL_HOVER, uses counter-propagating opposing waves (anterior +1, posterior -1) to hold zero-velocity hover!
	var dorsal_bones: PackedInt32Array = skel_info["dorsal_bones"]
	var dorsal_roll_axes: Array = skel_info["dorsal_roll_axes"]
	var n_dor := dorsal_bones.size()
	var d_amp: float = float(_params["oar_dorsal_amp_rad"])
	var d_waves: float = float(_params["oar_dorsal_waves"]) * TAU
	var is_counter_hover := (posture == OarfishPosture.VERTICAL_HOVER)
	for i in range(n_dor):
		var bi := dorsal_bones[i]
		var u := float(i) / maxf(float(n_dor - 1), 1.0)
		var wave_val: float
		if is_counter_hover:
			# Counter-propagating opposing waves meet gently near mid-trunk for authentic station-keeping
			var dir_local := 1.0 if u < 0.5 else -1.0
			wave_val = sin(dorsal_phase - dir_local * u * d_waves)
		else:
			var w_fwd := clampf(0.5 + 0.5 * wave_blend, 0.0, 1.0)
			var w_rev := 1.0 - w_fwd
			wave_val = w_fwd * sin(dorsal_phase - u * d_waves) + w_rev * sin(dorsal_phase + u * d_waves)
		# Envelope ramps 0.4 -> 1.0 over anterior bones and stays strong along trunk
		var env := lerpf(0.42, 1.0, clampf(u / 0.16, 0.0, 1.0)) * lerpf(1.0, 0.72, clampf((u - 0.88) / 0.12, 0.0, 1.0))
		var roll_ang := wave_val * d_amp * env
		skel.set_bone_pose_rotation(bi, (rest_rots[bi] as Quaternion) * Quaternion(dorsal_roll_axes[i] as Vector3, roll_ang))

	# C. Flowing Scarlet Head-Crest Rays (Crest_0..2)
	var crest_bones: PackedInt32Array = skel_info["crest_bones"]
	var crest_pitch_axes: Array = skel_info["crest_pitch_axes"]
	var crest_yaw_axes: Array = skel_info["crest_yaw_axes"]
	var c_lag: float = float(c["crest_lag"])
	for i in range(crest_bones.size()):
		var bi := crest_bones[i]
		var f_idx := float(i)
		var p_ang := c_lag * (0.6 + 0.25 * f_idx) + sin(_sim_time * 1.1 - f_idx * 0.85) * 0.12
		var y_ang := cos(_sim_time * 0.85 - f_idx * 0.6) * 0.08
		var q := Quaternion(crest_pitch_axes[i] as Vector3, p_ang) * Quaternion(crest_yaw_axes[i] as Vector3, y_ang)
		skel.set_bone_pose_rotation(bi, (rest_rots[bi] as Quaternion) * q)

	# D. Long Pelvic Oar-Filaments (PelvicL/R): passive stabilizing oars (NO rowing — only subtle ±4 deg hydrodynamic drift!)
	var p_lag: float = float(c["pelvic_lag"])
	for pair in [["pelvic_l", -1.0], ["pelvic_r", 1.0]]:
		var bi: int = int(skel_info.get(pair[0], -1))
		if bi >= 0:
			var sgn: float = pair[1]
			var axis_p: Vector3 = skel_info[pair[0] + "_pitch_axis"]
			var axis_y: Vector3 = skel_info[pair[0] + "_yaw_axis"]
			var p_ang := p_lag * 0.45 + sin(_sim_time * 0.45 + sgn * 0.7) * 0.065
			var y_ang := sgn * (0.04 + cos(_sim_time * 0.38 + sgn) * 0.045)
			skel.set_bone_pose_rotation(bi, (rest_rots[bi] as Quaternion) * Quaternion(axis_p, p_ang) * Quaternion(axis_y, y_ang))

	for pair in [["pec_l", -1.0], ["pec_r", 1.0]]:
		var bi: int = int(skel_info.get(pair[0], -1))
		if bi >= 0:
			var sgn: float = pair[1]
			var axis_y: Vector3 = skel_info[pair[0] + "_yaw_axis"]
			var flap := sin(_sim_time * 2.1 + sgn * 0.6) * 0.18
			skel.set_bone_pose_rotation(bi, (rest_rots[bi] as Quaternion) * Quaternion(axis_y, sgn * flap))


func _update_frilled_shark(c: Dictionary, dt: float) -> void:
	var pos: Vector3 = c["pos"]
	var fwd: Vector3 = c["fwd"]
	var home_c: Vector3 = _params["shark_home_center"]
	var home_e: Vector3 = _params["shark_home_extents"]
	var cruise_spd: float = float(_params["shark_cruise_speed"])

	# 1. Slow stealthy benthic canyon prowling path
	var w_timer: float = float(c["wander_timer"]) - dt
	var wander_ang: float = float(c["wander_angle"])
	if w_timer <= 0.0:
		w_timer = _rng.randf_range(5.0, 11.0)
		wander_ang += _rng.randf_range(-0.95, 0.95)
		c["target_alt"] = _rng.randf_range(float(_params["shark_min_alt"]), float(_params["shark_max_alt"]))
	c["wander_timer"] = w_timer

	# Gently steer back into canyon cruising corridor
	var rel := Vector2((pos.x - home_c.x) / maxf(home_e.x, 1.0), (pos.z - home_c.z) / maxf(home_e.z, 1.0))
	if rel.length() > 0.72:
		var back_ang := atan2(-rel.x, -rel.y)
		wander_ang = lerp_angle(wander_ang, back_ang, 1.0 - exp(-dt * 0.9))
	c["wander_angle"] = wander_ang

	var desired_horiz := Vector3(sin(wander_ang), 0.0, cos(wander_ang)).normalized()
	# Look ahead along canyon slope so shark glides smoothly over rises and drop-offs
	var look_pos := pos + desired_horiz * 2.8
	var floor_now := _sample_floor(pos.x, pos.z)
	var floor_ahead := _sample_floor(look_pos.x, look_pos.z)
	var target_alt: float = float(c["target_alt"])
	var desired_y := maxf(float(floor_now["height"]), float(floor_ahead["height"])) + target_alt
	var vert_comp := clampf((desired_y - pos.y) * 0.35, -0.32, 0.32)
	var desired_dir := Vector3(desired_horiz.x, vert_comp, desired_horiz.z).normalized()

	var prev_fwd := fwd
	var max_turn := float(_params["shark_turn_rate"]) * dt
	var dot_v := clampf(fwd.dot(desired_dir), -1.0, 1.0)
	var ang := acos(dot_v)
	if ang > 1e-4:
		fwd = fwd.slerp(desired_dir, minf(1.0, max_turn / ang)).normalized()

	var right_v := fwd.cross(Vector3.UP)
	right_v = right_v.normalized() if right_v.length_squared() > 1e-5 else Vector3.RIGHT
	var signed_turn := clampf(right_v.dot(fwd - prev_fwd) / maxf(dt, 0.005), -2.0, 2.0)
	var turn_curv := lerpf(float(c["turn_curv"]), clampf(signed_turn * 0.85, -1.0, 1.0), 1.0 - exp(-dt * 4.0))
	var bank_roll := lerpf(float(c["bank_roll"]), clampf(-signed_turn * 0.25, -0.28, 0.28), 1.0 - exp(-dt * 3.5))

	# Subtle speed modulation with sinuous swimming stroke
	var wave_hz := float(_params["shark_wave_hz"]) * (0.92 + 0.16 * sin(_sim_time * 0.35))
	var wave_phase := fposmod(float(c["wave_phase"]) + dt * TAU * wave_hz, TAU * 64.0)
	var gill_phase := fposmod(float(c["gill_phase"]) + dt * TAU * float(_params["shark_gill_hz"]), TAU * 64.0)

	var vel := fwd * (cruise_spd * (0.94 + 0.08 * sin(wave_phase * 2.0)))
	pos += vel * dt
	var new_floor := _sample_floor(pos.x, pos.z)
	pos.y = maxf(pos.y, float(new_floor["height"]) + 1.0)

	c["pos"] = pos
	c["vel"] = vel
	c["fwd"] = fwd
	c["turn_curv"] = turn_curv
	c["bank_roll"] = bank_roll
	c["wave_phase"] = wave_phase
	c["gill_phase"] = gill_phase
	c["live_pos"] = pos

	var root: Node3D = c["root"]
	var safe_fwd := fwd if absf(fwd.y) < 0.95 else Vector3(fwd.x + 0.05, fwd.y, fwd.z).normalized()
	var nose_trim: float = float(_params["shark_nose_trim_rad"])
	var basis := Basis.looking_at(safe_fwd, Vector3.UP) * Basis(Vector3.RIGHT, nose_trim) * Basis(Vector3.BACK, bank_roll)
	root.transform = Transform3D(basis.scaled(Vector3.ONE * float(c["scale"])), pos)

	# Drive Anguilliform Skeleton3D
	var skel_info: Dictionary = c["skel_info"]
	var skel: Skeleton3D = skel_info.get("skeleton", null)
	if skel == null:
		return
	var rest_rots: Array = skel_info["rest_rots"]

	# A. Full-body Anguilliform S-wave (Spine_0..15): >1 full wavelength traveling head-to-tail!
	var spine_bones: PackedInt32Array = skel_info["spine_bones"]
	var spine_yaw_axes: Array = skel_info["spine_yaw_axes"]
	var n_sp := spine_bones.size()
	var head_amp: float = float(_params["shark_head_amp_rad"])
	var tail_amp: float = float(_params["shark_tail_amp_rad"])
	var wave_k: float = float(_params["shark_wave_cycles"]) * TAU

	for i in range(n_sp):
		var bi := spine_bones[i]
		var u := float(i) / maxf(float(n_sp - 1), 1.0)
		var env := lerpf(head_amp, tail_amp, pow(u, 1.28))
		var yaw_ang := sin(wave_phase - u * wave_k) * env + turn_curv * (0.06 + 0.16 * u)
		skel.set_bone_pose_rotation(bi, (rest_rots[bi] as Quaternion) * Quaternion(spine_yaw_axes[i] as Vector3, yaw_ang))

	# B. Slow predatory respiratory pumping on Jaw & 6-slit ruffled GillL/GillR
	var jaw_bi: int = int(skel_info.get("jaw", -1))
	if jaw_bi >= 0:
		var jaw_axis: Vector3 = skel_info["jaw_pitch_axis"]
		var jaw_open := 0.04 + 0.055 * (0.5 + 0.5 * sin(gill_phase))
		skel.set_bone_pose_rotation(jaw_bi, (rest_rots[jaw_bi] as Quaternion) * Quaternion(jaw_axis, jaw_open))

	for pair in [["gill_l", -1.0], ["gill_r", 1.0]]:
		var bi: int = int(skel_info.get(pair[0], -1))
		if bi >= 0:
			var sgn: float = pair[1]
			var axis_y: Vector3 = skel_info[pair[0] + "_yaw_axis"]
			# Gills flare out slightly out-of-phase after buccal jaw intake
			var flare := (0.5 + 0.5 * sin(gill_phase - 1.1)) * 0.18
			skel.set_bone_pose_rotation(bi, (rest_rots[bi] as Quaternion) * Quaternion(axis_y, sgn * flare))

	# C. Stabilizing Pectoral & Pelvic fins counter-pitching slightly against body roll
	for pair in [["pec_l", -1.0], ["pec_r", 1.0], ["pelvic_l", -1.0], ["pelvic_r", 1.0]]:
		var bi: int = int(skel_info.get(pair[0], -1))
		if bi >= 0:
			var sgn: float = pair[1]
			var axis_p: Vector3 = skel_info[pair[0] + "_pitch_axis"]
			var trim := -bank_roll * sgn * 0.35 + sin(wave_phase - 0.8) * 0.06
			skel.set_bone_pose_rotation(bi, (rest_rots[bi] as Quaternion) * Quaternion(axis_p, trim))


func _bind_skeleton(root: Node3D, rig_inst: Dictionary, mode: Mode) -> Dictionary:
	var skel: Skeleton3D = rig_inst.get("skeleton", null)
	if skel == null:
		skel = _find_skeleton(root)
	if skel == null:
		return {}

	var b_count := skel.get_bone_count()
	var rest_rots: Array[Quaternion] = []
	var rest_global: Array[Transform3D] = []
	rest_rots.resize(b_count)
	rest_global.resize(b_count)
	for b in range(b_count):
		rest_rots[b] = skel.get_bone_rest(b).basis.get_rotation_quaternion()
		rest_global[b] = skel.get_bone_global_rest(b)

	var info: Dictionary = {
		"skeleton": skel,
		"rest_rots": rest_rots,
	}

	# Spine_0..15
	var spine_bones := PackedInt32Array()
	var spine_yaw_axes: Array[Vector3] = []
	var spine_pitch_axes: Array[Vector3] = []
	for i in range(20):
		var bi := skel.find_bone("Spine_%d" % i)
		if bi >= 0:
			spine_bones.append(bi)
			var inv_b := rest_global[bi].basis.inverse()
			spine_yaw_axes.append((inv_b * Vector3.UP).normalized())
			spine_pitch_axes.append((inv_b * Vector3.RIGHT).normalized())
	info["spine_bones"] = spine_bones
	info["spine_yaw_axes"] = spine_yaw_axes
	info["spine_pitch_axes"] = spine_pitch_axes

	if mode == Mode.OARFISH_AMIIFORM:
		# Dorsal_0..23: waves laterally left/right around the longitudinal (-Z / +Z) axis!
		var dorsal_bones := PackedInt32Array()
		var dorsal_roll_axes: Array[Vector3] = []
		for i in range(32):
			var bi := skel.find_bone("Dorsal_%d" % i)
			if bi >= 0:
				dorsal_bones.append(bi)
				var inv_b := rest_global[bi].basis.inverse()
				dorsal_roll_axes.append((inv_b * Vector3.BACK).normalized())
		info["dorsal_bones"] = dorsal_bones
		info["dorsal_roll_axes"] = dorsal_roll_axes

		# Crest_0..2
		var crest_bones := PackedInt32Array()
		var crest_pitch_axes: Array[Vector3] = []
		var crest_yaw_axes: Array[Vector3] = []
		for i in range(6):
			var bi := skel.find_bone("Crest_%d" % i)
			if bi >= 0:
				crest_bones.append(bi)
				var inv_b := rest_global[bi].basis.inverse()
				crest_pitch_axes.append((inv_b * Vector3.RIGHT).normalized())
				crest_yaw_axes.append((inv_b * Vector3.UP).normalized())
		info["crest_bones"] = crest_bones
		info["crest_pitch_axes"] = crest_pitch_axes
		info["crest_yaw_axes"] = crest_yaw_axes

	# Shared named appendages (Jaw, GillL/R, PecL/R, PelvicL/R)
	var named_map := {
		"jaw": "Jaw",
		"gill_l": "GillL",
		"gill_r": "GillR",
		"pec_l": "PecL",
		"pec_r": "PecR",
		"pelvic_l": "PelvicL",
		"pelvic_r": "PelvicR",
	}
	for k in named_map.keys():
		var bi := skel.find_bone(str(named_map[k]))
		info[k] = bi
		if bi >= 0:
			var inv_b := rest_global[bi].basis.inverse()
			info[k + "_yaw_axis"] = (inv_b * Vector3.UP).normalized()
			info[k + "_pitch_axis"] = (inv_b * Vector3.RIGHT).normalized()

	return info


func _sample_floor(x: float, z: float) -> Dictionary:
	if not _height_query.is_valid():
		return {"height": -2.0, "normal": Vector3.UP}
	var res: Variant = _height_query.call(x, z)
	if res is Dictionary:
		var d: Dictionary = res
		var h := float(d.get("height", d.get("y", (d["pos"] as Vector3).y if d.has("pos") else -2.0)))
		var n: Vector3 = d.get("normal", d.get("nrm", Vector3.UP))
		return {"height": h, "normal": n.normalized() if n.length_squared() > 1e-6 else Vector3.UP}
	return {"height": float(res), "normal": Vector3.UP}


static func _find_skeleton(node: Node) -> Skeleton3D:
	if node is Skeleton3D:
		return node as Skeleton3D
	for ch in node.get_children():
		var found := _find_skeleton(ch)
		if found != null:
			return found
	return null
