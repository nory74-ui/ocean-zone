class_name ArthropodSwimmerV2
extends Node3D

## Deep-Sea Arthropod Locomotion Controller (Godot 4.8 Forward+)
## Supports two biologically distinct Suruga Bay arthropod species:
## 1. SAKURA SHRIMP (サクラエビ / Lucensosergia lucens):
##    - Mesopelagic swirling vortex aggregation with soft schooling cohesion
##    - Posterior-to-anterior metachronal pleopod (Pleopod_0..4) beating for hovering/cruising at subtle head-up pitch
##    - Sweeping hydrodynamic long crimson antennae (AntL/R_0..2) with velocity-lag inertia
##    - Stochastic Caridoid Tail-Flip Escape Reflex: explosive ventral flexion of Abd_0..5 + TailFan propelling backward,
##      followed by fluid drag deceleration, photophore pulse, and smooth recovery
## 2. GIANT ISOPOD (オオグソクムシ / Bathynomus doederleini):
##    - 7-Tergite terrain-conforming articulated armor spine (Tergite_0..6 + Pleotelson) matching rock/mud contours via HeightQuery
##    - 14-Leg (Leg_{L,R}{0..6}) metachronal benthic crawl alternating with low-energy resting & slow gill ventilation
##    - Periodic pleopod-driven swimming bursts (lifting off cold-seep seabed with tucked walking legs & rapid Pleopod_0..2 beats)

enum ShrimpState {
	HOVER_SWARM,
	TAIL_FLIP_SNAP,
	TAIL_FLIP_RECOVER,
}

enum IsopodState {
	CRAWL,
	REST,
	SWIM_BURST,
}

var _shrimp: Array[Dictionary] = []
var _isopods: Array[Dictionary] = []
var _height_query: Callable = Callable()
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()
var _cam_pos: Vector3 = Vector3.ZERO
var _has_cam_pos: bool = false
var _frame_counter: int = 0
var _sim_time: float = 0.0

var _params: Dictionary = {
	# Sakura shrimp parameters
	"shrimp_vortex_center": Vector3(-3.5, 14.2, 1.5),
	"shrimp_vortex_radius": 3.8,
	"shrimp_vortex_height": 2.6,
	"shrimp_vortex_omega": 0.24,
	"shrimp_cruise_speed": 0.34,
	"shrimp_hover_pitch_rad": 0.32, # authentic +12..+28 deg nose-up hover pitch
	"shrimp_pleopod_hz": 8.2, # 6-11 Hz posterior-to-anterior metachronal pleopods
	"shrimp_escape_prob_per_sec": 0.075, # stochastic caridoid reflex rate per individual
	"shrimp_escape_impulse": 2.20, # rapid backward dart speed (12-20 BL/s)
	"shrimp_snap_dur": 0.085, # empirical 45-90 ms explosive flexion!
	"shrimp_recover_dur": 0.38,
	"shrimp_biolum_base": 1.6,
	"shrimp_biolum_flash": 3.8,
	# Giant isopod parameters
	"isopod_home_center": Vector3(14.2, -8.8, -1.0),
	"isopod_home_radius": 4.2,
	"isopod_crawl_speed": 0.11,
	"isopod_swim_speed": 0.36,
	"isopod_crawl_dur_min": 10.0,
	"isopod_crawl_dur_max": 22.0,
	"isopod_rest_dur_min": 8.0,
	"isopod_rest_dur_max": 16.0,
	"isopod_swim_dur_min": 4.8,
	"isopod_swim_dur_max": 8.2,
	"isopod_swim_prob": 0.34, # periodic inverted swimming burst probability
	"isopod_leg_hz": 1.75, # 1.2-2.2 Hz 14-leg metachronal crawl
	"isopod_pleopod_rest_hz": 1.45, # gill ventilation
	"isopod_pleopod_swim_hz": 5.4, # 4.0-6.5 Hz vigorous inverted pleopod propulsion
	"isopod_body_len": 0.45,
	"isopod_floor_offset": 0.045,
}


func setup(cfg: Dictionary, height_query: Callable, seed_val: int = 20261217) -> void:
	_rng.seed = seed_val
	_height_query = height_query
	for k in cfg.keys():
		if _params.has(k):
			_params[k] = cfg[k]
	_shrimp.clear()
	_isopods.clear()


