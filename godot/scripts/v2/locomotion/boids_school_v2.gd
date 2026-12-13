class_name BoidsSchoolV2
extends Node3D

## 3D Hydrodynamic Boids Schooling & Swimming Locomotion Controller (Godot 4.8 Forward+)
## Supports:
## - Subcarangiform / Carangiform Burst-and-Coast (Kinmedai / Beryx splendens, Lanternfish / Myctophidae)
## - Labriform Pectoral-Fin Rowing + Reef Darting (Sakura-dai / Sacura margaritacea)
## - True 3D spatial-grid Boids (separation, alignment, cohesion, home-zone attraction, current drift, terrain clearance)
## - Velocity-driven tail-beat frequency, turn-rate banking, body C-curvature, pectoral fin braking & rowing
## - Drives Skeleton3D rigs, articulated Node3D joint hierarchies, or MultiMeshInstance3D shader schools seamlessly.

enum GaitMode {
	SUBCARANGIFORM,
	CARANGIFORM,
	LABRIFORM,
}

# Spatial hash cell size (meters) for fast neighbor queries
const DEFAULT_CELL_SIZE := 2.4

var _species_id: String = "fish"
var _gait_mode: GaitMode = GaitMode.SUBCARANGIFORM
var _agents: Array[Dictionary] = []
var _height_query: Callable = Callable()
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()

# Optional MultiMesh backend
var _multimesh_body: MultiMesh = null
var _multimesh_fin: MultiMesh = null
var _multimesh_materials: Array[ShaderMaterial] = []

# Biomechanical & Boids parameters (overridable via setup config)
var _params: Dictionary = {
	"home_center": Vector3(0.0, 12.0, 0.0),
	"home_extents": Vector3(14.0, 4.5, 14.0),
	"min_altitude": 1.2,
	"max_altitude": 28.0,
	"ceiling_y": 24.0,
	"floor_clearance": 1.1,
	"current_vel": Vector3(0.12, 0.0, -0.05),
	# Boids radii & weights
	"neighbor_radius": 3.4,
	"separation_radius": 1.15,
	"w_separation": 2.4,
	"w_alignment": 1.45,
	"w_cohesion": 1.10,
	"w_home": 0.95,
	"w_terrain": 3.6,
	"w_wander": 0.38,
	"w_avoid": 3.2,
	# Hydrodynamics
	"min_speed": 0.35,
	"cruise_speed": 1.05,
	"burst_speed": 1.85,
	"max_accel": 2.8,
	"drag_coeff": 1.15,
	"max_turn_rate": 2.4,
	"max_pitch_rad": 0.42,
	"bank_gain": 0.45,
	"curvature_gain": 0.65,
	# Burst-and-coast timing (seconds)
	"burst_dur_min": 0.55,
	"burst_dur_max": 1.25,
	"coast_dur_min": 0.85,
	"coast_dur_max": 2.15,
	# Tail / Pectoral kinematics
	"tail_base_hz": 2.4,
	"tail_speed_hz_gain": 1.8,
	"tail_amp_rad": 0.34,
	"coast_amp_ratio": 0.14,
	"body_wave_number": 4.2, # radians across spine length
	"pec_row_hz": 2.8,
	"pec_sweep_rad": 0.62,
	"pec_feather_rad": 0.95, # 55-70 deg feathered recovery roll for labriform rowing
	"pec_brake_rad": 0.72,
	# Characteristic cruising body roll/pitch tilt (e.g. Kinmedai empirical 10-32 deg tilt!)
	"cruise_tilt_rad": 0.0,
	# Optional reef/anchor attractors & diel vertical drift
	"diel_drift_amp": 0.0,
	"diel_drift_hz": 0.03,
	"photophore_enabled": false,
	"photophore_base": 1.8,
	"photophore_pulse_amp": 0.5,
	"photophore_pulse_hz": 0.35,
	"photophore_flash_energy": 3.9,
	# Forward axis convention of the creature mesh: -Z (Godot standard) or +Z
	"forward_sign": -1.0,
}

# Dynamic external attractor/repulsor (e.g. ROV camera position)
var _repulsor_pos: Vector3 = Vector3.ZERO
var _repulsor_radius: float = 0.0
var _attractor_pos: Vector3 = Vector3.ZERO
var _attractor_weight: float = 0.0
var _cam_pos: Vector3 = Vector3.ZERO
var _has_cam_pos: bool = false
var _frame_counter: int = 0
var _sim_time: float = 0.0

# Spatial hash table reused across ticks
var _grid: Dictionary = {}
var _cell_size: float = DEFAULT_CELL_SIZE


func setup(cfg: Dictionary, height_query: Callable = Callable(), seed_val: int = 20261213) -> void:
	_rng.seed = seed_val
	_height_query = height_query
	_species_id = str(cfg.get("species_id", "fish"))

	for k in cfg.keys():
		if _params.has(k):
			_params[k] = cfg[k]

	var gait_str := str(cfg.get("gait", "subcarangiform")).to_lower()
	match gait_str:
		"carangiform":
			_gait_mode = GaitMode.CARANGIFORM
		"labriform":
			_gait_mode = GaitMode.LABRIFORM
		_:
			_gait_mode = GaitMode.SUBCARANGIFORM

	_cell_size = maxf(1.0, float(_params["neighbor_radius"]))
	_agents.clear()


