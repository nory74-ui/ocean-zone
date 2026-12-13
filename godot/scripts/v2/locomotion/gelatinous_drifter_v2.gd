class_name GelatinousDrifterV2
extends Node3D

## Bioluminescent Comb Jelly (発光クシクラゲ / Ctenophora) & Deep-Sea Anglerfish (チョウチンアンコウ / Himantolophus sagamius)
## Real-world biomechanics from biomechanics_spec.md (§5 & §10):
## 1. COMB JELLY (comb_jelly):
##    - ZERO medusa bell pumping! Smooth omnidirectional ciliary gliding at 0.015-0.045 m/s
##    - 8 meridional ctene rows driven by antiplectic metachronal waves (5-15 Hz; up to 20 Hz on defense)
##    - Strictly separates light-reactive structural rainbow diffraction from 490 nm blue-green biolum_pulse defense waves
##    - Gentle elastic body volume breathing (±2% at 0.2 Hz) + OralLobeL/R feeding flare vs protective inward curl
## 2. PACIFIC FOOTBALLFISH / ANGLERFISH (anglerfish):
##    - Spends 85-90% of time virtually motionless in near-neutral buoyant suspension (0.01-0.05 m/s)
##    - Lazy, asynchronous fan-like pectoral sculling (0.5-1.1 Hz) purely for attitude trim
##    - Irregular copepod-mimicking Illicium_0..2 + Esca twitch-and-pause clusters (NEVER metronomic pendulum swings!)
##    - Vascular cyan-blue bioluminescent modulation (470 nm, HDR 2.4-4.2) + local OmniLight3D illuminating its own fangs
##    - Slow heavy buccal gill respiration (Jaw 0.18-0.28 Hz) + rare slow reposition & clumsy escape burst

enum JellyState {
	SERENE_DRIFT,
	OMNIDIRECTIONAL_TURN,
	BIOLUM_DEFENSE_WAVE,
}

enum AnglerState {
	AMBUSH_HOVER,
	SLOW_REPOSITION,
	CLUMSY_ESCAPE_BURST,
}

var _jellies: Array[Dictionary] = []
var _anglers: Array[Dictionary] = []
var _height_query: Callable = Callable()
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()
var _sim_time: float = 0.0
var _rov_pos: Vector3 = Vector3(0.0, 999.0, 0.0)

var _params: Dictionary = {
	# Comb jelly parameters
	"jelly_home_center": Vector3(2.0, 11.5, 1.0),
	"jelly_home_extents": Vector3(11.0, 6.5, 9.0),
	"jelly_drift_speed": 0.032,
	"jelly_ctene_hz_drift": 7.5,
	"jelly_ctene_hz_turn": 13.5,
	"jelly_ctene_hz_defense": 19.5,
	"jelly_defense_interval_min": 22.0,
	"jelly_defense_interval_max": 42.0,
	"jelly_rov_trigger_dist": 2.4,
	# Anglerfish parameters
	"angler_home_center": Vector3(15.2, -5.8, -1.2),
	"angler_home_radius": 4.2,
	"angler_min_alt": 1.8,
	"angler_max_alt": 4.6,
	"angler_hover_speed": 0.03,
	"angler_repos_speed": 0.11,
	"angler_escape_speed": 0.42,
	"angler_pec_hz_hover": 0.72,
	"angler_jaw_hz": 0.22,
	"angler_biolum_min": 2.3,
	"angler_biolum_max": 3.8,
	"angler_biolum_twitch": 4.2,
	"angler_rov_escape_dist": 1.75,
}


func setup(cfg: Dictionary, height_query: Callable, seed_val: int = 20261218) -> void:
	_rng.seed = seed_val
	_height_query = height_query
	for k in cfg.keys():
		if _params.has(k):
			_params[k] = cfg[k]
	_jellies.clear()
	_anglers.clear()


func set_rov_position(world_pos: Vector3) -> void:
	_rov_pos = world_pos


