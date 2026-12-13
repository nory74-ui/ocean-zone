class_name CreatureModelsV2
extends RefCounted
## Factory & Rig Interface for all 11 Suruga Bay V2 Photorealistic 3D Deep-Sea Creatures.
##
## Coordinate Convention:
## - Forward = -Z (head points toward -Z, tail toward +Z; Godot look_at standard)
## - Up = +Y, Right = +X, 1 unit = 1 meter.
## - All meshes reside on default render layer 1, cast real shadows (except comb_jelly),
##   and use exclusively lit Forward+ PBR materials via CreaturePBRMaterialsV2.

const MODEL_DIR := "res://assets/models/"

const SPECIES_IDS: PackedStringArray = [
	"oarfish",
	"frilled_shark",
	"kinmedai",
	"lanternfish",
	"sakuradai",
	"anglerfish",
	"spider_crab",
	"mendako",
	"giant_isopod",
	"sakura_shrimp",
	"comb_jelly",
]

const SPECIES_ALIASES: Dictionary = {
	"sakura_anthias": "sakuradai",
	"ryuuguu": "oarfish",
	"rabuka": "frilled_shark",
	"hadakaiwashi": "lanternfish",
	"chouchinankou": "anglerfish",
	"takaashigani": "spider_crab",
	"oogusokumushi": "giant_isopod",
	"sakuraebi": "sakura_shrimp",
	"ctenophore": "comb_jelly",
}

const SPECIES_META: Dictionary = {
	"oarfish": { "length": 4.80, "radius": 0.22, "rest_height": 0.0, "cast_shadow": true },
	"frilled_shark": { "length": 1.80, "radius": 0.16, "rest_height": 0.0, "cast_shadow": true },
	"kinmedai": { "length": 0.48, "radius": 0.14, "rest_height": 0.0, "cast_shadow": true },
	"lanternfish": { "length": 0.18, "radius": 0.04, "rest_height": 0.0, "cast_shadow": false },
	"sakuradai": { "length": 0.24, "radius": 0.06, "rest_height": 0.0, "cast_shadow": true },
	"anglerfish": { "length": 0.46, "radius": 0.20, "rest_height": 0.0, "cast_shadow": true },
	"spider_crab": { "length": 2.20, "radius": 1.10, "rest_height": 0.34, "cast_shadow": true },
	"mendako": { "length": 0.32, "radius": 0.18, "rest_height": 0.04, "cast_shadow": true },
	"giant_isopod": { "length": 0.45, "radius": 0.14, "rest_height": 0.065, "cast_shadow": true },
	"sakura_shrimp": { "length": 0.14, "radius": 0.05, "rest_height": 0.0, "cast_shadow": false },
	"comb_jelly": { "length": 0.28, "radius": 0.11, "rest_height": 0.0, "cast_shadow": false },
}

static var _scene_cache: Dictionary = {}


static func get_species_ids() -> PackedStringArray:
	return SPECIES_IDS.duplicate()


static func resolve_species_id(species_id: String) -> String:
	if SPECIES_META.has(species_id):
		return species_id
	if SPECIES_ALIASES.has(species_id):
		return SPECIES_ALIASES[species_id]
	return species_id


static func preload_all() -> void:
	for sid in SPECIES_IDS:
		_load_scene(sid)


static func clear_cache() -> void:
	_scene_cache.clear()
	CreaturePBRMaterialsV2.clear_cache()


static func _load_scene(species_id: String) -> PackedScene:
	if _scene_cache.has(species_id):
		return _scene_cache[species_id]
	var path := MODEL_DIR + species_id + ".glb"
	if not ResourceLoader.exists(path):
		push_error("CreatureModelsV2: Model not found at %s" % path)
		return null
	var packed := load(path) as PackedScene
	_scene_cache[species_id] = packed
	return packed