func register_node_agent(rig_root: Node3D, initial_pos: Vector3, scale_val: float = 1.0, rig_meta: Dictionary = {}) -> int:
	if rig_root.get_parent() == null:
		add_child(rig_root)

	var agent := _create_agent_state(initial_pos, scale_val)
	agent["node"] = rig_root
	agent["rig"] = _bind_rig_joints(rig_root, rig_meta)
	agent["photophore_mats"] = _extract_photophore_materials(rig_root, rig_meta)
	_agents.append(agent)
	_apply_agent_transform(agent, _agents.size() - 1)
	return _agents.size() - 1


func setup_multimesh_agents(
	body_mm: MultiMesh,
	count: int,
	scale_base: float,
	scale_var: float = 0.18,
	fin_mm: MultiMesh = null,
	materials: Array[ShaderMaterial] = []
) -> void:
	_multimesh_body = body_mm
	_multimesh_fin = fin_mm
	_multimesh_materials = materials
	_agents.clear()

	var center: Vector3 = _params["home_center"]
	var ext: Vector3 = _params["home_extents"]
	for i in range(count):
		var offset := Vector3(
			_rng.randf_range(-0.75, 0.75) * ext.x,
			_rng.randf_range(-0.65, 0.65) * ext.y,
			_rng.randf_range(-0.75, 0.75) * ext.z
		)
		var pos := _clamp_to_water_column(center + offset)
		var sc := scale_base * (1.0 + _rng.randf_range(-0.5, 0.5) * scale_var)
		var agent := _create_agent_state(pos, sc)
		agent["mm_index"] = i
		_agents.append(agent)

		if _multimesh_body != null and _multimesh_body.use_colors:
			var col := Color(agent["phase_seed"], _rng.randf(), 0.0, 1.0)
			_multimesh_body.set_instance_color(i, col)
			if _multimesh_fin != null and _multimesh_fin.use_colors:
				_multimesh_fin.set_instance_color(i, col)

	update_school(0.016)


func set_repulsor(world_pos: Vector3, radius: float) -> void:
	_repulsor_pos = world_pos
	_repulsor_radius = maxf(0.0, radius)


func set_attractor(world_pos: Vector3, weight: float) -> void:
	_attractor_pos = world_pos
	_attractor_weight = maxf(0.0, weight)


func set_camera_position(world_pos: Vector3) -> void:
	_cam_pos = world_pos
	_has_cam_pos = true


