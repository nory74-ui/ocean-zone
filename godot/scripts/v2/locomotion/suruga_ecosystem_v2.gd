class_name SurugaEcosystemV2
extends Node3D

## Master Suruga Bay (駿河湾) Deep-Sea V2 Ecosystem Orchestrator (Godot 4.8 Forward+)
## Mounts into SurugaV2/CreaturesRoot/Ecosystem and drives all 11 real-world marine species
## via biologically faithful locomotion controllers:
## - AmiiformRibbonV2: Oarfish (vertical/oblique amiiform dorsal wave) & Frilled Shark (1.3-wave anguilliform S-curve)
## - BoidsSchoolV2: Kinmedai (tilt + dual pec/caudal burst-and-coast), Lanternfish (counter-illuminating tight school), Sakuradai (labriform feathered rowing)
## - CrabIKGaitV2: Japanese Spider Crab (forward/oblique 8-leg metachronal IK + zero foot slide + rock terrain conform)
## - SoftbodyCephalopodV2: Flapjack Octopus / Mendako (31-bone pancake rest / medusoid takeoff / ear-fin scull / parachute glide)
## - ArthropodSwimmerV2: Sakura Shrimp (nose-up 5-pair pleopod vortex + caridoid tail-flip) & Giant Isopod (7-tergite crawl + 180° inverted swim burst)
## - GelatinousDrifterV2: Comb Jelly (zero-pump 8-row ciliary glide + 490nm defense wave) & Anglerfish (motionless hover + irregular esca twitch)

const CREATURE_MODELS_SCRIPT_PATH := "res://scripts/v2/models/creature_models_v2.gd"

var _controller: Node = null
var _models_script: Script = null
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()
var _is_setup: bool = false

# Sub-controllers
var _oarfish_ctrl: AmiiformRibbonV2
var _shark_ctrl: AmiiformRibbonV2
var _kinmedai_school: BoidsSchoolV2
var _lanternfish_school: BoidsSchoolV2
var _sakuradai_school: BoidsSchoolV2
var _crab_ctrl: CrabIKGaitV2
var _mendako_ctrl: SoftbodyCephalopodV2
var _arthropod_ctrl: ArthropodSwimmerV2
var _drifter_ctrl: GelatinousDrifterV2

# Focus targets manifest for RovCameraRig & DeepSeaHudV2
var _focus_targets: Array[Dictionary] = []
var _spawn_counts: Dictionary = {}


func setup(controller: Node = null) -> void:
	if _is_setup:
		return
	_is_setup = true
	_controller = controller
	_rng.seed = 20261213

	_load_models_factory()
	_create_subcontrollers()
	_spawn_all_species()
	_build_focus_targets()


func _ready() -> void:
	# If scene is run standalone without SurugaV2Controller calling setup(), self-initialize safely
	if not _is_setup and get_parent() != null and get_parent().name != "CreaturesRoot":
		setup(null)


func _process(delta: float) -> void:
	if not _is_setup:
		return
	var dt := clampf(delta, 0.001, 0.06)

	# Feed live ROV camera position for proximity reactions & distance-LOD skeleton throttling
	var cam := get_viewport().get_camera_3d()
	if cam != null:
		var cam_pos := cam.global_position
		if _kinmedai_school != null:
			_kinmedai_school.set_repulsor(cam_pos, 1.8)
			_kinmedai_school.set_camera_position(cam_pos)
		if _lanternfish_school != null:
			_lanternfish_school.set_repulsor(cam_pos, 1.6)
			_lanternfish_school.set_camera_position(cam_pos)
		if _sakuradai_school != null:
			_sakuradai_school.set_repulsor(cam_pos, 1.3)
			_sakuradai_school.set_camera_position(cam_pos)
		if _arthropod_ctrl != null:
			_arthropod_ctrl.set_camera_position(cam_pos)
		if _drifter_ctrl != null:
			_drifter_ctrl.set_rov_position(cam_pos)

	if _oarfish_ctrl != null:
		_oarfish_ctrl.update_all(dt)
	if _shark_ctrl != null:
		_shark_ctrl.update_all(dt)
	if _kinmedai_school != null:
		_kinmedai_school.update_school(dt)
	if _lanternfish_school != null:
		_lanternfish_school.update_school(dt)
	if _sakuradai_school != null:
		_sakuradai_school.update_school(dt)
	if _crab_ctrl != null:
		_crab_ctrl.update_crabs(dt)
	if _mendako_ctrl != null:
		_mendako_ctrl.update_cephalopods(dt)
	if _arthropod_ctrl != null:
		_arthropod_ctrl.update_arthropods(dt)
	if _drifter_ctrl != null:
		_drifter_ctrl.update_drifters(dt)


