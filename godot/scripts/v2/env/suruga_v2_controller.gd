class_name SurugaV2Controller
extends Node3D

## Master Scene Controller for Suruga Bay (駿河湾) Deep-Sea V2 (Godot 4.8 Forward+).
## Orchestrates EnvRoot, LightingRoot, VFXRoot and dynamically mounts peer subsystems
## (SurugaEcosystemV2, RovCameraRig, DeepSeaHudV2, AbyssalAudioV2) into clean mount points.

const ECOSYSTEM_SCRIPT_PATH := "res://scripts/v2/locomotion/suruga_ecosystem_v2.gd"
const CAMERA_RIG_SCRIPT_PATH := "res://scripts/v2/camera/rov_camera_rig.gd"
const HUD_SCRIPT_PATH := "res://scripts/v2/ui/deep_sea_hud_v2.gd"
const AUDIO_SCRIPT_PATH := "res://scripts/v2/audio/abyssal_audio_v2.gd"

const ZONES: Dictionary = {
	"auto": {
		"id": "auto",
		"name": "自動巡航",
		"pos": Vector3(-3.0, 12.5, 19.0),
		"target": Vector3(1.5, 4.5, 0.0),
		"look_at": Vector3(1.5, 4.5, 0.0),
		"yaw": -0.23,
		"pitch": -0.39,
		"description": "▶ 駿河湾 — 薄明帯から駿河トラフの大陸棚斜面・冷水湧出帯へ潜航する深海ドキュメンタリー巡航",
	},
	"twilight": {
		"id": "twilight",
		"name": "トワイライト帯",
		"pos": Vector3(-5.5, 16.5, 16.0),
		"target": Vector3(-1.5, 14.2, 0.0),
		"look_at": Vector3(-1.5, 14.2, 0.0),
		"yaw": -0.24,
		"pitch": -0.14,
		"description": "◈ トワイライト帯（230–420 m）— 蒼光が消えゆく中層にリュウグウノツカイ・サクラエビ・ハダカイワシ・クシクラゲが漂う",
	},
	"canyon": {
		"id": "canyon",
		"name": "大陸棚斜面",
		"pos": Vector3(4.5, 8.2, 11.8),
		"target": Vector3(-2.0, 5.4, 0.2),
		"look_at": Vector3(-2.0, 5.4, 0.2),
		"yaw": 0.51,
		"pitch": -0.21,
		"description": "▲ 大陸棚斜面（480–650 m）— 駿河トラフの泥岩崖をタカアシガニが歩み、ラブカ・キンメダイ・サクラダイ・ガラス海綿が息づく",
	},
	"seep": {
		"id": "seep",
		"name": "冷水湧出帯",
		"pos": Vector3(10.8, -3.4, 7.2),
		"target": Vector3(13.8, -6.5, -1.6),
		"look_at": Vector3(13.8, -6.5, -1.6),
		"yaw": -0.33,
		"pitch": -0.32,
		"description": "✦ 冷水湧出帯（720–840 m）— メタン湧水とシロウリガイ・ハオリムシ群落の闇にメンダコ・オオグソクムシ・チョウチンアンコウが潜む",
	},
}

@onready var env_root: Node3D = $EnvRoot
@onready var atmosphere: SurugaAtmosphereV2 = $EnvRoot/SurugaAtmosphere
@onready var terrain: SurugaTerrainV2 = $EnvRoot/SurugaTerrain
@onready var benthic_colonies: SurugaBenthicColoniesV2 = $EnvRoot/BenthicColonies
@onready var lighting_root: Node3D = $LightingRoot
@onready var vfx_root: SurugaParticlesV2 = $VFXRoot
@onready var creatures_root: Node3D = $CreaturesRoot
@onready var camera_mount: Node3D = $CameraRig
@onready var hud_mount: CanvasLayer = $HUD
@onready var audio_mount: Node = $AudioRoot

var ecosystem: Node = null
var camera_rig: Node = null
var hud: Node = null
var audio: Node = null
var _fallback_camera: Camera3D = null


func _ready() -> void:
	_mount_peer_subsystems()
	_wire_peer_subsystems()


func _mount_peer_subsystems() -> void:
	# 1. Ecosystem (locomotion-dev)
	ecosystem = _try_mount_script(ECOSYSTEM_SCRIPT_PATH, creatures_root, "Ecosystem")

	# 2. ROV Camera Rig (camera-ui-dev) or standalone preview fallback
	camera_rig = _try_mount_script(CAMERA_RIG_SCRIPT_PATH, camera_mount, "RovCamera")
	if camera_rig == null:
		_create_fallback_rov_camera()

	# 3. Spatial Underwater Audio (camera-ui-dev)
	audio = _try_mount_script(AUDIO_SCRIPT_PATH, audio_mount, "AbyssalAudio")

	# 4. Documentary Minimal HUD (camera-ui-dev)
	hud = _try_mount_script(HUD_SCRIPT_PATH, hud_mount, "DeepSeaHud")