func update_school(dt: float) -> void:
	if _agents.is_empty():
		return
	var step_dt := clampf(dt, 0.001, 0.08)
	_sim_time += step_dt
	_frame_counter += 1

	_rebuild_spatial_grid()

	var neighbor_r: float = float(_params["neighbor_radius"])
	var neighbor_r2 := neighbor_r * neighbor_r
	var sep_r: float = float(_params["separation_radius"])
	var sep_r2 := sep_r * sep_r

	var w_sep: float = float(_params["w_separation"])
	var w_ali: float = float(_params["w_alignment"])
	var w_coh: float = float(_params["w_cohesion"])
	var w_home: float = float(_params["w_home"])
	var w_terr: float = float(_params["w_terrain"])
	var w_wander: float = float(_params["w_wander"])
	var w_avoid: float = float(_params["w_avoid"])

	var home_center: Vector3 = _params["home_center"]
	var diel_amp: float = float(_params["diel_drift_amp"])
	if diel_amp > 0.001:
		var diel_hz: float = float(_params["diel_drift_hz"])
		home_center = home_center + Vector3(0.0, sin(_sim_time * TAU * diel_hz) * diel_amp, 0.0)
	var home_ext: Vector3 = _params["home_extents"]
	var current_vel: Vector3 = _params["current_vel"]
	var min_spd: float = float(_params["min_speed"])
	var cruise_spd: float = float(_params["cruise_speed"])
	var burst_spd: float = float(_params["burst_speed"])
	var max_accel: float = float(_params["max_accel"])
	var drag_coeff: float = float(_params["drag_coeff"])
	var max_pitch: float = float(_params["max_pitch_rad"])

	var count := _agents.size()
	for i in range(count):
		var a: Dictionary = _agents[i]
		var pos: Vector3 = a["pos"]
		var vel: Vector3 = a["vel"]
		var fwd: Vector3 = a["fwd"]

		# 1. Burst-and-coast / Labriform darting state machine
		var burst_timer: float = float(a["burst_timer"]) - step_dt
		var in_burst: bool = bool(a["in_burst"])
		if burst_timer <= 0.0:
			in_burst = not in_burst
			a["in_burst"] = in_burst
			if in_burst:
				burst_timer = _rng.randf_range(float(_params["burst_dur_min"]), float(_params["burst_dur_max"]))
			else:
				burst_timer = _rng.randf_range(float(_params["coast_dur_min"]), float(_params["coast_dur_max"]))
		a["burst_timer"] = burst_timer

		# 2. Spatial-grid Boids neighborhood forces
		var sep_sum := Vector3.ZERO
		var ali_sum := Vector3.ZERO
		var coh_sum := Vector3.ZERO
		var n_neighbors := 0
		var n_sep := 0

		var cell := _world_to_cell(pos)
		for cx in range(cell.x - 1, cell.x + 2):
			for cy in range(cell.y - 1, cell.y + 2):
				for cz in range(cell.z - 1, cell.z + 2):
					var key := Vector3i(cx, cy, cz)
					if not _grid.has(key):
						continue
					var bucket: Array = _grid[key]
					for j_var in bucket:
						var j: int = int(j_var)
						if j == i:
							continue
						var other: Dictionary = _agents[j]
						var diff: Vector3 = pos - (other["pos"] as Vector3)
						var d2 := diff.length_squared()
						if d2 < 1e-6 or d2 > neighbor_r2:
							continue
						# Sensory blind cone behind tail (~60 deg) for realistic schooling polarization
						var to_other_dir := (-diff) / sqrt(d2)
						if fwd.dot(to_other_dir) < -0.55 and d2 > sep_r2:
							continue
						n_neighbors += 1
						ali_sum += other["vel"] as Vector3
						coh_sum += other["pos"] as Vector3
						if d2 < sep_r2:
							var inv_d := 1.0 / maxf(sqrt(d2), 0.12)
							sep_sum += diff * (inv_d * inv_d)
							n_sep += 1

		var steer := Vector3.ZERO
		if n_sep > 0:
			steer += (sep_sum / float(n_sep)).limit_length(2.5) * w_sep
		if n_neighbors > 0:
			var avg_vel := ali_sum / float(n_neighbors)
			if avg_vel.length_squared() > 1e-5:
				steer += (avg_vel.normalized() * cruise_spd - vel) * w_ali
			var center_mass := coh_sum / float(n_neighbors)
			var to_coh := center_mass - pos
			if to_coh.length_squared() > 1e-5:
				steer += to_coh.normalized() * w_coh

		# 3. Soft ellipsoidal home-zone containment
		var rel := pos - home_center
		var norm_rel := Vector3(
			rel.x / maxf(home_ext.x, 0.5),
			rel.y / maxf(home_ext.y, 0.5),
			rel.z / maxf(home_ext.z, 0.5)
		)
		var norm_len := norm_rel.length()
		if norm_len > 0.72:
			var pull_strength := pow((norm_len - 0.72) / 0.28, 1.6)
			steer += (-norm_rel.normalized()) * pull_strength * w_home * 2.2
		else:
			# Subtle centripetal cohesion toward home reef/zone
			steer += (-norm_rel) * (w_home * 0.22)

		# 4. Gentle organic wander (low-frequency 3D Lissajous perturbation)
		var w_ph: float = float(a["wander_phase"]) + step_dt * float(a["wander_freq"])
		a["wander_phase"] = w_ph
		var wander_dir := Vector3(
			sin(w_ph * 1.13 + float(a["phase_seed"]) * TAU),
			sin(w_ph * 0.71 + float(a["phase_seed"]) * 11.3) * 0.35,
			cos(w_ph * 0.97 + float(a["phase_seed"]) * 5.7)
		).normalized()
		steer += wander_dir * w_wander

		# 5. Terrain & ceiling avoidance with lookahead
		var lookahead_pos := pos + fwd * clampf(vel.length() * 1.35, 1.0, 3.2)
		var floor_now := _sample_floor(pos.x, pos.z)
		var floor_ahead := _sample_floor(lookahead_pos.x, lookahead_pos.z)
		var floor_clear: float = float(_params["floor_clearance"]) + float(a["scale"]) * 0.35
		var clearance_now := pos.y - (float(floor_now["height"]) + floor_clear)
		var clearance_ahead := lookahead_pos.y - (float(floor_ahead["height"]) + floor_clear)

		if clearance_now < 1.8:
			var push_y := clampf((1.8 - clearance_now) / 1.8, 0.0, 1.5)
			steer += (floor_now["normal"] as Vector3 * 0.45 + Vector3.UP * 0.85).normalized() * push_y * w_terr
		if clearance_ahead < 1.6:
			var push_ahead := clampf((1.6 - clearance_ahead) / 1.6, 0.0, 1.5)
			steer += (floor_ahead["normal"] as Vector3 * 0.65 + Vector3.UP * 0.65).normalized() * push_ahead * w_terr * 0.9

		var ceil_y: float = float(_params["ceiling_y"])
		if pos.y > ceil_y - 1.5:
			steer.y -= clampf((pos.y - (ceil_y - 1.5)) / 1.5, 0.0, 1.5) * w_terr

		# 6. External repulsor (e.g. ROV approaching too close) & attractor
		var panic_boost := 0.0
		if _repulsor_radius > 0.1:
			var from_rep := pos - _repulsor_pos
			var rep_d := from_rep.length()
			if rep_d < _repulsor_radius and rep_d > 0.01:
				var f_rep := 1.0 - (rep_d / _repulsor_radius)
				steer += (from_rep / rep_d) * (f_rep * f_rep) * w_avoid * 2.5
				panic_boost = f_rep
				if f_rep > 0.45:
					a["in_burst"] = true
					a["burst_timer"] = maxf(float(a["burst_timer"]), 0.65)
		if _attractor_weight > 0.01:
			var to_att := _attractor_pos - pos
			if to_att.length_squared() > 0.25:
				steer += to_att.normalized() * _attractor_weight

		# 7. Hydrodynamic thrust + drag integration
		var target_spd := burst_spd if in_burst else cruise_spd
		if _gait_mode == GaitMode.LABRIFORM and not in_burst:
			# Labriform reef fish hover and row slowly between brief darts
			target_spd = lerpf(min_spd, cruise_spd * 0.72, 0.5 + 0.5 * sin(w_ph * 0.8))
		target_spd *= (1.0 + panic_boost * 0.45)

		var thrust_level := 1.0 if in_burst else (0.18 if _gait_mode != GaitMode.LABRIFORM else 0.45)
		thrust_level = clampf(thrust_level + panic_boost * 0.5, 0.0, 1.35)
		var smooth_thrust := lerpf(float(a["thrust"]), thrust_level, 1.0 - exp(-step_dt * 5.2))
		a["thrust"] = smooth_thrust

		# Combine steering with forward propulsive thrust & fluid drag
		var desired_vel := (vel + steer * step_dt + current_vel * 0.15)
		if desired_vel.length_squared() < 1e-5:
			desired_vel = fwd * min_spd
		var desired_dir := desired_vel.normalized()

		# Clamp vertical pitch angle to biologically realistic range
		var horiz_len := Vector2(desired_dir.x, desired_dir.z).length()
		var desired_pitch := atan2(desired_dir.y, maxf(horiz_len, 0.001))
		var clamped_pitch := clampf(desired_pitch, -max_pitch, max_pitch)
		if absf(desired_pitch - clamped_pitch) > 1e-4 and horiz_len > 1e-4:
			var cp := cos(clamped_pitch)
			desired_dir = Vector3((desired_dir.x / horiz_len) * cp, sin(clamped_pitch), (desired_dir.z / horiz_len) * cp).normalized()

		var accel := (desired_dir * target_spd - vel) * drag_coeff + steer * 0.45
		accel = accel.limit_length(max_accel * (1.25 if in_burst else 0.85))
		var prev_spd := vel.length()
		vel += accel * step_dt
		var new_spd := clampf(vel.length(), min_spd * (0.45 if _gait_mode == GaitMode.LABRIFORM else 0.8), burst_spd * 1.35)
		if vel.length_squared() > 1e-6:
			vel = vel.normalized() * new_spd
		else:
			vel = fwd * min_spd

		# Deceleration triggers pectoral braking flare
		var decel := maxf(0.0, (prev_spd - new_spd) / maxf(step_dt, 0.005))
		var brake_target := clampf(decel * 0.55 + (0.35 if (_gait_mode == GaitMode.LABRIFORM and new_spd < cruise_spd * 0.6) else 0.0), 0.0, 1.0)
		a["brake"] = lerpf(float(a["brake"]), brake_target, 1.0 - exp(-step_dt * 6.0))

		pos += vel * step_dt
		pos = _clamp_to_water_column(pos)

		# 8. Smooth heading orientation, signed yaw rate, body C-curvature, and banking roll
		var prev_fwd := fwd
		var vel_dir := vel.normalized()
		var max_turn_step := float(_params["max_turn_rate"]) * step_dt
		var dot_f := clampf(fwd.dot(vel_dir), -1.0, 1.0)
		var ang_diff := acos(dot_f)
		if ang_diff > 1e-4:
			var t_slerp := minf(1.0, max_turn_step / ang_diff)
			fwd = fwd.slerp(vel_dir, t_slerp).normalized()

		var right_axis := fwd.cross(Vector3.UP)
		if right_axis.length_squared() < 1e-5:
			right_axis = Vector3.RIGHT
		else:
			right_axis = right_axis.normalized()

		var signed_turn := clampf(right_axis.dot(fwd - prev_fwd) / maxf(step_dt, 0.005), -3.0, 3.0)
		var k_curv := 1.0 - exp(-step_dt * 6.5)
		var turn_curv := lerpf(float(a["turn_curv"]), clampf(signed_turn * float(_params["curvature_gain"]), -1.0, 1.0), k_curv)
		var bank_roll := lerpf(float(a["bank_roll"]), clampf(-signed_turn * float(_params["bank_gain"]), -0.55, 0.55), k_curv)

		# 9. Velocity & thrust-coupled tail-beat and pectoral fin phase integration
		var tail_hz := float(_params["tail_base_hz"]) + new_spd * float(_params["tail_speed_hz_gain"]) * (0.45 + 0.85 * smooth_thrust)
		var target_amp := lerpf(float(_params["coast_amp_ratio"]), 1.0, smooth_thrust)
		if _gait_mode == GaitMode.LABRIFORM:
			# Labriform fish (Sakuradai) keep spine nearly motionless (<2.5 deg) except during crisp plankton darts!
			target_amp = lerpf(0.05, 0.92, clampf((smooth_thrust - 0.60) / 0.40, 0.0, 1.0))
			tail_hz *= lerpf(0.45, 1.45, smooth_thrust)

		var swim_amp := lerpf(float(a["swim_amp"]), target_amp, 1.0 - exp(-step_dt * 6.0))
		var swim_phase := fposmod(float(a["swim_phase"]) + step_dt * TAU * tail_hz, TAU * 64.0)

		var pec_hz := float(_params["pec_row_hz"])
		if _gait_mode == GaitMode.LABRIFORM:
			pec_hz *= (0.85 + 0.55 * clampf(new_spd / maxf(cruise_spd, 0.2), 0.2, 1.5))
		else:
			# Kinmedai maintains steady PBF 1.5-2.0x CBF; Lanternfish tucks pectorals during burst
			pec_hz *= (0.75 if in_burst else 1.05)
		var pec_phase := fposmod(float(a["pec_phase"]) + step_dt * TAU * pec_hz, TAU * 64.0)

		# Startle/turn flash trigger for counter-illuminating lanternfish
		var flash := float(a["startle_flash"])
		if panic_boost > 0.35 or absf(signed_turn) > 1.45:
			flash = maxf(flash, 1.0)
		else:
			flash = lerpf(flash, 0.0, 1.0 - exp(-step_dt * 3.2))
		a["startle_flash"] = flash

		a["pos"] = pos
		a["vel"] = vel
		a["fwd"] = fwd
		a["turn_curv"] = turn_curv
		a["bank_roll"] = bank_roll
		a["swim_amp"] = swim_amp
		a["swim_phase"] = swim_phase
		a["pec_phase"] = pec_phase

		_apply_agent_transform(a, i)


