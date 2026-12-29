class_name Profile
extends RefCounted
## Character looks: the saved player profile and the AI squads.

const SEXES := ["Male", "Female"]
const HAIR_NAMES := [["Cropped", "Side sweep", "Tousled", "Curls"], ["Long", "Ponytail", "Bob", "Braid"]]
const HAIR_COLOR_NAMES := ["Black", "Brown", "Auburn", "Blonde"]
const HAIR_COLORS := [Color(0.035, 0.028, 0.025), Color(0.17, 0.09, 0.045), Color(0.38, 0.11, 0.035), Color(0.66, 0.47, 0.2)]
const SKIN_NAMES := ["Fair", "Warm", "Brown", "Deep"]
## multipliers on the light CC0 skin texture
const SKINS := [Color(0.8, 0.7, 0.64), Color(0.72, 0.56, 0.45), Color(0.52, 0.36, 0.26), Color(0.33, 0.22, 0.17)]
const FIRST := ["Rowan", "Isla", "Callum", "Maren", "Tobias", "Elowen", "Idris", "Freya", "Ansel", "Nia", "Piers", "Selah", "Corin", "Wren"]
const LAST := ["Ashdown", "Mercer", "Thorne", "Vale", "Hollis", "Brightwater", "Kettle", "Orme", "Sable", "Fenwick", "Larkin", "Quill", "Hargrave", "Sorrel"]

static func look(r: Sim.Rider, mine: bool) -> Dictionary:
	if mine:
		return Store.data.profile
	var n := r.team * 7 + r.slot
	return {"sex": n % 2, "hair": (n / 2 + r.team) % 4, "hair_color": (n * 3 + 1) % 4, "skin": [0, 1, 0, 2, 1, 3, 0][(n * 5) % 7], "number": 11 if r.team == 0 and r.slot + 2 == int(Store.data.profile.number) else r.slot + 2}

static func full_name(r: Sim.Rider, mine: bool) -> String:
	if mine:
		var own := ("%s %s" % [Store.data.profile.first, Store.data.profile.last]).strip_edges()
		if own != "":
			return own
	var n := r.team * 7 + r.slot
	return "%s %s" % [FIRST[n], LAST[(n * 5 + 3) % LAST.size()]]