static func create(species_id: String, variant_seed: int = 0) -> Dictionary:
	var canonical := resolve_species_id(species_id)
	var packed := _load_scene(canonical)
	var root := Node3D.new()
	root.name = "%s_%d" % [canonical, variant_seed]

	var inst: Dictionary = {
		"root": root,
		"species_id": canonical,
		"skeleton": null,
		"bones": {},
		"rest_poses": {},
		"joints": {},
		"materials": {},
		"meta": SPECIES_META.get(canonical, { "length": 0.5, "radius": 0.2, "rest_height": 0.0, "cast_shadow": true }).duplicate(true),
	}

	if packed == null:
		return inst

	var model_root := packed.instantiate()
	model_root.name = "Model"
	root.add_child(model_root)

	var cast_shadow_on: bool = bool(inst["meta"].get("cast_shadow", true))
	var shadow_mode := (
		GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		if cast_shadow_on
		else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	)

	# Traverse imported glTF hierarchy to collect Skeleton3D, Node3D joints, and bind Forward+ PBR materials
	_bind_subtree(model_root, canonical, variant_seed, shadow_mode, inst)

	# Apply subtle biological per-individual sexual dimorphism / scale variation
	if canonical == "sakuradai":
		var is_female := (variant_seed % 2 == 1)
		inst["meta"]["sex"] = "female" if is_female else "male"
		if is_female and inst["skeleton"] != null and inst["bones"].has("DorsalFilament"):
			var skel: Skeleton3D = inst["skeleton"]
			var df_idx: int = inst["bones"]["DorsalFilament"]
			skel.set_bone_pose_scale(df_idx, Vector3(0.75, 0.35, 0.75))

	# Extract exact spider crab IK segment vectors & socket offsets directly from the imported joint tree
	if canonical == "spider_crab":
		_populate_spider_crab_meta(inst)

	return inst


static func _bind_subtree(
	node: Node,
	species_id: String,
	variant_seed: int,
	shadow_mode: GeometryInstance3D.ShadowCastingSetting,
	inst: Dictionary
) -> void:
	if node is Skeleton3D and inst["skeleton"] == null:
		var skel := node as Skeleton3D
		inst["skeleton"] = skel
		var bones: Dictionary = inst["bones"]
		var rest_poses: Dictionary = inst["rest_poses"]
		for b_idx in range(skel.get_bone_count()):
			var b_name := skel.get_bone_name(b_idx)
			bones[b_name] = b_idx
			rest_poses[b_idx] = skel.get_bone_rest(b_idx)

	if node is Node3D and species_id == "spider_crab":
		var nname := node.name
		if nname == "Body" or nname.begins_with("Leg_") or nname.begins_with("Claw_"):
			if not nname.ends_with("Mesh"):
				inst["joints"][nname] = node

	if node is MeshInstance3D:
		var mi := node as MeshInstance3D
		mi.layers = 1
		mi.cast_shadow = shadow_mode
		var mesh := mi.mesh
		if mesh != null:
			for s in range(mesh.get_surface_count()):
				var orig_mat := mesh.surface_get_material(s)
				var mat_name := ""
				if orig_mat != null and not orig_mat.resource_name.is_empty():
					mat_name = orig_mat.resource_name
				elif not mesh.surface_get_name(s).is_empty():
					mat_name = mesh.surface_get_name(s)
				var pbr_mat := CreaturePBRMaterialsV2.get_material(mat_name, species_id, variant_seed)
				mi.set_surface_override_material(s, pbr_mat)
				_register_material(inst["materials"], mat_name, pbr_mat)

	for child in node.get_children():
		_bind_subtree(child, species_id, variant_seed, shadow_mode, inst)


static func _register_material(mat_dict: Dictionary, mat_name: String, mat: Material) -> void:
	if not mat_name.is_empty():
		mat_dict[mat_name] = mat
	if mat_name.begins_with("mat_biolum"):
		mat_dict["biolum"] = mat
	elif mat_name == "mat_comb_ctene":
		mat_dict["ctene"] = mat
	elif mat_name == "mat_comb_glass":
		mat_dict["glass"] = mat
	elif mat_name.ends_with("_body") or mat_name.ends_with("_skin") or mat_name.ends_with("_carapace") or mat_name.ends_with("_armor"):
		mat_dict["body"] = mat