func register_sakura_shrimp(rig_inst: Dictionary, scale_val: float = 1.0) -> int:
	var root: Node3D = rig_inst["root"]
	if root.get_parent() == null:
		add_child(root)

	var center: Vector3 = _params["shrimp_vortex_center"]
	var r_max: float = float(_params["shrimp_vortex_radius"])
	var h_max: float = float(_params["shrimp_vortex_height"])
	var angle := _rng.randf_range(0.0, TAU)
	var orbit_r := _rng.randf_range(0.28, 1.0) * r_max
	var orbit_y := _rng.randf_range(-0.85, 0.85) * h_max
	var pos := center + Vector3(cos(angle) * orbit_r, orbit_y, sin(angle) * orbit_r)
	var tangent := Vector3(-sin(angle), 0.0, cos(angle)).normalized()
	var skel_info := _bind_shrimp_skeleton(root, rig_inst)

	var s := {
		"root": root,
		"skel_info": skel_info,
		"materials": rig_inst.get("materials", {}),
		"scale": scale_val,
		"pos": pos,
		"vel": tangent * float(_params["shrimp_cruise_speed"]),
		"fwd": tangent,
		"orbit_angle": angle,
		"orbit_r": orbit_r,
		"orbit_y": orbit_y,
		"bob_phase": _rng.randf_range(0.0, TAU),
		"bob_freq": _rng.randf_range(0.45, 0.95),
		"pleopod_phase": _rng.randf_range(0.0, TAU),
		"state": ShrimpState.HOVER_SWARM,
		"state_timer": 0.0,
		"curl_amount": 0.0,
		"biolum_flash": 0.0,
		"ant_lag_pitch": 0.0,
		"ant_lag_yaw": 0.0,
		"live_pos": pos,
	}
	_shrimp.append(s)
	_apply_shrimp_transform_and_pose(s, _shrimp.size() - 1)
	return _shrimp.size() - 1


func register_giant_isopod(rig_inst: Dictionary, spawn_xz: Vector2, scale_val: float = 1.0, initial_state: int = -1) -> int:
	var root: Node3D = rig_inst["root"]
	if root.get_parent() == null:
		add_child(root)

	var surf := _sample_floor(spawn_xz.x, spawn_xz.y)
	var state: IsopodState
	if initial_state >= 0 and initial_state <= IsopodState.SWIM_BURST:
		state = initial_state as IsopodState
	else:
		var r := _rng.randf()
		if r < 0.55:
			state = IsopodState.CRAWL
		elif r < 0.85:
			state = IsopodState.REST
		else:
			state = IsopodState.SWIM_BURST

	var yaw := _rng.randf_range(0.0, TAU)
	var fwd := Vector3(sin(yaw), 0.0, cos(yaw)).normalized()
	var floor_off := float(_params["isopod_floor_offset"]) * scale_val
	var pos := Vector3(spawn_xz.x, float(surf["height"]) + floor_off + (0.9 if state == IsopodState.SWIM_BURST else 0.0), spawn_xz.y)
	var skel_info := _bind_isopod_skeleton(root, rig_inst)

	var iso := {
		"root": root,
		"skel_info": skel_info,
		"scale": scale_val,
		"pos": pos,
		"vel": Vector3.ZERO,
		"fwd": fwd,
		"up": surf["normal"] as Vector3,
		"wander_angle": yaw,
		"state": state,
		"state_timer": _next_isopod_duration(state),
		"state_elapsed": 0.0,
		"swim_target_alt": _rng.randf_range(0.75, 1.55),
		"leg_phase": _rng.randf_range(0.0, TAU),
		"pleopod_phase": _rng.randf_range(0.0, TAU),
		"ant_phase": _rng.randf_range(0.0, TAU),
		"swim_blend": 1.0 if state == IsopodState.SWIM_BURST else 0.0,
		"invert_roll": PI if state == IsopodState.SWIM_BURST else 0.0,
		"live_pos": pos,
	}
	_isopods.append(iso)
	_apply_isopod_transform_and_pose(iso, 0.016)
	return _isopods.size() - 1


func set_camera_position(world_pos: Vector3) -> void:
	_cam_pos = world_pos
	_has_cam_pos = true


func update_arthropods(dt: float) -> void:
	var step_dt := clampf(dt, 0.001, 0.06)
	_sim_time += step_dt
	_frame_counter += 1
	_update_all_shrimp(step_dt)
	_update_all_isopods(step_dt)


func get_shrimp_centroid() -> Vector3:
	if _shrimp.is_empty():
		return _params["shrimp_vortex_center"]
	var acc := Vector3.ZERO
	for si in range(_shrimp.size()):
		var s: Dictionary = _shrimp[si]
		acc += s["live_pos"] as Vector3
	return acc / float(_shrimp.size())


func get_shrimp_pos(index: int = 0) -> Vector3:
	if _shrimp.is_empty():
		return _params["shrimp_vortex_center"]
	return _shrimp[clampi(index, 0, _shrimp.size() - 1)]["live_pos"]


func get_isopod_pos(index: int = 0) -> Vector3:
	if _isopods.is_empty():
		return _params["isopod_home_center"]
	return _isopods[clampi(index, 0, _isopods.size() - 1)]["live_pos"]