func get_agent_count() -> int:
	return _agents.size()


func get_agent_pos(index: int = 0) -> Vector3:
	if _agents.is_empty():
		return _params["home_center"]
	return _agents[clampi(index, 0, _agents.size() - 1)]["pos"]


func get_centroid() -> Vector3:
	if _agents.is_empty():
		return _params["home_center"]
	var acc := Vector3.ZERO
	for a in _agents:
		acc += a["pos"] as Vector3
	return acc / float(_agents.size())


func _create_agent_state(initial_pos: Vector3, scale_val: float) -> Dictionary:
	var heading := _rng.randf_range(0.0, TAU)
	var fwd := Vector3(cos(heading), _rng.randf_range(-0.08, 0.08), sin(heading)).normalized()
	var spd := float(_params["cruise_speed"]) * _rng.randf_range(0.75, 1.15)
	return {
		"pos": initial_pos,
		"vel": fwd * spd,
		"fwd": fwd,
		"scale": scale_val,
		"in_burst": _rng.randf() < 0.45,
		"burst_timer": _rng.randf_range(0.3, 1.6),
		"thrust": 0.5,
		"brake": 0.0,
		"turn_curv": 0.0,
		"bank_roll": 0.0,
		"swim_amp": 0.45,
		"swim_phase": _rng.randf_range(0.0, TAU),
		"pec_phase": _rng.randf_range(0.0, TAU),
		"wander_phase": _rng.randf_range(0.0, TAU),
		"wander_freq": _rng.randf_range(0.35, 0.85),
		"phase_seed": _rng.randf(),
		"tilt_sign": 1.0 if _rng.randf() > 0.5 else -1.0,
		"startle_flash": 0.0,
		"node": null,
		"rig": {},
		"photophore_mats": [],
		"mm_index": -1,
	}


