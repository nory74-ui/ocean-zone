class_name AbyssalAudioV2
extends Node

## 駿河湾深海 ROV ハイドロフォン・マルチレイヤー環境音 (Godot 4.8 AudioStreamGenerator)
## 1. 深海静水圧アンビエンス (サブベース共鳴 + 深層ブラウンノイズ)
## 2. 深層海流ローパスウォッシュ (深度連動カットオフ変調)
## 3. 冷水湧出帯メタン気泡レゾナンス (Minnaert周波数チャープ + 近接度連動)
## 4. ROV 電動スラスター微振動 (移動速度・旋回速度に連動する低周波ハム + キャビテーション)

const MIX_RATE := 24000.0
const MAX_VOICES := 10

var _player: AudioStreamPlayer
var _playback: AudioStreamGeneratorPlayback
var _enabled: bool = false
var _master_volume: float = 0.72
var _gain: float = 0.0
var _target_gain: float = 0.0

# テレメトリ連動パラメータ (カメラ/シーンから毎フレーム更新)
var _camera_rig: Node = null
var _depth_m: float = 340.0
var _depth_norm: float = 0.25 # 0.0 (220m) .. 1.0 (850m)
var _rov_speed: float = 0.0
var _angular_speed: float = 0.0
var _seep_proximity: float = 0.0

# スムージング済みDSP状態
var _smooth_depth: float = 0.25
var _smooth_thruster: float = 0.0
var _smooth_seep: float = 0.0

# ノイズ・フィルタ内部状態 (ステレオ)
var _brown_l: float = 0.0
var _brown_r: float = 0.0
var _lp1_l: float = 0.0
var _lp1_r: float = 0.0
var _lp2_l: float = 0.0
var _lp2_r: float = 0.0
var _sub_l: float = 0.0
var _sub_r: float = 0.0
var _cav_l: float = 0.0
var _cav_r: float = 0.0

# オシレータ位相
var _sample_idx: int = 0
var _thruster_ph1: float = 0.0
var _thruster_ph2: float = 0.0
var _pressure_ph: float = 0.0

# 気泡・単発ハイドロフォンイベントボイス
var _voices: Array[Dictionary] = []
var _next_bubble_time: float = 0.45
var _next_deep_creak_time: float = 3.2
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	_rng.seed = 20261214
	_player = AudioStreamPlayer.new()
	_player.name = "HydrophoneStreamPlayer"
	var gen := AudioStreamGenerator.new()
	gen.mix_rate = MIX_RATE
	gen.buffer_length = 0.22
	_player.stream = gen
	add_child(_player)


func setup(camera_rig: Node) -> void:
	## SurugaV2Controller からの自動ワイヤリング用
	_camera_rig = camera_rig


func set_sound_enabled(enabled: bool) -> void:
	_enabled = enabled
	_target_gain = _master_volume if enabled else 0.0
	if enabled and _player != null:
		if not _player.playing:
			_player.play()
		_playback = _player.get_stream_playback() as AudioStreamGeneratorPlayback


func is_sound_enabled() -> bool:
	return _enabled


func set_master_volume(vol: float) -> void:
	_master_volume = clampf(vol, 0.0, 1.0)
	if _enabled:
		_target_gain = _master_volume


func update_telemetry(depth_m: float, rov_speed: float, seep_proximity: float = 0.0, angular_speed: float = 0.0) -> void:
	_depth_m = clampf(depth_m, 120.0, 1400.0)
	_depth_norm = clampf((_depth_m - 220.0) / 630.0, 0.0, 1.0)
	_rov_speed = maxf(0.0, rov_speed)
	_angular_speed = maxf(0.0, angular_speed)
	_seep_proximity = clampf(seep_proximity, 0.0, 1.0)


func trigger_focus_ping() -> void:
	## 生物フォーカス切替時のごく控えめなハイドロフォン・リレー確認音
	if not _enabled or _playback == null:
		return
	if _voices.size() >= MAX_VOICES:
		return
	_voices.append({
		"type": "relay",
		"age": 0.0,
		"dur": 0.16,
		"f0": 720.0,
		"f1": 660.0,
		"amp": 0.018,
		"pan": 0.0,
		"phase": 0.0,
	})