func _update_all_shrimp(dt: float) -> void:
	if _shrimp.is_empty():
		return
	var center: Vector3 = _params["shrimp_vortex_center"]
	var omega: float = float(_params["shrimp_vortex_omega"])
	var cruise_spd: float = float(_params["shrimp_cruise_speed"])
	var escape_prob: float = float(_params["shrimp_escape_prob_per_sec"]) * dt
	var escape_imp: float = float(_params["shrimp_escape_impulse"])
	var snap_dur: float = float(_params["shrimp_snap_dur"])
	var rec_dur: float = float(_params["shrimp_recover_dur"])

	for si in range(_shrimp.size()):
		var s: Dictionary = _shrimp[si]
		var pos: Vector3 = s["pos"]
		var vel: Vector3 = s["vel"]
		var fwd: Vector3 = s["fwd"]
		var state: ShrimpState = s["state"] as ShrimpState

		# Advance swirling mesopelagic vortex anchor
		var ang := fposmod(float(s["orbit_angle"]) + omega * dt, TAU)
		s["orbit_angle"] = ang
		var bob_ph := float(s["bob_phase"]) + dt * float(s["bob_freq"])
		s["bob_phase"] = bob_ph

		var orbit_r: float = float(s["orbit_r"])
		var target_pos := center + Vector3(
			cos(ang) * orbit_r + sin(bob_ph * 1.1) * 0.35,
			float(s["orbit_y"]) + sin(bob_ph * 1.45) * 0.42,
			sin(ang) * orbit_r + cos(bob_ph * 0.9) * 0.35
		)
		var vortex_tangent := Vector3(-sin(ang), sin(bob_ph) * 0.12, cos(ang)).normalized()

		match state:
			ShrimpState.HOVER_SWARM:
				var to_slot := target_pos - pos
				var desired_vel := vortex_tangent * cruise_spd + to_slot * 0.85
				vel = vel.lerp(desired_vel.limit_length(cruise_spd * 1.6), 1.0 - exp(-dt * 2.8))
				if vel.length_squared() > 1e-4:
					fwd = fwd.slerp(vel.normalized(), 1.0 - exp(-dt * 3.5)).normalized()
				s["curl_amount"] = lerpf(float(s["curl_amount"]), 0.0, 1.0 - exp(-dt * 6.0))
				s["biolum_flash"] = lerpf(float(s["biolum_flash"]), 0.0, 1.0 - exp(-dt * 2.5))

				# Stochastic caridoid backward tail-flip escape reflex!
				if _rng.randf() < escape_prob:
					state = ShrimpState.TAIL_FLIP_SNAP
					s["state"] = state
					s["state_timer"] = snap_dur
					# Explosive backward + slightly upward propulsion (-fwd)
					var escape_dir := (-fwd + Vector3(_rng.randf_range(-0.22, 0.22), _rng.randf_range(0.15, 0.45), _rng.randf_range(-0.22, 0.22))).normalized()
					vel = escape_dir * escape_imp
					s["biolum_flash"] = 1.0

			ShrimpState.TAIL_FLIP_SNAP:
				var t_rem := float(s["state_timer"]) - dt
				s["state_timer"] = t_rem
				# Strong hydrodynamic drag after explosive snap impulse
				vel *= exp(-dt * 3.2)
				s["curl_amount"] = lerpf(float(s["curl_amount"]), 1.0, 1.0 - exp(-dt * 26.0))
				if t_rem <= 0.0:
					state = ShrimpState.TAIL_FLIP_RECOVER
					s["state"] = state
					s["state_timer"] = rec_dur

			ShrimpState.TAIL_FLIP_RECOVER:
				var t_rem := float(s["state_timer"]) - dt
				s["state_timer"] = t_rem
				vel *= exp(-dt * 4.5)
				s["curl_amount"] = lerpf(float(s["curl_amount"]), 0.0, 1.0 - exp(-dt * 6.5))
				s["biolum_flash"] = lerpf(float(s["biolum_flash"]), 0.0, 1.0 - exp(-dt * 3.0))
				if t_rem <= 0.0:
					state = ShrimpState.HOVER_SWARM
					s["state"] = state

		pos += vel * dt
		s["pos"] = pos
		s["vel"] = vel
		s["fwd"] = fwd
		s["live_pos"] = pos

		var pleo_hz := float(_params["shrimp_pleopod_hz"]) * (0.2 if state == ShrimpState.TAIL_FLIP_SNAP else 1.0)
		s["pleopod_phase"] = fposmod(float(s["pleopod_phase"]) + dt * TAU * pleo_hz, TAU * 64.0)

		# Antennae lag behind acceleration & speed
		var fwd_speed := vel.dot(fwd)
		s["ant_lag_pitch"] = lerpf(float(s["ant_lag_pitch"]), clampf(-fwd_speed * 0.35, -0.45, 0.55), 1.0 - exp(-dt * 5.0))
		s["ant_lag_yaw"] = lerpf(float(s["ant_lag_yaw"]), sin(bob_ph * 1.8) * 0.14, 1.0 - exp(-dt * 4.0))

		_apply_shrimp_transform_and_pose(s, si)


