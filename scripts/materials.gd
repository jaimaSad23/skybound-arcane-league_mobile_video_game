class_name Mats
extends RefCounted
## PBR materials swapped in by the material names that tools/gen_assets.py assigns.

# name: [texture set, tint, roughness, metallic, triplanar scale]
const DEFS := {
	"cloth": ["linen", Color(0.2, 0.18, 0.19), 0.95, 0.0, 3.0],
	"leather": ["leather", Color(0.95, 0.72, 0.55), 0.7, 0.0, 2.5],
	"leather_dark": ["leather", Color(0.42, 0.31, 0.26), 0.62, 0.0, 3.0],
	"skin": ["", Color(0.76, 0.55, 0.44), 0.6, 0.0, 1.0],
	"hair": ["", Color(0.16, 0.09, 0.05), 0.7, 0.0, 1.0],
	"eye": ["", Color(0.04, 0.03, 0.03), 0.2, 0.0, 1.0],
	"gold": ["metal", Color(1.0, 0.8, 0.45), 0.36, 0.6, 1.5],
	"steel": ["metal", Color(0.7, 0.71, 0.74), 0.42, 0.85, 2.0],
	"iron": ["metal", Color(0.24, 0.23, 0.26), 0.5, 0.8, 2.0],
	"wood": ["wood", Color(0.68, 0.48, 0.34), 0.55, 0.0, 1.6],
	"bristle": ["wood", Color(0.95, 0.7, 0.42), 0.9, 0.0, 2.5],
	"planks": ["wood", Color(0.85, 0.7, 0.55), 0.85, 0.0, 0.35],
	"stone": ["stone", Color(1.0, 0.95, 0.87), 0.92, 0.0, 0.22],
	"stone_dark": ["stone", Color(0.66, 0.62, 0.58), 0.95, 0.0, 0.34],
	"roof": ["roof", Color(0.55, 0.63, 0.8), 0.7, 0.0, 0.3],
	"dark": ["", Color(0.03, 0.028, 0.035), 0.4, 0.0, 1.0],
	"banner_red": ["linen", Color(0.56, 0.07, 0.07), 0.9, 0.0, 0.8],
	"banner_blue": ["linen", Color(0.08, 0.2, 0.47), 0.9, 0.0, 0.8],
	"grass": ["grass", Color(0.78, 0.82, 0.62), 0.95, 0.0, 0.09],
	"rock": ["rock", Color(0.55, 0.55, 0.58), 0.98, 0.0, 0.045],
	"snow": ["rock", Color(1.7, 1.8, 2.0), 0.75, 0.0, 0.03],
	"scalp": ["", Color(0.085, 0.055, 0.038), 0.92, 0.0, 1.0],
	"breeches": ["linen", Color(0.4, 0.28, 0.18), 0.9, 0.0, 5.0],
	"ball": ["leather", Color(0.85, 0.28, 0.14), 0.5, 0.0, 1.6],
	"trousers": ["linen", Color(0.3, 0.2, 0.12), 0.92, 0.0, 4.0],
	"glove": ["leather", Color(0.55, 0.36, 0.25), 0.62, 0.0, 6.0],
	"boot": ["leather", Color(0.27, 0.16, 0.1), 0.66, 0.0, 4.0],
	"wood_dark": ["wood", Color(0.24, 0.17, 0.14), 0.42, 0.0, 1.6],
	"wood_pale": ["wood", Color(1.15, 0.92, 0.68), 0.55, 0.0, 1.6],
}

static var _cache := {}
static var _hair: Shader

## Hair that lifts and ripples with airspeed; loose ends below the crown move most.
static func _hair_shader() -> Shader:
	if _hair == null:
		_hair = Shader.new()
		_hair.code = """
shader_type spatial;
render_mode cull_disabled;
uniform sampler2D tex : source_color, filter_linear_mipmap;
uniform float speed = 0.0;
uniform vec4 tint : source_color;
void vertex() {
	float loose = clamp((0.86 - VERTEX.y) * 6.0, 0.0, 1.0) + 0.12;
	VERTEX.x += sin(TIME * 11.0 + VERTEX.y * 40.0) * 0.012 * speed * loose;
	VERTEX.z -= (0.025 + 0.012 * sin(TIME * 8.0 + VERTEX.x * 30.0)) * speed * loose;
}
void fragment() {
	vec4 c = texture(tex, UV);
	ALBEDO = tint.rgb * (0.55 + dot(c.rgb, vec3(0.3, 0.6, 0.1)) * 2.2);
	ALPHA = c.a;
	ALPHA_SCISSOR_THRESHOLD = 0.2;
	ROUGHNESS = 0.7;
}
"""
	return _hair