static func _populate_spider_crab_meta(inst: Dictionary) -> void:
	var joints: Dictionary = inst["joints"]
	var leg_lengths: Dictionary = {}
	var leg_sockets: Dictionary = {}
	var tip_ys: Array[float] = []
	var body_node: Node3D = joints.get("Body", null) as Node3D

	for side in ["L", "R"]:
		for i in range(4):
			var prefix := "Leg_%s%d" % [side, i]
			var n_coxa: Node3D = joints.get(prefix + "_Coxa", null) as Node3D
			var n_merus: Node3D = joints.get(prefix + "_Merus", null) as Node3D
			var n_carpus: Node3D = joints.get(prefix + "_Carpus", null) as Node3D
			var n_prop: Node3D = joints.get(prefix + "_Propodus", null) as Node3D
			var n_tip: Node3D = joints.get(prefix + "_Tip", null) as Node3D
			if n_coxa != null and n_merus != null and n_carpus != null and n_prop != null and n_tip != null:
				leg_sockets[prefix] = n_coxa.position
				leg_lengths[prefix] = [
					n_merus.position.length(),
					n_carpus.position.length(),
					n_prop.position.length(),
					n_tip.position.length(),
				]
				# Compute neutral tip Y relative to Body origin
				var rel_tip := (
					n_coxa.transform
					* n_merus.transform
					* n_carpus.transform
					* n_prop.transform
					* n_tip.position
				)
				tip_ys.append(rel_tip.y)

	inst["meta"]["leg_lengths"] = leg_lengths
	inst["meta"]["leg_sockets"] = leg_sockets
	if body_node != null and not tip_ys.is_empty():
		var avg_tip_y := 0.0
		for ty in tip_ys:
			avg_tip_y += ty
		avg_tip_y /= float(tip_ys.size())
		inst["meta"]["rest_height"] = maxf(0.18, -avg_tip_y)


static func set_biolum_intensity(inst: Dictionary, energy: float) -> void:
	var mats: Dictionary = inst.get("materials", {})
	var m = mats.get("biolum", null)
	if m is StandardMaterial3D:
		var sm := m as StandardMaterial3D
		sm.emission_energy_multiplier = maxf(0.0, energy)
	elif mats.has("ctene"):
		var ctene := mats["ctene"] as ShaderMaterial
		if ctene != null:
			ctene.set_shader_parameter("biolum_pulse", clampf(energy, 0.0, 1.0))


static func set_ctene_wave(
	inst: Dictionary,
	phase: float,
	biolum_pulse: float = 0.0,
	wave_freq: float = 2.4,
	biolum_wave_pos: float = 0.5
) -> void:
	var mats: Dictionary = inst.get("materials", {})
	var ctene = mats.get("ctene", null)
	if ctene is ShaderMaterial:
		var sm := ctene as ShaderMaterial
		sm.set_shader_parameter("wave_phase", phase)
		sm.set_shader_parameter("wave_freq", wave_freq)
		sm.set_shader_parameter("biolum_pulse", clampf(biolum_pulse, 0.0, 1.0))
		sm.set_shader_parameter("biolum_wave_pos", biolum_wave_pos)
	var glass = mats.get("glass", null)
	if glass is ShaderMaterial:
		(glass as ShaderMaterial).set_shader_parameter("biolum_glow", clampf(biolum_pulse, 0.0, 1.0))


static func set_bone_rot_euler(inst: Dictionary, bone_name: String, euler_rad: Vector3) -> void:
	set_bone_rot_quat(inst, bone_name, Quaternion.from_euler(euler_rad))


static func set_bone_rot_quat(inst: Dictionary, bone_name: String, local_rot: Quaternion) -> void:
	var skel: Skeleton3D = inst.get("skeleton", null) as Skeleton3D
	if skel == null:
		return
	var bones: Dictionary = inst.get("bones", {})
	if not bones.has(bone_name):
		return
	var idx: int = bones[bone_name]
	var rest: Transform3D = inst["rest_poses"].get(idx, skel.get_bone_rest(idx))
	skel.set_bone_pose_rotation(idx, rest.basis.get_rotation_quaternion() * local_rot)