func _apply_shrimp_transform_and_pose(s: Dictionary, shrimp_idx: int) -> void:
	var root: Node3D = s["root"]
	var pos: Vector3 = s["pos"]
	var fwd: Vector3 = s["fwd"]
	var sc: float = float(s["scale"])
	var curl: float = float(s["curl_amount"])
	var hover_pitch: float = float(_params["shrimp_hover_pitch_rad"])

	var safe_fwd := fwd if absf(fwd.y) < 0.95 else Vector3(fwd.x + 0.05, fwd.y, fwd.z).normalized()
	# Slight head-up hover posture; tilts nose up slightly more during caridoid tail-flip recoil
	var basis := Basis.looking_at(safe_fwd, Vector3.UP) * Basis(Vector3.RIGHT, hover_pitch + curl * 0.38)
	root.transform = Transform3D(basis.scaled(Vector3.ONE * sc), pos)

	# Distance-LOD skeleton bone throttling for dense sakura shrimp swarm
	if _has_cam_pos and curl < 0.05:
		var dist_sq := pos.distance_squared_to(_cam_pos)
		if dist_sq > 256.0 and ((_frame_counter + shrimp_idx) % 4) != 0:
			return
		elif dist_sq > 64.0 and ((_frame_counter + shrimp_idx) % 2) != 0:
			return

	var skel_info: Dictionary = s["skel_info"]
	var skel: Skeleton3D = skel_info.get("skeleton", null)
	if skel != null:
		var rest_rots: Array = skel_info["rest_rots"]

		# 1. Abdomen ventral flexion (Abd_0..5 + TailFan) for Caridoid Tail-Flip Escape Reflex!
		var abd_bones: PackedInt32Array = skel_info["abd_bones"]
		var abd_pitch_axes: Array = skel_info["abd_pitch_axes"]
		var n_abd := abd_bones.size()
		for i in range(n_abd):
			var bi := abd_bones[i]
			var u := float(i) / maxf(float(n_abd - 1), 1.0)
			# Ventral tuck curls abdomen underneath carapace during snap; gentle hover arch normally
			var gentle_flex := sin(float(s["bob_phase"]) * 2.0 - u * 1.4) * 0.045
			var snap_curl := -curl * (0.34 + 0.24 * u)
			skel.set_bone_pose_rotation(bi, (rest_rots[bi] as Quaternion) * Quaternion(abd_pitch_axes[i] as Vector3, snap_curl + gentle_flex))

		var tail_bi: int = int(skel_info.get("tail_fan", -1))
		if tail_bi >= 0:
			var t_axis: Vector3 = skel_info["tail_fan_pitch_axis"]
			var fan_scoop := -curl * 0.65 + sin(float(s["bob_phase"]) * 1.6) * 0.06
			skel.set_bone_pose_rotation(tail_bi, (rest_rots[tail_bi] as Quaternion) * Quaternion(t_axis, fan_scoop))

		# 2. Posterior-to-anterior metachronal pleopod rowing wave (Pleopod_0..4)
		var pleo_bones: PackedInt32Array = skel_info["pleopod_bones"]
		var pleo_pitch_axes: Array = skel_info["pleopod_pitch_axes"]
		var pleo_ph: float = float(s["pleopod_phase"])
		var n_pl := pleo_bones.size()
		for i in range(n_pl):
			var bi := pleo_bones[i]
			# Posterior pleopods lead anterior ones (Δφ = 0.20 cycle ≈ 1.25 rad per pair -> 1 full wave!)
			var rear_idx := float(n_pl - 1 - i)
			var stroke := sin(pleo_ph - rear_idx * 1.25) * 0.58 * (1.0 - curl * 0.85)
			skel.set_bone_pose_rotation(bi, (rest_rots[bi] as Quaternion) * Quaternion(pleo_pitch_axes[i] as Vector3, stroke))

		# 3. Ultra-long crimson antennae (AntL/R_0..2) hydrodynamic sweep
		var ant_p: float = float(s["ant_lag_pitch"])
		var ant_y: float = float(s["ant_lag_yaw"])
		for side_key in [["ant_l", -1.0], ["ant_r", 1.0]]:
			var key: String = side_key[0]
			var sgn: float = side_key[1]
			var ab: PackedInt32Array = skel_info[key + "_bones"]
			var p_axes: Array = skel_info[key + "_pitch_axes"]
			var y_axes: Array = skel_info[key + "_yaw_axes"]
			for seg_i in range(ab.size()):
				var bi := ab[seg_i]
				var lag_mult := 0.55 + 0.45 * float(seg_i)
				var dp := ant_p * lag_mult + sin(_sim_time * 2.2 - float(seg_i) * 0.8 + sgn) * 0.09
				var dy := sgn * (0.08 + ant_y * lag_mult) + cos(_sim_time * 1.7 - float(seg_i) * 0.7) * 0.08
				var q := Quaternion(p_axes[seg_i] as Vector3, dp) * Quaternion(y_axes[seg_i] as Vector3, dy)
				skel.set_bone_pose_rotation(bi, (rest_rots[bi] as Quaternion) * q)

	# 4. Photophore bioluminescence pulse (bright flash during caridoid escape)
	var mats: Dictionary = s["materials"]
	if mats.has("biolum"):
		var bm: Variant = mats["biolum"]
		var energy := lerpf(float(_params["shrimp_biolum_base"]), float(_params["shrimp_biolum_flash"]), float(s["biolum_flash"]))
		energy *= (0.85 + 0.15 * sin(_sim_time * 2.4 + float(s["bob_phase"])))
		if bm is StandardMaterial3D:
			(bm as StandardMaterial3D).emission_energy_multiplier = energy
		elif bm is ShaderMaterial:
			(bm as ShaderMaterial).set_shader_parameter("u_biolum_energy", energy)


