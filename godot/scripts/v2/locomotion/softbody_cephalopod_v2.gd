class_name SoftbodyCephalopodV2
extends Node3D

## Flapjack Octopus / Mendako (メンダコ / Opisthoteuthis depressa) 31-Bone Softbody Skeleton3D Controller
## Real cirrate octopod biomechanics:
## 1. BENTHIC_REST (Pancake settle): soft gelatinous flattening on cold-seep mud, splayed arms conforming to seabed normal, slow respiratory pulse
## 2. UMBRELLA_PULSE (Medusoid takeoff): wide web flare -> proximal-to-distal bell contraction wave generating upward jet impulse
## 3. FIN_SWIM (Ear-fin sculling): two-segment lateral ear fins (EarL/R_0..1) beating with distal phase lag & feathering twist
## 4. PARACHUTE_GLIDE (Passive umbrella descent): arms flared into buoyant parachute canopy with 2nd-order spring-damper skirt drag/inertia

enum State {
	BENTHIC_REST,
	UMBRELLA_PULSE,
	FIN_SWIM,
	PARACHUTE_GLIDE,
}

var _octos: Array[Dictionary] = []
var _height_query: Callable = Callable()
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()
var _sim_time: float = 0.0

var _params: Dictionary = {
	"home_center": Vector3(13.5, -8.5, -1.0),
	"home_radius": 4.2,
	"max_altitude_above_floor": 3.2,
	"min_swim_altitude": 0.9,
	"rest_height_offset": 0.055,
	# State durations (seconds)
	"rest_dur_min": 5.5,
	"rest_dur_max": 11.0,
	"pulse_dur_min": 2.4,
	"pulse_dur_max": 4.0,
	"swim_dur_min": 5.0,
	"swim_dur_max": 9.5,
	"glide_dur_min": 4.5,
	"glide_dur_max": 8.0,
	# Locomotion speeds & kinematics (calibrated to biomechanics_spec.md §7)
	"fin_swim_speed": 0.14,
	"pulse_up_impulse": 0.28,
	"pulse_hz": 0.36, # slow 2.2-3.2 s medusoid takeoff bell pulse!
	"ear_flap_hz_swim": 1.25, # 0.8-1.6 Hz ear-fin sculling
	"ear_flap_hz_glide": 0.45,
	"ear_flap_amp_rad": 0.64,
	"ear_feather_rad": 0.36,
	"glide_sink_speed": 0.055, # slow passive parachute drag descent (~0.04-0.06 m/s)
	"breath_hz": 0.28,
	# Spring-damper secondary motion for soft umbrella skirt
	"skirt_stiffness": 18.0,
	"skirt_damping": 4.8,
	"drag_billow_gain": 1.35,
}


func setup(cfg: Dictionary, height_query: Callable, seed_val: int = 20261215) -> void:
	_rng.seed = seed_val
	_height_query = height_query
	for k in cfg.keys():
		if _params.has(k):
			_params[k] = cfg[k]
	_octos.clear()