## House colours change between matches.
static func reset() -> void:
	_cache.clear()

## Costume materials for a rider; skin, hair and eyes keep their own textures.
static func dress(mi: MeshInstance3D, side: int, look: Dictionary) -> void:
	var hair_color: Color = Profile.HAIR_COLORS[int(look.hair_color)]
	for i in mi.mesh.get_surface_count():
		var source := mi.mesh.surface_get_material(i) as BaseMaterial3D
		var key: String = source.resource_name
		if key.begins_with("hair"):
			var hair := ShaderMaterial.new()
			hair.shader = _hair_shader()
			hair.set_shader_parameter("tex", source.albedo_texture)
			hair.set_shader_parameter("tint", hair_color)
			mi.set_surface_override_material(i, hair)
		elif key == "scalp":
			var cap := StandardMaterial3D.new()
			cap.albedo_color = hair_color * 1.05
			cap.roughness = 0.9
			cap.metallic_specular = 0.15
			mi.set_surface_override_material(i, cap)
		elif key == "house_a" or key == "trim":
			mi.set_surface_override_material(i, get_mat("team%d_%s" % [side, "a" if key == "house_a" else "t"]))
		elif DEFS.has(key):
			mi.set_surface_override_material(i, get_mat(key))
		elif key.begins_with("skin"):
			var skin := source.duplicate() as BaseMaterial3D
			skin.albedo_color = Profile.SKINS[int(look.skin)]
			skin.roughness = 0.62
			skin.metallic_specular = 0.3
			mi.set_surface_override_material(i, skin)
		elif key.begins_with("brows") or key.begins_with("eyes") or key.begins_with("lash"):
			var m := source.duplicate() as BaseMaterial3D
			m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
			m.alpha_scissor_threshold = 0.45 if key.begins_with("brows") else 0.2
			m.cull_mode = BaseMaterial3D.CULL_DISABLED
			m.roughness = 0.12 if key.begins_with("eyes") else 0.8
			if key.begins_with("brows"):
				m.albedo_color = hair_color.lerp(Color.BLACK, 0.25) * 2.0
			mi.set_surface_override_material(i, m)

static func tex(file: String) -> Texture2D:
	var path := "res://assets/textures/" + file
	return load(path) if ResourceLoader.exists(path) else null

static func get_mat(key: String) -> Material:
	if _cache.has(key):
		return _cache[key]
	if key == "terrain":
		_cache[key] = _terrain()
		return _cache[key]
	var m := StandardMaterial3D.new()
	if key == "hoop_gold":
		m = get_mat("gold").duplicate()
		m.metallic = 0.45
		m.emission_enabled = true
		m.emission = Color(0.45, 0.3, 0.08)
		m.emission_energy_multiplier = 0.55
	elif key.begins_with("glow_"):
		var c := Color(0.68, 0.3, 1.0) if key == "glow_purple" else Color(1.0, 0.72, 0.25)
		m.albedo_color = c
		m.emission_enabled = true
		m.emission = c
		m.emission_energy_multiplier = 2.6
	elif key == "feather":
		m.albedo_color = Color(1.0, 0.86, 0.55, 0.55)
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
	else:
		var team := key.begins_with("team")
		var d: Array = DEFS.get(key, DEFS.stone)
		if team: # "team0_a" house cloth, "team0_t" trim
			var house: Dictionary = Houses.get_side(int(key.substr(4, 1)))
			if key.ends_with("_t"):
				d = ["linen", house.trim, 0.72, 0.15, 6.0] # embroidery, not armour
			else:
				d = ["linen", house.primary, 0.86, 0.0, 5.0]
		elif key.begins_with("banner") or key.begins_with("sash"):
			var house := Houses.get_side(0 if key.ends_with("red") else 1)
			d = ["linen", house.primary if key.begins_with("banner") else house.trim, 0.9, 0.0, 0.7]
		m.albedo_color = d[1]
		m.roughness = d[2]
		m.metallic = d[3]
		if team or key in ["scalp", "breeches", "trousers", "boot", "glove", "leather", "leather_dark"]:
			m.metallic_specular = 0.22 # no blue sky sheen on cloth and hide
		if d[0] != "":
			m.albedo_texture = tex(d[0] + "_albedo.jpg")
			m.normal_enabled = true
			m.normal_texture = tex(d[0] + "_normal.jpg")
			m.normal_scale = 0.8
			if d[3] < 0.5:
				m.roughness_texture = tex(d[0] + "_rough.jpg")
				m.roughness = minf(1.0, d[2] * 1.15)
			m.uv1_triplanar = true
			m.uv1_scale = Vector3.ONE * d[4]
			# static scenery samples in world space so neighbouring blocks line up
			m.uv1_world_triplanar = key in ["stone", "stone_dark", "roof", "planks", "grass", "rock", "snow"]
		if team or key.begins_with("banner"):
			m.cull_mode = BaseMaterial3D.CULL_DISABLED
	_cache[key] = m
	return m