func get_focus_targets() -> Array[Dictionary]:
	return _focus_targets


func get_spawn_counts() -> Dictionary:
	return _spawn_counts


func _load_models_factory() -> void:
	if not ResourceLoader.exists(CREATURE_MODELS_SCRIPT_PATH):
		push_warning("SurugaEcosystemV2: CreatureModelsV2 not found at %s; using fallback placeholder rigs." % CREATURE_MODELS_SCRIPT_PATH)
		return
	var res := load(CREATURE_MODELS_SCRIPT_PATH)
	if res is Script:
		_models_script = res as Script
		if _models_script.has_method("preload_all"):
			_models_script.call("preload_all")


func _create_creature_instance(species_id: String, variant_seed: int = 0) -> Dictionary:
	if _models_script != null and _models_script.has_method("create"):
		var inst: Variant = _models_script.call("create", species_id, variant_seed)
		if inst is Dictionary and inst.has("root") and inst["root"] is Node3D:
			var d := inst as Dictionary
			# Disable shadow casting on tiny (<0.25m) schooling/translucent species to slash Forward+ shadow draw calls
			if species_id == "lanternfish" or species_id == "sakura_shrimp" or species_id == "comb_jelly":
				_disable_shadows_recursive(d["root"] as Node)
			return d

	# Safe fallback placeholder node if models are not yet built
	var root := Node3D.new()
	root.name = "%s_placeholder_%d" % [species_id, variant_seed]
	return {
		"root": root,
		"species_id": species_id,
		"skeleton": null,
		"bones": {},
		"rest_poses": {},
		"joints": {},
		"materials": {},
		"meta": {},
	}