func _update_all_isopods(dt: float) -> void:
	if _isopods.is_empty():
		return
	var home_c: Vector3 = _params["isopod_home_center"]
	var home_r: float = float(_params["isopod_home_radius"])
	var crawl_spd: float = float(_params["isopod_crawl_speed"])
	var swim_spd: float = float(_params["isopod_swim_speed"])
	var floor_off: float = float(_params["isopod_floor_offset"])

	for iso in _isopods:
		var sc: float = float(iso["scale"])
		var pos: Vector3 = iso["pos"]
		var fwd: Vector3 = iso["fwd"]
		var state: IsopodState = iso["state"] as IsopodState

		var timer: float = float(iso["state_timer"]) - dt
		iso["state_elapsed"] = float(iso["state_elapsed"]) + dt
		if timer <= 0.0:
			match state:
				IsopodState.CRAWL:
					if _rng.randf() < float(_params["isopod_swim_prob"]):
						state = IsopodState.SWIM_BURST
						iso["swim_target_alt"] = _rng.randf_range(0.75, 1.65)
					else:
						state = IsopodState.REST
				IsopodState.REST:
					state = IsopodState.CRAWL if _rng.randf() < 0.78 else IsopodState.SWIM_BURST
				IsopodState.SWIM_BURST:
					state = IsopodState.CRAWL
			iso["state"] = state
			timer = _next_isopod_duration(state)
			iso["state_elapsed"] = 0.0
		iso["state_timer"] = timer

		var swim_blend := lerpf(float(iso["swim_blend"]), 1.0 if state == IsopodState.SWIM_BURST else 0.0, 1.0 - exp(-dt * 2.6))
		iso["swim_blend"] = swim_blend

		# Steer gently inside cold-seep basin
		var to_home := Vector2(home_c.x - pos.x, home_c.z - pos.z)
		var w_ang: float = float(iso["wander_angle"]) + sin(_sim_time * 0.35 + float(iso["ant_phase"])) * 0.25 * dt
		if to_home.length() > home_r * 0.75:
			w_ang = lerp_angle(w_ang, atan2(to_home.x, to_home.y), 1.0 - exp(-dt * 1.1))
		iso["wander_angle"] = w_ang
		var desired_horiz := Vector3(sin(w_ang), 0.0, cos(w_ang)).normalized()

		var surf := _sample_floor(pos.x, pos.z)
		var floor_y: float = float(surf["height"])
		var floor_nrm: Vector3 = surf["normal"]

		match state:
			IsopodState.REST:
				iso["vel"] = (iso["vel"] as Vector3).lerp(Vector3.ZERO, 1.0 - exp(-dt * 4.5))
				pos.y = lerpf(pos.y, floor_y + floor_off * sc, 1.0 - exp(-dt * 5.0))
				iso["up"] = (iso["up"] as Vector3).slerp(floor_nrm, 1.0 - exp(-dt * 3.5)).normalized()

			IsopodState.CRAWL:
				fwd = fwd.slerp(desired_horiz, 1.0 - exp(-dt * 1.4)).normalized()
				var vel := fwd * crawl_spd * sc
				pos.x += vel.x * dt
				pos.z += vel.z * dt
				var new_surf := _sample_floor(pos.x, pos.z)
				pos.y = lerpf(pos.y, float(new_surf["height"]) + floor_off * sc, 1.0 - exp(-dt * 8.0))
				iso["vel"] = vel
				iso["up"] = (iso["up"] as Vector3).slerp(new_surf["normal"] as Vector3, 1.0 - exp(-dt * 5.0)).normalized()
				iso["leg_phase"] = fposmod(float(iso["leg_phase"]) + dt * TAU * float(_params["isopod_leg_hz"]), TAU * 64.0)

			IsopodState.SWIM_BURST:
				# Periodic INVERTED (180 deg ventral-side-up) pleopod-driven swimming burst!
				# Smoothly rolls 0 -> PI on takeoff, swims inverted, then rights PI -> 0 as it descends to land.
				var dur_left := maxf(0.0, timer)
				var el: float = float(iso["state_elapsed"])
				var want_invert := PI if (el > 0.45 and dur_left > 1.45) else 0.0
				iso["invert_roll"] = lerpf(float(iso["invert_roll"]), want_invert, 1.0 - exp(-dt * 3.4))
				var want_alt: float = float(iso["swim_target_alt"]) if dur_left > 1.45 else 0.05
				var target_y := floor_y + floor_off * sc + want_alt
				var vy := clampf((target_y - pos.y) * 1.35, -0.35, 0.52)
				var swim_dir := Vector3(desired_horiz.x, vy * 0.45, desired_horiz.z).normalized()
				fwd = fwd.slerp(swim_dir, 1.0 - exp(-dt * 2.0)).normalized()
				var vel := fwd * (swim_spd * sc)
				pos += vel * dt
				var new_surf := _sample_floor(pos.x, pos.z)
				pos.y = maxf(pos.y, float(new_surf["height"]) + floor_off * sc)
				iso["vel"] = vel
				var swim_up := (Vector3.UP + Vector3(sin(_sim_time * 1.4) * 0.12, 0.0, 0.0)).normalized()
				iso["up"] = (iso["up"] as Vector3).slerp(swim_up, 1.0 - exp(-dt * 3.0)).normalized()

		if state != IsopodState.SWIM_BURST:
			iso["invert_roll"] = lerpf(float(iso["invert_roll"]), 0.0, 1.0 - exp(-dt * 4.5))

		var pleo_hz := lerpf(float(_params["isopod_pleopod_rest_hz"]), float(_params["isopod_pleopod_swim_hz"]), swim_blend)
		iso["pleopod_phase"] = fposmod(float(iso["pleopod_phase"]) + dt * TAU * pleo_hz, TAU * 64.0)
		iso["ant_phase"] = fposmod(float(iso["ant_phase"]) + dt * 1.8, TAU * 64.0)
		iso["pos"] = pos
		iso["fwd"] = fwd
		iso["live_pos"] = pos

		_apply_isopod_transform_and_pose(iso, dt)


