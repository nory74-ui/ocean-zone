# Suruga Bay (駿河湾) Deep-Sea V2 — Forward+ Architecture & Integration Specification

**Engine**: Godot 4.8.stable (`forward_plus`, Vulkan/Metal)  
**Master Scene**: `res://scenes/suruga_v2.tscn`  
**Visual Benchmark**: NHK Deep Ocean / BBC Blue Planet II ROV documentary footage — dark abyssal water column, physical Beer-Lambert spectral attenuation, volumetric spotlight scattering, wet PBR micro-surface realism, and true HDR bioluminescence.

---

## 1. Non-Negotiable Rendering & PBR Rules (All Agents)

1. **NEVER use `unshaded` on creatures, terrain, rocks, benthic flora, or water particles.** Every 3D organism and environment surface MUST respond to real Godot 4.8 Forward+ lighting (`DirectionalLight3D`, ROV `SpotLight3D`, `OmniLight3D` bioluminescent bounce, shadows, SSAO, SSIL, and Volumetric Fog).
2. **ACES Filmic + HDR Glow Budget**:
   - `WorldEnvironment` uses `TONE_MAPPER_ACES` (`tonemap_exposure = 1.0`, `tonemap_white = 6.0`).
   - Glow is strictly reserved for genuine bioluminescence: `glow_hdr_threshold = 1.18`, `glow_intensity = 0.45`, `glow_bloom = 0.08`.
   - Standard illuminated tissues/chitin MUST keep albedo/specular luminance `< 1.0` so non-bioluminescent surfaces never falsely bloom.
   - True bioluminescent organs (lanternfish ventral photophores, anglerfish esca bulb, sakura shrimp photophores, comb jelly ctene iridescent/bioluminescent bands) SHOULD drive `EMISSION` with HDR multiplier `1.6 .. 4.2` (or `StandardMaterial3D.emission_energy_multiplier = 1.8 .. 4.0`).
3. **Wet Deep-Sea PBR Surface Guidelines**:
   - **Fish skin / mucus**: `roughness = 0.16..0.32`, `clearcoat_enabled = true`, `clearcoat = 0.75..1.0`, `clearcoat_roughness = 0.08..0.18`. Use `metallic = 0.55..0.88` for guanine-iridescent pelagic silver (Oarfish, Lanternfish, Kinmedai flank).
   - **Crustacean / isopod chitin**: `roughness = 0.25..0.48`, `clearcoat_enabled = true`, `clearcoat = 0.55..0.85`, micro-bump/normal map for calcified carapace texture.
   - **Gelatinous / translucent flesh** (Mendako, Sakura shrimp, Comb jelly, deep-sea fin membranes): `subsurf_scatter_enabled = true`, `subsurf_scatter_strength = 0.45..0.85`, `subsurf_scatter_skin_mode = false`, subtle `rim_enabled = true` (`rim = 0.25..0.5`, `rim_tint = 0.4`) or `backlight_enabled = true` so ROV headlights transmit realistically through thin tissue!
   - **3D Eyes**: Dark glossy cornea (`roughness = 0.04`, `clearcoat = 1.0`, dark pupil + metallic/reflective tapetum iris for Kinmedai/Lanternfish/Frilled Shark).
   - **Shadows**: Creatures set `cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON` (except ultra-transparent comb jelly / microscopic particles which use `SHADOW_CASTING_SETTING_OFF`).
4. **Light & Visual Layers**:
   - **Layer 1 (`bit 0`, default)**: All terrain, rocks, benthic colonies, creatures, and primary lights (`DirectionalLight3D` twilight sun, ROV `SpotLight3D` twin LEDs, cold-seep bounce `OmniLight3D`). Keep all creature meshes on default `layers = 1`.
   - **Layer 2 (`bit 1`)**: Reserved for optional ROV-only macro fill light or close-up inspection fill.
   - **Volumetric Fog**: Enabled globally with strong forward scattering (`anisotropy = 0.72`). Any ROV `SpotLight3D` MUST set `light_volumetric_fog_energy = 2.6 .. 3.8` and `shadow_enabled = true` to carve dramatic documentary volumetric light beams through marine snow.

---

## 2. World Coordinate System & Depth Mapping