func register_comb_jelly(rig_inst: Dictionary, start_pos: Vector3, scale_val: float = 1.0) -> int:
	var root: Node3D = rig_inst["root"]
	if root.get_parent() == null:
		add_child(root)

	var skel_info := _bind_jelly_skeleton(root, rig_inst)
	var heading := Vector3(_rng.randf_range(-1.0, 1.0), _rng.randf_range(-0.6, 0.6), _rng.randf_range(-1.0, 1.0)).normalized()
	if heading.length_squared() < 1e-4:
		heading = Vector3.UP

	var j := {
		"root": root,
		"rig_inst": rig_inst,
		"skel_info": skel_info,
		"materials": rig_inst.get("materials", {}),
		"scale": scale_val,
		"pos": start_pos,
		"vel": heading * float(_params["jelly_drift_speed"]),
		"axis_dir": heading,
		"target_axis": heading,
		"spin_angle": _rng.randf_range(0.0, TAU),
		"spin_rate": _rng.randf_range(-0.14, 0.14),
		"state": JellyState.SERENE_DRIFT,
		"state_timer": _rng.randf_range(12.0, 28.0),
		"defense_cooldown": _rng.randf_range(10.0, 26.0),
		"defense_elapsed": 0.0,
		"ctene_phase": _rng.randf_range(0.0, TAU),
		"ctene_hz": float(_params["jelly_ctene_hz_drift"]),
		"biolum_pulse": 0.0,
		"lobe_flare": 0.45,
		"breath_phase": _rng.randf_range(0.0, TAU),
		"live_pos": start_pos,
	}
	_jellies.append(j)
	_apply_jelly_pose(j)
	return _jellies.size() - 1


func register_anglerfish(rig_inst: Dictionary, start_pos: Vector3, scale_val: float = 1.0) -> int:
	var root: Node3D = rig_inst["root"]
	if root.get_parent() == null:
		add_child(root)

	var surf := _sample_floor(start_pos.x, start_pos.z)
	var alt := clampf(start_pos.y - float(surf["height"]), float(_params["angler_min_alt"]), float(_params["angler_max_alt"]))
	var pos := Vector3(start_pos.x, float(surf["height"]) + alt, start_pos.z)
	var yaw := _rng.randf_range(0.0, TAU)
	var fwd := Vector3(sin(yaw), 0.0, cos(yaw)).normalized()
	var skel_info := _bind_angler_skeleton(root, rig_inst)

	# Attach subtle local cyan OmniLight3D near Esca to illuminate its own fangs & snout in dark water!
	var esca_light := _ensure_esca_light(root, skel_info)

	var ang := {
		"root": root,
		"rig_inst": rig_inst,
		"skel_info": skel_info,
		"materials": rig_inst.get("materials", {}),
		"esca_light": esca_light,
		"scale": scale_val,
		"pos": pos,
		"vel": Vector3.ZERO,
		"fwd": fwd,
		"target_pos": pos,
		"state": AnglerState.AMBUSH_HOVER,
		"state_timer": _rng.randf_range(22.0, 44.0),
		"buoy_phase": _rng.randf_range(0.0, TAU),
		"pec_l_phase": _rng.randf_range(0.0, TAU),
		"pec_r_phase": _rng.randf_range(0.0, TAU),
		"tail_phase": _rng.randf_range(0.0, TAU),
		"jaw_phase": _rng.randf_range(0.0, TAU),
		"biolum_phase": _rng.randf_range(0.0, TAU),
		# Copepod-mimicking irregular twitch-and-pause cluster state
		"twitch_wait": _rng.randf_range(1.2, 3.2),
		"twitch_clicks_left": 0,
		"twitch_active_t": 0.0,
		"twitch_dur": 0.22,
		"twitch_target_pitch": 0.0,
		"twitch_target_yaw": 0.0,
		"illicium_pitch": 0.0,
		"illicium_yaw": 0.0,
		"esca_tip_pitch": 0.0,
		"esca_tip_yaw": 0.0,
		"illicium_fold": 0.0, # folds back during reposition
		"live_pos": pos,
	}
	_anglers.append(ang)
	_apply_angler_pose(ang, 0.016)
	return _anglers.size() - 1


func update_drifters(dt: float) -> void:
	var step_dt := clampf(dt, 0.001, 0.06)
	_sim_time += step_dt
	_update_jellies(step_dt)
	_update_anglers(step_dt)


func get_jelly_pos(index: int = 0) -> Vector3:
	if _jellies.is_empty():
		return _params["jelly_home_center"]
	return _jellies[clampi(index, 0, _jellies.size() - 1)]["live_pos"]


func get_angler_pos(index: int = 0) -> Vector3:
	if _anglers.is_empty():
		return _params["angler_home_center"]
	return _anglers[clampi(index, 0, _anglers.size() - 1)]["live_pos"]