func _process(delta: float) -> void:
	if _camera_rig != null and is_instance_valid(_camera_rig):
		var d_m: float = float(_camera_rig.call("get_depth_meters")) if _camera_rig.has_method("get_depth_meters") else _depth_m
		var spd: float = float(_camera_rig.call("get_speed_mps")) if _camera_rig.has_method("get_speed_mps") else 0.0
		var seep_p: float = float(_camera_rig.call("get_seep_proximity")) if _camera_rig.has_method("get_seep_proximity") else 0.0
		var ang: float = float(_camera_rig.call("get_angular_speed")) if _camera_rig.has_method("get_angular_speed") else 0.0
		update_telemetry(d_m, spd, seep_p, ang)

	if _playback == null:
		return

	var dt := minf(delta, 0.1)
	var fade_k := 1.0 - exp(-dt * 2.8)
	_gain = lerpf(_gain, _target_gain, fade_k)

	if not _enabled and _gain < 0.002:
		if _player.playing:
			_player.stop()
		_playback = null
		return

	var param_k := 1.0 - exp(-dt * 3.5)
	_smooth_depth = lerpf(_smooth_depth, _depth_norm, param_k)
	_smooth_seep = lerpf(_smooth_seep, _seep_proximity, param_k)
	var target_thruster := clampf(_rov_speed * 0.14 + _angular_speed * 0.22, 0.0, 1.0)
	_smooth_thruster = lerpf(_smooth_thruster, target_thruster, 1.0 - exp(-dt * 4.5))

	var frames := _playback.get_frames_available()
	if frames <= 0:
		return

	var inv_sr := 1.0 / MIX_RATE
	var depth_d := _smooth_depth
	var seep_p := _smooth_seep
	var thrust := _smooth_thruster

	for _i in range(frames):
		var t := float(_sample_idx) * inv_sr
		_sample_idx += 1

		# ── 1. 深海静水圧アンビエンス & 海流ローパスウォッシュ ──
		var wn_l := _rng.randf_range(-1.0, 1.0)
		var wn_r := _rng.randf_range(-1.0, 1.0)
		_brown_l = (_brown_l + 0.018 * wn_l) / 1.018
		_brown_r = (_brown_r + 0.018 * wn_r) / 1.018

		# 深いほど高域が減衰し重厚な圧力音になる
		var base_cut := lerpf(195.0, 92.0, depth_d)
		var lfo_swell := sin(TAU * 0.037 * t) * 34.0 + sin(TAU * 0.083 * t + 1.1) * 16.0
		var cutoff := maxf(48.0, base_cut + lfo_swell)
		var alpha := clampf(TAU * cutoff * inv_sr, 0.004, 0.28)
		_lp1_l += alpha * (_brown_l * 3.1 - _lp1_l)
		_lp1_r += alpha * (_brown_r * 3.1 - _lp1_r)
		# 2段目カスケードLPFで滑らかな水中減衰カーブ
		_lp2_l += alpha * 1.35 * (_lp1_l - _lp2_l)
		_lp2_r += alpha * 1.35 * (_lp1_r - _lp2_r)

		# 超低周波の静水圧うねり (30〜46Hz)
		var sub_alpha := clampf(TAU * 42.0 * inv_sr, 0.002, 0.06)
		_sub_l += sub_alpha * (_brown_l * 4.2 - _sub_l)
		_sub_r += sub_alpha * (_brown_r * 4.2 - _sub_r)
		var pressure_freq := lerpf(36.0, 29.0, depth_d) + sin(TAU * 0.05 * t) * 1.6
		_pressure_ph = fmod(_pressure_ph + TAU * pressure_freq * inv_sr, TAU)
		var pressure_drone := sin(_pressure_ph) * (0.032 + depth_d * 0.028)

		var out_l := _lp2_l * 0.50 + _sub_l * (0.28 + depth_d * 0.16) + pressure_drone
		var out_r := _lp2_r * 0.50 + _sub_r * (0.28 + depth_d * 0.16) + pressure_drone * 0.96

		# ── 2. ROV 電動スラスター微振動 (移動・旋回時のみ緩やかに立ち上がる) ──
		if thrust > 0.004:
			var t_f1 := 96.0 + thrust * 38.0 + sin(TAU * 0.7 * t) * 1.4
			var t_f2 := t_f1 * 2.015
			_thruster_ph1 = fmod(_thruster_ph1 + TAU * t_f1 * inv_sr, TAU)
			_thruster_ph2 = fmod(_thruster_ph2 + TAU * t_f2 * inv_sr, TAU)
			var motor_hum := (sin(_thruster_ph1) * 0.65 + sin(_thruster_ph2) * 0.35) * thrust * 0.048
			# スラスター水流キャビテーション (帯域制限ノイズ)
			var cav_alpha := clampf(TAU * (220.0 + thrust * 240.0) * inv_sr, 0.01, 0.32)
			_cav_l += cav_alpha * (wn_l * 0.25 - _cav_l)
			_cav_r += cav_alpha * (wn_r * 0.25 - _cav_r)
			var cav_amp := thrust * thrust * 0.18
			out_l += motor_hum + _cav_l * cav_amp
			out_r += motor_hum * 0.94 + _cav_r * cav_amp

		# ── 3. 冷水湧出帯メタン気泡レゾナンス (近接度に応じて頻度・音量が上昇) ──
		if t >= _next_bubble_time:
			var min_wait := lerpf(1.45, 0.16, seep_p)
			var max_wait := lerpf(3.40, 0.52, seep_p)
			_next_bubble_time = t + _rng.randf_range(min_wait, max_wait)
			if _voices.size() < MAX_VOICES:
				var f0 := _rng.randf_range(210.0, 560.0)
				var is_cluster := seep_p > 0.35 and _rng.randf() < 0.65
				_voices.append({
					"type": "bubble",
					"age": 0.0,
					"dur": _rng.randf_range(0.09, 0.24) if is_cluster else _rng.randf_range(0.18, 0.34),
					"f0": f0,
					"f1": f0 * _rng.randf_range(1.45, 2.25),
					"amp": _rng.randf_range(0.018, 0.044) * (0.45 + seep_p * 0.95),
					"pan": _rng.randf_range(-0.78, 0.78),
					"phase": 0.0,
				})

		# ── 4. 遠方の深海静水圧クレーク / 生物音響マイクロパルス ──
		if t >= _next_deep_creak_time:
			_next_deep_creak_time = t + _rng.randf_range(4.2, 9.5)
			if _voices.size() < MAX_VOICES:
				var f_base := _rng.randf_range(115.0, 260.0)
				_voices.append({
					"type": "resonance",
					"age": 0.0,
					"dur": _rng.randf_range(1.1, 2.2),
					"f0": f_base,
					"f1": f_base * _rng.randf_range(0.92, 1.06),
					"amp": _rng.randf_range(0.012, 0.024) * (0.65 + depth_d * 0.5),
					"pan": _rng.randf_range(-0.7, 0.7),
					"phase": 0.0,
				})

		# ボイス合成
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
			var vtype: String = str(v["type"])
			var freq: float
			var env: float
			if vtype == "bubble":
				# Minnaert 気泡上昇ピッチカーブ (指数的立ち上がり)
				freq = float(v["f0"]) * pow(float(v["f1"]) / maxf(1.0, float(v["f0"])), u * u)
				env = sin(minf(1.0, u / 0.12) * PI * 0.5) * exp(-u * 4.2)
			elif vtype == "relay":
				freq = lerpf(float(v["f0"]), float(v["f1"]), u)
				env = sin(minf(1.0, u / 0.08) * PI * 0.5) * exp(-u * 5.0)
			else:
				freq = lerpf(float(v["f0"]), float(v["f1"]), u)
				env = sin(minf(1.0, u / 0.25) * PI * 0.5) * exp(-u * 2.6)

			var ph := float(v["phase"]) + TAU * freq * inv_sr
			v["age"] = age
			v["phase"] = ph
			var sample := sin(ph) * float(v["amp"]) * env
			var pan := float(v["pan"])
			out_l += sample * (0.5 - pan * 0.44)
			out_r += sample * (0.5 + pan * 0.44)
			vi -= 1

		# 穏やかなソフトクリップ (tanh近似) でクリップ歪み防止
		var l_sig := clampf(out_l * _gain, -0.92, 0.92)
		var r_sig := clampf(out_r * _gain, -0.92, 0.92)
		_playback.push_frame(Vector2(l_sig, r_sig))