func _rebuild_spatial_grid() -> void:
	_grid.clear()
	for i in range(_agents.size()):
		var key := _world_to_cell(_agents[i]["pos"] as Vector3)
		if not _grid.has(key):
			_grid[key] = [i]
		else:
			(_grid[key] as Array).append(i)


func _world_to_cell(p: Vector3) -> Vector3i:
	return Vector3i(
		int(floor(p.x / _cell_size)),
		int(floor(p.y / _cell_size)),
		int(floor(p.z / _cell_size))
	)


func _sample_floor(x: float, z: float) -> Dictionary:
	if not _height_query.is_valid():
		return {"height": 0.0, "normal": Vector3.UP}
	var res: Variant = _height_query.call(x, z)
	if res is Dictionary:
		var d: Dictionary = res
		var h := float(d.get("height", d.get("y", (d["pos"] as Vector3).y if d.has("pos") else 0.0)))
		var n: Vector3 = d.get("normal", d.get("nrm", Vector3.UP))
		return {"height": h, "normal": n.normalized() if n.length_squared() > 1e-6 else Vector3.UP}
	return {"height": float(res), "normal": Vector3.UP}


func _clamp_to_water_column(p: Vector3) -> Vector3:
	var floor_info := _sample_floor(p.x, p.z)
	var min_y: float = maxf(float(_params["min_altitude"]), float(floor_info["height"]) + float(_params["floor_clearance"]) * 0.75)
	var max_y: float = minf(float(_params["max_altitude"]), float(_params["ceiling_y"]))
	p.y = clampf(p.y, min_y, maxf(min_y + 0.5, max_y))
	return p


func _apply_agent_transform(a: Dictionary, agent_idx: int) -> void:
	var pos: Vector3 = a["pos"]
	var fwd: Vector3 = a["fwd"]
	var safe_fwd := fwd if absf(fwd.y) < 0.96 else Vector3(fwd.x + 0.04, fwd.y, fwd.z).normalized()
	var fwd_sign: float = float(_params["forward_sign"])
	var look_dir := safe_fwd if fwd_sign < 0.0 else -safe_fwd
	var basis := Basis.looking_at(look_dir, Vector3.UP)
	# Add species-specific cruise body tilt (e.g. Kinmedai 10-32 deg roll tilt!) + turn banking
	var cruise_tilt := float(_params["cruise_tilt_rad"]) * float(a["tilt_sign"]) * (0.72 + 0.28 * sin(_sim_time * 0.45 + float(a["phase_seed"]) * TAU))
	basis = basis * Basis(Vector3.BACK, float(a["bank_roll"]) + cruise_tilt)
	var scaled_basis := basis.scaled(Vector3.ONE * float(a["scale"]))
	var xf := Transform3D(scaled_basis, pos)

	var mm_idx: int = int(a["mm_index"])
	if mm_idx >= 0 and _multimesh_body != null:
		_multimesh_body.set_instance_transform(mm_idx, xf)
		var custom := Color(float(a["swim_phase"]), float(a["swim_amp"]), float(a["turn_curv"]), float(a["pec_phase"]))
		if _multimesh_body.use_custom_data:
			_multimesh_body.set_instance_custom_data(mm_idx, custom)
		if _multimesh_fin != null:
			_multimesh_fin.set_instance_transform(mm_idx, xf)
			if _multimesh_fin.use_custom_data:
				_multimesh_fin.set_instance_custom_data(mm_idx, custom)
		return

	var node: Node3D = a["node"]
	if node == null:
		return
	node.transform = xf

	# Distance-LOD skeleton pose throttling: <10m every frame, 10-20m every 2nd frame, >20m every 4th frame
	if _has_cam_pos:
		var dist_sq := pos.distance_squared_to(_cam_pos)
		if dist_sq > 400.0 and ((_frame_counter + agent_idx) % 4) != 0:
			return
		elif dist_sq > 100.0 and ((_frame_counter + agent_idx) % 2) != 0:
			return
	_drive_rig_animation(a)


