extends Node
## Settings, high scores and statistics. Autoload "Store".

var path := "user://save.json"
var data := {}

const DEFAULTS := {
	"settings": {"music": 0.6, "sfx": 0.8, "vibration": true, "sensitivity": 1.0, "quality": 1, "house": 0, "rival": 1, "broom": 0, "controls": 0},
	"stats": {"played": 0, "wins": 0, "losses": 0, "goals": 0, "passes": 0, "saves": 0, "captures": 0, "hits": 0, "my_passes": 0, "my_intercepts": 0},
	"profile": {"created": false, "first": "", "last": "", "sex": 0, "hair": 0, "hair_color": 1, "skin": 0, "number": 7},
	"high_scores": [],
	"history": [],
	"achievements": {}, # id -> date unlocked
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
	for section in ["settings", "stats", "profile"]:
		var got = loaded.get(section)
		if not got is Dictionary:
			continue
		for key in data[section]:
			var def = data[section][key]
			var v = got.get(key)
			if def is bool and v is bool:
				data[section][key] = v
			elif def is String and v is String:
				data[section][key] = v.left(14)
			elif (def is int or def is float) and (v is float or v is int):
				data[section][key] = v
	for list in ["high_scores", "history"]:
		if loaded.get(list) is Array:
			data[list] = loaded[list].filter(func(e): return e is Dictionary and e.has("for") and e.has("against"))
	if loaded.get("achievements") is Dictionary:
		for id in loaded.achievements:
			if not Achievements.info(str(id)).is_empty():
				data.achievements[str(id)] = str(loaded.achievements[id])
	for key in ["music", "sfx"]:
		data.settings[key] = clamp(data.settings[key], 0.0, 1.0)
	data.settings.sensitivity = clamp(data.settings.sensitivity, 0.5, 1.8)
	for pair in [["quality", 2], ["house", 3], ["rival", 3], ["broom", 2], ["controls", 1]]:
		data.settings[pair[0]] = clampi(int(data.settings[pair[0]]), 0, pair[1])
	for pair in [["sex", 1], ["hair", 3], ["hair_color", 3], ["skin", 3], ["number", 99]]:
		data.profile[pair[0]] = clampi(int(data.profile[pair[0]]), 0, pair[1])
	if data.settings.rival == data.settings.house:
		data.settings.rival = (int(data.settings.house) + 1) % 4

func save() -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(data))

func get_setting(key: String):
	return data.settings[key]

func set_setting(key: String, value) -> void:
	data.settings[key] = value
	save()

func save_profile(profile: Dictionary, house: int, broom: int) -> void:
	data.profile = profile.duplicate()
	data.profile.created = true
	data.settings.house = house
	data.settings.broom = broom
	if data.settings.rival == house:
		data.settings.rival = (house + 1) % 4
	save()

## Permanent, and true only the first time.
func unlock(id: String) -> bool:
	if data.achievements.has(id) or Achievements.info(id).is_empty():
		return false
	data.achievements[id] = Time.get_date_string_from_system()
	save()
	return true

func count(stat: String) -> void:
	data.stats[stat] += 1
	save()

func record_match(mine: int, theirs: int, team: int, difficulty: int, stats: Dictionary, won := mine > theirs) -> void:
	data.stats.played += 1
	if won:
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