func register_mendako(rig_inst: Dictionary, spawn_xz: Vector2, scale_val: float = 1.0, initial_state: int = -1) -> int:
	var root: Node3D = rig_inst["root"]
	if root.get_parent() == null:
		add_child(root)

	var surf := _sample_floor(spawn_xz.x, spawn_xz.y)
	var state: State
	if initial_state >= 0 and initial_state <= State.PARACHUTE_GLIDE:
		state = initial_state as State
	else:
		var r := _rng.randf()
		if r < 0.35:
			state = State.PARACHUTE_GLIDE
		elif r < 0.70:
			state = State.FIN_SWIM
		else:
			state = State.BENTHIC_REST

	var start_alt := float(_params["rest_height_offset"]) * scale_val
	if state == State.FIN_SWIM:
		start_alt = _rng.randf_range(1.2, 2.5)
	elif state == State.PARACHUTE_GLIDE:
		start_alt = _rng.randf_range(1.8, 3.0)
	elif state == State.UMBRELLA_PULSE:
		start_alt = _rng.randf_range(0.4, 1.2)

	var start_pos := Vector3(spawn_xz.x, float(surf["height"]) + start_alt, spawn_xz.y)
	var yaw := _rng.randf_range(0.0, TAU)
	var fwd := Vector3(sin(yaw), 0.0, cos(yaw)).normalized()
	var skel_info := _bind_mendako_skeleton(root, rig_inst)

	# Per-arm spring-damper states (8 arms x 2 distal segments) for soft secondary drag
	var arm_spring_pos := PackedFloat32Array()
	var arm_spring_vel := PackedFloat32Array()
	arm_spring_pos.resize(16)
	arm_spring_vel.resize(16)
	for i in range(16):
		arm_spring_pos[i] = 0.0
		arm_spring_vel[i] = 0.0

	var octo := {
		"root": root,
		"skel_info": skel_info,
		"scale": scale_val,
		"home_xz": spawn_xz,
		"pos": start_pos,
		"vel": Vector3.ZERO,
		"prev_vel": Vector3.ZERO,
		"fwd": fwd,
		"up": Vector3.UP if state != State.BENTHIC_REST else (surf["normal"] as Vector3),
		"state": state,
		"state_timer": _next_state_duration(state),
		"state_elapsed": 0.0,
		"pulse_phase": _rng.randf_range(0.0, TAU),
		"ear_phase": _rng.randf_range(0.0, TAU),
		"breath_phase": _rng.randf_range(0.0, TAU),
		"wander_angle": yaw,
		"pancake_blend": 1.0 if state == State.BENTHIC_REST else 0.0,
		"arm_spring_pos": arm_spring_pos,
		"arm_spring_vel": arm_spring_vel,
		"live_pos": start_pos,
	}
	_octos.append(octo)
	_apply_transform_and_pose(octo, 0.016, Vector3.ZERO)
	return _octos.size() - 1


