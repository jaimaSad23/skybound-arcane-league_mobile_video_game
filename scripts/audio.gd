extends Node
## Original synthesized sounds and music. Autoload "Audio".

const RATE := 22050
var sounds := {}
var players: Array[AudioStreamPlayer] = []
var music: AudioStreamPlayer
var wind: AudioStreamPlayer
var _next := 0

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	for bus in ["Music", "SFX"]:
		AudioServer.add_bus()
		AudioServer.set_bus_name(AudioServer.bus_count - 1, bus)
	# name: [duration, start_hz, end_hz, noise_mix, volume]
	var defs := {
		"click": [0.07, 900, 1200, 0.0, 0.5], "boost": [0.5, 120, 340, 0.8, 0.35],
		"pass": [0.18, 300, 620, 0.3, 0.45], "shoot": [0.3, 520, 160, 0.4, 0.55],
		"catch": [0.1, 420, 300, 0.2, 0.45], "bump": [0.14, 140, 70, 0.6, 0.5],
		"hit": [0.35, 220, 60, 0.6, 0.7], "strike": [0.25, 700, 180, 0.5, 0.6],
		"dodge": [0.2, 250, 700, 0.9, 0.3], "count": [0.12, 660, 660, 0.0, 0.5],
	}
	for n in defs:
		var d: Array = defs[n]
		sounds[n] = _sweep(d[0], d[1], d[2], d[3], d[4])
	sounds["goal"] = _notes([523, 659, 784, 1047], 0.11, 0.5)
	sounds["victory"] = _notes([523, 523, 659, 784, 659, 784, 1047], 0.15, 0.5)
	sounds["defeat"] = _notes([392, 349, 311, 262], 0.22, 0.45)
	sounds["wisp"] = _notes([1319, 1568, 1760, 2093, 1760, 2093], 0.07, 0.35)
	for i in 8:
		var p := AudioStreamPlayer.new()
		p.bus = "SFX"
		add_child(p)
		players.append(p)
	music = AudioStreamPlayer.new()
	music.bus = "Music"
	# original modal loop
	music.stream = _notes([220, 330, 440, 330, 262, 392, 523, 392, 196, 294, 392, 294, 247, 370, 494, 370], 0.34, 0.16)
	_loop(music.stream)
	add_child(music)
	music.play()
	wind = AudioStreamPlayer.new()
	wind.bus = "SFX"
	wind.stream = _sweep(3.0, 80, 80, 1.0, 0.05, false)
	_loop(wind.stream)
	add_child(wind)
	wind.play()
	apply_volumes()

func apply_volumes() -> void:
	for pair in [["Music", "music"], ["SFX", "sfx"]]:
		var i := AudioServer.get_bus_index(pair[0])
		var v: float = Store.get_setting(pair[1])
		AudioServer.set_bus_volume_db(i, linear_to_db(max(v, 0.0001)))
		AudioServer.set_bus_mute(i, v <= 0.01)

func play(n: String) -> void:
	if not sounds.has(n):
		return
	_next = (_next + 1) % players.size()
	players[_next].stream = sounds[n]
	players[_next].play()

func _wav(bytes: PackedByteArray) -> AudioStreamWAV:
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = RATE
	w.data = bytes
	return w

func _loop(w: AudioStreamWAV) -> void:
	w.loop_mode = AudioStreamWAV.LOOP_FORWARD
	w.loop_end = w.data.size() / 2

func _sweep(dur: float, f0: float, f1: float, noise: float, vol: float, fade := true) -> AudioStreamWAV:
	var n := int(dur * RATE)
	var out := PackedByteArray()
	out.resize(n * 2)
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var phase := 0.0
	var low := 0.0
	for i in n:
		var k := float(i) / n
		phase += TAU * lerpf(f0, f1, k) / RATE
		low = lerpf(low, rng.randf_range(-1, 1), 0.12)
		var env := minf(1.0, i / 200.0) * (1.0 - k) if fade else 1.0
		var s := (sin(phase) * (1.0 - noise) + low * noise * 2.0) * env * vol
		out.encode_s16(i * 2, int(clampf(s, -1, 1) * 32000))
	return _wav(out)

func _notes(freqs: Array, each: float, vol: float) -> AudioStreamWAV:
	var n := int(each * RATE)
	var out := PackedByteArray()
	out.resize(n * freqs.size() * 2)
	var at := 0
	for f in freqs:
		for i in n:
			var t := float(i) / RATE
			var env := minf(1.0, i / 150.0) * pow(1.0 - float(i) / n, 1.5)
			var s: float = (sin(TAU * f * t) + 0.3 * sin(TAU * f * 2.0 * t)) * env * vol
			out.encode_s16(at, int(clampf(s, -1, 1) * 32000))
			at += 2
	return _wav(out)
