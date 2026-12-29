class_name Achievements
extends RefCounted
## The twelve honours and the conditions that earn them.

const LIST := [
	["first_flight", "First Flight", "Complete your first match"],
	["first_goal", "First Goal", "Score your first goal"],
	["sharp_reflexes", "Sharp Reflexes", "Dodge a Bludger"],
	["team_player", "Team Player", "Complete five passes"],
	["hat_trick", "Hat Trick", "Score three goals in one match"],
	["safe_hands", "Safe Hands", "Make five interceptions"],
	["untouchable", "Untouchable", "Dodge five Bludgers in one match"],
	["golden_catch", "Golden Catch", "Capture the Golden Snitch"],
	["house_champion", "House Champion", "Win your first match"],
	["comeback_king", "Comeback King", "Win after falling behind"],
	["perfect_victory", "Perfect Victory", "Win without conceding a goal"],
	["legendary_rider", "Legendary Rider", "Win ten matches"],
]

static func info(id: String) -> Array:
	for a in LIST:
		if a[0] == id:
			return a
	return []

## Unlocks what the match has earned so far; returns only the new ones.
static func during(sim: Sim) -> Array:
	var m := sim.mine
	var s: Dictionary = Store.data.stats
	return _unlock({
		"first_goal": m.goals >= 1, "sharp_reflexes": m.dodges >= 1, "untouchable": m.dodges >= 5,
		"hat_trick": m.goals >= 3, "team_player": s.my_passes >= 5, "safe_hands": s.my_intercepts >= 5,
		"golden_catch": m.snitch >= 1,
	})

## Call once, after the result has been recorded.
static func at_end(sim: Sim) -> Array:
	var won := sim.winner() == sim.player_team
	return during(sim) + _unlock({
		"first_flight": true, "house_champion": won, "comeback_king": won and sim.trailed,
		"perfect_victory": won and sim.score[1 - sim.player_team] == 0, "legendary_rider": Store.data.stats.wins >= 10,
	})

static func _unlock(met: Dictionary) -> Array:
	return met.keys().filter(func(id): return met[id] and Store.unlock(id))