func update_cephalopods(dt: float) -> void:
	if _octos.is_empty():
		return
	var step_dt := clampf(dt, 0.001, 0.06)
	_sim_time += step_dt

	var home_center: Vector3 = _params["home_center"]
	var home_r: float = float(_params["home_radius"])
	var max_alt: float = float(_params["max_altitude_above_floor"])
	var rest_off: float = float(_params["rest_height_offset"])

	for octo in _octos:
		var sc: float = float(octo["scale"])
		var pos: Vector3 = octo["pos"]
		var vel: Vector3 = octo["vel"]
		var prev_vel := vel
		var fwd: Vector3 = octo["fwd"]
		var state: State = octo["state"] as State

		var surf := _sample_floor(pos.x, pos.z)
		var floor_y: float = float(surf["height"])
		var floor_nrm: Vector3 = surf["normal"]
		var altitude := pos.y - floor_y

		# 1. State machine transitions
		var state_timer: float = float(octo["state_timer"]) - step_dt
		var state_elapsed: float = float(octo["state_elapsed"]) + step_dt
		octo["state_elapsed"] = state_elapsed

		var next_state := state
		match state:
			State.BENTHIC_REST:
				if state_timer <= 0.0:
					next_state = State.UMBRELLA_PULSE
			State.UMBRELLA_PULSE:
				if state_timer <= 0.0 or altitude > max_alt * 0.88:
					next_state = State.FIN_SWIM if _rng.randf() < 0.58 else State.PARACHUTE_GLIDE
			State.FIN_SWIM:
				if state_timer <= 0.0:
					next_state = State.PARACHUTE_GLIDE if altitude > 0.7 else State.UMBRELLA_PULSE
			State.PARACHUTE_GLIDE:
				if altitude <= rest_off * sc + 0.04:
					next_state = State.BENTHIC_REST
				elif state_timer <= 0.0:
					next_state = State.FIN_SWIM if _rng.randf() < 0.65 else State.UMBRELLA_PULSE

		if next_state != state:
			state = next_state
			octo["state"] = state
			state_timer = _next_state_duration(state)
			octo["state_elapsed"] = 0.0
			if state == State.UMBRELLA_PULSE:
				octo["pulse_phase"] = 0.0
		octo["state_timer"] = state_timer

		# 2. Home-zone horizontal steering
		var to_home := Vector2(home_center.x - pos.x, home_center.z - pos.z)
		var dist_home := to_home.length()
		var wander_ang: float = float(octo["wander_angle"]) + sin(_sim_time * 0.45 + float(octo["breath_phase"])) * 0.35 * step_dt
		if dist_home > home_r * 0.72:
			var home_ang := atan2(to_home.x, to_home.y)
			wander_ang = lerp_angle(wander_ang, home_ang, 1.0 - exp(-step_dt * 1.1))
		octo["wander_angle"] = wander_ang
		var desired_horiz := Vector3(sin(wander_ang), 0.0, cos(wander_ang)).normalized()

		# 3. Physics per biomechanical state
		var pulse_hz: float = float(_params["pulse_hz"])
		var ear_hz: float = float(_params["ear_flap_hz_swim"])
		var target_vel := Vector3.ZERO
		var target_up := Vector3.UP

		match state:
			State.BENTHIC_REST:
				ear_hz = 0.22
				target_vel = Vector3.ZERO
				pos.y = lerpf(pos.y, floor_y + rest_off * sc, 1.0 - exp(-step_dt * 4.5))
				vel = vel.lerp(Vector3.ZERO, 1.0 - exp(-step_dt * 5.0))
				target_up = floor_nrm

			State.UMBRELLA_PULSE:
				ear_hz = 1.65
				var p_ph := float(octo["pulse_phase"]) + step_dt * TAU * pulse_hz
				octo["pulse_phase"] = p_ph
				# Power stroke during contraction half-cycle (sin > 0) produces buoyant upward burst
				var thrust_wave := maxf(0.0, sin(p_ph - 0.55))
				var up_spd := float(_params["pulse_up_impulse"]) * (0.35 + 1.15 * pow(thrust_wave, 1.4))
				if altitude > max_alt:
					up_spd *= 0.15
				target_vel = desired_horiz * (float(_params["fin_swim_speed"]) * 0.65) + Vector3.UP * up_spd
				vel = vel.lerp(target_vel, 1.0 - exp(-step_dt * 3.8))
				fwd = fwd.slerp(desired_horiz, 1.0 - exp(-step_dt * 1.6)).normalized()
				target_up = (Vector3.UP + desired_horiz * 0.12).normalized()

			State.FIN_SWIM:
				ear_hz = float(_params["ear_flap_hz_swim"])
				var cruise_alt := lerpf(float(_params["min_swim_altitude"]), max_alt * 0.78, 0.5 + 0.5 * sin(_sim_time * 0.25 + float(octo["breath_phase"])))
				var alt_err := clampf(cruise_alt - altitude, -0.8, 0.8)
				var ear_surge := 1.0 + 0.14 * sin(float(octo["ear_phase"]))
				target_vel = desired_horiz * (float(_params["fin_swim_speed"]) * ear_surge) + Vector3.UP * (alt_err * 0.28)
				vel = vel.lerp(target_vel, 1.0 - exp(-step_dt * 2.4))
				fwd = fwd.slerp(desired_horiz, 1.0 - exp(-step_dt * 1.4)).normalized()
				# Slight forward head-tilt during fin sculling
				target_up = (Vector3.UP + fwd * 0.20).normalized()

			State.PARACHUTE_GLIDE:
				ear_hz = float(_params["ear_flap_hz_glide"])
				var drift_sway := Vector3(
					sin(_sim_time * 0.52 + float(octo["breath_phase"])) * 0.07,
					-float(_params["glide_sink_speed"]),
					cos(_sim_time * 0.44 + float(octo["breath_phase"])) * 0.07
				)
				target_vel = desired_horiz * 0.08 + drift_sway
				vel = vel.lerp(target_vel, 1.0 - exp(-step_dt * 1.8))
				fwd = fwd.slerp(desired_horiz, 1.0 - exp(-step_dt * 0.6)).normalized()
				# Gentle pendulum sway while parachuting down
				target_up = (Vector3.UP + Vector3(sin(_sim_time * 0.65) * 0.12, 0.0, cos(_sim_time * 0.58) * 0.12)).normalized()

		if state != State.BENTHIC_REST:
			pos += vel * step_dt
			var new_surf := _sample_floor(pos.x, pos.z)
			pos.y = maxf(pos.y, float(new_surf["height"]) + rest_off * sc)

		var accel := (vel - prev_vel) / maxf(step_dt, 0.005)
		octo["pos"] = pos
		octo["vel"] = vel
		octo["prev_vel"] = vel
		octo["fwd"] = fwd
		octo["up"] = (octo["up"] as Vector3).slerp(target_up, 1.0 - exp(-step_dt * 2.8)).normalized()
		octo["ear_phase"] = fposmod(float(octo["ear_phase"]) + step_dt * TAU * ear_hz, TAU * 64.0)
		octo["breath_phase"] = fposmod(float(octo["breath_phase"]) + step_dt * TAU * float(_params["breath_hz"]), TAU * 64.0)
		octo["pancake_blend"] = lerpf(float(octo["pancake_blend"]), 1.0 if state == State.BENTHIC_REST else 0.0, 1.0 - exp(-step_dt * 2.2))
		octo["live_pos"] = pos

		_apply_transform_and_pose(octo, step_dt, accel)