func _drive_rig_animation(a: Dictionary) -> void:
	var rig: Dictionary = a["rig"]
	if rig.is_empty():
		return

	var swim_phase: float = float(a["swim_phase"])
	var swim_amp: float = float(a["swim_amp"])
	var turn_curv: float = float(a["turn_curv"])
	var pec_phase: float = float(a["pec_phase"])
	var brake: float = float(a["brake"])
	var thrust: float = float(a["thrust"])
	var amp_rad: float = float(_params["tail_amp_rad"])
	var wave_k: float = float(_params["body_wave_number"])
	var pec_sweep: float = float(_params["pec_sweep_rad"])
	var pec_feather: float = float(_params["pec_feather_rad"])
	var pec_brake: float = float(_params["pec_brake_rad"])

	# Amplitude envelope along spine depends on propulsion mode
	var skel: Skeleton3D = rig.get("skeleton", null)
	if skel != null:
		var spine_bones: PackedInt32Array = rig.get("spine_bones", PackedInt32Array())
		var spine_yaw_axes: Array = rig.get("spine_yaw_axes", [])
		var n_spine := spine_bones.size()
		for i in range(n_spine):
			var u := float(i) / maxf(float(n_spine - 1), 1.0)
			var env := _spine_envelope(u)
			var yaw := sin(swim_phase - u * wave_k) * amp_rad * swim_amp * env + turn_curv * (0.14 + 0.34 * u)
			var rest_rot: Quaternion = rig["bone_rest_rot"][spine_bones[i]]
			var yaw_axis: Vector3 = spine_yaw_axes[i] if i < spine_yaw_axes.size() else Vector3.UP
			skel.set_bone_pose_rotation(spine_bones[i], rest_rot * Quaternion(yaw_axis, yaw))

		_drive_pectoral_bone(skel, rig, "pec_l_bone", -1.0, pec_phase, pec_sweep, pec_feather, pec_brake, brake, thrust, turn_curv)
		_drive_pectoral_bone(skel, rig, "pec_r_bone", 1.0, pec_phase, pec_sweep, pec_feather, pec_brake, brake, thrust, turn_curv)

		# Secondary fluid ripple on Sakuradai filaments (DorsalFilament, TailUpper, TailLower) if present
		for fkey in ["dorsal_fil", "tail_upper", "tail_lower"]:
			var fbi: int = int(rig.get(fkey, -1))
			if fbi >= 0:
				var f_axis: Vector3 = rig.get(fkey + "_yaw_axis", Vector3.UP)
				var f_wave := sin(swim_phase - 1.6) * 0.24 * (0.35 + swim_amp) + turn_curv * 0.22
				skel.set_bone_pose_rotation(fbi, (rig["bone_rest_rot"][fbi] as Quaternion) * Quaternion(f_axis, f_wave))
	else:
		# Articulated Node3D joint hierarchy
		var spine_nodes: Array = rig.get("spine_nodes", [])
		var n_nodes := spine_nodes.size()
		for i in range(n_nodes):
			var jn: Node3D = spine_nodes[i]
			var u := float(i) / maxf(float(n_nodes - 1), 1.0)
			var env := _spine_envelope(u)
			var yaw := sin(swim_phase - u * wave_k) * amp_rad * swim_amp * env + turn_curv * (0.14 + 0.34 * u)
			var base_eul: Vector3 = rig["node_base_rot"][i]
			jn.rotation = Vector3(base_eul.x, base_eul.y + yaw, base_eul.z)

		_drive_pectoral_node(rig.get("pec_l_node", null), rig.get("pec_l_base", Vector3.ZERO), -1.0, pec_phase, pec_sweep, pec_feather, pec_brake, brake, thrust, turn_curv)
		_drive_pectoral_node(rig.get("pec_r_node", null), rig.get("pec_r_base", Vector3.ZERO), 1.0, pec_phase, pec_sweep, pec_feather, pec_brake, brake, thrust, turn_curv)

	# Ventral photophore counter-illumination (depth-reactive twilight matching + startle/turn flash!)
	if bool(_params["photophore_enabled"]):
		var mats: Array = a["photophore_mats"]
		if not mats.is_empty():
			var base_e: float = float(_params["photophore_base"])
			var pulse_a: float = float(_params["photophore_pulse_amp"])
			var pulse_hz: float = float(_params["photophore_pulse_hz"])
			var ph := _sim_time * TAU * pulse_hz + float(a["phase_seed"]) * TAU
			# Stronger steady counter-illumination higher in twilight zone (y=6..18) to erase silhouette from below
			var twilight_factor := clampf(((a["pos"] as Vector3).y - 2.0) / 18.0, 0.35, 1.15)
			var steady := maxf(0.2, (base_e + sin(ph) * pulse_a) * twilight_factor)
			var energy := lerpf(steady, float(_params["photophore_flash_energy"]), clampf(float(a["startle_flash"]), 0.0, 1.0))
			for m in mats:
				if m is StandardMaterial3D:
					(m as StandardMaterial3D).emission_energy_multiplier = energy
				elif m is ShaderMaterial:
					(m as ShaderMaterial).set_shader_parameter("u_biolum_energy", energy)


