extends Node
## Settings, high scores and statistics. Autoload "Store".

var path := "user://save.json"
var data := {}

const DEFAULTS := {
	"settings": {"music": 0.6, "sfx": 0.8, "vibration": true, "sensitivity": 1.0, "high_graphics": true},
	"stats": {"played": 0, "wins": 0, "losses": 0, "goals": 0, "passes": 0, "saves": 0, "captures": 0, "hits": 0},
	"high_scores": [],
	"history": [],
}

func _ready() -> void:
	load_data()

func load_data() -> void:
	data = DEFAULTS.duplicate(true)
	if not FileAccess.file_exists(path):
		return
	var json := JSON.new()
	if json.parse(FileAccess.get_file_as_string(path)) != OK or not json.data is Dictionary:
		push_warning("Save file unreadable, using defaults")
		return
	var loaded: Dictionary = json.data
	for section in ["settings", "stats"]:
		var got = loaded.get(section)
		if not got is Dictionary:
			continue
		for key in data[section]:
			var def = data[section][key]
			var v = got.get(key)
			if def is bool and v is bool:
				data[section][key] = v
			elif not def is bool and (v is float or v is int):
				data[section][key] = v
	for list in ["high_scores", "history"]:
		if loaded.get(list) is Array:
			data[list] = loaded[list].filter(func(e): return e is Dictionary and e.has("for") and e.has("against"))
	for key in ["music", "sfx"]:
		data.settings[key] = clamp(data.settings[key], 0.0, 1.0)
	data.settings.sensitivity = clamp(data.settings.sensitivity, 0.5, 1.8)

func save() -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(data))

func get_setting(key: String):
	return data.settings[key]

func set_setting(key: String, value) -> void:
	data.settings[key] = value
	save()

func record_match(mine: int, theirs: int, team: int, difficulty: int, stats: Dictionary) -> void:
	data.stats.played += 1
	if mine > theirs:
		data.stats.wins += 1
	else:
		data.stats.losses += 1
	for key in stats:
		if data.stats.has(key):
			data.stats[key] += stats[key]
	var entry := {"for": mine, "against": theirs, "team": team, "difficulty": difficulty, "date": Time.get_date_string_from_system()}
	data.history.push_front(entry)
	data.history = data.history.slice(0, 10)
	data.high_scores.append(entry)
	data.high_scores.sort_custom(func(a, b): return a["for"] - a["against"] > b["for"] - b["against"] if a["for"] == b["for"] else a["for"] > b["for"])
	data.high_scores = data.high_scores.slice(0, 5)
	save()