func get_mendako_pos(index: int = 0) -> Vector3:
	if _octos.is_empty():
		return _params["home_center"]
	return _octos[clampi(index, 0, _octos.size() - 1)]["live_pos"]


func get_mendako_count() -> int:
	return _octos.size()


func _apply_transform_and_pose(octo: Dictionary, dt: float, accel: Vector3) -> void:
	var root: Node3D = octo["root"]
	var sc: float = float(octo["scale"])
	var pos: Vector3 = octo["pos"]
	var fwd: Vector3 = octo["fwd"]
	var up: Vector3 = octo["up"]
	var vel: Vector3 = octo["vel"]
	var state: State = octo["state"] as State
	var pancake: float = float(octo["pancake_blend"])

	# Build orthonormal basis (Forward = -Z, Up = +Y)
	var z_axis := -(fwd - up * fwd.dot(up))
	if z_axis.length_squared() < 1e-5:
		z_axis = Vector3.BACK
	else:
		z_axis = z_axis.normalized()
	var x_axis := up.cross(z_axis).normalized()
	var y_axis := z_axis.cross(x_axis).normalized()
	var basis := Basis(x_axis, y_axis, z_axis)

	# Gelatinous pancake flattening on seabed + subtle respiratory volume conservation
	var breath := sin(float(octo["breath_phase"]))
	var scale_xz := sc * lerpf(1.0 + breath * 0.025, 1.15 + breath * 0.03, pancake)
	var scale_y := sc * lerpf(1.0 - breath * 0.025, 0.74 - breath * 0.03, pancake)
	root.transform = Transform3D(basis.scaled(Vector3(scale_xz, scale_y, scale_xz)), pos)

	var skel_info: Dictionary = octo["skel_info"]
	var skel: Skeleton3D = skel_info.get("skeleton", null)
	if skel == null:
		return

	var rest_rots: Array = skel_info["rest_rots"]
	var ear_ph: float = float(octo["ear_phase"])
	var pulse_ph: float = float(octo["pulse_phase"])
	var breath_ph: float = float(octo["breath_phase"])

	# 1. Mantle soft gelatinous jiggle & respiratory dome bob
	var mantle_idx: int = int(skel_info.get("mantle_bone", -1))
	if mantle_idx >= 0:
		var m_pitch := clampf(-vel.y * 0.18 + sin(breath_ph) * 0.04, -0.22, 0.22)
		var m_roll := clampf(sin(ear_ph) * 0.045 * (1.0 - pancake), -0.15, 0.15)
		var m_rest: Quaternion = rest_rots[mantle_idx]
		skel.set_bone_pose_rotation(mantle_idx, m_rest * Quaternion.from_euler(Vector3(m_pitch, 0.0, m_roll)))

	# 2. Ear-fin sculling (EarL_0/1, EarR_0/1) with proximal-to-distal flex lag + feather twist
	var ear_amp := float(_params["ear_flap_amp_rad"])
	var ear_feather := float(_params["ear_feather_rad"])
	if state == State.BENTHIC_REST:
		ear_amp *= 0.16
		ear_feather *= 0.12
	elif state == State.PARACHUTE_GLIDE:
		ear_amp *= 0.42
		ear_feather *= 0.35
	elif state == State.UMBRELLA_PULSE:
		ear_amp *= 0.85

	for side_i in range(2):
		var side_sign := -1.0 if side_i == 0 else 1.0 # -1 = Left, +1 = Right
		var b0_key := "ear_l0" if side_i == 0 else "ear_r0"
		var b1_key := "ear_l1" if side_i == 0 else "ear_r1"
		var b0: int = int(skel_info.get(b0_key, -1))
		var b1: int = int(skel_info.get(b1_key, -1))
		var flap0 := sin(ear_ph) * ear_amp
		var feather0 := cos(ear_ph) * ear_feather
		# Empirical 65-85 deg (~1.28 rad) distal fin phase lag for supple figure-8 feathering
		var flap1 := sin(ear_ph - 1.28) * ear_amp * 0.72
		var feather1 := cos(ear_ph - 1.28) * ear_feather * 0.50

		if b0 >= 0:
			var flap_axis: Vector3 = skel_info[b0_key + "_flap_axis"]
			var twist_axis: Vector3 = skel_info[b0_key + "_twist_axis"]
			var q0 := Quaternion(flap_axis, side_sign * flap0) * Quaternion(twist_axis, feather0)
			skel.set_bone_pose_rotation(b0, (rest_rots[b0] as Quaternion) * q0)
		if b1 >= 0:
			var flap_axis1: Vector3 = skel_info[b1_key + "_flap_axis"]
			var twist_axis1: Vector3 = skel_info[b1_key + "_twist_axis"]
			var q1 := Quaternion(flap_axis1, side_sign * flap1) * Quaternion(twist_axis1, feather1)
			skel.set_bone_pose_rotation(b1, (rest_rots[b1] as Quaternion) * q1)

	# 3. 8-Arm Webbed Umbrella with Medusoid Wave + 2nd-Order Spring-Damper Skirt Inertia!
	var arm_chains: Array = skel_info.get("arms", [])
	var spring_pos: PackedFloat32Array = octo["arm_spring_pos"]
	var spring_vel: PackedFloat32Array = octo["arm_spring_vel"]
	var k_stiff: float = float(_params["skirt_stiffness"])
	var c_damp: float = float(_params["skirt_damping"])
	var drag_gain: float = float(_params["drag_billow_gain"])

	# Vertical hydrodynamic drag lifts skirt UP when descending (vel.y < 0) and pulls DOWN when ascending (vel.y > 0)
	var vert_drag := clampf((-vel.y * drag_gain) - accel.y * 0.14, -0.68, 0.78)

	for arm_i in range(arm_chains.size()):
		var chain: Dictionary = arm_chains[arm_i]
		var b_indices: PackedInt32Array = chain["bones"]
		var flare_axes: Array = chain["flare_axes"]
		var sway_axes: Array = chain["sway_axes"]
		var arm_az: float = float(arm_i) * (TAU / 8.0)

		# Directional fluid drag: trailing arms behind velocity sweep slightly outward/back
		var arm_dir_w := basis * Vector3(cos(arm_az), 0.0, sin(arm_az))
		var horiz_drag := clampf(-arm_dir_w.dot(vel) * 0.45, -0.25, 0.35)

		# Target umbrella opening angle per segment (positive = flare open / lift skirt, negative = contract downward)
		var target0 := 0.0
		var target1 := 0.0
		var target2 := 0.0
		match state:
			State.BENTHIC_REST:
				# Splay smoothly flat onto mud with gentle breathing ripple
				target0 = 0.46 + sin(breath_ph + arm_az * 0.5) * 0.04
				target1 = 0.22 + sin(breath_ph + arm_az) * 0.05
				target2 = -0.08 + sin(breath_ph - 0.6 + arm_az) * 0.06
			State.UMBRELLA_PULSE:
				# Traveling proximal-to-distal medusoid bell wave!
				target0 = 0.15 + sin(pulse_ph) * 0.48
				target1 = 0.08 + sin(pulse_ph - 0.75) * 0.55
				target2 = 0.02 + sin(pulse_ph - 1.45) * 0.62
			State.FIN_SWIM:
				# Relaxed streaming umbrella bell trailing behind fin propulsion
				var gentle := sin(ear_ph * 0.5 + arm_az) * 0.07
				target0 = -0.14 + horiz_drag * 0.45 + gentle
				target1 = -0.08 + vert_drag * 0.35 + horiz_drag * 0.55 + gentle
				target2 = 0.04 + vert_drag * 0.55 + horiz_drag * 0.65 - gentle
			State.PARACHUTE_GLIDE:
				# Iconic wide flared parachute dome with billowing skirt edge!
				var ripple := sin(_sim_time * 1.4 + arm_az * 2.0) * 0.09
				target0 = 0.42 + vert_drag * 0.28 + ripple * 0.5
				target1 = 0.26 + vert_drag * 0.48 + ripple
				target2 = 0.18 + vert_drag * 0.62 + sin(_sim_time * 1.4 - 0.8 + arm_az * 2.0) * 0.14

		# Integrate 2nd-order spring-damper on segments 1 and 2 for true gelatinous lag & overshoot
		var s1_idx := arm_i * 2
		var s2_idx := arm_i * 2 + 1
		if s2_idx < spring_pos.size():
			var x1 := spring_pos[s1_idx]
			var v1 := spring_vel[s1_idx]
			var a1 := (target1 - x1) * k_stiff - v1 * c_damp
			v1 += a1 * dt
			x1 += v1 * dt
			spring_pos[s1_idx] = clampf(x1, -1.1, 1.1)
			spring_vel[s1_idx] = v1

			var x2 := spring_pos[s2_idx]
			var v2 := spring_vel[s2_idx]
			var a2 := (target2 - x2) * (k_stiff * 0.72) - v2 * (c_damp * 0.82)
			v2 += a2 * dt
			x2 += v2 * dt
			spring_pos[s2_idx] = clampf(x2, -1.25, 1.25)
			spring_vel[s2_idx] = v2

			target1 = spring_pos[s1_idx]
			target2 = spring_pos[s2_idx]

		var seg_angles := [target0, target1, target2]
		var lateral_wave := sin(_sim_time * 1.15 + arm_az * 1.5) * (0.04 if state == State.BENTHIC_REST else 0.09)

		for seg_i in range(mini(b_indices.size(), 3)):
			var bi := b_indices[seg_i]
			if bi < 0:
				continue
			var flare_axis: Vector3 = flare_axes[seg_i]
			var sway_axis: Vector3 = sway_axes[seg_i]
			var q_arm := Quaternion(flare_axis, float(seg_angles[seg_i])) * Quaternion(sway_axis, lateral_wave * (0.4 + 0.4 * float(seg_i)))
			skel.set_bone_pose_rotation(bi, (rest_rots[bi] as Quaternion) * q_arm)

	octo["arm_spring_pos"] = spring_pos
	octo["arm_spring_vel"] = spring_vel