func _wire_peer_subsystems() -> void:
	if ecosystem != null and ecosystem.has_method("setup"):
		ecosystem.call("setup", self)

	if camera_rig != null and camera_rig.has_method("setup"):
		camera_rig.call("setup", self, ecosystem)

	if audio != null and audio.has_method("setup"):
		audio.call("setup", camera_rig)

	if hud != null and hud.has_method("setup"):
		hud.call("setup", self, camera_rig, ecosystem, audio)


func _try_mount_script(path: String, parent: Node, node_name: String) -> Node:
	if parent == null:
		return null
	if parent.has_node(node_name):
		return parent.get_node(node_name)
	if not ResourceLoader.exists(path):
		return null
	var res: Resource = load(path)
	if res == null or not (res is Script):
		return null
	var scr: Script = res as Script
	if not scr.can_instantiate():
		return null
	var inst: Variant = scr.new()
	if not (inst is Node):
		return null
	var node: Node = inst as Node
	node.name = node_name
	parent.add_child(node)
	return node


# Lightweight ROV camera + twin volumetric headlights fallback when running suruga_v2.tscn standalone
func _create_fallback_rov_camera() -> void:
	var cam := Camera3D.new()
	cam.name = "FallbackRovCamera"
	cam.fov = 52.0
	cam.near = 0.08
	cam.far = 160.0
	cam.current = true

	var attrs := CameraAttributesPractical.new()
	attrs.dof_blur_far_enabled = true
	attrs.dof_blur_far_distance = 32.0
	attrs.dof_blur_far_transition = 20.0
	attrs.dof_blur_amount = 0.045
	cam.attributes = attrs

	camera_mount.add_child(cam)
	var z_canyon: Dictionary = ZONES["canyon"]
	cam.look_at_from_position(z_canyon["pos"], z_canyon["target"], Vector3.UP)

	# Twin volumetric ROV LED headlights for immediate documentary visual test
	for side in [-1.0, 1.0]:
		var spot := SpotLight3D.new()
		spot.name = "FallbackRovSpot_%s" % ("L" if side < 0.0 else "R")
		spot.position = Vector3(side * 0.42, -0.18, -0.15)
		spot.light_color = Color(0.86, 0.94, 1.0)
		spot.light_energy = 7.5
		spot.light_volumetric_fog_energy = 3.2
		spot.spot_range = 34.0
		spot.spot_angle = 36.0
		spot.spot_attenuation = 1.35
		spot.spot_angle_attenuation = 0.65
		spot.shadow_enabled = (side < 0.0)
		cam.add_child(spot)

	_fallback_camera = cam


# --- Public API for peers & QA verification ---

func get_zones() -> Dictionary:
	return ZONES


func get_atmosphere() -> SurugaAtmosphereV2:
	return atmosphere


func get_terrain() -> SurugaTerrainV2:
	return terrain


func get_ecosystem() -> Node:
	return ecosystem


func get_camera_rig() -> Node:
	return camera_rig


func get_hud() -> Node:
	return hud


func get_audio() -> Node:
	return audio


func set_zone(zone_id: String, snap: bool = false) -> void:
	if hud != null and hud.has_method("set_zone"):
		hud.call("set_zone", zone_id, snap)
	elif camera_rig != null and camera_rig.has_method("set_zone"):
		camera_rig.call("set_zone", zone_id, snap)
	elif _fallback_camera != null and ZONES.has(zone_id):
		var z: Dictionary = ZONES[zone_id]
		_fallback_camera.look_at_from_position(z["pos"], z["target"], Vector3.UP)


func focus_creature(species_id: String, snap: bool = false) -> void:
	if hud != null and hud.has_method("focus_creature"):
		hud.call("focus_creature", species_id, snap)
	elif camera_rig != null and camera_rig.has_method("focus_creature"):
		camera_rig.call("focus_creature", species_id, snap)


func set_rov_light(enabled: bool) -> void:
	if hud != null and hud.has_method("set_rov_light"):
		hud.call("set_rov_light", enabled)
	elif camera_rig != null and camera_rig.has_method("set_rov_light"):
		camera_rig.call("set_rov_light", enabled)


func set_guide_visible(enabled: bool) -> void:
	if hud != null and hud.has_method("set_guide_visible"):
		hud.call("set_guide_visible", enabled)