func _update_jellies(dt: float) -> void:
	if _jellies.is_empty():
		return
	var home_c: Vector3 = _params["jelly_home_center"]
	var home_e: Vector3 = _params["jelly_home_extents"]
	var drift_spd: float = float(_params["jelly_drift_speed"])
	var rov_dist_trig: float = float(_params["jelly_rov_trigger_dist"])

	for j in _jellies:
		var pos: Vector3 = j["pos"]
		var axis_dir: Vector3 = j["axis_dir"]
		var target_axis: Vector3 = j["target_axis"]
		var state: JellyState = j["state"] as JellyState

		var timer: float = float(j["state_timer"]) - dt
		var def_cd: float = float(j["defense_cooldown"]) - dt
		j["defense_cooldown"] = def_cd

		# Trigger blue-green 490nm defense flash if ROV approaches close or periodic timer fires
		var rov_near := pos.distance_to(_rov_pos) < rov_dist_trig
		if state != JellyState.BIOLUM_DEFENSE_WAVE and ((rov_near and def_cd < 12.0) or def_cd <= 0.0):
			state = JellyState.BIOLUM_DEFENSE_WAVE
			j["state"] = state
			timer = _rng.randf_range(2.6, 3.8)
			j["defense_elapsed"] = 0.0
			j["defense_cooldown"] = _rng.randf_range(float(_params["jelly_defense_interval_min"]), float(_params["jelly_defense_interval_max"]))
		elif timer <= 0.0:
			match state:
				JellyState.SERENE_DRIFT:
					state = JellyState.OMNIDIRECTIONAL_TURN
					timer = _rng.randf_range(6.0, 12.0)
					target_axis = Vector3(_rng.randf_range(-1.0, 1.0), _rng.randf_range(-0.85, 0.85), _rng.randf_range(-1.0, 1.0)).normalized()
				JellyState.OMNIDIRECTIONAL_TURN, JellyState.BIOLUM_DEFENSE_WAVE:
					state = JellyState.SERENE_DRIFT
					timer = _rng.randf_range(16.0, 32.0)
			j["state"] = state
		j["state_timer"] = timer

		# Gentle ellipsoidal soft boundary pulling back toward midwater
		var rel := Vector3(
			(pos.x - home_c.x) / maxf(home_e.x, 1.0),
			(pos.y - home_c.y) / maxf(home_e.y, 1.0),
			(pos.z - home_c.z) / maxf(home_e.z, 1.0)
		)
		if rel.length() > 0.78:
			target_axis = target_axis.slerp((-rel).normalized(), 1.0 - exp(-dt * 0.45)).normalized()
		j["target_axis"] = target_axis

		# Smooth omnidirectional heading reorientation (no fish pitch constraint!)
		var turn_k := 0.55 if state == JellyState.OMNIDIRECTIONAL_TURN else 0.16
		axis_dir = axis_dir.slerp(target_axis, 1.0 - exp(-dt * turn_k)).normalized()
		j["axis_dir"] = axis_dir

		var target_ctene_hz: float = float(_params["jelly_ctene_hz_drift"])
		var target_spd := drift_spd
		var target_lobe := 0.52 # open feeding flare
		var biolum_val := 0.0

		match state:
			JellyState.SERENE_DRIFT:
				target_ctene_hz = float(_params["jelly_ctene_hz_drift"])
				target_spd = drift_spd
				target_lobe = 0.55
				biolum_val = 0.0
			JellyState.OMNIDIRECTIONAL_TURN:
				target_ctene_hz = float(_params["jelly_ctene_hz_turn"])
				target_spd = drift_spd * 0.45
				target_lobe = 0.35
				biolum_val = 0.0
			JellyState.BIOLUM_DEFENSE_WAVE:
				var d_el: float = float(j["defense_elapsed"]) + dt
				j["defense_elapsed"] = d_el
				target_ctene_hz = float(_params["jelly_ctene_hz_defense"])
				target_spd = drift_spd * 1.45
				target_lobe = -0.42 # protective inward curl of oral lobes
				# Smooth traveling blue-green 490 nm wave envelope (0 -> 1 -> 0 over ~1.8s)
				var u := clampf(d_el / 2.2, 0.0, 1.0)
				biolum_val = sin(u * PI) * pow(1.0 - u * 0.35, 0.8)

		var ctene_hz := lerpf(float(j["ctene_hz"]), target_ctene_hz, 1.0 - exp(-dt * 3.0))
		j["ctene_hz"] = ctene_hz
		# Antiplectic metachronal wave phase (visual wave propagates smoothly along 8 ctene rows)
		j["ctene_phase"] = fposmod(float(j["ctene_phase"]) + dt * ctene_hz * 0.65, 1024.0)
		j["biolum_pulse"] = lerpf(float(j["biolum_pulse"]), biolum_val, 1.0 - exp(-dt * 7.5))
		j["lobe_flare"] = lerpf(float(j["lobe_flare"]), target_lobe, 1.0 - exp(-dt * 2.4))
		j["spin_angle"] = fposmod(float(j["spin_angle"]) + float(j["spin_rate"]) * dt, TAU)
		j["breath_phase"] = fposmod(float(j["breath_phase"]) + dt * TAU * 0.20, TAU * 64.0)

		var current_drift := Vector3(sin(_sim_time * 0.14 + float(j["breath_phase"])) * 0.012, cos(_sim_time * 0.11) * 0.008, cos(_sim_time * 0.13) * 0.012)
		var vel := (j["vel"] as Vector3).lerp(axis_dir * target_spd + current_drift, 1.0 - exp(-dt * 1.5))
		pos += vel * dt
		var floor_info := _sample_floor(pos.x, pos.z)
		pos.y = clampf(pos.y, float(floor_info["height"]) + 1.4, 22.0)

		j["pos"] = pos
		j["vel"] = vel
		j["live_pos"] = pos

		_apply_jelly_pose(j)