func _apply_isopod_transform_and_pose(iso: Dictionary, _dt: float) -> void:
	var root: Node3D = iso["root"]
	var pos: Vector3 = iso["pos"]
	var fwd: Vector3 = iso["fwd"]
	var up: Vector3 = iso["up"]
	var sc: float = float(iso["scale"])
	var state: IsopodState = iso["state"] as IsopodState
	var swim_blend: float = float(iso["swim_blend"])

	# Orthonormal basis: Forward = -Z, Up = +Y
	var z_axis := -(fwd - up * fwd.dot(up))
	if z_axis.length_squared() < 1e-5:
		z_axis = Vector3.BACK
	else:
		z_axis = z_axis.normalized()
	var x_axis := up.cross(z_axis).normalized()
	var y_axis := z_axis.cross(x_axis).normalized()
	var basis := Basis(x_axis, y_axis, z_axis) * Basis(Vector3.BACK, float(iso["invert_roll"]))
	root.transform = Transform3D(basis.scaled(Vector3.ONE * sc), pos)

	var skel_info: Dictionary = iso["skel_info"]
	var skel: Skeleton3D = skel_info.get("skeleton", null)
	if skel == null:
		return
	var rest_rots: Array = skel_info["rest_rots"]

	# 1. 7-Tergite Terrain-Conforming Articulated Spine (Tergite_0..6 + Pleotelson)
	var terg_bones: PackedInt32Array = skel_info["tergite_bones"]
	var terg_pitch_axes: Array = skel_info["tergite_pitch_axes"]
	var terg_roll_axes: Array = skel_info["tergite_roll_axes"]
	var body_len := float(_params["isopod_body_len"]) * sc
	var horiz_fwd := Vector3(fwd.x, 0.0, fwd.z)
	horiz_fwd = horiz_fwd.normalized() if horiz_fwd.length_squared() > 1e-5 else Vector3.FORWARD
	var n_t := terg_bones.size()

	# Sample terrain slope gradient along the 7 thoracic plates when crawling/resting
	var prev_slope := 0.0
	for i in range(n_t):
		var bi := terg_bones[i]
		var u := float(i) / maxf(float(n_t - 1), 1.0)
		var local_pitch := 0.0
		var local_roll := 0.0

		if swim_blend < 0.95:
			var dist_along := (0.42 - u) * body_len
			var sample_p := pos + horiz_fwd * dist_along
			var s_a := _sample_floor(sample_p.x + horiz_fwd.x * 0.06, sample_p.z + horiz_fwd.z * 0.06)
			var s_b := _sample_floor(sample_p.x - horiz_fwd.x * 0.06, sample_p.z - horiz_fwd.z * 0.06)
			var seg_slope := atan2(float(s_a["height"]) - float(s_b["height"]), 0.12)
			var delta_slope := clampf(seg_slope - prev_slope, -0.24, 0.24)
			prev_slope = seg_slope
			local_pitch += delta_slope * (1.0 - swim_blend)

		if swim_blend > 0.05:
			# Subtle hydrodynamic arch/undulation during swimming burst
			local_pitch += (sin(float(iso["pleopod_phase"]) * 0.5 - u * 2.2) * 0.06 - 0.025) * swim_blend
			local_roll += sin(float(iso["pleopod_phase"]) * 0.25 - u * 1.2) * 0.03 * swim_blend

		var q := Quaternion(terg_pitch_axes[i] as Vector3, local_pitch) * Quaternion(terg_roll_axes[i] as Vector3, local_roll)
		skel.set_bone_pose_rotation(bi, (rest_rots[bi] as Quaternion) * q)

	# 2. 14-Leg (Leg_L0..6, Leg_R0..6) Metachronal Crawl (or tucked streamlined during Swim Burst!)
	var leg_ph: float = float(iso["leg_phase"])
	var crawl_amp := 1.0 if state == IsopodState.CRAWL else 0.05
	for side_pair in [["legs_l", -1.0], ["legs_r", 1.0]]:
		var key: String = side_pair[0]
		var sgn: float = side_pair[1]
		var leg_bones: PackedInt32Array = skel_info[key + "_bones"]
		var swing_axes: Array = skel_info[key + "_swing_axes"]
		var lift_axes: Array = skel_info[key + "_lift_axes"]
		var n_legs := leg_bones.size()
		for i in range(n_legs):
			var bi := leg_bones[i]
			# Rear-to-front metachronal wave across 7 pereiopod pairs (Δφ ≈ 0.18 cycle ≈ 1.13 rad)
			var rear_idx := float(n_legs - 1 - i)
			var phase := leg_ph - rear_idx * 1.13 + (0.0 if sgn < 0.0 else PI)
			var swing := sin(phase) * 0.34 * crawl_amp * (1.0 - swim_blend)
			var lift := maxf(0.0, cos(phase)) * 0.24 * crawl_amp * (1.0 - swim_blend)
			# Tuck legs tightly against ventral thorax during swimming burst
			var tuck := swim_blend * 0.52
			var q := Quaternion(swing_axes[i] as Vector3, sgn * swing) * Quaternion(lift_axes[i] as Vector3, sgn * (lift - tuck))
			skel.set_bone_pose_rotation(bi, (rest_rots[bi] as Quaternion) * q)

	# 3. Ventral Pleopods (Pleopod_0..2): slow gill ventilation at rest, rapid Δφ=0.22 wave during inverted Swim Burst!
	var pleo_bones: PackedInt32Array = skel_info["pleopod_bones"]
	var pleo_pitch_axes: Array = skel_info["pleopod_pitch_axes"]
	var pleo_ph: float = float(iso["pleopod_phase"])
	var pleo_amp := lerpf(0.22, 0.68, swim_blend)
	for i in range(pleo_bones.size()):
		var bi := pleo_bones[i]
		var rear_i := float(pleo_bones.size() - 1 - i)
		var beat := sin(pleo_ph - rear_i * 1.38) * pleo_amp
		skel.set_bone_pose_rotation(bi, (rest_rots[bi] as Quaternion) * Quaternion(pleo_pitch_axes[i] as Vector3, beat))

	# 4. Sensory Antennae (AntL, AntR)
	var ant_ph: float = float(iso["ant_phase"])
	for pair in [["ant_l", -1.0], ["ant_r", 1.0]]:
		var bi: int = int(skel_info.get(pair[0], -1))
		if bi >= 0:
			var sgn: float = pair[1]
			var ant_y_axis: Vector3 = skel_info[pair[0] + "_yaw_axis"]
			var ant_p_axis: Vector3 = skel_info[pair[0] + "_pitch_axis"]
			var sweep := sin(ant_ph + sgn * 1.1) * 0.24 * (1.0 - swim_blend * 0.5)
			var nod := cos(ant_ph * 0.75 + sgn) * 0.14
			skel.set_bone_pose_rotation(bi, (rest_rots[bi] as Quaternion) * Quaternion(ant_y_axis, sgn * sweep) * Quaternion(ant_p_axis, nod))