- **Units**: `1.0` Godot unit ≈ `1.0` meter (macro-compressed vertical column so the user can smoothly traverse from the lower twilight mesopelagic zone to the Suruga Trough cold-seep basin within one cohesive canyon).
- **Orientation**:
  - `+Y` = Up toward sea surface. Upper twilight ceiling is `SURF_Y = 30.0`.
  - `-X` = Continental shelf upper slope (shallower, `x ∈ [-32, -6]`, floor `y ≈ +2.0 .. +6.5`).
  - `X ≈ 0` = Steep Suruga Trough rocky canyon terrace (`x ∈ [-6, +7]`, floor `y ≈ -2.0 .. +2.5`).
  - `+X` = Suruga Trough abyssal drop-off & cold-seep methane basin (`x ∈ [+8, +26]`, floor `y ≈ -11.5 .. -7.5`).
  - `Z` = Along-trough canyon axis (`z ∈ [-35, +35]`).
- **Real-World Depth & Temperature Telemetry Formula** (use in `deep_sea_hud_v2.gd`):
  ```gdscript
  const SURF_Y := 30.0
  # Maps world_y = +28 -> ~240 m (lower twilight zone), world_y = 0 -> ~580 m (canyon slope), world_y = -11 -> ~820 m (cold-seep trough)
  static func world_y_to_depth_m(world_y: float) -> float:
      return clampf(220.0 + (30.0 - world_y) * 14.5, 200.0, 950.0)

  # Suruga Bay realistic thermocline curve: ~11.8°C at 220m -> ~4.2°C at 850m
  static func depth_m_to_temp_c(depth_m: float) -> float:
      var t := clampf((depth_m - 220.0) / 630.0, 0.0, 1.0)
      return lerpf(11.8, 4.2, pow(t, 0.72))
  ```

---

## 3. Master Scene Tree Contract (`res://scenes/suruga_v2.tscn`)

```text
SurugaV2 (Node3D, script: res://scripts/v2/env/suruga_v2_controller.gd)
├── EnvRoot (Node3D)
│   ├── SurugaAtmosphere (Node3D, script: res://scripts/v2/env/suruga_atmosphere_v2.gd)
│   │   ├── WorldEnvironment
│   │   ├── PelagicFogVolume (FogVolume — depth-stratified Beer-Lambert volume)
│   │   ├── TwilightCausticFogVolume (FogVolume — animated upper-zone light curtains)
│   │   └── SeepHazeFogVolume (FogVolume — cold-seep methane turbidity)
│   ├── SurugaTerrain (Node3D, script: res://scripts/v2/env/suruga_terrain_v2.gd)
│   │   ├── SeabedMesh (MeshInstance3D + StaticBody3D/CollisionShape3D)
│   │   ├── RockFormations (Node3D — stratified mudstone cliffs, overhangs, boulders)
│   │   └── SeepFissures (Node3D — carbonate chimneys & bacterial mat patches)
│   └── BenthicColonies (Node3D, script: res://scripts/v2/env/suruga_benthic_colonies_v2.gd)
│       ├── ClamBeds (MultiMeshInstance3D — Calyptogena シロウリガイ)
│       ├── TubewormClusters (Node3D / MultiMeshInstance3D — ハオリムシ)
│       ├── GlassSponges (MultiMeshInstance3D — ガラス海綿)
│       └── DeepSeaPens (MultiMeshInstance3D — ウミエラ & gorgonians)
├── LightingRoot (Node3D)
│   ├── TwilightSunLight (DirectionalLight3D — soft shadows, subtle blue-cyan mesopelagic downwelling)
│   ├── AbyssalFillLight (DirectionalLight3D — very dim upward scatter fill, no shadows)
│   ├── CausticProjectorViewport (SubViewport — animated procedural caustic cookie)
│   └── SeepBounceLights (Node3D — subtle cold-seep cyan/amber bioluminescent OmniLight3D accents)
├── VFXRoot (Node3D, script: res://scripts/v2/env/suruga_particles_v2.gd)
│   ├── MarineSnowFine (GPUParticles3D — dense micro-detritus catching ROV headlights)
│   ├── MarineSnowFlocs (GPUParticles3D — larger drifting organic flocs with depth fade)
│   └── MethanePlumes (Node3D — GPUParticles3D rising oblate bubble streams from vent anchors)
├── CreaturesRoot (Node3D)  <-- MOUNT POINT for @locomotion-dev (`SurugaEcosystemV2`)
├── CameraRig (Node3D)      <-- MOUNT POINT for @camera-ui-dev (`RovCameraRig`)
├── HUD (CanvasLayer)       <-- MOUNT POINT for @camera-ui-dev (`DeepSeaHudV2`)
└── AudioRoot (Node)        <-- MOUNT POINT for @camera-ui-dev (`AbyssalAudioV2`)
```

