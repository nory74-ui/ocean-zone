class_name CrabIKGaitV2
extends Node3D

## Japanese Spider Crab (タカアシガニ / Macrocheira kaempferi) Multi-Segment IK & Sideways Metachronal Gait
## Real biomechanics:
## - True sideways & oblique walking (carapace oriented ~65-90 deg relative to travel direction, switching lead side naturally)
## - Slow deliberate metachronal wave stepping across 8 walking legs (L0..L3, R0..R3) with >=5-6 planted legs at all times
## - Zero foot sliding: planted feet stay locked in world space until stretch/phase triggers a smooth cycloidal arc lift
## - 4-joint / 3-segment analytical + CCD hybrid IK (Coxa yaw -> Merus upward arch -> Carpus sharp downward bend -> Propodus/Dactylus tip contact)
## - Body plane (height, pitch, roll) dynamically conforms to planted foot centroid + rocky slope normal via HeightQuery
## - Slow scavenging cheliped (claw) sweeping and mouthpart probing during benthic pauses

const LEG_NAMES_L: Array[String] = ["Leg_L0", "Leg_L1", "Leg_L2", "Leg_L3"]
const LEG_NAMES_R: Array[String] = ["Leg_R0", "Leg_R1", "Leg_R2", "Leg_R3"]
# Metachronal wave order (rear-to-front alternating sides for maximum stability on rocky slopes)
const METACHRONAL_PHASE_L: Array[float] = [0.75, 0.50, 0.25, 0.00]
const METACHRONAL_PHASE_R: Array[float] = [0.25, 0.00, 0.75, 0.50]

var _crabs: Array[Dictionary] = []
var _height_query: Callable = Callable()
var _rock_ray_query: Callable = Callable()
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()
var _sim_time: float = 0.0

var _params: Dictionary = {
	"walk_speed_min": 0.10,
	"walk_speed_max": 0.19,
	"walk_dur_min": 6.5,
	"walk_dur_max": 12.0,
	"pause_dur_min": 4.5,
	"pause_dur_max": 9.5,
	"step_duration": 0.82, # slow deliberate deep-sea stepping (0.25-0.50 Hz cycle, duty factor ~0.72)
	"step_lift_height": 0.15,
	"step_trigger_dist": 0.26,
	"max_concurrent_steps": 2, # never lift more than 2 non-adjacent legs simultaneously (>=6 legs planted)
	"body_clearance": 0.35, # carapace height above foot plane
	"oblique_angle_rad": 0.42, # ~24-40 deg forward/oblique majoid spider crab orientation (NOT strictly sideways!)
	"default_l_merus": 0.44,
	"default_l_carpus": 0.20,
	"default_l_propodus": 0.52,
	"merus_arch_bias": 0.58, # high spider-crab knee arch
}


func setup(cfg: Dictionary, height_query: Callable, rock_ray_query: Callable = Callable(), seed_val: int = 20261214) -> void:
	_rng.seed = seed_val
	_height_query = height_query
	_rock_ray_query = rock_ray_query
	for k in cfg.keys():
		if _params.has(k):
			_params[k] = cfg[k]
	_crabs.clear()


