class_name UnderwaterAudio
extends Node

## 全海域共通 プロシージャル海中環境音 (AudioStreamGenerator: 深層うねり＋メタン気泡チャープ＋発光クリスタル倍音)

const MIX_RATE := 22050.0

var _player: AudioStreamPlayer
var _playback: AudioStreamGeneratorPlayback
var _enabled: bool = false
var _gain: float = 0.0
var _target_gain: float = 0.0

var _brown_l: float = 0.0
var _brown_r: float = 0.0
var _lp_l: float = 0.0
var _lp_r: float = 0.0
var _sample_idx: int = 0

var _voices: Array[Dictionary] = []
var _next_event_time: float = 0.8
var _rng := RandomNumberGenerator.new()

func _ready() -> void:
	_rng.seed = 20261213
	_player = AudioStreamPlayer.new()
	var gen := AudioStreamGenerator.new()
	gen.mix_rate = MIX_RATE
	gen.buffer_length = 0.25
	_player.stream = gen
	add_child(_player)


func set_sound_enabled(on: bool) -> void:
	_enabled = on
	_target_gain = 0.65 if on else 0.0
	if on and not _player.playing:
		_player.play()
		_playback = _player.get_stream_playback() as AudioStreamGeneratorPlayback


func is_sound_enabled() -> bool:
	return _enabled


func _process(delta: float) -> void:
	if _playback == null:
		return
	var k := 1.0 - exp(-delta * 2.2)
	_gain = lerpf(_gain, _target_gain, k)
	if not _enabled and _gain < 0.002:
		if _player.playing:
			_player.stop()
			_playback = null
		return

	var frames := _playback.get_frames_available()
	if frames <= 0:
		return

	var inv_sr := 1.0 / MIX_RATE
	for _i in range(frames):
		var t := float(_sample_idx) * inv_sr
		_sample_idx += 1

		# 1. 深層水のステレオブラウンノイズ + 低周波LFOローパス
		_brown_l = (_brown_l + 0.020 * _rng.randf_range(-1.0, 1.0)) / 1.020
		_brown_r = (_brown_r + 0.020 * _rng.randf_range(-1.0, 1.0)) / 1.020
		var cutoff := 165.0 + 65.0 * sin(TAU * 0.042 * t)
		var alpha := clampf(TAU * cutoff * inv_sr, 0.005, 0.35)
		_lp_l += alpha * (_brown_l * 2.8 - _lp_l)
		_lp_r += alpha * (_brown_r * 2.8 - _lp_r)
		var out_l := _lp_l * 0.56
		var out_r := _lp_r * 0.56

		# 2. 冷水湧出帯の気泡チャープ & 生物発光ハーモニクス
		if t >= _next_event_time:
			_next_event_time = t + _rng.randf_range(1.1, 3.4)
			if _voices.size() < 4:
				if _rng.randf() < 0.55:
					var f0 := _rng.randf_range(180.0, 460.0)
					_voices.append({
						"age": 0.0,
						"dur": 0.24,
						"f0": f0,
						"f1": f0 * _rng.randf_range(1.4, 2.0),
						"amp": _rng.randf_range(0.025, 0.050),
						"pan": _rng.randf_range(-0.75, 0.75),
						"phase": 0.0,
					})
				else:
					var f_c := _rng.randf_range(440.0, 880.0)
					_voices.append({
						"age": 0.0,
						"dur": 1.85,
						"f0": f_c,
						"f1": f_c * 1.01,
						"amp": 0.022,
						"pan": _rng.randf_range(-0.65, 0.65),
						"phase": 0.0,
					})

		var vi := _voices.size() - 1
		while vi >= 0:
			var v: Dictionary = _voices[vi]
			var age: float = float(v["age"]) + inv_sr
			var dur: float = float(v["dur"])
			if age >= dur:
				_voices.remove_at(vi)
				vi -= 1
				continue
			var u := age / dur
			var freq := lerpf(float(v["f0"]), float(v["f1"]), u)
			var ph := float(v["phase"]) + TAU * freq * inv_sr
			v["age"] = age
			v["phase"] = ph
			var env := sin(minf(1.0, u / 0.18) * PI * 0.5) * exp(-u * 3.4)
			var s := sin(ph) * float(v["amp"]) * env
			var pan := float(v["pan"])
			out_l += s * (0.5 - pan * 0.45)
			out_r += s * (0.5 + pan * 0.45)
			vi -= 1

		_playback.push_frame(Vector2(clampf(out_l * _gain, -0.95, 0.95), clampf(out_r * _gain, -0.95, 0.95)))