### Automatic Peer Discovery & Wiring (`suruga_v2_controller.gd`)
`SurugaV2Controller` automatically checks `ResourceLoader.exists(...)` at `_ready()` and mounts peer scripts cleanly without hard preload failures:
- `res://scripts/v2/locomotion/suruga_ecosystem_v2.gd` -> instantiated as child of `CreaturesRoot` (name `Ecosystem`).
- `res://scripts/v2/camera/rov_camera_rig.gd` -> instantiated as child of `CameraRig` (name `RovCamera`). If absent, a lightweight fallback `Camera3D` activates so `suruga_v2.tscn` always renders cleanly.
- `res://scripts/v2/ui/deep_sea_hud_v2.gd` -> instantiated as child of `HUD` (name `DeepSeaHud`).
- `res://scripts/v2/audio/abyssal_audio_v2.gd` -> instantiated as child of `AudioRoot` (name `AbyssalAudio`).

After mounting, `SurugaV2Controller` calls optional setup methods if present (`has_method`):
- `ecosystem.setup(self)` (or ecosystem can use `SurugaHeightQuery` directly!)
- `camera_rig.setup(self, ecosystem)`
- `hud.setup(self, camera_rig, ecosystem, audio)`
- `audio.setup(camera_rig)`

`SurugaV2Controller` also exposes convenience getters & QA helpers:
- `get_zones() -> Dictionary`
- `get_atmosphere() -> SurugaAtmosphereV2`
- `get_terrain() -> SurugaTerrainV2`
- `get_ecosystem() -> Node`
- `get_camera_rig() -> Node`
- `get_hud() -> Node`

---

## 4. Zone Coordinates & Ecological Staging

Every zone has exact camera vantage points, look-at centers, and ecological bounding volumes so creatures, vents, and camera routes frame documentary hero shots cleanly.

| Zone ID | Japanese Name | Real Depth Band | Camera Start Pos (`Vector3`) | Look-At Target (`Vector3`) | Default Yaw / Pitch (rad) | Primary Habitat & Featured Species |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| `auto` | 自動巡航 | 240–820 m | `(-3.0, 12.5, 19.0)` | `(1.5, 4.5, 0.0)` | `yaw: 0.24, pitch: -0.36` | Full ROV dive tour across twilight -> canyon slope -> cold-seep basin |
| `twilight` | トワイライト帯 | 230–420 m | `(-5.5, 16.5, 16.0)` | `(-1.5, 14.2, 0.0)` | `yaw: 0.24, pitch: -0.14` | Midwater pelagic twilight (`y ∈ [8.0, 24.0]`). Oarfish (`リュウグウノツカイ`), Sakura Shrimp swarm (`サクラエビ`), Lanternfish school (`ハダカイワシ`), Comb Jellies (`発光クシクラゲ`) |
| `canyon` | 大陸棚斜面 | 480–650 m | `(4.5, 8.2, 11.8)` | `(-2.0, 5.4, 0.2)` | `yaw: -0.50, pitch: -0.21` | Steep mudstone shelf & canyon terrace (`x ∈ [-14, +6], z ∈ [-10, +10]`). Japanese Spider Crabs (`タカアシガニ`), Frilled Shark (`ラブカ`), Splendid Alfonsino (`キンメダイ`), Cherry Anthias (`サクラダイ`), Glass Sponges |
| `seep` | 冷水湧出帯 | 720–840 m | `(10.8, -3.4, 7.2)` | `(13.8, -6.5, -1.6)` | `yaw: -0.33, pitch: -0.32` | Cold-seep trough basin (`x ∈ [+9, +21], z ∈ [-9, +7]`, floor `y ≈ -8.0..-7.1`). Flapjack Octopus (`メンダコ`), Giant Isopod (`オオグソクムシ`), Deep-sea Anglerfish (`チョウチンアンコウ`), Calyptogena clams, Tubeworms, Methane bubble plumes |