func _apply_jelly_pose(j: Dictionary) -> void:
	var root: Node3D = j["root"]
	var pos: Vector3 = j["pos"]
	var axis_dir: Vector3 = j["axis_dir"]
	var sc: float = float(j["scale"])
	var spin: float = float(j["spin_angle"])

	# Align local +Y / -Z softly along omnidirectional gliding axis + slow axial spin
	var up_ref := Vector3.UP if absf(axis_dir.y) < 0.94 else Vector3.RIGHT
	var basis := Basis.looking_at(axis_dir, up_ref) * Basis(Vector3.BACK, spin)
	# Ultra-subtle ±2% gelatinous volume elasticity (NO jellyfish pumping!)
	var breath := 1.0 + sin(float(j["breath_phase"])) * 0.018
	root.transform = Transform3D(basis.scaled(Vector3(sc * breath, sc / breath, sc * breath)), pos)

	# Animate subtle OralLobeL/R & BodyPulse bones
	var skel_info: Dictionary = j["skel_info"]
	var skel: Skeleton3D = skel_info.get("skeleton", null)
	if skel != null:
		var rest_rots: Array = skel_info["rest_rots"]
		var flare: float = float(j["lobe_flare"])
		var ripple := sin(_sim_time * 0.9 + float(j["breath_phase"])) * 0.06
		for pair in [["lobe_l", -1.0], ["lobe_r", 1.0]]:
			var bi: int = int(skel_info.get(pair[0], -1))
			if bi >= 0:
				var sgn: float = pair[1]
				var axis_f: Vector3 = skel_info[pair[0] + "_flare_axis"]
				skel.set_bone_pose_rotation(bi, (rest_rots[bi] as Quaternion) * Quaternion(axis_f, sgn * (flare + ripple)))

	# Drive 8-row metachronal ctene & glass shader uniforms (aligned to CreatureModelsV2.set_ctene_wave)
	var mats: Dictionary = j["materials"]
	var wave_freq := lerpf(1.8, 3.6, clampf((float(j["ctene_hz"]) - 5.0) / 14.0, 0.0, 1.0))
	var wave_pos := clampf(float(j["defense_elapsed"]) / 1.8, 0.0, 1.0)
	var bp := clampf(float(j["biolum_pulse"]), 0.0, 1.0)
	if mats.has("ctene"):
		var cm: Variant = mats["ctene"]
		if cm is ShaderMaterial:
			var sm := cm as ShaderMaterial
			sm.set_shader_parameter("wave_phase", float(j["ctene_phase"]))
			sm.set_shader_parameter("wave_freq", wave_freq)
			sm.set_shader_parameter("biolum_pulse", bp)
			sm.set_shader_parameter("biolum_wave_pos", wave_pos)
	if mats.has("glass"):
		var gm: Variant = mats["glass"]
		if gm is ShaderMaterial:
			(gm as ShaderMaterial).set_shader_parameter("biolum_glow", bp)