func _spine_envelope(u: float) -> float:
	match _gait_mode:
		GaitMode.CARANGIFORM:
			# Stiff anterior 60%, concentrated caudal oscillation
			return 0.04 + 0.96 * pow(u, 2.15)
		GaitMode.LABRIFORM:
			# Rigid reef-fish torso, tail acts mainly as rudder or dart booster
			return 0.03 + 0.85 * pow(u, 2.4)
		_:
			# Subcarangiform: posterior 50-65% undulates smoothly
			return 0.08 + 0.92 * pow(u, 1.55)


func _compute_pectoral_angles(side_sign: float, pec_phase: float, pec_sweep: float, pec_feather: float, pec_brake: float, brake: float, thrust: float, turn_curv: float) -> Vector3:
	# side_sign: -1 = Left, +1 = Right
	var row_gain := 1.0 if _gait_mode == GaitMode.LABRIFORM else lerpf(0.68, 0.22, clampf(thrust, 0.0, 1.0))
	var phase := pec_phase + (0.35 if (_gait_mode == GaitMode.LABRIFORM and absf(turn_curv) > 0.2) else 0.0) * side_sign
	var turn_boost := clampf(1.0 - side_sign * turn_curv * 0.45, 0.35, 1.5)

	var sweep: float
	var feather: float
	if _gait_mode == GaitMode.LABRIFORM:
		# Asymmetric labriform stroke: crisp broad-blade power stroke (42%) + edge-on 55-70 deg feathered recovery (58%)!
		var cyc := fposmod(phase / TAU, 1.0)
		if cyc < 0.42:
			var u := cyc / 0.42
			sweep = lerpf(0.45, -1.0, u) * pec_sweep * turn_boost
			feather = 0.08 * sin(u * PI)
		else:
			var u := (cyc - 0.42) / 0.58
			sweep = lerpf(-1.0, 0.45, u) * pec_sweep * turn_boost
			feather = sin(u * PI) * pec_feather
		# Clamp pectorals close to body during sudden caudal dart bursts
		var dart_clamp := clampf((thrust - 0.65) / 0.35, 0.0, 1.0)
		sweep = lerpf(sweep, -0.45, dart_clamp)
		feather *= (1.0 - dart_clamp)
	else:
		sweep = sin(phase) * pec_sweep * row_gain * turn_boost
		feather = cos(phase) * pec_feather * 0.42 * row_gain

	var flare := brake * pec_brake + maxf(0.0, side_sign * turn_curv) * 0.28
	var tuck := clampf(thrust - 0.55, 0.0, 0.8) * (0.0 if _gait_mode == GaitMode.LABRIFORM else 0.42)
	return Vector3(
		feather,
		side_sign * (sweep + flare - tuck),
		side_sign * (sin(phase * 2.0) * 0.14 * row_gain - flare * 0.22)
	)


func _drive_pectoral_bone(skel: Skeleton3D, rig: Dictionary, key: String, side_sign: float, pec_phase: float, pec_sweep: float, pec_feather: float, pec_brake: float, brake: float, thrust: float, turn_curv: float) -> void:
	var idx: int = int(rig.get(key, -1))
	if idx < 0:
		return
	var ang := _compute_pectoral_angles(side_sign, pec_phase, pec_sweep, pec_feather, pec_brake, brake, thrust, turn_curv)
	var rest_rot: Quaternion = rig["bone_rest_rot"][idx]
	var ax_p: Vector3 = rig.get(key + "_pitch_axis", Vector3.RIGHT)
	var ax_y: Vector3 = rig.get(key + "_yaw_axis", Vector3.UP)
	var ax_r: Vector3 = rig.get(key + "_roll_axis", Vector3.BACK)
	var q := Quaternion(ax_y, ang.y) * Quaternion(ax_p, ang.x) * Quaternion(ax_r, ang.z)
	skel.set_bone_pose_rotation(idx, rest_rot * q)


func _drive_pectoral_node(node: Node3D, base_rot: Vector3, side_sign: float, pec_phase: float, pec_sweep: float, pec_feather: float, pec_brake: float, brake: float, thrust: float, turn_curv: float) -> void:
	if node == null:
		return
	var ang := _compute_pectoral_angles(side_sign, pec_phase, pec_sweep, pec_feather, pec_brake, brake, thrust, turn_curv)
	node.rotation = base_rot + ang