### Recommended Species Spawn Regions (World Coordinates)
- **Oarfish (リュウグウノツカイ)**: Midwater `x ∈ [-6, +4], y ∈ [10.5, 19.0], z ∈ [-6, +5]` (vertical/oblique hovering silhouette framed against faint twilight shafts).
- **Sakura Shrimp (サクラエビ)**: Dense shimmering swarm `x ∈ [-8, +1], y ∈ [11.0, 17.5], z ∈ [-5, +8]`.
- **Lanternfish (ハダカイワシ)**: Counter-illuminated school `x ∈ [-4, +10], y ∈ [6.0, 14.5], z ∈ [-10, +8]`.
- **Comb Jellies (発光クシクラゲ)**: Drifting across twilight & upper seep `x ∈ [-7, +12], y ∈ [4.0, 18.0], z ∈ [-8, +10]`.
- **Frilled Shark (ラブカ)**: Slow benthic canyon cruiser `1.5..4.5 m` above canyon slope/scarp `x ∈ [-8, +12], z ∈ [-12, +10]`.
- **Splendid Alfonsino (キンメダイ)**: Polarized schools cruising above canyon terrace `x ∈ [-10, +5], y ∈ [1.5, 7.5], z ∈ [-10, +9]`.
- **Sacura Anthias (サクラダイ)**: Hovering/darting near upper shelf mudstone outcrops `x ∈ [-16, -4], y ∈ [2.5, 6.5], z ∈ [-8, +7]`.
- **Japanese Spider Crab (タカアシガニ)**: Walking on exact terrain via `SurugaHeightQuery` across canyon terrace `x ∈ [-9, +4], z ∈ [-7, +7]`.
- **Flapjack Octopus (メンダコ)**: Benthic resting & parachute gliding near cold-seep rim `x ∈ [+9.5, +17.5], z ∈ [-6.5, +5.5]`, `0.0..3.5 m` above floor.
- **Giant Isopod (オオグソクムシ)**: Crawling on cold-seep mud & clam beds via `SurugaHeightQuery` `x ∈ [+10.5, +18.0], z ∈ [-6.0, +4.5]`.
- **Deep-Sea Anglerfish (チョウチンアンコウ)**: Ambush hovering in dark trough periphery `x ∈ [+11.5, +19.5], z ∈ [-7.0, +5.0]`, `1.8..4.8 m` above floor.

---

## 5. `SurugaHeightQuery` API Contract (`res://scripts/v2/env/suruga_height_query.gd`)

`class_name SurugaHeightQuery` provides **100% deterministic, allocation-free, thread-safe static queries** that exactly match the sculpted `SurugaTerrainV2` mesh and `CollisionShape3D`.

```gdscript
class_name SurugaHeightQuery
extends RefCounted

# Exact seabed Y coordinate at world (x, z). Matches SeabedMesh vertices 1:1.
static func get_height(x: float, z: float) -> float

# Analytic/central-difference unit surface normal at world (x, z) (+Y upward).
static func get_normal(x: float, z: float) -> Vector3

# Slope angle in radians (0 = flat, PI/2 = vertical cliff).
static func get_slope_angle(x: float, z: float) -> float

# Cold-seep chemical activity [0.0 .. 1.0] (1.0 right on bacterial mat / fissure).
static func get_seep_intensity(x: float, z: float) -> float

# Substrate classification: "mud", "rock", "talus", "bacterial_mat", "carbonate_vent"
static func get_substrate_type(x: float, z: float) -> String

# World positions of the primary methane cold-seep vents (floor-anchored).
static func get_vent_positions() -> PackedVector3Array

# Curated benthic terrace anchors [{pos: Vector3, normal: Vector3, zone: String, radius: float}]
static func get_terrace_anchors() -> Array[Dictionary]

# Optional physics raycast against both SeabedMesh AND RockFormations static colliders
# (useful for spider crabs / isopods stepping over boulders & rock ledges).
# Returns {hit: bool, position: Vector3, normal: Vector3, collider: Object}
static func sample_surface_with_rocks(space_state: PhysicsDirectSpaceState3D, x: float, z: float, y_top: float = 20.0, y_bottom: float = -24.0) -> Dictionary
```