func _update_anglers(dt: float) -> void:
	if _anglers.is_empty():
		return
	var home_c: Vector3 = _params["angler_home_center"]
	var home_r: float = float(_params["angler_home_radius"])
	var rov_esc: float = float(_params["angler_rov_escape_dist"])

	for ang in _anglers:
		var pos: Vector3 = ang["pos"]
		var vel: Vector3 = ang["vel"]
		var fwd: Vector3 = ang["fwd"]
		var state: AnglerState = ang["state"] as AnglerState
		var timer: float = float(ang["state_timer"]) - dt

		# Rare clumsy escape burst only if ROV intrudes very closely
		if state != AnglerState.CLUMSY_ESCAPE_BURST and pos.distance_to(_rov_pos) < rov_esc:
			state = AnglerState.CLUMSY_ESCAPE_BURST
			ang["state"] = state
			timer = _rng.randf_range(3.0, 4.5)
			var away := (pos - _rov_pos)
			away.y *= 0.25
			if away.length_squared() > 1e-4:
				ang["target_pos"] = pos + away.normalized() * 3.0
		elif timer <= 0.0:
			match state:
				AnglerState.AMBUSH_HOVER:
					# Spend ~85-90% of time motionless hovering; occasionally reposition slowly
					if _rng.randf() < 0.72:
						state = AnglerState.SLOW_REPOSITION
						timer = _rng.randf_range(7.0, 13.0)
						var a_dir := _rng.randf_range(0.0, TAU)
						var r_dist := _rng.randf_range(0.4, home_r)
						var tx := home_c.x + cos(a_dir) * r_dist
						var tz := home_c.z + sin(a_dir) * r_dist
						var sf := _sample_floor(tx, tz)
						var ty := float(sf["height"]) + _rng.randf_range(float(_params["angler_min_alt"]), float(_params["angler_max_alt"]))
						ang["target_pos"] = Vector3(tx, ty, tz)
					else:
						timer = _rng.randf_range(18.0, 35.0)
				AnglerState.SLOW_REPOSITION, AnglerState.CLUMSY_ESCAPE_BURST:
					state = AnglerState.AMBUSH_HOVER
					timer = _rng.randf_range(26.0, 48.0)
			ang["state"] = state
		ang["state_timer"] = timer

		var target_pos: Vector3 = ang["target_pos"]
		var to_t := target_pos - pos
		var pec_hz := float(_params["angler_pec_hz_hover"])
		var tail_hz := 0.25
		var fold_target := 0.0

		match state:
			AnglerState.AMBUSH_HOVER:
				# Virtually motionless buoyant suspension with subtle abyssal current sway
				var drift := Vector3(
					sin(_sim_time * 0.16 + float(ang["buoy_phase"])) * 0.015,
					sin(_sim_time * 0.22 + float(ang["buoy_phase"])) * 0.012,
					cos(_sim_time * 0.14 + float(ang["buoy_phase"])) * 0.015
				)
				vel = vel.lerp(drift, 1.0 - exp(-dt * 1.4))
				# Slow lazy yaw turn to scan the dark water
				var yaw_drift := sin(_sim_time * 0.09 + float(ang["buoy_phase"])) * 0.08 * dt
				fwd = fwd.rotated(Vector3.UP, yaw_drift).normalized()
				pec_hz = float(_params["angler_pec_hz_hover"])
				tail_hz = 0.20
				fold_target = 0.0

			AnglerState.SLOW_REPOSITION:
				var spd := float(_params["angler_repos_speed"])
				if to_t.length() > 0.25:
					var d := to_t.normalized()
					fwd = fwd.slerp(Vector3(d.x, clampf(d.y, -0.25, 0.25), d.z).normalized(), 1.0 - exp(-dt * 0.85)).normalized()
					vel = vel.lerp(d * spd, 1.0 - exp(-dt * 1.2))
				else:
					vel = vel.lerp(Vector3.ZERO, 1.0 - exp(-dt * 2.0))
				pec_hz = 1.35
				tail_hz = 0.72
				fold_target = 0.65 # illicium tucks partially back to reduce drag

			AnglerState.CLUMSY_ESCAPE_BURST:
				var spd := float(_params["angler_escape_speed"])
				if to_t.length() > 0.2:
					var d := to_t.normalized()
					fwd = fwd.slerp(Vector3(d.x, clampf(d.y, -0.25, 0.25), d.z).normalized(), 1.0 - exp(-dt * 2.5)).normalized()
					vel = vel.lerp(d * spd, 1.0 - exp(-dt * 2.8))
				pec_hz = 2.1
				tail_hz = 2.25
				fold_target = 1.0

		pos += vel * dt
		var floor_info := _sample_floor(pos.x, pos.z)
		pos.y = clampf(pos.y, float(floor_info["height"]) + float(_params["angler_min_alt"]) * 0.75, float(floor_info["height"]) + float(_params["angler_max_alt"]) + 1.5)

		ang["pos"] = pos
		ang["vel"] = vel
		ang["fwd"] = fwd
		ang["live_pos"] = pos
		ang["buoy_phase"] = fposmod(float(ang["buoy_phase"]) + dt * TAU * 0.08, TAU * 64.0)
		# Deliberately asynchronous pectoral sculling frequencies!
		ang["pec_l_phase"] = fposmod(float(ang["pec_l_phase"]) + dt * TAU * pec_hz * 0.94, TAU * 64.0)
		ang["pec_r_phase"] = fposmod(float(ang["pec_r_phase"]) + dt * TAU * pec_hz * 1.07, TAU * 64.0)
		ang["tail_phase"] = fposmod(float(ang["tail_phase"]) + dt * TAU * tail_hz, TAU * 64.0)
		ang["jaw_phase"] = fposmod(float(ang["jaw_phase"]) + dt * TAU * float(_params["angler_jaw_hz"]), TAU * 64.0)
		ang["biolum_phase"] = fposmod(float(ang["biolum_phase"]) + dt * TAU * 0.22, TAU * 64.0)
		ang["illicium_fold"] = lerpf(float(ang["illicium_fold"]), fold_target, 1.0 - exp(-dt * 2.2))

		# Irregular copepod-mimicking twitch-and-pause cluster state machine for Esca lure!
		_step_esca_lure_twitch(ang, dt, state == AnglerState.AMBUSH_HOVER)
		_apply_angler_pose(ang, dt)


