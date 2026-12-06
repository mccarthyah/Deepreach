class_name SynthAudio
extends Node
## Original procedural sound cues synthesized at startup as 16-bit PCM WAVs.
## No external audio files or third-party samples are used.

const MIX_RATE := 22050
const VOICES := 8

var muted: bool = false
var master_volume: float = 0.8
var _playback_enabled: bool = true
var _streams: Dictionary = {}
var _players: Array[AudioStreamPlayer] = []
var _voice_cursor: int = 0
var _cutter_player: AudioStreamPlayer
var _cutter_level: float = 0.0

func _ready() -> void:
	# Headless runs still synthesize and validate all WAV buffers, but skip
	# starting playbacks on the dummy audio driver.
	_playback_enabled = DisplayServer.get_name() != "headless"
	for i in range(VOICES):
		var player := AudioStreamPlayer.new()
		player.volume_db = -9.0
		add_child(player)
		_players.append(player)
	_cutter_player = AudioStreamPlayer.new()
	_cutter_player.volume_db = -80.0
	add_child(_cutter_player)
	_synthesize()

func _synthesize() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 90210

	_streams[&"pickup"] = _render(0.26, func(t: float, _d: float) -> float:
		var freq := 659.25 if t < 0.09 else 987.77
		var local := t if t < 0.09 else t - 0.09
		var env := exp(-local * 16.0) * minf(1.0, t * 120.0)
		return (sin(TAU * freq * t) * 0.7 + sin(TAU * freq * 2.0 * t) * 0.2) * env * 0.55
	)
	_streams[&"deliver"] = _render(0.52, func(t: float, _d: float) -> float:
		var notes: Array[float] = [523.25, 659.25, 783.99, 1046.5]
		var idx := mini(3, int(t / 0.11))
		var local := t - float(idx) * 0.11
		var env := exp(-local * 9.0) * minf(1.0, local * 150.0)
		var f := notes[idx]
		return (sin(TAU * f * t) * 0.65 + sin(TAU * f * 1.5 * t) * 0.15) * env * 0.55
	)
	_streams[&"hold_full"] = _render(0.24, func(t: float, _d: float) -> float:
		var local := t if t < 0.12 else t - 0.12
		var env := (1.0 - clampf(local / 0.11, 0.0, 1.0)) * minf(1.0, local * 200.0)
		return (sin(TAU * 233.08 * t) * 0.6 + sin(TAU * 466.16 * t) * 0.25) * env * 0.5
	)
	_streams[&"denied"] = _render(0.14, func(t: float, _d: float) -> float:
		var env := exp(-t * 26.0) * minf(1.0, t * 200.0)
		return sin(TAU * (150.0 - t * 250.0) * t) * env * 0.5
	)
	_streams[&"wall_cut"] = _render(0.22, func(t: float, _d: float) -> float:
		var env := exp(-t * 18.0) * minf(1.0, t * 400.0)
		return (rng.randf_range(-1.0, 1.0) * 0.45 + sin(TAU * 82.0 * t) * 0.55) * env * 0.65
	)
	_streams[&"loadout"] = _render(0.20, func(t: float, d: float) -> float:
		var env := sin(PI * clampf(t / d, 0.0, 1.0))
		return sin(TAU * (320.0 * t + 900.0 * t * t)) * env * 0.45
	)
	_streams[&"warning"] = _render(0.34, func(t: float, _d: float) -> float:
		var env := exp(-t * 10.0) * minf(1.0, t * 100.0)
		return sin(TAU * 440.0 * t) * env * 0.42
	)
	_streams[&"victory"] = _render(1.05, func(t: float, _d: float) -> float:
		var notes: Array[float] = [523.25, 659.25, 783.99, 1046.5, 1318.5]
		var idx := mini(4, int(t / 0.16))
		var local := t - float(idx) * 0.16
		var env := exp(-local * 5.5) * minf(1.0, local * 120.0)
		var f := notes[idx]
		return (sin(TAU * f * t) * 0.6 + sin(TAU * f * 2.0 * t) * 0.2 + sin(TAU * f * 0.5 * t) * 0.2) * env * 0.5
	)
	_streams[&"defeat"] = _render(0.95, func(t: float, d: float) -> float:
		var env := (1.0 - clampf(t / d, 0.0, 1.0)) * minf(1.0, t * 40.0)
		return (sin(TAU * (260.0 * t - 85.0 * t * t)) * 0.6 + sin(TAU * 55.0 * t) * 0.3) * env * 0.55
	)
	_streams[&"ui"] = _render(0.06, func(t: float, _d: float) -> float:
		return sin(TAU * 880.0 * t) * exp(-t * 70.0) * 0.35
	)
	_streams[&"sonar"] = _render(0.55, func(t: float, _d: float) -> float:
		var echo := exp(-t * 7.5) + (0.35 * exp(-(t - 0.22) * 12.0) if t > 0.22 else 0.0)
		return sin(TAU * (980.0 - 320.0 * t) * t) * echo * minf(1.0, t * 160.0) * 0.40
	)
	_streams[&"surge"] = _render(0.70, func(t: float, d: float) -> float:
		var env := sin(PI * clampf(t / d, 0.0, 1.0))
		var pulse := 0.65 + 0.35 * sin(TAU * 6.0 * t)
		return (sin(TAU * (72.0 * t + 45.0 * t * t)) * 0.6 + sin(TAU * 310.0 * t) * 0.25) * env * pulse * 0.55
	)
	_streams[&"pod_pop"] = _render(0.30, func(t: float, _d: float) -> float:
		var env := exp(-t * 14.0) * minf(1.0, t * 500.0)
		return (sin(TAU * (180.0 - 220.0 * t) * t) * 0.65 + rng.randf_range(-1.0, 1.0) * 0.35) * env * 0.6
	)
	_streams[&"pod_safe"] = _render(0.30, func(t: float, _d: float) -> float:
		var env := exp(-t * 11.0) * minf(1.0, t * 120.0)
		return (sin(TAU * 1046.5 * t) * 0.5 + sin(TAU * 1568.0 * t) * 0.3) * env * 0.38
	)
	_streams[&"boon"] = _render(0.42, func(t: float, _d: float) -> float:
		var notes: Array[float] = [587.33, 880.0, 1174.66]
		var idx := mini(2, int(t / 0.10))
		var local := t - float(idx) * 0.10
		var f := notes[idx]
		return sin(TAU * f * t) * exp(-local * 9.0) * minf(1.0, local * 140.0) * 0.48
	)
	_streams[&"star"] = _render(0.36, func(t: float, _d: float) -> float:
		var f := 1318.5 if t < 0.12 else 1760.0
		var local := t if t < 0.12 else t - 0.12
		return (sin(TAU * f * t) * 0.6 + sin(TAU * f * 2.01 * t) * 0.2) * exp(-local * 10.0) * minf(1.0, local * 150.0) * 0.42
	)

	var loop := _render(0.25, func(t: float, _d: float) -> float:
		return (
			sin(TAU * 24.0 * t) * 0.35
			+ sin(TAU * 48.0 * t) * 0.18
			+ sin(TAU * 73.0 * t) * 0.10
		) * 0.5
	)
	loop.loop_mode = AudioStreamWAV.LOOP_FORWARD
	loop.loop_begin = 0
	loop.loop_end = int(0.25 * MIX_RATE)
	_streams[&"cutter_loop"] = loop
	_cutter_player.stream = loop
	if _playback_enabled:
		_cutter_player.play()

