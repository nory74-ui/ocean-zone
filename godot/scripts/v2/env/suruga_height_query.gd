class_name SurugaHeightQuery
extends RefCounted

## Deterministic Suruga Trough 3D Terrain Height, Normal, Slope & Cold-Seep Query API.
## Matches SurugaTerrainV2 mesh vertices 1:1 so locomotion IK (spider crab, giant isopod,
## flapjack octopus) can plant feet accurately with zero allocation overhead.

const SURF_Y: float = 30.0

# Primary cold-seep methane vent XZ locations in the Suruga Trough basin
const VENT_XZ: Array[Vector2] = [
	Vector2(13.8, -1.6),  # Hero cold-seep carbonate mound
	Vector2(11.6, 2.3),   # South-west fissure vent
	Vector2(16.2, -4.3),  # North-east deep seep chimney
	Vector2(15.4, 1.8),   # East secondary clam-bed fissure
]

static func _gauss2(x: float, z: float, cx: float, cz: float, sx: float, sz: float) -> float:
	var dx: float = (x - cx) / sx
	var dz: float = (z - cz) / sz
	return exp(-(dx * dx + dz * dz))


## Maps world Y to documentary Suruga Bay water depth in meters (200 m .. 950 m).
static func world_y_to_depth_m(world_y: float) -> float:
	return clampf(220.0 + (SURF_Y - world_y) * 14.5, 200.0, 950.0)


## Realistic Suruga Bay thermocline water temperature (°C) from depth in meters.
static func depth_m_to_temp_c(depth_m: float) -> float:
	var t: float = clampf((depth_m - 220.0) / 630.0, 0.0, 1.0)
	return lerpf(11.8, 4.2, pow(t, 0.72))


## Exact sculpted seabed Y height at world (x, z).
static func get_height(x: float, z: float) -> float:
	var r: float = Vector2(x, z).length()

	# Organic current-carved seabed undulations & canyon micro-relief
	var mud_wave: float = (
		0.52 * sin(x * 0.055 + 0.35) * cos(z * 0.052 - 0.15)
		+ 0.28 * sin((x * 0.68 - z * 0.92) * 0.115)
		+ 0.14 * cos(x * 0.23 + z * 0.19)
		+ 0.06 * sin(x * 0.58 - z * 0.49)
	)

	# Upper continental shelf slope (west / -X side)
	var shelf_upper: float = 5.8 * _gauss2(x, z, -12.5, -2.0, 11.5, 16.0)
	var shelf_spur: float = 2.1 * _gauss2(x, z, -7.2, 5.8, 5.5, 6.2)

	# Sculpted mid-canyon rocky terrace (spider crab & alfonsino stage)
	var canyon_terrace: float = 2.6 * _gauss2(x, z, -1.0, 0.4, 7.2, 11.5)
	var terrace_ridge: float = 1.15 * _gauss2(x, z, 2.8, -5.2, 4.2, 5.4)

	# Dramatic Suruga Trough tectonic scarp drop-off (+X side) with sinuous canyon meander
	var scarp_line: float = 7.4 + sin(z * 0.16) * 1.65 + cos(z * 0.34) * 0.55
	var trough_drop: float = -8.6 * (0.5 + 0.5 * tanh((x - scarp_line) * 0.46))

	# Cold-seep basin floor subtle bowl & raised carbonate vent mounds
	var seep_mound: float = (
		1.25 * _gauss2(x, z, 13.8, -1.6, 4.2, 4.6)
		+ 0.65 * _gauss2(x, z, 11.6, 2.3, 2.6, 2.8)
		+ 0.72 * _gauss2(x, z, 16.2, -4.3, 2.8, 3.0)
		+ 0.45 * _gauss2(x, z, 15.4, 1.8, 2.4, 2.4)
	)

	# Shallow fissure depression directly between main vent and west scarp
	var fissure_trench: float = -0.75 * _gauss2(x, z, 10.6, -1.0, 1.8, 6.5)

	# Distant enclosing canyon rim so no open void edge is visible
	var outer_rim: float = 0.0
	if x < 12.0:
		outer_rim = maxf(0.0, r - 38.0) * 0.16
	else:
		outer_rim = maxf(0.0, r - 44.0) * 0.08

	return -0.75 + mud_wave + shelf_upper + shelf_spur + canyon_terrace + terrace_ridge + trough_drop + seep_mound + fissure_trench + outer_rim