func register_crab(
	rig_inst: Dictionary,
	waypoints: Array[Vector3],
	scale_val: float = 1.0
) -> int:
	var root: Node3D = rig_inst["root"]
	if root.get_parent() == null:
		add_child(root)

	var wps: Array[Vector3] = []
	for p in waypoints:
		var surf := _sample_ground(p.x, p.z)
		wps.append(Vector3(p.x, surf["height"], p.z))
	if wps.is_empty():
		var s0 := _sample_ground(0.0, 0.0)
		wps.append(Vector3(0.0, s0["height"], 0.0))

	var start_pos := wps[0]
	var start_surf := _sample_ground(start_pos.x, start_pos.z)
	var body_clear: float = float(_params["body_clearance"]) * scale_val
	var init_heading := _rng.randf_range(0.0, TAU)
	var carapace_fwd := Vector3(sin(init_heading), 0.0, cos(init_heading)).normalized()

	var joints: Dictionary = rig_inst.get("joints", {})
	var meta: Dictionary = rig_inst.get("meta", {})
	var body_node: Node3D = joints.get("Body", root.find_child("Body", true, false))

	var root_pos := Vector3(start_pos.x, start_surf["height"] + body_clear, start_pos.z)
	var root_basis := _build_crab_basis(carapace_fwd, start_surf["normal"])
	root.transform = Transform3D(root_basis.scaled(Vector3.ONE * scale_val), root_pos)

	var legs := _bind_crab_legs(root, joints, meta, scale_val)
	var claws := _bind_crab_claws(root, joints)

	# Snap initial planted feet onto exact rock/seabed surface
	var root_xf := root.transform
	for leg in legs:
		var rest_w := root_xf * (leg["rest_local"] as Vector3)
		var g := _sample_ground(rest_w.x, rest_w.z)
		var foot_w := Vector3(rest_w.x, g["height"], rest_w.z)
		leg["planted"] = foot_w
		leg["step_start"] = foot_w
		leg["step_target"] = foot_w

	var crab := {
		"root": root,
		"body_node": body_node,
		"body_base_pos": body_node.position if body_node != null else Vector3.ZERO,
		"scale": scale_val,
		"waypoints": wps,
		"wp_index": 0,
		"pos": Vector3(start_pos.x, start_surf["height"], start_pos.z),
		"body_y": start_surf["height"] + body_clear,
		"smooth_nrm": start_surf["normal"],
		"carapace_fwd": carapace_fwd,
		"move_dir": carapace_fwd.rotated(Vector3.UP, float(_params["oblique_angle_rad"])),
		"lead_side": 1.0 if _rng.randf() > 0.5 else -1.0,
		"walk_speed": _rng.randf_range(float(_params["walk_speed_min"]), float(_params["walk_speed_max"])) * scale_val,
		"is_walking": _rng.randf() < 0.65,
		"state_timer": _rng.randf_range(3.0, 8.0),
		"walk_blend": 0.5,
		"gait_clock": _rng.randf(),
		"claw_phase": _rng.randf_range(0.0, TAU),
		"breath_phase": _rng.randf_range(0.0, TAU),
		"legs": legs,
		"claws": claws,
		"live_pos": root_pos,
	}
	_crabs.append(crab)
	_solve_all_legs_ik(crab)
	return _crabs.size() - 1


