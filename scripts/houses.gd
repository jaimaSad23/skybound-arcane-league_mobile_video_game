class_name Houses
extends RefCounted
## The one place house names and colours live. Side 0 is the player's house, side 1 the opponent.

const ALL := [
	{"name": "Gryffindor", "primary": Color(0.43, 0.035, 0.05), "trim": Color(0.82, 0.62, 0.2), "metal": true, "ui": Color(0.86, 0.22, 0.2)},
	{"name": "Slytherin", "primary": Color(0.025, 0.2, 0.12), "trim": Color(0.68, 0.71, 0.73), "metal": true, "ui": Color(0.24, 0.68, 0.43)},
	{"name": "Ravenclaw", "primary": Color(0.05, 0.1, 0.32), "trim": Color(0.6, 0.4, 0.22), "metal": true, "ui": Color(0.36, 0.55, 0.95)},
	{"name": "Hufflepuff", "primary": Color(0.8, 0.57, 0.04), "trim": Color(0.05, 0.045, 0.04), "metal": false, "ui": Color(0.95, 0.76, 0.2)},
]
const BROOMS := [
	["Oakwind", "Seasoned oak, gilt ferrules and a full birch head."],
	["Nightthorn", "Ebonised long handle, silver fittings, swept tail."],
	["Emberleaf", "Twisted ash with gold spiral inlay and a broad brush."],
]

static var current := [0, 1]

static func get_side(side: int) -> Dictionary:
	return ALL[current[side]]
