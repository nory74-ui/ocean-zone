class_name TerrainGrid
extends RefCounted

## 空間フィルタ + 0.125m バイリニアキャッシュ地形・岩棚高さクエリ (全海域共通)

const H_RES := 0.125
const H_HALF := 44.0

var _h_n: int
var _h_grid: PackedFloat32Array
var _floor_fn: Callable
var _rocks: Array[Dictionary] = []

func _init(floor_fn: Callable) -> void:
	_floor_fn = floor_fn
	_h_n = int(ceil((H_HALF * 2.0) / H_RES)) + 2
	_h_grid = PackedFloat32Array()
	_h_grid.resize(_h_n * _h_n)
	_h_grid.fill(NAN)

func register_rock(pos: Vector3, rot: Vector3, scale_v: Vector3) -> void:
	var xf := Transform3D(Basis.from_euler(rot).scaled(scale_v), pos)
	var max_r := maxf(scale_v.x, maxf(scale_v.y, scale_v.z)) * 1.48
	_rocks.append({
		"x": pos.x,
		"z": pos.z,
		"r2": max_r * max_r,
		"inv": xf.affine_inverse(),
		"xf": xf,
	})

static func rock_displacement(dir: Vector3) -> float:
	var strata := 0.07 * sin(dir.y * 10.5 + sin(dir.x * 3.8 + dir.z * 3.2) * 1.4)
	return (1.0
		+ 0.18 * sin(dir.x * 3.0 + dir.y * 1.6) * cos(dir.z * 2.8 - dir.y * 1.3)
		+ 0.09 * sin(dir.x * 6.0 + dir.z * 5.4 + 0.7)
		+ strata)

func ray_height_exact(x: float, z: float) -> float:
	var best_y: float = _floor_fn.call(x, z)
	for rk in _rocks:
		var dx: float = x - rk["x"]
		var dz: float = z - rk["z"]
		if dx * dx + dz * dz > rk["r2"]:
			continue
		var inv: Transform3D = rk["inv"]
		var xf: Transform3D = rk["xf"]
		# ワールド鉛直レイ (x, 30, z) + t*(0, -1, 0) を岩のローカル空間へ変換し球交差＋凹凸反復
		var ro: Vector3 = inv * Vector3(x, 30.0, z)
		var rd: Vector3 = (inv.basis * Vector3(0.0, -1.0, 0.0))
		var rd_len := rd.length()
		if rd_len < 1e-6:
			continue
		var rdn := rd / rd_len
		var b := ro.dot(rdn)
		var c := ro.dot(ro) - 1.36 * 1.36
		var disc := b * b - c
		if disc < 0.0:
			continue
		var t_near := -b - sqrt(disc)
		if t_near < 0.0:
			continue
		var p_loc := ro + rdn * t_near
		# 3回反復して岩の変位表面へ収束
		for _it in range(3):
			var d_n := p_loc.normalized()
			var r_surf := rock_displacement(d_n)
			var c2 := ro.dot(ro) - r_surf * r_surf
			var disc2 := b * b - c2
			if disc2 < 0.0:
				p_loc = Vector3(0, -999, 0)
				break
			t_near = -b - sqrt(disc2)
			p_loc = ro + rdn * t_near
		if p_loc.y < -500.0:
			continue
		var p_world: Vector3 = xf * p_loc
		if p_world.y > best_y:
			best_y = p_world.y
	return best_y

func _sample_grid(ix: int, iz: int) -> float:
	var idx := iz * _h_n + ix
	var y := _h_grid[idx]
	if is_nan(y):
		y = ray_height_exact(float(ix) * H_RES - H_HALF, float(iz) * H_RES - H_HALF)
		_h_grid[idx] = y
	return y

func ray_height(x: float, z: float) -> float:
	var fx := (x + H_HALF) / H_RES
	var fz := (z + H_HALF) / H_RES
	if fx < 0.0 or fz < 0.0 or fx >= float(_h_n - 1) or fz >= float(_h_n - 1):
		return ray_height_exact(x, z)
	var ix := int(fx)
	var iz := int(fz)
	var tx := fx - float(ix)
	var tz := fz - float(iz)
	var y00 := _sample_grid(ix, iz)
	var y10 := _sample_grid(ix + 1, iz)
	var y01 := _sample_grid(ix, iz + 1)
	var y11 := _sample_grid(ix + 1, iz + 1)
	return lerpf(lerpf(y00, y10, tx), lerpf(y01, y11, tx), tz)

func surface_at(x: float, z: float) -> Dictionary:
	var y := ray_height(x, z)
	var e := 0.14
	var nrm := Vector3(-(ray_height(x + e, z) - y), e, -(ray_height(x, z + e) - y)).normalized()
	return {"pos": Vector3(x, y, z), "nrm": nrm}

func sample_rock_surface(rng: SeededRNG, cx: float, cz: float, radius: float, min_above: float, min_nrm_y: float, fallback_rocks: Array) -> Dictionary:
	for _t in range(140):
		var a := rng.r(0.0, TAU)
		var rad := sqrt(rng.next_float()) * radius
		var x := cx + cos(a) * rad
		var z := cz + sin(a) * rad
		if ray_height(x, z) - float(_floor_fn.call(x, z)) > min_above:
			var s := surface_at(x, z)
			if s["nrm"].y >= min_nrm_y:
				return s
	if fallback_rocks.size() > 0:
		var rk: Dictionary = fallback_rocks[rng.randi_range(0, fallback_rocks.size() - 1)]
		var x: float = rk["x"] + rng.r(-0.34, 0.34) * rk["sx"]
		var z: float = rk["z"] + rng.r(-0.34, 0.34) * rk["sz"]
		return surface_at(x, z)
	return surface_at(cx, cz)
