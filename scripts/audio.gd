extends Node
## Original synthesized sounds and music. Autoload "Audio".

const RATE := 22050
var sounds := {}
var players: Array[AudioStreamPlayer] = []
var music: AudioStreamPlayer
var music_b: AudioStreamPlayer
var _fade: Tween
var wind: AudioStreamPlayer
var crowd: AudioStreamPlayer
var rush: AudioStreamPlayer
var track := ""
var _next := 0

## Crowd reactions: [variations, quiet time before the same kind again, volume, matters]
const REACTIONS := {
	"goal": [["cheer_1", "cheer_2", "cheer_3"], 1.0, 0.0, true],
	"applause": [["applause_1", "applause_2"], 3.5, -3.0, false],
	"dodge": [["whistle_1", "whistle_2", "applause_2"], 3.0, -5.0, false],
	"save": [["cheer_2", "applause_1", "whistle_1"], 3.0, -3.0, false],
	"close": [["gasp_1", "gasp_2"], 3.0, -2.0, false],
	"chant": [["chant"], 18.0, -9.0, false],
	"wisp": [["gasp_1"], 5.0, 0.0, true],
	"triumph": [["roar"], 2.0, 2.0, true],
}
var voices: Array[AudioStreamPlayer] = []
var _last := {} # kind -> [time, variation]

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
	music = _loop_player("Music", 0.0)
	wind = _loop_player("SFX", -14.0)
	crowd = _loop_player("SFX", -60.0)
	rush = _loop_player("SFX", -60.0)
	wind.stream = _file("wind", true)
	crowd.stream = _file("crowd", true)
	rush.stream = wind.stream
	rush.pitch_scale = 1.9
	for p in [wind, crowd, rush]:
		p.play()
	# recorded and designed effects replace the synthesized placeholders
	for n in ["cheer", "whoosh", "catch", "shoot", "pass", "hit", "bump", "click", "goal", "wisp", "count"]:
		sounds[n] = _file(n, false)
	music_b = _loop_player("Music", -60.0)
	for n in ["achievement", "chime", "chant", "roar"]:
		sounds[n] = _file(n, false)
	for kind in REACTIONS:
		for n: String in REACTIONS[kind][0]:
			sounds[n] = _file(n, false)
	for i in 3:
		voices.append(_loop_player("SFX", 0.0))
	set_music("menu")
	apply_volumes()

func apply_volumes() -> void:
	for pair in [["Music", "music"], ["SFX", "sfx"]]:
		var i := AudioServer.get_bus_index(pair[0])
		var v: float = Store.get_setting(pair[1])
		AudioServer.set_bus_volume_db(i, linear_to_db(max(v, 0.0001)))
		AudioServer.set_bus_mute(i, v <= 0.01)

func _file(n: String, looped: bool) -> AudioStreamWAV:
	var w: AudioStreamWAV = load("res://assets/audio/%s.wav" % n)
	if looped:
		w.loop_mode = AudioStreamWAV.LOOP_FORWARD
		w.loop_end = int(w.get_length() * w.mix_rate)
	return w

func _loop_player(bus: String, db: float) -> AudioStreamPlayer:
	var p := AudioStreamPlayer.new()
	p.bus = bus
	p.volume_db = db
	add_child(p)
	return p

const LOOPS := ["menu", "match", "snitch"]

## Crossfades to a looping cue ("menu", "match", "snitch") or a one-shot ("opening", "victory", "defeat").
func set_music(n: String) -> void:
	if n == track:
		return
	var fade := 0.35 if n in ["opening", "victory", "defeat"] else 1.4
	track = n
	var old := music
	music = music_b
	music_b = old
	music.stream = _file(n, n in LOOPS)
	music.volume_db = -30.0
	music.play()
	if _fade != null:
		_fade.kill()
	_fade = create_tween().set_parallel()
	_fade.tween_property(music, "volume_db", 0.0, fade)
	_fade.tween_property(old, "volume_db", -60.0, fade)
	_fade.chain().tween_callback(old.stop)

## Crowd level and the rush of air follow the match; call every frame.
func atmosphere(in_match: bool, speed: float) -> void:
	var k := clampf((speed - 8.0) / 20.0, 0.0, 1.0)
	rush.volume_db = lerpf(rush.volume_db, linear_to_db(maxf(k * k * 0.55, 0.001)), 0.08)
	crowd.volume_db = lerpf(crowd.volume_db, -13.0 if in_match else -24.0, 0.04)

## Plays one of a kind's variations, never the same twice running, without piling the crowd up.
func react(kind: String) -> bool:
	var r: Array = REACTIONS[kind]
	var now := Time.get_ticks_msec() / 1000.0
	var last: Array = _last.get(kind, [-100.0, ""])
	if now - last[0] < r[1]:
		return false
	var free: Array = voices.filter(func(v): return not v.playing)
	if free.is_empty() and not r[3]:
		return false
	var voice: AudioStreamPlayer = free[0] if not free.is_empty() else voices[randi() % voices.size()]
	var choices: Array = r[0].filter(func(n): return n != last[1] or r[0].size() == 1)
	var pick: String = choices[randi() % choices.size()]
	_last[kind] = [now, pick]
	voice.stream = sounds[pick]
	voice.volume_db = r[2]
	voice.pitch_scale = randf_range(0.95, 1.05)
	voice.play()
	return true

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