func update_crabs(dt: float) -> void:
	if _crabs.is_empty():
		return
	var step_dt := clampf(dt, 0.001, 0.08)
	_sim_time += step_dt

	var step_dur: float = maxf(0.2, float(_params["step_duration"]))
	var step_lift: float = float(_params["step_lift_height"])
	var max_steps: int = int(_params["max_concurrent_steps"])
	var oblique_ang: float = float(_params["oblique_angle_rad"])

	for crab in _crabs:
		var sc: float = float(crab["scale"])
		var wps: Array = crab["waypoints"]

		# 1. Walk / Scavenge-Pause behavioral state machine
		var state_timer: float = float(crab["state_timer"]) - step_dt
		var is_walking: bool = bool(crab["is_walking"])
		if state_timer <= 0.0:
			is_walking = not is_walking
			crab["is_walking"] = is_walking
			if is_walking:
				state_timer = _rng.randf_range(float(_params["walk_dur_min"]), float(_params["walk_dur_max"]))
				if _rng.randf() < 0.35:
					crab["lead_side"] = -float(crab["lead_side"])
			else:
				state_timer = _rng.randf_range(float(_params["pause_dur_min"]), float(_params["pause_dur_max"]))
		crab["state_timer"] = state_timer

		var walk_blend := lerpf(float(crab["walk_blend"]), 1.0 if (is_walking and wps.size() > 1) else 0.0, 1.0 - exp(-step_dt * 2.4))
		crab["walk_blend"] = walk_blend

		# 2. Waypoint traversal with authentic sideways/oblique carapace heading
		var ground_pos: Vector3 = crab["pos"]
		var move_dir: Vector3 = crab["move_dir"]
		var carapace_fwd: Vector3 = crab["carapace_fwd"]
		var actual_speed: float = float(crab["walk_speed"]) * walk_blend

		if wps.size() > 1:
			var wp_idx: int = int(crab["wp_index"])
			var target_wp: Vector3 = wps[wp_idx]
			var to_wp := Vector3(target_wp.x - ground_pos.x, 0.0, target_wp.z - ground_pos.z)
			var dist_wp := to_wp.length()
			if dist_wp < 0.45 * sc:
				wp_idx = (wp_idx + 1) % wps.size()
				crab["wp_index"] = wp_idx
				target_wp = wps[wp_idx]
				to_wp = Vector3(target_wp.x - ground_pos.x, 0.0, target_wp.z - ground_pos.z)
				dist_wp = to_wp.length()

			if dist_wp > 0.02:
				var desired_move := to_wp / dist_wp
				move_dir = move_dir.slerp(desired_move, 1.0 - exp(-step_dt * 1.4)).normalized()
				crab["move_dir"] = move_dir

				# Majoid spider crabs preferentially walk forward and obliquely (±24-40 deg, not strictly sideways!)
				var lead_side: float = float(crab["lead_side"])
				var desired_carapace := move_dir.rotated(Vector3.UP, -lead_side * oblique_ang)
				carapace_fwd = carapace_fwd.slerp(desired_carapace, 1.0 - exp(-step_dt * 0.95)).normalized()
				crab["carapace_fwd"] = carapace_fwd

			ground_pos.x += move_dir.x * actual_speed * step_dt
			ground_pos.z += move_dir.z * actual_speed * step_dt

		var surf := _sample_ground(ground_pos.x, ground_pos.z)
		ground_pos.y = surf["height"]
		crab["pos"] = ground_pos

		# 3. Compute body height & slope-conforming normal from both terrain and planted feet
		var legs: Array = crab["legs"]
		var foot_centroid := Vector3.ZERO
		var left_avg := Vector3.ZERO
		var right_avg := Vector3.ZERO
		var front_avg := Vector3.ZERO
		var back_avg := Vector3.ZERO
		for leg in legs:
			var fp: Vector3 = leg["current_foot"]
			foot_centroid += fp
			if float(leg["side"]) < 0.0:
				left_avg += fp
			else:
				right_avg += fp
			if int(leg["pair_idx"]) < 2:
				front_avg += fp
			else:
				back_avg += fp
		foot_centroid /= maxf(float(legs.size()), 1.0)
		left_avg *= 0.25
		right_avg *= 0.25
		front_avg *= 0.25
		back_avg *= 0.25

		var foot_right := (right_avg - left_avg)
		var foot_fwd := (front_avg - back_avg)
		var foot_plane_nrm: Vector3 = surf["normal"]
		if foot_right.length_squared() > 0.01 and foot_fwd.length_squared() > 0.01:
			var cross_n := foot_fwd.cross(foot_right)
			if cross_n.y < 0.0:
				cross_n = -cross_n
			if cross_n.length_squared() > 1e-4:
				foot_plane_nrm = cross_n.normalized()

		var blended_nrm: Vector3 = (surf["normal"] as Vector3 * 0.55 + foot_plane_nrm * 0.45).normalized()
		var smooth_nrm: Vector3 = (crab["smooth_nrm"] as Vector3).lerp(blended_nrm, 1.0 - exp(-step_dt * 3.8)).normalized()
		crab["smooth_nrm"] = smooth_nrm

		var body_clear: float = float(_params["body_clearance"]) * sc
		var breath_ph: float = float(crab["breath_phase"]) + step_dt * 1.15
		crab["breath_phase"] = breath_ph
		var target_body_y := maxf(ground_pos.y, foot_centroid.y) + body_clear + sin(breath_ph) * 0.012 * sc
		var body_y := lerpf(float(crab["body_y"]), target_body_y, 1.0 - exp(-step_dt * 5.0))
		crab["body_y"] = body_y

		var root_pos := Vector3(ground_pos.x, body_y, ground_pos.z)
		var root_basis := _build_crab_basis(carapace_fwd, smooth_nrm)
		var root: Node3D = crab["root"]
		root.transform = Transform3D(root_basis.scaled(Vector3.ONE * sc), root_pos)
		crab["live_pos"] = root_pos

		# Subtle organic body suspension sway
		var body_node: Node3D = crab["body_node"]
		if body_node != null and body_node != root:
			var base_p: Vector3 = crab["body_base_pos"]
			body_node.position = base_p + Vector3(0.0, sin(breath_ph * 1.4) * 0.008, 0.0)

		# 4. Metachronal Stepping State Machine (strictly preventing adjacent simultaneous lifts & foot sliding)
		var gait_clock := fposmod(float(crab["gait_clock"]) + step_dt * (0.42 * walk_blend + 0.05), 1.0)
		crab["gait_clock"] = gait_clock

		var active_steps := 0
		for leg in legs:
			if bool(leg["stepping"]):
				active_steps += 1

		var root_xf := root.transform
		var trigger_dist: float = float(_params["step_trigger_dist"]) * sc
		var lead_vel := move_dir * actual_speed * (step_dur * 0.58)

		# Evaluate stepping candidates ordered by stretch distance + metachronal phase alignment
		if active_steps < max_steps:
			var best_idx := -1
			var best_score := 0.0
			for li in range(legs.size()):
				var leg: Dictionary = legs[li]
				if bool(leg["stepping"]):
					continue
				if _has_adjacent_stepping(legs, li):
					continue
				var ideal_w := root_xf * (leg["rest_local"] as Vector3)
				var g_ideal := _sample_ground(ideal_w.x, ideal_w.z)
				ideal_w.y = g_ideal["height"]
				var stretch := ideal_w.distance_to(leg["planted"] as Vector3)
				if stretch < trigger_dist * 0.65:
					continue
				# Phase proximity to this leg's metachronal slot boosts priority
				var ph_diff := absf(_wrap_unit_dist(gait_clock, float(leg["meta_phase"])))
				var phase_bonus := clampf(1.0 - ph_diff * 4.0, 0.0, 1.0) * 0.14 * sc
				var score := stretch + phase_bonus
				if stretch >= trigger_dist or (walk_blend > 0.35 and score > trigger_dist * 0.92):
					if score > best_score:
						best_score = score
						best_idx = li

			if best_idx >= 0:
				var leg: Dictionary = legs[best_idx]
				var ideal_next := root_xf * (leg["rest_local"] as Vector3) + lead_vel
				var g_next := _sample_ground(ideal_next.x, ideal_next.z)
				ideal_next.y = g_next["height"]
				leg["stepping"] = true
				leg["step_prog"] = 0.0
				leg["step_start"] = leg["planted"]
				leg["step_target"] = ideal_next
				# Ensure lift clears any rock bump between start and target
				var mid_p := ((leg["step_start"] as Vector3) + ideal_next) * 0.5
				var g_mid := _sample_ground(mid_p.x, mid_p.z)
				var bump_clear := maxf(0.0, float(g_mid["height"]) - minf((leg["step_start"] as Vector3).y, ideal_next.y))
				leg["step_arc_h"] = (step_lift * sc) + bump_clear * 0.85

		# Advance active steps with smooth cycloidal vertical lift
		for leg in legs:
			if bool(leg["stepping"]):
				var prog := minf(1.0, float(leg["step_prog"]) + step_dt / step_dur)
				leg["step_prog"] = prog
				var s_ease := _smootherstep(prog)
				var p_start: Vector3 = leg["step_start"]
				var p_end: Vector3 = leg["step_target"]
				var foot_w := p_start.lerp(p_end, s_ease)
				# Asymmetric cycloid + subtle proprioceptive tactile micro-hesitation before touchdown
				var arc := sin(pow(prog, 0.85) * PI)
				var probe_tap := 0.0
				if prog > 0.72 and prog < 0.95:
					var u_probe := (prog - 0.72) / 0.23
					probe_tap = sin(u_probe * PI * 2.0) * 0.015 * sc
				foot_w.y += arc * float(leg["step_arc_h"]) + probe_tap
				leg["current_foot"] = foot_w
				if prog >= 1.0:
					leg["stepping"] = false
					leg["planted"] = p_end
					leg["current_foot"] = p_end
			else:
				leg["current_foot"] = leg["planted"]

		# 5. Solve 3-segment analytical + CCD IK for all 8 walking legs
		_solve_all_legs_ik(crab)

		# 6. Scavenging chelipeds (claws): sweep seabed & bring morsels toward mouthparts when paused
		var claw_ph := float(crab["claw_phase"]) + step_dt * lerpf(1.45, 0.55, walk_blend)
		crab["claw_phase"] = claw_ph
		_animate_chelipeds(crab, claw_ph, walk_blend)