func _step_esca_lure_twitch(ang: Dictionary, dt: float, lure_active: bool) -> void:
	if not lure_active:
		ang["illicium_pitch"] = lerpf(float(ang["illicium_pitch"]), 0.0, 1.0 - exp(-dt * 4.0))
		ang["illicium_yaw"] = lerpf(float(ang["illicium_yaw"]), 0.0, 1.0 - exp(-dt * 4.0))
		ang["esca_tip_pitch"] = lerpf(float(ang["esca_tip_pitch"]), 0.0, 1.0 - exp(-dt * 6.0))
		ang["esca_tip_yaw"] = lerpf(float(ang["esca_tip_yaw"]), 0.0, 1.0 - exp(-dt * 6.0))
		return

	var active_t: float = float(ang["twitch_active_t"])
	var clicks_left: int = int(ang["twitch_clicks_left"])

	if active_t > 0.0:
		active_t -= dt
		ang["twitch_active_t"] = maxf(0.0, active_t)
		# Crisp flick toward target offset, then hold/snap
		ang["illicium_pitch"] = lerpf(float(ang["illicium_pitch"]), float(ang["twitch_target_pitch"]), 1.0 - exp(-dt * 24.0))
		ang["illicium_yaw"] = lerpf(float(ang["illicium_yaw"]), float(ang["twitch_target_yaw"]), 1.0 - exp(-dt * 24.0))
	elif clicks_left > 0:
		# Next flick in this 1-3 flick copepod cluster!
		ang["twitch_clicks_left"] = clicks_left - 1
		var dur := _rng.randf_range(0.16, 0.28)
		ang["twitch_dur"] = dur
		ang["twitch_active_t"] = dur
		ang["twitch_target_pitch"] = _rng.randf_range(-0.34, 0.36)
		ang["twitch_target_yaw"] = _rng.randf_range(-0.32, 0.32)
	else:
		# Stillness pause between clusters (1.2 - 3.5 s) with tiny buoyant micro-bob only
		var wait_t := float(ang["twitch_wait"]) - dt
		if wait_t <= 0.0:
			ang["twitch_clicks_left"] = _rng.randi_range(1, 3)
			ang["twitch_wait"] = _rng.randf_range(1.4, 3.6)
		else:
			ang["twitch_wait"] = wait_t
		var micro_p := sin(_sim_time * 2.4 + float(ang["buoy_phase"])) * 0.045
		var micro_y := cos(_sim_time * 1.9 + float(ang["buoy_phase"])) * 0.035
		ang["illicium_pitch"] = lerpf(float(ang["illicium_pitch"]), micro_p, 1.0 - exp(-dt * 6.5))
		ang["illicium_yaw"] = lerpf(float(ang["illicium_yaw"]), micro_y, 1.0 - exp(-dt * 6.5))

	# 60ms elastic whip lag on distal Illicium_2 / Esca tip!
	var k_tip := 1.0 - exp(-dt * 14.0)
	ang["esca_tip_pitch"] = lerpf(float(ang["esca_tip_pitch"]), float(ang["illicium_pitch"]) * 1.35, k_tip)
	ang["esca_tip_yaw"] = lerpf(float(ang["esca_tip_yaw"]), float(ang["illicium_yaw"]) * 1.45, k_tip)


