class_name AudioManager
extends Node
## Procedural SFX: generated AudioStreamWAV tones/noise, pitch-randomised.

var players: Array[AudioStreamPlayer] = []
var streams: Dictionary = {}
var enabled := true

func _ready() -> void:
	for i in 6:
		var p := AudioStreamPlayer.new()
		add_child(p)
		players.append(p)
	streams["bat"] = _tone(180.0, 0.09, 0.9, true)
	streams["bounce"] = _tone(90.0, 0.07, 0.6, true)
	streams["cheer"] = _noise(0.9, 0.5, 900.0)
	streams["wicket"] = _noise(0.7, 0.6, 500.0)
	streams["click"] = _tone(700.0, 0.05, 0.4, false)
	streams["coin"] = _tone(1320.0, 0.16, 0.5, false)
	streams["whoosh"] = _noise(0.25, 0.35, 1600.0)

func _tone(freq: float, dur: float, vol: float, decay: bool) -> AudioStreamWAV:
	var rate := 22050
	var frames := int(rate * dur)
	var data := PackedByteArray()
	data.resize(frames * 2)
	for i in frames:
		var t := float(i) / rate
		var env := exp(-t * 28.0) if decay else (1.0 - t / dur)
		var s := sin(TAU * freq * t) * vol * env
		data.encode_s16(i * 2, int(clampf(s, -1.0, 1.0) * 32000.0))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = rate
	w.data = data
	return w

func _noise(dur: float, vol: float, _cutoff: float) -> AudioStreamWAV:
	var rate := 22050
	var frames := int(rate * dur)
	var data := PackedByteArray()
	data.resize(frames * 2)
	var rng := RandomNumberGenerator.new()
	rng.seed = 42
	var smooth := 0.0
	for i in frames:
		var t := float(i) / dur
		smooth = smooth * 0.82 + rng.randf_range(-1.0, 1.0) * 0.18
		var env := sin(PI * clampf(t, 0.0, 1.0))
		data.encode_s16(i * 2, int(clampf(smooth * 2.4 * vol * env, -1.0, 1.0) * 32000.0))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = rate
	w.data = data
	return w

func play(name: String) -> void:
	if not enabled or not streams.has(name):
		return
	for p in players:
		if not p.playing:
			p.stream = streams[name]
			p.pitch_scale = randf_range(0.92, 1.1)
			p.play()
			return