func get_crab_pos(index: int = 0) -> Vector3:
	if _crabs.is_empty():
		return Vector3.ZERO
	return _crabs[clampi(index, 0, _crabs.size() - 1)]["live_pos"]


func get_crab_count() -> int:
	return _crabs.size()


func _bind_crab_legs(root: Node3D, joints: Dictionary, meta: Dictionary, _scale_val: float) -> Array[Dictionary]:
	var legs: Array[Dictionary] = []
	var leg_lengths: Dictionary = meta.get("leg_lengths", {})
	var leg_sockets: Dictionary = meta.get("leg_sockets", {})

	for side_i in range(2):
		var side_sign := -1.0 if side_i == 0 else 1.0 # -1 = Left (-X), +1 = Right (+X)
		var names := LEG_NAMES_L if side_i == 0 else LEG_NAMES_R
		var phases := METACHRONAL_PHASE_L if side_i == 0 else METACHRONAL_PHASE_R
		for p in range(4):
			var prefix := names[p]
			var coxa: Node3D = _find_joint(root, joints, prefix + "_Coxa")
			var merus: Node3D = _find_joint(root, joints, prefix + "_Merus")
			var carpus: Node3D = _find_joint(root, joints, prefix + "_Carpus")
			var propodus: Node3D = _find_joint(root, joints, prefix + "_Propodus")
			var tip: Node3D = _find_joint(root, joints, prefix + "_Tip")

			# Measure actual rest bone vectors & lengths from the rig hierarchy!
			var l_merus: float = float(_params["default_l_merus"])
			var l_carpus: float = float(_params["default_l_carpus"])
			var l_propodus: float = float(_params["default_l_propodus"])
			if leg_lengths.has(prefix) and leg_lengths[prefix] is Array and (leg_lengths[prefix] as Array).size() >= 4:
				var arr: Array = leg_lengths[prefix]
				l_merus = float(arr[1])
				l_carpus = float(arr[2])
				l_propodus = float(arr[3])

			var v_merus := Vector3(side_sign, 0.35, 0.0).normalized()
			var v_carpus := Vector3(side_sign * 0.4, -0.9, 0.0).normalized()
			var v_propodus := Vector3(side_sign * 0.25, -0.96, 0.0).normalized()

			if merus != null and carpus != null and carpus.get_parent() == merus and carpus.position.length() > 0.005:
				l_merus = carpus.position.length()
				v_merus = carpus.position.normalized()
			if carpus != null and propodus != null and propodus.get_parent() == carpus and propodus.position.length() > 0.005:
				l_carpus = propodus.position.length()
				v_carpus = propodus.position.normalized()
			if propodus != null and tip != null and tip.get_parent() == propodus and tip.position.length() > 0.005:
				l_propodus = tip.position.length()
				v_propodus = tip.position.normalized()

			# Compute natural splayed rest foot target in crab local space
			var socket_local := Vector3(side_sign * 0.14, 0.02, lerpf(-0.12, 0.10, float(p) / 3.0))
			if leg_sockets.has(prefix):
				socket_local = leg_sockets[prefix]
			elif coxa != null:
				socket_local = root.to_local(coxa.global_position) if coxa.is_inside_tree() else coxa.position

			var splay_ang := lerpf(-0.56, 0.56, float(p) / 3.0) # front legs angle forward (-Z), rear legs angle back (+Z)
			var reach_r := (l_merus + l_carpus + l_propodus) * 0.70
			var rest_local := Vector3(
				socket_local.x + side_sign * cos(splay_ang) * reach_r,
				-float(_params["body_clearance"]),
				socket_local.z + sin(splay_ang) * reach_r
			)

			legs.append({
				"prefix": prefix,
				"side": side_sign,
				"pair_idx": p,
				"meta_phase": phases[p],
				"coxa": coxa,
				"merus": merus,
				"carpus": carpus,
				"propodus": propodus,
				"tip": tip,
				"coxa_rest_rot": coxa.quaternion if coxa != null else Quaternion.IDENTITY,
				"merus_rest_dir": v_merus,
				"carpus_rest_dir": v_carpus,
				"propodus_rest_dir": v_propodus,
				"l_merus": l_merus,
				"l_carpus": l_carpus,
				"l_propodus": l_propodus,
				"socket_local": socket_local,
				"rest_local": rest_local,
				"planted": Vector3.ZERO,
				"current_foot": Vector3.ZERO,
				"step_start": Vector3.ZERO,
				"step_target": Vector3.ZERO,
				"step_arc_h": 0.16,
				"stepping": false,
				"step_prog": 0.0,
			})
	return legs