func _apply_angler_pose(ang: Dictionary, _dt: float) -> void:
	var root: Node3D = ang["root"]
	var pos: Vector3 = ang["pos"]
	var fwd: Vector3 = ang["fwd"]
	var sc: float = float(ang["scale"])
	var state: AnglerState = ang["state"] as AnglerState
	var buoy_ph: float = float(ang["buoy_phase"])

	# Slight buoyant pitch/roll attitude; awkward heavy body roll during clumsy escape
	var pitch_sway := sin(buoy_ph * 1.1) * 0.14 + (0.08 if state == AnglerState.AMBUSH_HOVER else -0.05)
	var roll_sway := cos(buoy_ph * 0.85) * 0.12
	if state == AnglerState.CLUMSY_ESCAPE_BURST:
		roll_sway += sin(float(ang["tail_phase"])) * 0.28

	var safe_fwd := fwd if absf(fwd.y) < 0.94 else Vector3(fwd.x + 0.05, fwd.y, fwd.z).normalized()
	var basis := Basis.looking_at(safe_fwd, Vector3.UP) * Basis(Vector3.RIGHT, pitch_sway) * Basis(Vector3.BACK, roll_sway)
	root.transform = Transform3D(basis.scaled(Vector3.ONE * sc), pos)

	var skel_info: Dictionary = ang["skel_info"]
	var skel: Skeleton3D = skel_info.get("skeleton", null)
	if skel != null:
		var rest_rots: Array = skel_info["rest_rots"]

		# 1. Spine_0..2: nearly motionless during hover, heavy clumsy thrashes during escape
		var spine_bones: PackedInt32Array = skel_info["spine_bones"]
		var spine_yaw_axes: Array = skel_info["spine_yaw_axes"]
		var tail_amp := 0.04 if state == AnglerState.AMBUSH_HOVER else (0.19 if state == AnglerState.SLOW_REPOSITION else 0.40)
		var tail_ph: float = float(ang["tail_phase"])
		for i in range(spine_bones.size()):
			var bi := spine_bones[i]
			var u := float(i) / maxf(float(spine_bones.size() - 1), 1.0)
			var yaw_a := sin(tail_ph - u * 1.8) * tail_amp * (0.18 + 0.82 * u)
			skel.set_bone_pose_rotation(bi, (rest_rots[bi] as Quaternion) * Quaternion(spine_yaw_axes[i] as Vector3, yaw_a))

		# 2. Asynchronous lazy pectoral sculling (PecL, PecR)
		var pec_amp := 0.30 if state == AnglerState.AMBUSH_HOVER else 0.48
		for pair in [["pec_l", -1.0, "pec_l_phase"], ["pec_r", 1.0, "pec_r_phase"]]:
			var bi: int = int(skel_info.get(pair[0], -1))
			if bi >= 0:
				var sgn: float = pair[1]
				var ph: float = float(ang[pair[2]])
				var y_axis: Vector3 = skel_info[pair[0] + "_yaw_axis"]
				var p_axis: Vector3 = skel_info[pair[0] + "_pitch_axis"]
				var sweep := sin(ph) * pec_amp
				var feather := cos(ph) * (pec_amp * 0.55)
				skel.set_bone_pose_rotation(bi, (rest_rots[bi] as Quaternion) * Quaternion(y_axis, sgn * sweep) * Quaternion(p_axis, feather))

		# 3. Slow heavy buccal respiration on upturned fanged Jaw
		var jaw_bi: int = int(skel_info.get("jaw", -1))
		if jaw_bi >= 0:
			var j_axis: Vector3 = skel_info["jaw_pitch_axis"]
			var gape := 0.05 + 0.075 * (0.5 + 0.5 * sin(float(ang["jaw_phase"])))
			skel.set_bone_pose_rotation(jaw_bi, (rest_rots[jaw_bi] as Quaternion) * Quaternion(j_axis, gape))

		# 4. Illicium_0..2 & Esca irregular copepod-twitching lure!
		var ill_bones: PackedInt32Array = skel_info["illicium_bones"]
		var ill_p_axes: Array = skel_info["illicium_pitch_axes"]
		var ill_y_axes: Array = skel_info["illicium_yaw_axes"]
		var base_p: float = float(ang["illicium_pitch"])
		var base_y: float = float(ang["illicium_yaw"])
		var tip_p: float = float(ang["esca_tip_pitch"])
		var tip_y: float = float(ang["esca_tip_yaw"])
		var fold: float = float(ang["illicium_fold"])

		for i in range(ill_bones.size()):
			var bi := ill_bones[i]
			var u := float(i) / maxf(float(ill_bones.size() - 1), 1.0)
			var p_ang := lerpf(base_p, tip_p, u) * (0.45 + 0.55 * u) - (0.42 * fold if i == 0 else 0.12 * fold)
			var y_ang := lerpf(base_y, tip_y, u) * (0.45 + 0.55 * u)
			var q := Quaternion(ill_p_axes[i] as Vector3, p_ang) * Quaternion(ill_y_axes[i] as Vector3, y_ang)
			skel.set_bone_pose_rotation(bi, (rest_rots[bi] as Quaternion) * q)

		var esca_bi: int = int(skel_info.get("esca", -1))
		if esca_bi >= 0:
			var ep_axis: Vector3 = skel_info["esca_pitch_axis"]
			var ey_axis: Vector3 = skel_info["esca_yaw_axis"]
			var q_e := Quaternion(ep_axis, tip_p * 0.8) * Quaternion(ey_axis, tip_y * 0.9)
			skel.set_bone_pose_rotation(esca_bi, (rest_rots[esca_bi] as Quaternion) * q_e)

	# 5. Vascular cyan-blue bioluminescence modulation (470-475nm, HDR 2.3-4.2) + local OmniLight3D sync
	var is_twitching := float(ang["twitch_active_t"]) > 0.0
	var base_e := lerpf(float(_params["angler_biolum_min"]), float(_params["angler_biolum_max"]), 0.5 + 0.5 * sin(float(ang["biolum_phase"])))
	var energy := float(_params["angler_biolum_twitch"]) if is_twitching else base_e

	var mats: Dictionary = ang["materials"]
	if mats.has("biolum"):
		var bm: Variant = mats["biolum"]
		if bm is StandardMaterial3D:
			(bm as StandardMaterial3D).emission_energy_multiplier = energy
		elif bm is ShaderMaterial:
			(bm as ShaderMaterial).set_shader_parameter("u_biolum_energy", energy)

	var esca_light: OmniLight3D = ang["esca_light"]
	if esca_light != null:
		esca_light.light_energy = energy * 0.22