> **Tip for `@locomotion-dev`**: For fast per-frame foot IK (spider crab 8 legs, isopod 14 legs, mendako resting), `SurugaHeightQuery.get_height(x, z)` and `get_normal(x, z)` run in pure GDScript math with zero physics overhead. If a creature walks near boulders in `RockFormations`, `sample_surface_with_rocks()` (collision layer `1`) also resolves rock surfaces!

---

## 6. Peer Integration Interfaces

### A. `SurugaEcosystemV2` (`@locomotion-dev` -> `@camera-ui-dev` & QA)
Mounted at `SurugaV2/CreaturesRoot/Ecosystem`. Must expose:
```gdscript
func get_focus_targets() -> Array[Dictionary]
# Each element:
# {
#   "id": String,           # e.g. "oarfish", "frilled_shark", "kinmedai", "lanternfish",
#                           #      "sakura_anthias", "anglerfish", "spider_crab",
#                           #      "mendako", "giant_isopod", "sakura_shrimp", "comb_jelly"
#   "name": String,         # Japanese display name, e.g. "メンダコ"
#   "sci_name": String,     # e.g. "Opisthoteuthis depressa"
#   "zone": String,         # "twilight" | "canyon" | "seep"
#   "depth_text": String,   # e.g. "200–1,000 m"
#   "behavior_note": String,# Concise Japanese biomechanics caption for HUD
#   "get_pos": Callable,    # () -> Vector3  (live world position of featured individual/school)
#   "focus_dist": float,    # Ideal ROV close-up distance in meters (e.g. 1.6 .. 6.5)
#   "focus_offset": Vector3 # Optional preferred viewing offset in world/local space
# }
```

### B. `RovCameraRig` & `DeepSeaHudV2` (`@camera-ui-dev` -> `SurugaV2Controller` & QA)
- `RovCameraRig` (mounted at `SurugaV2/CameraRig/RovCamera`) must own the active `Camera3D` (with `CameraAttributesPractical` subtle DoF) and twin ROV `SpotLight3D` headlights (`light_volumetric_fog_energy = 3.2`, `shadow_enabled = true`).
- Public methods required for HUD and QA verification:
  - `set_zone(zone_id: String, snap: bool = false) -> void`
  - `focus_creature(species_id: String, snap: bool = false) -> void`
  - `clear_focus() -> void`
  - `set_rov_light(enabled: bool) -> void`
  - `is_rov_light_enabled() -> bool`
  - `get_camera() -> Camera3D`
- `DeepSeaHudV2` (mounted at `SurugaV2/HUD/DeepSeaHud`) exposes:
  - `set_zone(zone_id: String, snap: bool = false) -> void`
  - `focus_creature(species_id: String, snap: bool = false) -> void`
  - `set_rov_light(enabled: bool) -> void`
  - `set_guide_visible(enabled: bool) -> void`
- Atmosphere depth reactivity: `SurugaAtmosphereV2` reads `get_viewport().get_camera_3d().global_position.y` each frame to smoothly modulate VolumetricFog albedo, density, caustic intensity, and ambient downwelling light across the 220 m–850 m dive profile!

---

## 7. Shader Include Library (`res://shaders/v2/beer_lambert_v2.gdshaderinc`)

Any peer custom `spatial` shader may optionally `#include "res://shaders/v2/beer_lambert_v2.gdshaderinc"` to get consistent:
- `beer_lambert_transmittance(float dist_m) -> vec3` (physical RGB water attenuation: red absorbs fastest `k_r=0.14`, green `k_g=0.042`, blue `k_b=0.018`)
- `depth_twilight_factor(float world_y) -> float` (smooth `0..1` downwelling light penetration from `y=28` down to `y=-10`)
- `caustic_pattern(vec2 xz, float t) -> float` (procedural dual-layer animated Voronoi/interference water caustics)