## Replace every surface of a loaded model; "team" becomes the given team's cloth.
static func apply(node: Node, team := 0) -> void:
	for mi: MeshInstance3D in node.find_children("*", "MeshInstance3D", true, false):
		for i in mi.mesh.get_surface_count():
			var source := mi.mesh.surface_get_material(i)
			var key: String = source.resource_name if source != null else "stone"
			if key == "team":
				key = "team%d" % team
			mi.set_surface_override_material(i, get_mat(key))

# ---- mountains: grass, rock and snow blended per pixel by height and slope

const TERRAIN_SHADER := """
shader_type spatial;
uniform sampler2D grass : source_color, repeat_enable, filter_linear_mipmap;
uniform sampler2D rock : source_color, repeat_enable, filter_linear_mipmap;
uniform sampler2D rock_bump : hint_normal, repeat_enable, filter_linear_mipmap;
varying vec3 wp;
varying vec3 wn;
void vertex() { wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; wn = NORMAL; }
vec3 side(sampler2D t, float s) {
	vec3 w = abs(wn) / (abs(wn.x) + abs(wn.y) + abs(wn.z));
	return texture(t, wp.zy * s).rgb * w.x + texture(t, wp.xz * s).rgb * w.y + texture(t, wp.xy * s).rgb * w.z;
}
void fragment() {
	float n = side(rock, 0.006).g * 2.0 - 0.45;
	float steep = 1.0 - normalize(wn).y;
	vec3 g = texture(grass, wp.xz * 0.11).rgb * vec3(0.66, 0.74, 0.5) * (0.6 + side(rock, 0.013).g);
	vec3 r = side(rock, 0.05) * (0.55 + side(rock, 0.009).g) * vec3(0.72, 0.72, 0.78);
	float rocky = clamp(smoothstep(0.16, 0.42, steep + n * 0.14) + smoothstep(48.0, 74.0, wp.y + n * 30.0), 0.0, 1.0);
	float snow = smoothstep(80.0, 100.0, wp.y + n * 34.0) * (1.0 - smoothstep(0.35, 0.65, steep + n * 0.2));
	// Highland cover: heather and bracken patching the green slopes
	float heath = smoothstep(0.42, 0.62, side(rock, 0.0045).r + n * 0.25) * smoothstep(6.0, 22.0, wp.y);
	g = mix(g, g.ggg * vec3(1.15, 0.72, 0.78), heath * 0.75);
	ALBEDO = mix(mix(g, r * vec3(0.86, 0.84, 0.82), rocky), vec3(0.8, 0.84, 0.92), snow);
	NORMAL_MAP = texture(rock_bump, wp.xz * 0.04).rgb;
	NORMAL_MAP_DEPTH = 1.0 - snow * 0.7;
	ROUGHNESS = 0.95;
	SPECULAR = 0.2;
}
"""

static func _terrain() -> ShaderMaterial:
	var shader := Shader.new()
	shader.code = TERRAIN_SHADER
	var m := ShaderMaterial.new()
	m.shader = shader
	m.set_shader_parameter("grass", tex("grass_albedo.jpg"))
	m.set_shader_parameter("rock", tex("rock_albedo.jpg"))
	m.set_shader_parameter("rock_bump", tex("rock_normal.jpg"))
	return m