func _ensure_esca_light(root: Node3D, skel_info: Dictionary) -> OmniLight3D:
	var existing := root.find_child("EscaOmniLight", true, false)
	if existing is OmniLight3D:
		return existing as OmniLight3D

	var light := OmniLight3D.new()
	light.name = "EscaOmniLight"
	light.light_color = Color(0.12, 0.80, 1.0)
	light.light_energy = 0.65
	light.omni_range = 1.65
	light.omni_attenuation = 1.8
	light.light_volumetric_fog_energy = 1.4
	light.shadow_enabled = false

	var skel: Skeleton3D = skel_info.get("skeleton", null)
	var esca_bi: int = int(skel_info.get("esca", -1))
	if skel != null and esca_bi >= 0:
		var att := BoneAttachment3D.new()
		att.name = "EscaLightAttachment"
		att.bone_name = "Esca"
		skel.add_child(att)
		att.add_child(light)
	else:
		light.position = Vector3(0.0, 0.16, -0.32)
		root.add_child(light)
	return light


func _bind_jelly_skeleton(root: Node3D, rig_inst: Dictionary) -> Dictionary:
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
	for pair in [["lobe_l", "OralLobeL"], ["lobe_r", "OralLobeR"]]:
		var bi := skel.find_bone(pair[1])
		info[pair[0]] = bi
		if bi >= 0:
			info[pair[0] + "_flare_axis"] = (rest_global[bi].basis.inverse() * Vector3.BACK).normalized()
	return info


func _bind_angler_skeleton(root: Node3D, rig_inst: Dictionary) -> Dictionary:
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

	var spine_bones := PackedInt32Array()
	var spine_yaw_axes: Array[Vector3] = []
	for i in range(6):
		var bi := skel.find_bone("Spine_%d" % i)
		if bi >= 0:
			spine_bones.append(bi)
			spine_yaw_axes.append((rest_global[bi].basis.inverse() * Vector3.UP).normalized())
	info["spine_bones"] = spine_bones
	info["spine_yaw_axes"] = spine_yaw_axes

	var ill_bones := PackedInt32Array()
	var ill_p_axes: Array[Vector3] = []
	var ill_y_axes: Array[Vector3] = []
	for i in range(5):
		var bi := skel.find_bone("Illicium_%d" % i)
		if bi >= 0:
			ill_bones.append(bi)
			var inv_b := rest_global[bi].basis.inverse()
			ill_p_axes.append((inv_b * Vector3.RIGHT).normalized())
			ill_y_axes.append((inv_b * Vector3.UP).normalized())
	info["illicium_bones"] = ill_bones
	info["illicium_pitch_axes"] = ill_p_axes
	info["illicium_yaw_axes"] = ill_y_axes

	for pair in [["jaw", "Jaw"], ["esca", "Esca"], ["pec_l", "PecL"], ["pec_r", "PecR"]]:
		var bi := skel.find_bone(pair[1])
		info[pair[0]] = bi
		if bi >= 0:
			var inv_b := rest_global[bi].basis.inverse()
			info[pair[0] + "_pitch_axis"] = (inv_b * Vector3.RIGHT).normalized()
			info[pair[0] + "_yaw_axis"] = (inv_b * Vector3.UP).normalized()

	return info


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
