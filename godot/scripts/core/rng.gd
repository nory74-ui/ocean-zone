class_name SeededRNG
extends RefCounted

## 決定論的シード乱数ジェネレータ (各海域の再現性を担保)

var _rng: RandomNumberGenerator

func _init(seed_val: int = 20261201) -> void:
	_rng = RandomNumberGenerator.new()
	_rng.seed = seed_val

func next_float() -> float:
	return _rng.randf()

func r(a: float, b: float) -> float:
	return _rng.randf_range(a, b)

func randi_range(a: int, b: int) -> int:
	return _rng.randi_range(a, b)