func _bind_rig_joints(root: Node3D, rig_meta: Dictionary) -> Dictionary:
	var rig: Dictionary = {}
	var skel: Skeleton3D = rig_meta.get("skeleton", null)
	if skel == null:
		skel = _find_skeleton(root)

	if skel != null:
		rig["skeleton"] = skel
		var rest_rots: Array[Quaternion] = []
		var rest_global: Array[Transform3D] = []
		var b_count := skel.get_bone_count()
		rest_rots.resize(b_count)
		rest_global.resize(b_count)
		for b in range(b_count):
			rest_rots[b] = skel.get_bone_rest(b).basis.get_rotation_quaternion()
			rest_global[b] = skel.get_bone_global_rest(b)
		rig["bone_rest_rot"] = rest_rots

		var spine_bones := PackedInt32Array()
		var spine_yaw_axes: Array[Vector3] = []
		if rig_meta.has("spine_bones"):
			for bname in rig_meta["spine_bones"]:
				var bi := skel.find_bone(str(bname))
				if bi >= 0:
					spine_bones.append(bi)
					spine_yaw_axes.append((rest_global[bi].basis.inverse() * Vector3.UP).normalized())
		else:
			for i in range(16):
				var bi := skel.find_bone("Spine_%d" % i)
				if bi < 0:
					bi = skel.find_bone("spine_%d" % i)
				if bi >= 0:
					spine_bones.append(bi)
					spine_yaw_axes.append((rest_global[bi].basis.inverse() * Vector3.UP).normalized())
			var caud := skel.find_bone("Caudal")
			if caud >= 0 and not spine_bones.has(caud):
				spine_bones.append(caud)
				spine_yaw_axes.append((rest_global[caud].basis.inverse() * Vector3.UP).normalized())
		rig["spine_bones"] = spine_bones
		rig["spine_yaw_axes"] = spine_yaw_axes

		var pec_l_idx := _find_first_bone(skel, ["PecL", "Pectoral_L", "Fin_Pec_L", "pec_l"])
		var pec_r_idx := _find_first_bone(skel, ["PecR", "Pectoral_R", "Fin_Pec_R", "pec_r"])
		rig["pec_l_bone"] = pec_l_idx
		rig["pec_r_bone"] = pec_r_idx
		for p_pair in [["pec_l_bone", pec_l_idx], ["pec_r_bone", pec_r_idx]]:
			var pk: String = p_pair[0]
			var pbi: int = int(p_pair[1])
			if pbi >= 0:
				var inv_b := rest_global[pbi].basis.inverse()
				rig[pk + "_pitch_axis"] = (inv_b * Vector3.RIGHT).normalized()
				rig[pk + "_yaw_axis"] = (inv_b * Vector3.UP).normalized()
				rig[pk + "_roll_axis"] = (inv_b * Vector3.BACK).normalized()

		for f_pair in [["dorsal_fil", "DorsalFilament"], ["tail_upper", "TailUpper"], ["tail_lower", "TailLower"]]:
			var fbi := skel.find_bone(f_pair[1])
			rig[f_pair[0]] = fbi
			if fbi >= 0:
				rig[f_pair[0] + "_yaw_axis"] = (rest_global[fbi].basis.inverse() * Vector3.UP).normalized()
		return rig

	# Fallback: Node3D joint hierarchy
	var spine_nodes: Array = []
	var node_base_rot: Array[Vector3] = []
	if rig_meta.has("spine_nodes"):
		for n in rig_meta["spine_nodes"]:
			if n is Node3D:
				spine_nodes.append(n)
				node_base_rot.append((n as Node3D).rotation)
	else:
		for i in range(16):
			var jn := root.find_child("Spine_%d" % i, true, false)
			if jn is Node3D:
				spine_nodes.append(jn)
				node_base_rot.append((jn as Node3D).rotation)
		var cn := root.find_child("Caudal", true, false)
		if cn is Node3D and not spine_nodes.has(cn):
			spine_nodes.append(cn)
			node_base_rot.append((cn as Node3D).rotation)

	rig["spine_nodes"] = spine_nodes
	rig["node_base_rot"] = node_base_rot
	var pl := _find_first_node3d(root, ["PecL", "Pectoral_L", "Fin_Pec_L"])
	var pr := _find_first_node3d(root, ["PecR", "Pectoral_R", "Fin_Pec_R"])
	rig["pec_l_node"] = pl
	rig["pec_l_base"] = pl.rotation if pl != null else Vector3.ZERO
	rig["pec_r_node"] = pr
	rig["pec_r_base"] = pr.rotation if pr != null else Vector3.ZERO
	return rig


func _extract_photophore_materials(root: Node3D, rig_meta: Dictionary) -> Array:
	var mats: Array = []
	if rig_meta.has("photophore_materials"):
		for m in rig_meta["photophore_materials"]:
			if m is Material:
				mats.append(m)
		return mats
	if rig_meta.has("materials") and rig_meta["materials"] is Dictionary:
		var mdict: Dictionary = rig_meta["materials"]
		if mdict.has("biolum") and mdict["biolum"] is Material:
			mats.append(mdict["biolum"])
			return mats
	# Auto-discover meshes named with Photophore / Biolum
	var stack: Array[Node] = [root]
	while not stack.is_empty():
		var cur: Node = stack.pop_back()
		if cur is MeshInstance3D:
			var lname := cur.name.to_lower()
			if lname.contains("photo") or lname.contains("biolum") or lname.contains("glow"):
				var mi := cur as MeshInstance3D
				if mi.material_override != null:
					mats.append(mi.material_override)
				elif mi.mesh != null and mi.mesh.get_surface_count() > 0:
					var sm := mi.get_active_material(0)
					if sm != null:
						mats.append(sm)
		for ch in cur.get_children():
			stack.append(ch)
	return mats


static func _find_skeleton(node: Node) -> Skeleton3D:
	if node is Skeleton3D:
		return node as Skeleton3D
	for ch in node.get_children():
		var found := _find_skeleton(ch)
		if found != null:
			return found
	return null


static func _find_first_bone(skel: Skeleton3D, names: Array[String]) -> int:
	for n in names:
		var idx := skel.find_bone(n)
		if idx >= 0:
			return idx
	return -1


static func _find_first_node3d(root: Node, names: Array[String]) -> Node3D:
	for n in names:
		var ch := root.find_child(n, true, false)
		if ch is Node3D:
			return ch as Node3D
	return null