func _bind_crab_claws(root: Node3D, joints: Dictionary) -> Array[Dictionary]:
	var claws: Array[Dictionary] = []
	for side_i in range(2):
		var side_sign := -1.0 if side_i == 0 else 1.0
		var prefix := "Claw_L" if side_i == 0 else "Claw_R"
		var coxa := _find_joint(root, joints, prefix + "_Coxa")
		var merus := _find_joint(root, joints, prefix + "_Merus")
		var carpus := _find_joint(root, joints, prefix + "_Carpus")
		var palm := _find_joint(root, joints, prefix + "_Palm")
		var finger := _find_joint(root, joints, prefix + "_Finger")
		claws.append({
			"side": side_sign,
			"coxa": coxa,
			"merus": merus,
			"carpus": carpus,
			"palm": palm,
			"finger": finger,
			"coxa_base": coxa.rotation if coxa != null else Vector3.ZERO,
			"merus_base": merus.rotation if merus != null else Vector3.ZERO,
			"carpus_base": carpus.rotation if carpus != null else Vector3.ZERO,
			"palm_base": palm.rotation if palm != null else Vector3.ZERO,
			"finger_base": finger.rotation if finger != null else Vector3.ZERO,
		})
	return claws


func _solve_all_legs_ik(crab: Dictionary) -> void:
	var root: Node3D = crab["root"]
	var inv_root := root.transform.affine_inverse()
	var arch_bias: float = float(_params["merus_arch_bias"])

	for leg in crab["legs"]:
		var merus: Node3D = leg["merus"]
		var carpus: Node3D = leg["carpus"]
		var propodus: Node3D = leg["propodus"]
		if merus == null or carpus == null:
			continue

		var foot_local := inv_root * (leg["current_foot"] as Vector3)
		var coxa: Node3D = leg["coxa"]
		var hip_local: Vector3 = leg["socket_local"] as Vector3
		if merus.is_inside_tree():
			hip_local = inv_root * merus.global_position
		elif coxa != null and merus.get_parent() == coxa:
			hip_local = coxa.position + coxa.basis * merus.position
		elif merus.get_parent() == root:
			hip_local = merus.position

		var l1: float = float(leg["l_merus"])
		var l2: float = float(leg["l_carpus"])
		var l3: float = float(leg["l_propodus"])
		var l_lower := l2 + l3

		# Analytic planar spider-crab arch IK in the vertical leg plane (hip -> foot)
		var diff := foot_local - hip_local
		var horiz := Vector2(diff.x, diff.z)
		var r_horiz := maxf(horiz.length(), 0.025)
		var ux := diff.x / r_horiz
		var uz := diff.z / r_horiz
		var radial_dir := Vector3(ux, 0.0, uz)

		var min_d := absf(l1 - l_lower) + 0.02
		var max_d := (l1 + l_lower) - 0.015
		var dist := clampf(Vector2(r_horiz, diff.y).length(), min_d, max_d)
		var base_elev := atan2(diff.y, r_horiz)
		var cos_a := clampf((l1 * l1 + dist * dist - l_lower * l_lower) / maxf(2.0 * l1 * dist, 1e-5), -1.0, 1.0)
		# High spider-crab knee arch (+Y elevation)
		var elev1 := base_elev + acos(cos_a) * clampf(0.88 + arch_bias * 0.2, 0.85, 1.05)

		var dir_merus := (radial_dir * cos(elev1) + Vector3.UP * sin(elev1)).normalized()
		var knee_pos := hip_local + dir_merus * l1

		# Split lower limb into bent Carpus (short elbow knuckle) + slender steeply angled Propodus/Dactylus
		var to_foot := foot_local - knee_pos
		var lower_dist := maxf(to_foot.length(), 0.02)
		var lower_dir := to_foot / lower_dist
		# Outward bend at carpus gives authentic spider-crab angular silhouette
		var bend_out := clampf(1.0 - lower_dist / maxf(l_lower, 0.05), 0.05, 0.55)
		var dir_carpus := (lower_dir + radial_dir * (0.42 * bend_out) + Vector3.UP * (0.12 * bend_out)).normalized()
		var ankle_pos := knee_pos + dir_carpus * l2
		var dir_propodus := (foot_local - ankle_pos)
		if dir_propodus.length_squared() > 1e-6:
			dir_propodus = dir_propodus.normalized()
		else:
			dir_propodus = lower_dir

		# Orient joints cleanly in crab-local space by aligning each joint's rest bone vector to solved target direction
		var q_merus_world := _quat_from_to(leg["merus_rest_dir"] as Vector3, dir_merus)
		var q_parent := Quaternion.IDENTITY
		if coxa != null and merus.get_parent() == coxa:
			q_parent = coxa.quaternion
		merus.quaternion = (q_parent.inverse() * q_merus_world).normalized()

		var q_carpus_world := _quat_from_to(leg["carpus_rest_dir"] as Vector3, dir_carpus)
		carpus.quaternion = (q_merus_world.inverse() * q_carpus_world).normalized()

		if propodus != null:
			var q_prop_world := _quat_from_to(leg["propodus_rest_dir"] as Vector3, dir_propodus)
			propodus.quaternion = (q_carpus_world.inverse() * q_prop_world).normalized()