func _bind_shrimp_skeleton(root: Node3D, rig_inst: Dictionary) -> Dictionary:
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

	var info: Dictionary = {"skeleton": skel, "rest_rots": rest_rots}

	var abd_bones := PackedInt32Array()
	var abd_pitch_axes: Array[Vector3] = []
	for i in range(8):
		var bi := skel.find_bone("Abd_%d" % i)
		if bi >= 0:
			abd_bones.append(bi)
			abd_pitch_axes.append((rest_global[bi].basis.inverse() * Vector3.RIGHT).normalized())
	info["abd_bones"] = abd_bones
	info["abd_pitch_axes"] = abd_pitch_axes

	var tf := skel.find_bone("TailFan")
	info["tail_fan"] = tf
	if tf >= 0:
		info["tail_fan_pitch_axis"] = (rest_global[tf].basis.inverse() * Vector3.RIGHT).normalized()

	var pleo_bones := PackedInt32Array()
	var pleo_pitch_axes: Array[Vector3] = []
	for i in range(6):
		var bi := skel.find_bone("Pleopod_%d" % i)
		if bi >= 0:
			pleo_bones.append(bi)
			pleo_pitch_axes.append((rest_global[bi].basis.inverse() * Vector3.RIGHT).normalized())
	info["pleopod_bones"] = pleo_bones
	info["pleopod_pitch_axes"] = pleo_pitch_axes

	for pair in [["ant_l", "AntL"], ["ant_r", "AntR"]]:
		var key: String = pair[0]
		var prefix: String = pair[1]
		var ab := PackedInt32Array()
		var p_axes: Array[Vector3] = []
		var y_axes: Array[Vector3] = []
		for seg_i in range(4):
			var bi := skel.find_bone("%s_%d" % [prefix, seg_i])
			if bi >= 0:
				ab.append(bi)
				var inv_b := rest_global[bi].basis.inverse()
				p_axes.append((inv_b * Vector3.RIGHT).normalized())
				y_axes.append((inv_b * Vector3.UP).normalized())
		info[key + "_bones"] = ab
		info[key + "_pitch_axes"] = p_axes
		info[key + "_yaw_axes"] = y_axes

	return info