func _disable_shadows_recursive(node: Node) -> void:
	if node is GeometryInstance3D:
		(node as GeometryInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for ch in node.get_children():
		_disable_shadows_recursive(ch)


func _query_surface(x: float, z: float) -> Dictionary:
	var h := SurugaHeightQuery.get_height(x, z)
	var n := SurugaHeightQuery.get_normal(x, z)
	return {"height": h, "normal": n}


func _query_surface_with_rocks(x: float, z: float) -> Dictionary:
	var world := get_world_3d()
	if world != null and world.direct_space_state != null:
		var res := SurugaHeightQuery.sample_surface_with_rocks(world.direct_space_state, x, z, 18.0, -22.0)
		if bool(res.get("hit", false)):
			return res
	var h := SurugaHeightQuery.get_height(x, z)
	var n := SurugaHeightQuery.get_normal(x, z)
	return {"hit": true, "position": Vector3(x, h, z), "normal": n}


func _create_subcontrollers() -> void:
	var hq := Callable(self, "_query_surface")
	var rq := Callable(self, "_query_surface_with_rocks")

	_oarfish_ctrl = AmiiformRibbonV2.new()
	_oarfish_ctrl.name = "OarfishController"
	add_child(_oarfish_ctrl)
	_oarfish_ctrl.setup({
		"oar_home_center": Vector3(-1.8, 14.2, -0.8),
		"oar_home_extents": Vector3(4.8, 3.2, 4.2),
		"oar_hover_pitch_deg": 80.0,
		"oar_oblique_pitch_deg": 66.0,
		"oar_dorsal_hz": 2.5,
		"oar_dorsal_amp_rad": 0.62,
		"oar_dorsal_waves": 3.25,
		"oar_body_sway_rad": 0.022,
		"oar_vertical_speed": 0.16,
		"oar_glide_speed": 0.18,
	}, hq, 1001)

	_shark_ctrl = AmiiformRibbonV2.new()
	_shark_ctrl.name = "FrilledSharkController"
	add_child(_shark_ctrl)
	_shark_ctrl.setup({
		"shark_home_center": Vector3(1.2, -0.8, -0.5),
		"shark_home_extents": Vector3(9.0, 3.5, 8.5),
		"shark_min_alt": 1.8,
		"shark_max_alt": 4.2,
		"shark_cruise_speed": 0.46,
		"shark_wave_hz": 0.68,
		"shark_wave_cycles": 1.33,
		"shark_head_amp_rad": 0.042,
		"shark_tail_amp_rad": 0.38,
		"shark_nose_trim_rad": 0.09,
		"shark_gill_hz": 0.30,
	}, hq, 1002)

	_kinmedai_school = BoidsSchoolV2.new()
	_kinmedai_school.name = "KinmedaiSchool"
	add_child(_kinmedai_school)
	_kinmedai_school.setup({
		"species_id": "kinmedai",
		"gait": "carangiform",
		"home_center": Vector3(-2.4, 3.8, 0.2),
		"home_extents": Vector3(7.2, 2.4, 6.8),
		"min_altitude": 1.0,
		"ceiling_y": 9.5,
		"floor_clearance": 1.3,
		"neighbor_radius": 2.9,
		"separation_radius": 0.72,
		"w_separation": 2.4,
		"w_alignment": 1.55,
		"w_cohesion": 0.95,
		"w_home": 1.15,
		"min_speed": 0.30,
		"cruise_speed": 0.54,
		"burst_speed": 0.92,
		"burst_dur_min": 0.38,
		"burst_dur_max": 0.68,
		"coast_dur_min": 0.70,
		"coast_dur_max": 1.35,
		"tail_base_hz": 1.45,
		"tail_speed_hz_gain": 1.15,
		"tail_amp_rad": 0.30,
		"coast_amp_ratio": 0.10,
		"pec_row_hz": 3.1, # empirical PBF ~1.5-2.0x CBF!
		"pec_sweep_rad": 0.42,
		"cruise_tilt_rad": 0.28, # empirical 10-32 deg characteristic body tilt
	}, hq, 1003)

	_lanternfish_school = BoidsSchoolV2.new()
	_lanternfish_school.name = "LanternfishSchool"
	add_child(_lanternfish_school)
	_lanternfish_school.setup({
		"species_id": "lanternfish",
		"gait": "subcarangiform",
		"home_center": Vector3(2.8, 10.6, -1.2),
		"home_extents": Vector3(6.8, 3.4, 6.5),
		"min_altitude": 4.5,
		"ceiling_y": 17.5,
		"floor_clearance": 2.0,
		"neighbor_radius": 1.65,
		"separation_radius": 0.32,
		"w_separation": 2.6,
		"w_alignment": 2.05,
		"w_cohesion": 1.25,
		"w_home": 1.05,
		"min_speed": 0.14,
		"cruise_speed": 0.24,
		"burst_speed": 0.48,
		"burst_dur_min": 0.22,
		"burst_dur_max": 0.40,
		"coast_dur_min": 0.58,
		"coast_dur_max": 1.15,
		"tail_base_hz": 4.4,
		"tail_speed_hz_gain": 4.8,
		"tail_amp_rad": 0.34,
		"coast_amp_ratio": 0.08,
		"pec_row_hz": 2.2,
		"diel_drift_amp": 1.8,
		"diel_drift_hz": 0.015,
		"photophore_enabled": true,
		"photophore_base": 2.4,
		"photophore_pulse_amp": 0.45,
		"photophore_pulse_hz": 0.28,
		"photophore_flash_energy": 3.9,
	}, hq, 1004)

	_sakuradai_school = BoidsSchoolV2.new()
	_sakuradai_school.name = "SakuradaiHarem"
	add_child(_sakuradai_school)
	_sakuradai_school.setup({
		"species_id": "sakuradai",
		"gait": "labriform",
		"home_center": Vector3(-8.8, 4.4, 0.4),
		"home_extents": Vector3(4.2, 1.8, 4.2),
		"min_altitude": 1.5,
		"ceiling_y": 8.5,
		"floor_clearance": 0.75,
		"neighbor_radius": 1.9,
		"separation_radius": 0.46,
		"w_separation": 2.2,
		"w_alignment": 0.65, # looser reef-tethered harem
		"w_cohesion": 0.85,
		"w_home": 1.65,
		"min_speed": 0.05,
		"cruise_speed": 0.18,
		"burst_speed": 0.78, # crisp plankton pick dart
		"burst_dur_min": 0.26,
		"burst_dur_max": 0.48,
		"coast_dur_min": 2.4,
		"coast_dur_max": 5.5,
		"tail_base_hz": 6.5,
		"tail_speed_hz_gain": 4.2,
		"tail_amp_rad": 0.36,
		"coast_amp_ratio": 0.04, # motionless spine during labriform hover!
		"pec_row_hz": 3.4, # 2.5-4.2 Hz feathered pectoral rowing
		"pec_sweep_rad": 0.65,
		"pec_feather_rad": 1.05, # ~60 deg edge-on recovery feathering
	}, hq, 1005)

	_crab_ctrl = CrabIKGaitV2.new()
	_crab_ctrl.name = "SpiderCrabController"
	add_child(_crab_ctrl)
	_crab_ctrl.setup({
		"walk_speed_min": 0.09,
		"walk_speed_max": 0.17,
		"walk_dur_min": 10.0,
		"walk_dur_max": 20.0,
		"pause_dur_min": 6.0,
		"pause_dur_max": 13.0,
		"step_duration": 0.82,
		"step_lift_height": 0.15,
		"step_trigger_dist": 0.26,
		"max_concurrent_steps": 2,
		"body_clearance": 0.35,
		"oblique_angle_rad": 0.42, # authentic forward/oblique majoid spider crab walk
	}, hq, rq, 1006)

	_mendako_ctrl = SoftbodyCephalopodV2.new()
	_mendako_ctrl.name = "MendakoController"
	add_child(_mendako_ctrl)
	_mendako_ctrl.setup({
		"home_center": Vector3(13.2, -8.5, -1.2),
		"home_radius": 3.8,
		"max_altitude_above_floor": 2.8,
		"min_swim_altitude": 0.85,
		"rest_height_offset": 0.05,
		"fin_swim_speed": 0.14,
		"pulse_up_impulse": 0.28,
		"pulse_hz": 0.36,
		"ear_flap_hz_swim": 1.25,
		"glide_sink_speed": 0.055,
	}, hq, 1007)

	_arthropod_ctrl = ArthropodSwimmerV2.new()
	_arthropod_ctrl.name = "ArthropodController"
	add_child(_arthropod_ctrl)
	_arthropod_ctrl.setup({
		"shrimp_vortex_center": Vector3(-3.6, 13.8, 1.6),
		"shrimp_vortex_radius": 3.2,
		"shrimp_vortex_height": 2.2,
		"shrimp_vortex_omega": 0.22,
		"shrimp_cruise_speed": 0.18,
		"shrimp_hover_pitch_rad": 0.32,
		"shrimp_pleopod_hz": 8.4,
		"shrimp_escape_prob_per_sec": 0.075,
		"shrimp_escape_impulse": 2.15,
		"shrimp_snap_dur": 0.085,
		"shrimp_recover_dur": 0.36,
		"isopod_home_center": Vector3(14.6, -8.8, -1.8),
		"isopod_home_radius": 3.6,
		"isopod_crawl_speed": 0.11,
		"isopod_swim_speed": 0.35,
		"isopod_leg_hz": 1.75,
		"isopod_pleopod_swim_hz": 5.4,
	}, hq, 1008)

	_drifter_ctrl = GelatinousDrifterV2.new()
	_drifter_ctrl.name = "GelatinousDrifterController"
	add_child(_drifter_ctrl)
	_drifter_ctrl.setup({
		"jelly_home_center": Vector3(1.5, 11.2, 0.8),
		"jelly_home_extents": Vector3(9.5, 6.0, 7.5),
		"jelly_drift_speed": 0.030,
		"angler_home_center": Vector3(15.6, -5.8, -1.4),
		"angler_home_radius": 3.8,
		"angler_min_alt": 1.8,
		"angler_max_alt": 4.2,
	}, hq, 1009)


func _spawn_all_species() -> void:
	_spawn_counts.clear()

	# 1. Oarfish (リュウグウノツカイ) — 2 vertical/oblique twilight icons
	var oar_positions: Array[Vector3] = [
		Vector3(-1.4, 14.2, 0.4),
		Vector3(2.8, 15.8, -3.6),
	]
	for i in range(oar_positions.size()):
		var inst := _create_creature_instance("oarfish", i)
		_oarfish_ctrl.register_oarfish(inst, oar_positions[i], 1.0 if i == 0 else 0.86)
	_spawn_counts["oarfish"] = oar_positions.size()

	# 2. Frilled Shark (ラブカ) — 2 stealthy benthic canyon prowlers
	var shark_positions: Array[Vector3] = [
		Vector3(-0.6, 1.4, -0.8),
		Vector3(5.8, -2.2, 3.2),
	]
	for i in range(shark_positions.size()):
		var inst := _create_creature_instance("frilled_shark", i)
		_shark_ctrl.register_frilled_shark(inst, shark_positions[i], 1.0 if i == 0 else 0.90)
	_spawn_counts["frilled_shark"] = shark_positions.size()

	# 3. Splendid Alfonsino (キンメダイ) — 14-fish burst-and-coast school above canyon terrace
	var n_kinmedai := 14
	for i in range(n_kinmedai):
		var inst := _create_creature_instance("kinmedai", i)
		var pos := Vector3(-2.4, 3.8, 0.2) + Vector3(
			_rng.randf_range(-4.5, 4.5),
			_rng.randf_range(-1.5, 1.8),
			_rng.randf_range(-4.2, 4.2)
		)
		var sc := _rng.randf_range(0.88, 1.14)
		_kinmedai_school.register_node_agent(inst["root"], pos, sc, inst)
	_spawn_counts["kinmedai"] = n_kinmedai

	# 4. Lanternfish (ハダカイワシ) — 24-fish tight counter-illuminating twilight cloud
	var n_lantern := 24
	for i in range(n_lantern):
		var inst := _create_creature_instance("lanternfish", i)
		var pos := Vector3(2.8, 10.6, -1.2) + Vector3(
			_rng.randf_range(-3.6, 3.6),
			_rng.randf_range(-1.8, 1.8),
			_rng.randf_range(-3.6, 3.6)
		)
		var sc := _rng.randf_range(0.86, 1.16)
		_lanternfish_school.register_node_agent(inst["root"], pos, sc, inst)
	_spawn_counts["lanternfish"] = n_lantern

	# 5. Cherry Anthias (サクラダイ) — 10-fish sexual-dimorphic harem (males + females) on upper shelf boulders
	var n_sakuradai := 10
	for i in range(n_sakuradai):
		var inst := _create_creature_instance("sakuradai", i)
		var pos := Vector3(-8.8, 4.4, 0.4) + Vector3(
			_rng.randf_range(-2.6, 2.6),
			_rng.randf_range(-0.9, 1.1),
			_rng.randf_range(-2.6, 2.6)
		)
		var sc := _rng.randf_range(0.90, 1.12)
		_sakuradai_school.register_node_agent(inst["root"], pos, sc, inst)
	_spawn_counts["sakuradai"] = n_sakuradai

	# 6. Japanese Spider Crab (タカアシガニ) — 5 stilt-legged crabs seated on gentle canyon terraces (slope < 22 deg)
	var crab_bases: Array[Vector2] = [
		Vector2(-1.4, 0.8),  # Hero crab directly framed in canyon vista
		Vector2(-5.2, -2.4),
		Vector2(-7.4, 2.2),  # Upper shelf flat ledge (avoids steep boulder at +2.4)
		Vector2(-4.0, 4.2),
		Vector2(-8.6, -3.4), # Flat western mudstone terrace (avoids 44 deg cliff at +3.6)
	]
	for i in range(crab_bases.size()):
		var c0 := crab_bases[i]
		var wps := _build_terrace_waypoints(c0, 1.4, 2.6)
		var inst := _create_creature_instance("spider_crab", i)
		var sc := 1.05 if i == 0 else _rng.randf_range(0.84, 1.04)
		_crab_ctrl.register_crab(inst, wps, sc)
	_spawn_counts["spider_crab"] = crab_bases.size()

	# 7. Flapjack Octopus / Mendako (メンダコ) — 5 specimens showing all 4 biomechanical states in seep basin!
	var mendako_spawns: Array[Array] = [
		[Vector2(12.6, -0.8), SoftbodyCephalopodV2.State.PARACHUTE_GLIDE], # Hero gliding right in seep camera view!
		[Vector2(14.4, -2.2), SoftbodyCephalopodV2.State.BENTHIC_REST],    # Pancaked on cold-seep mud
		[Vector2(11.4, 1.2), SoftbodyCephalopodV2.State.FIN_SWIM],         # Ear-fin sculling
		[Vector2(15.2, 0.6), SoftbodyCephalopodV2.State.UMBRELLA_PULSE],   # Medusoid takeoff
		[Vector2(13.0, -3.6), SoftbodyCephalopodV2.State.FIN_SWIM],
	]
	for i in range(mendako_spawns.size()):
		var inst := _create_creature_instance("mendako", i)
		var sc := 1.08 if i == 0 else _rng.randf_range(0.86, 1.06)
		_mendako_ctrl.register_mendako(inst, mendako_spawns[i][0] as Vector2, sc, int(mendako_spawns[i][1]))
	_spawn_counts["mendako"] = mendako_spawns.size()

	# 8. Giant Isopod (オオグソクムシ) — 5 armored scavengers in open cold-seep clam beds (hero clear of vents!)
	var isopod_spawns: Array[Array] = [
		[Vector2(11.4, 0.4), ArthropodSwimmerV2.IsopodState.CRAWL],        # Hero on clear mud/clam flat away from vents
		[Vector2(15.6, -2.6), ArthropodSwimmerV2.IsopodState.SWIM_BURST],  # Demonstrates inverted 180° swim!
		[Vector2(12.8, -2.8), ArthropodSwimmerV2.IsopodState.CRAWL],
		[Vector2(16.4, -0.4), ArthropodSwimmerV2.IsopodState.REST],
		[Vector2(14.5, 1.2), ArthropodSwimmerV2.IsopodState.CRAWL],
	]
	for i in range(isopod_spawns.size()):
		var inst := _create_creature_instance("giant_isopod", i)
		var sc := 1.05 if i == 0 else _rng.randf_range(0.88, 1.08)
		_arthropod_ctrl.register_giant_isopod(inst, isopod_spawns[i][0] as Vector2, sc, int(isopod_spawns[i][1]))
	_spawn_counts["giant_isopod"] = isopod_spawns.size()

	# 9. Sakura Shrimp (サクラエビ) — 26 shimmering twilight vortex shrimp with caridoid tail-flips
	var n_shrimp := 26
	for i in range(n_shrimp):
		var inst := _create_creature_instance("sakura_shrimp", i)
		var sc := _rng.randf_range(0.85, 1.18)
		_arthropod_ctrl.register_sakura_shrimp(inst, sc)
	_spawn_counts["sakura_shrimp"] = n_shrimp

	# 10. Bioluminescent Comb Jelly (発光クシクラゲ) — 7 ciliary drifters across twilight & upper seep
	var jelly_positions: Array[Vector3] = [
		Vector3(-4.2, 14.8, 3.8), # Hero twilight comb jelly
		Vector3(0.8, 12.2, 4.4),
		Vector3(4.5, 15.6, -2.2),
		Vector3(-6.0, 10.8, -1.8),
		Vector3(9.4, -2.8, 2.2),  # Deep bathypelagic drifter near seep rim
		Vector3(12.2, -3.4, -4.0),
		Vector3(2.2, 7.6, 3.6),
	]
	for i in range(jelly_positions.size()):
		var inst := _create_creature_instance("comb_jelly", i)
		var sc := 1.12 if i == 0 else _rng.randf_range(0.82, 1.18)
		_drifter_ctrl.register_comb_jelly(inst, jelly_positions[i], sc)
	_spawn_counts["comb_jelly"] = jelly_positions.size()

	# 11. Pacific Footballfish / Anglerfish (チョウチンアンコウ) — 2 motionless abyssal ambush predators
	var angler_positions: Array[Vector3] = [
		Vector3(14.8, -5.6, -0.4), # Hero anglerfish hovering above seep basin
		Vector3(17.8, -5.0, -3.8),
	]
	for i in range(angler_positions.size()):
		var inst := _create_creature_instance("anglerfish", i)
		_drifter_ctrl.register_anglerfish(inst, angler_positions[i], 1.05 if i == 0 else 0.90)
	_spawn_counts["anglerfish"] = angler_positions.size()


func _build_terrace_waypoints(origin_xz: Vector2, r_min: float, r_max: float) -> Array[Vector3]:
	var wps: Array[Vector3] = []
	var h0 := SurugaHeightQuery.get_height(origin_xz.x, origin_xz.y)
	wps.append(Vector3(origin_xz.x, h0, origin_xz.y))

	for k in range(3):
		var chosen := wps[0]
		for _attempt in range(28):
			var ang := float(k) * (TAU / 3.0) + _rng.randf_range(-0.65, 0.65)
			var dist := _rng.randf_range(r_min, r_max)
			var wx := origin_xz.x + cos(ang) * dist
			var wz := origin_xz.y + sin(ang) * dist
			var slope := SurugaHeightQuery.get_slope_angle(wx, wz)
			if slope > 0.42: # keep spider crabs strictly on gentle mudstone terraces (<24 deg)
				continue
			var wy := SurugaHeightQuery.get_height(wx, wz)
			if absf(wy - h0) > 0.85:
				continue
			chosen = Vector3(wx, wy, wz)
			break
		wps.append(chosen)
	return wps


func _build_focus_targets() -> void:
	# Exact documentary metadata aligned to architecture_spec.md §6A & biomechanics_spec.md
	_focus_targets = [
		{
			"id": "oarfish",
			"name": "リュウグウノツカイ",
			"sci_name": "Regalecus russelii",
			"zone": "twilight",
			"depth": "200–1,000 m",
			"depth_text": "200–1,000 m",
			"behavior_note": "頭を上にしたほぼ垂直姿勢を保ち、細長い体をほとんど曲げずに背びれへ連続波を送る『アミア型推進』で静かにホバリングする。",
			"get_pos": func() -> Vector3: return _oarfish_ctrl.get_creature_pos(0),
			"focus_dist": 5.8,
			"focus_offset": Vector3(0.0, 0.72, 0.0),
		},
		{
			"id": "frilled_shark",
			"name": "ラブカ",
			"sci_name": "Chlamydoselachus anguineus",
			"zone": "canyon",
			"depth": "500–1,200 m",
			"depth_text": "500–1,200 m",
			"behavior_note": "6対のひだ状の鰓孔と細長い体幹を持ち、全身に1波長以上のS字波をゆったり流す『ウナギ型遊泳』で大陸棚斜面を巡航する。",
			"get_pos": func() -> Vector3: return _shark_ctrl.get_creature_pos(0),
			"focus_dist": 3.4,
			"focus_offset": Vector3(0.0, 0.2, 0.0),
		},
		{
			"id": "spider_crab",
			"name": "タカアシガニ",
			"sci_name": "Macrocheira kaempferi",
			"zone": "canyon",
			"depth": "150–600 m",
			"depth_text": "150–600 m",
			"behavior_note": "一般的なカニと異なり、長い歩脚を後脚から前脚へ波状に送る『メタクロナル歩容』で前方や斜め方向へゆっくり進み、常に5〜6本を接地させて起伏のある海底を安定歩行する。",
			"get_pos": func() -> Vector3: return _crab_ctrl.get_crab_pos(0),
			"focus_dist": 3.2,
			"focus_offset": Vector3(0.0, 0.35, 0.0),
		},
		{
			"id": "mendako",
			"name": "メンダコ",
			"sci_name": "Opisthoteuthis depressa",
			"zone": "seep",
			"depth": "130–1,100 m",
			"depth_text": "130–1,100 m",
			"behavior_note": "海底では傘を広げて平たく休息し、離底時は8本腕の膜をクラゲのようにゆっくり拍動。水中では耳状のヒレで優雅に漕ぎ、膜を傘状に広げてパラシュートのように緩やかに降下する。",
			"get_pos": func() -> Vector3: return _mendako_ctrl.get_mendako_pos(0),
			"focus_dist": 1.65,
			"focus_offset": Vector3(0.0, 0.14, 0.0),
		},
		{
			"id": "giant_isopod",
			"name": "オオグソクムシ",
			"sci_name": "Bathynomus doederleini",
			"zone": "seep",
			"depth": "150–800 m",
			"depth_text": "150–800 m",
			"behavior_note": "7節の硬い背板を地形に沿って屈曲させながら14本の歩脚で波状に這い、泳ぐときは腹を上にして仰向けになり、腹肢（遊泳脚）を波打たせて力強く遊泳する。",
			"get_pos": func() -> Vector3: return _arthropod_ctrl.get_isopod_pos(0),
			"focus_dist": 1.75,
			"focus_offset": Vector3(0.0, 0.16, 0.0),
		},
		{
			"id": "anglerfish",
			"name": "チョウチンアンコウ",
			"sci_name": "Himantolophus sagamius",
			"zone": "seep",
			"depth": "300–1,200 m",
			"depth_text": "300–1,200 m",
			"behavior_note": "ほぼ中性浮力で暗黒の中層に静止漂流し、胸びれの微細な煽りだけで姿勢を保ちつつ、発光バクテリアを宿す擬餌状体（エスカ）を小エビのように不規則に震わせて獲物を誘う。",
			"get_pos": func() -> Vector3: return _drifter_ctrl.get_angler_pos(0),
			"focus_dist": 1.85,
			"focus_offset": Vector3(0.0, 0.12, 0.0),
		},
		{
			"id": "kinmedai",
			"name": "キンメダイ",
			"sci_name": "Beryx splendens",
			"zone": "canyon",
			"depth": "200–800 m",
			"depth_text": "200–800 m",
			"behavior_note": "金色の巨大な目と赤い体色を持つ深海魚。胸びれを尾びれの1.5〜2倍の頻度で動かし、体を傾けながら『バースト＆コースト』で群泳する。",
			"get_pos": func() -> Vector3: return _kinmedai_school.get_agent_pos(0),
			"focus_dist": 2.4,
			"focus_offset": Vector3(0.0, 0.1, 0.0),
		},
		{
			"id": "lanternfish",
			"name": "ハダカイワシ",
			"sci_name": "Diaphus sp. (Myctophidae)",
			"zone": "twilight",
			"depth": "200–700 m",
			"depth_text": "200–700 m",
			"behavior_note": "腹部に整列する青白い発光器で上方からの微光に紛れる『カウンターイルミネーション』を行い、瞬間的な尾びれ加速と滑空を繰り返して群れを保つ。",
			"get_pos": func() -> Vector3: return _lanternfish_school.get_centroid(),
			"focus_dist": 2.6,
			"focus_offset": Vector3(0.0, 0.1, 0.0),
		},
		{
			"id": "sakuradai",
			"name": "サクラダイ",
			"sci_name": "Sacura margaritacea",
			"zone": "canyon",
			"depth": "30–250 m",
			"depth_text": "30–250 m",
			"behavior_note": "岩礁斜面で流れに向き合い、尾びれをほとんど動かさず胸びれの繊細な羽ばたき（ベラ型推進）で静止ホバリングし、動物プランクトンへ鋭く突進する。",
			"get_pos": func() -> Vector3: return _sakuradai_school.get_agent_pos(0),
			"focus_dist": 1.8,
			"focus_offset": Vector3(0.0, 0.08, 0.0),
		},
		{
			"id": "sakura_shrimp",
			"name": "サクラエビ",
			"sci_name": "Lucensosergia lucens",
			"zone": "twilight",
			"depth": "20–350 m",
			"depth_text": "20–350 m",
			"behavior_note": "頭を上向きに保ち、5対の腹肢を後ろから前へ波状に高速で漕いで中層を漂う。長い触角を水流になびかせ、驚くと腹部を一瞬で折り曲げて後方へ高速退避（テイルフリップ）する。",
			"get_pos": func() -> Vector3: return _arthropod_ctrl.get_shrimp_pos(0),
			"focus_dist": 1.6,
			"focus_offset": Vector3(0.0, 0.06, 0.0),
		},
		{
			"id": "comb_jelly",
			"name": "発光クシクラゲ",
			"sci_name": "Ctenophora",
			"zone": "twilight",
			"depth": "100–900 m",
			"depth_text": "100–900 m",
			"behavior_note": "傘を拍動させず、体表の8列の櫛板（繊毛の束）が『メタクロナル波』を連続発生させて滑らかに移動する。虹色の輝きは光の回折による構造色で、刺激時にのみ本来の青緑色生物発光が走る。",
			"get_pos": func() -> Vector3: return _drifter_ctrl.get_jelly_pos(0),
			"focus_dist": 1.5,
			"focus_offset": Vector3(0.0, 0.05, 0.0),
		},
	]