func _animate_chelipeds(crab: Dictionary, claw_ph: float, walk_blend: float) -> void:
	# Scavenging sweep increases when crab pauses on rocky terrace
	var scavenge := lerpf(1.0, 0.32, walk_blend)
	for claw in crab["claws"]:
		var sgn: float = float(claw["side"])
		var ph := claw_ph + (0.0 if sgn < 0.0 else 2.1)
		var reach := sin(ph) * 0.24 * scavenge
		var sweep := cos(ph * 0.72) * 0.22 * scavenge
		var pinch := maxf(0.0, sin(ph * 1.65)) * 0.42 * scavenge

		if claw["coxa"] != null:
			var n: Node3D = claw["coxa"]
			n.rotation = (claw["coxa_base"] as Vector3) + Vector3(reach * 0.35, sgn * sweep * 0.55, 0.0)
		if claw["merus"] != null:
			var n: Node3D = claw["merus"]
			n.rotation = (claw["merus_base"] as Vector3) + Vector3(0.14 + reach * 0.55, -sgn * (0.18 + sweep * 0.45), 0.0)
		if claw["carpus"] != null:
			var n: Node3D = claw["carpus"]
			n.rotation = (claw["carpus_base"] as Vector3) + Vector3(0.24 + cos(ph) * 0.18 * scavenge, -sgn * 0.28, 0.0)
		if claw["palm"] != null:
			var n: Node3D = claw["palm"]
			n.rotation = (claw["palm_base"] as Vector3) + Vector3(0.10 * scavenge, -sgn * (0.15 + sweep * 0.25), 0.0)
		if claw["finger"] != null:
			var n: Node3D = claw["finger"]
			n.rotation = (claw["finger_base"] as Vector3) + Vector3(-pinch, 0.0, 0.0)