func _bind_isopod_skeleton(root: Node3D, rig_inst: Dictionary) -> Dictionary:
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

	var info: Dictionary = {"skeleton": skel, "rest_rots": rest_rots}

	var terg_bones := PackedInt32Array()
	var terg_pitch_axes: Array[Vector3] = []
	var terg_roll_axes: Array[Vector3] = []
	for i in range(7):
		var bi := skel.find_bone("Tergite_%d" % i)
		if bi >= 0:
			terg_bones.append(bi)
			var inv_b := rest_global[bi].basis.inverse()
			terg_pitch_axes.append((inv_b * Vector3.RIGHT).normalized())
			terg_roll_axes.append((inv_b * Vector3.BACK).normalized())
	var pleotelson := skel.find_bone("Pleotelson")
	if pleotelson >= 0:
		terg_bones.append(pleotelson)
		var inv_p := rest_global[pleotelson].basis.inverse()
		terg_pitch_axes.append((inv_p * Vector3.RIGHT).normalized())
		terg_roll_axes.append((inv_p * Vector3.BACK).normalized())
	info["tergite_bones"] = terg_bones
	info["tergite_pitch_axes"] = terg_pitch_axes
	info["tergite_roll_axes"] = terg_roll_axes

	for pair in [["legs_l", "Leg_L"], ["legs_r", "Leg_R"]]:
		var key: String = pair[0]
		var prefix: String = pair[1]
		var lb := PackedInt32Array()
		var s_axes: Array[Vector3] = []
		var l_axes: Array[Vector3] = []
		for i in range(7):
			var bi := skel.find_bone("%s%d" % [prefix, i])
			if bi >= 0:
				lb.append(bi)
				var inv_b := rest_global[bi].basis.inverse()
				s_axes.append((inv_b * Vector3.UP).normalized())
				l_axes.append((inv_b * Vector3.BACK).normalized())
		info[key + "_bones"] = lb
		info[key + "_swing_axes"] = s_axes
		info[key + "_lift_axes"] = l_axes

	var pleo_bones := PackedInt32Array()
	var pleo_pitch_axes: Array[Vector3] = []
	for i in range(4):
		var bi := skel.find_bone("Pleopod_%d" % i)
		if bi >= 0:
			pleo_bones.append(bi)
			pleo_pitch_axes.append((rest_global[bi].basis.inverse() * Vector3.RIGHT).normalized())
	info["pleopod_bones"] = pleo_bones
	info["pleopod_pitch_axes"] = pleo_pitch_axes

	for pair in [["ant_l", "AntL"], ["ant_r", "AntR"]]:
		var bi := skel.find_bone(pair[1])
		info[pair[0]] = bi
		if bi >= 0:
			var inv_b := rest_global[bi].basis.inverse()
			info[pair[0] + "_yaw_axis"] = (inv_b * Vector3.UP).normalized()
			info[pair[0] + "_pitch_axis"] = (inv_b * Vector3.RIGHT).normalized()

	return info


func _next_isopod_duration(state: IsopodState) -> float:
	match state:
		IsopodState.CRAWL:
			return _rng.randf_range(float(_params["isopod_crawl_dur_min"]), float(_params["isopod_crawl_dur_max"]))
		IsopodState.REST:
			return _rng.randf_range(float(_params["isopod_rest_dur_min"]), float(_params["isopod_rest_dur_max"]))
		_:
			return _rng.randf_range(float(_params["isopod_swim_dur_min"]), float(_params["isopod_swim_dur_max"]))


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