func _bind_mendako_skeleton(root: Node3D, rig_inst: Dictionary) -> Dictionary:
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
		"mantle_bone": skel.find_bone("Mantle"),
	}

	# Bind ear fins and compute exact local flap & feather axes from global rest orientation
	for pair in [["ear_l0", "EarL_0", -1.0], ["ear_l1", "EarL_1", -1.0], ["ear_r0", "EarR_0", 1.0], ["ear_r1", "EarR_1", 1.0]]:
		var key: String = pair[0]
		var bname: String = pair[1]
		var sgn: float = pair[2]
		var bi := skel.find_bone(bname)
		info[key] = bi
		if bi >= 0:
			var inv_b := rest_global[bi].basis.inverse()
			# Flapping up/down rotates around skeleton -Z (forward) axis; feathering twists around outward ±X axis
			info[key + "_flap_axis"] = (inv_b * Vector3.FORWARD).normalized()
			info[key + "_twist_axis"] = (inv_b * Vector3(sgn, 0.0, 0.0)).normalized()

	# Bind 8 radial arms (Arm_0..7 x segments 0..2) with auto-computed tangential flare axis!
	var arms: Array[Dictionary] = []
	for arm_i in range(8):
		var bones := PackedInt32Array()
		var flare_axes: Array[Vector3] = []
		var sway_axes: Array[Vector3] = []
		var fallback_az := float(arm_i) * (TAU / 8.0)

		for seg_i in range(3):
			var bi := skel.find_bone("Arm_%d_%d" % [arm_i, seg_i])
			bones.append(bi)
			if bi >= 0:
				var g_xf := rest_global[bi]
				var radial := Vector3(g_xf.origin.x, 0.0, g_xf.origin.z)
				if radial.length_squared() < 1e-5:
					radial = Vector3(cos(fallback_az), 0.0, sin(fallback_az))
				else:
					radial = radial.normalized()
				# Right-hand rule: rotating around tangent = UP x radial pitches radial outward tip UP (+Y) for positive angle!
				var tangent_skel := Vector3.UP.cross(radial).normalized()
				var inv_b := g_xf.basis.inverse()
				flare_axes.append((inv_b * tangent_skel).normalized())
				sway_axes.append((inv_b * Vector3.UP).normalized())
			else:
				flare_axes.append(Vector3.RIGHT)
				sway_axes.append(Vector3.UP)

		arms.append({
			"bones": bones,
			"flare_axes": flare_axes,
			"sway_axes": sway_axes,
		})
	info["arms"] = arms
	return info


func _next_state_duration(state: State) -> float:
	match state:
		State.BENTHIC_REST:
			return _rng.randf_range(float(_params["rest_dur_min"]), float(_params["rest_dur_max"]))
		State.UMBRELLA_PULSE:
			return _rng.randf_range(float(_params["pulse_dur_min"]), float(_params["pulse_dur_max"]))
		State.FIN_SWIM:
			return _rng.randf_range(float(_params["swim_dur_min"]), float(_params["swim_dur_max"]))
		_:
			return _rng.randf_range(float(_params["glide_dur_min"]), float(_params["glide_dur_max"]))


func _sample_floor(x: float, z: float) -> Dictionary:
	if not _height_query.is_valid():
		return {"height": -8.8, "normal": Vector3.UP}
	var res: Variant = _height_query.call(x, z)
	if res is Dictionary:
		var d: Dictionary = res
		var h := float(d.get("height", d.get("y", (d["pos"] as Vector3).y if d.has("pos") else -8.8)))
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