func _has_adjacent_stepping(legs: Array, idx: int) -> bool:
	var target: Dictionary = legs[idx]
	var side: float = float(target["side"])
	var pair_i: int = int(target["pair_idx"])
	for i in range(legs.size()):
		if i == idx:
			continue
		var other: Dictionary = legs[i]
		if not bool(other["stepping"]):
			continue
		# Do not lift immediate neighbor on the same side or opposite leg of the same pair
		if is_equal_approx(float(other["side"]), side) and abs(int(other["pair_idx"]) - pair_i) <= 1:
			return true
		if (not is_equal_approx(float(other["side"]), side)) and int(other["pair_idx"]) == pair_i:
			return true
	return false


func _sample_ground(x: float, z: float) -> Dictionary:
	var base_h := 0.0
	var base_n := Vector3.UP
	if _height_query.is_valid():
		var res: Variant = _height_query.call(x, z)
		if res is Dictionary:
			var d: Dictionary = res
			base_h = float(d.get("height", d.get("y", (d["pos"] as Vector3).y if d.has("pos") else 0.0)))
			var n: Vector3 = d.get("normal", d.get("nrm", Vector3.UP))
			base_n = n.normalized() if n.length_squared() > 1e-6 else Vector3.UP
		else:
			base_h = float(res)

	if _rock_ray_query.is_valid():
		var r_res: Variant = _rock_ray_query.call(x, z)
		if r_res is Dictionary and bool(r_res.get("hit", false)):
			var p: Vector3 = r_res.get("position", Vector3(x, base_h, z))
			var n: Vector3 = r_res.get("normal", base_n)
			# Accept gentle rock ledges/cobbles up to +0.32m above seabed, ignoring tall vertical cliff overhangs
			if p.y >= base_h - 0.10 and p.y <= base_h + 0.32:
				return {"height": p.y, "normal": n.normalized() if n.length_squared() > 1e-6 else base_n}

	return {"height": base_h, "normal": base_n}