func _master_db() -> float:
	return linear_to_db(maxf(0.001, clampf(master_volume, 0.0, 1.0)))

func play(cue: StringName, volume_db: float = 0.0) -> void:
	if muted or not _playback_enabled or not _streams.has(cue) or _players.is_empty():
		return
	var player := _players[_voice_cursor]
	_voice_cursor = (_voice_cursor + 1) % _players.size()
	player.stream = _streams[cue]
	player.volume_db = -9.0 + volume_db + _master_db()
	player.play()

func set_cutter_active(active: bool) -> void:
	_cutter_level = 1.0 if active else 0.0

func stream_count() -> int:
	return _streams.size()

func set_master_volume(value: float) -> void:
	master_volume = clampf(value, 0.0, 1.0)

func set_muted(value: bool) -> void:
	muted = value
	if muted:
		for player in _players:
			player.stop()
		_cutter_player.volume_db = -80.0

func _process(delta: float) -> void:
	if _cutter_player == null:
		return
	if muted:
		_cutter_player.volume_db = -80.0
		return
	var target := (-16.0 + _master_db()) if _cutter_level > 0.5 else -80.0
	_cutter_player.volume_db = move_toward(_cutter_player.volume_db, target, delta * 90.0)

func _exit_tree() -> void:
	for player in _players:
		player.stop()
		player.stream = null
	_players.clear()
	if _cutter_player != null:
		_cutter_player.stop()
		_cutter_player.stream = null
	_cutter_player = null
	_streams.clear()

func _render(duration: float, sample_fn: Callable) -> AudioStreamWAV:
	var frames := int(duration * MIX_RATE)
	var data := PackedByteArray()
	data.resize(frames * 2)
	for i in range(frames):
		var t := float(i) / float(MIX_RATE)
		var value: float = clampf(float(sample_fn.call(t, duration)), -1.0, 1.0)
		data.encode_s16(i * 2, int(value * 32767.0))
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = MIX_RATE
	wav.stereo = false
	wav.data = data
	return wav