## Unit surface normal (+Y upward) computed via central differences.
static func get_normal(x: float, z: float) -> Vector3:
	const EPS: float = 0.18
	var hl: float = get_height(x - EPS, z)
	var hr: float = get_height(x + EPS, z)
	var hd: float = get_height(x, z - EPS)
	var hu: float = get_height(x, z + EPS)
	return Vector3(hl - hr, 2.0 * EPS, hd - hu).normalized()


## Slope angle in radians (0 = flat horizontal, PI/2 = vertical wall).
static func get_slope_angle(x: float, z: float) -> float:
	var n: Vector3 = get_normal(x, z)
	return acos(clampf(n.y, -1.0, 1.0))


## Cold-seep chemical activity [0.0 .. 1.0] driving bacterial mats, clam beds & vents.
static func get_seep_intensity(x: float, z: float) -> float:
	var s: float = (
		1.00 * _gauss2(x, z, 13.8, -1.6, 3.1, 3.3)
		+ 0.78 * _gauss2(x, z, 11.6, 2.3, 2.2, 2.4)
		+ 0.82 * _gauss2(x, z, 16.2, -4.3, 2.3, 2.5)
		+ 0.65 * _gauss2(x, z, 15.4, 1.8, 2.0, 2.2)
	)
	return clampf(s, 0.0, 1.0)


## Substrate classification for locomotion footstep behavior & ecological staging.
static func get_substrate_type(x: float, z: float) -> String:
	var seep: float = get_seep_intensity(x, z)
	if seep > 0.72:
		return "carbonate_vent"
	if seep > 0.28:
		return "bacterial_mat"
	var slope: float = get_slope_angle(x, z)
	if slope > 0.44:
		return "rock"
	if slope > 0.26:
		return "talus"
	return "mud"


## Exact floor-anchored 3D world positions of the primary methane cold-seep vents.
static func get_vent_positions() -> PackedVector3Array:
	var out := PackedVector3Array()
	for xz in VENT_XZ:
		out.append(Vector3(xz.x, get_height(xz.x, xz.y), xz.y))
	return out


## Curated ecological terrace anchors for creature staging & benthic clusters.
static func get_terrace_anchors() -> Array[Dictionary]:
	var specs: Array[Array] = [
		[-10.5, -2.5, "canyon", 5.5],
		[-4.2, 2.2, "canyon", 4.8],
		[-0.5, -1.5, "canyon", 4.5],
		[2.2, 4.0, "canyon", 3.8],
		[13.8, -1.6, "seep", 4.2],
		[11.6, 2.3, "seep", 2.8],
		[16.2, -4.3, "seep", 3.0],
		[14.8, 0.8, "seep", 3.2],
	]
	var out: Array[Dictionary] = []
	for sp in specs:
		var x: float = float(sp[0])
		var z: float = float(sp[1])
		out.append({
			"pos": Vector3(x, get_height(x, z), z),
			"normal": get_normal(x, z),
			"zone": str(sp[2]),
			"radius": float(sp[3]),
		})
	return out


## Physics raycast against both SeabedMesh and RockFormations static colliders (layer 1).
static func sample_surface_with_rocks(
	space_state: PhysicsDirectSpaceState3D,
	x: float,
	z: float,
	y_top: float = 20.0,
	y_bottom: float = -24.0
) -> Dictionary:
	if space_state != null:
		var q := PhysicsRayQueryParameters3D.create(
			Vector3(x, y_top, z),
			Vector3(x, y_bottom, z),
			1
		)
		var hit: Dictionary = space_state.intersect_ray(q)
		if not hit.is_empty():
			return {
				"hit": true,
				"position": hit["position"],
				"normal": hit["normal"],
				"collider": hit["collider"],
			}
	return {
		"hit": true,
		"position": Vector3(x, get_height(x, z), z),
		"normal": get_normal(x, z),
		"collider": null,
	}