static func _build_crab_basis(carapace_fwd: Vector3, surface_nrm: Vector3) -> Basis:
	var up := surface_nrm.normalized()
	# Softly blend slope normal with world UP so steep rocks don't flip crab unnaturally
	up = up.slerp(Vector3.UP, 0.22).normalized()
	var fwd := (carapace_fwd - up * carapace_fwd.dot(up))
	if fwd.length_squared() < 1e-5:
		fwd = Vector3.FORWARD
	else:
		fwd = fwd.normalized()
	# Godot Forward = -Z
	var z_axis := -fwd
	var x_axis := up.cross(z_axis).normalized()
	var y_axis := z_axis.cross(x_axis).normalized()
	return Basis(x_axis, y_axis, z_axis)


static func _find_joint(root: Node3D, joints: Dictionary, joint_name: String) -> Node3D:
	if joints.has(joint_name) and joints[joint_name] is Node3D:
		return joints[joint_name] as Node3D
	var found := root.find_child(joint_name, true, false)
	if found is Node3D:
		return found as Node3D
	return null


static func _quat_from_to(from_dir: Vector3, to_dir: Vector3) -> Quaternion:
	var a := from_dir.normalized()
	var b := to_dir.normalized()
	var d := a.dot(b)
	if d > 0.99995:
		return Quaternion.IDENTITY
	if d < -0.99995:
		var ortho := Vector3.UP if absf(a.y) < 0.9 else Vector3.RIGHT
		return Quaternion(a.cross(ortho).normalized(), PI)
	return Quaternion(a, b)


static func _smootherstep(t: float) -> float:
	var x := clampf(t, 0.0, 1.0)
	return x * x * x * (x * (x * 6.0 - 15.0) + 10.0)


static func _wrap_unit_dist(a: float, b: float) -> float:
	var d := fposmod(a - b + 0.5, 1.0) - 0.5
	return d
