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
	"ball": ["leather", Color(0.85, 0.28, 0.14), 0.5, 0.0, 1.6],
}
const TEAM := [Color(0.6, 0.06, 0.07), Color(0.09, 0.24, 0.55)]

static var _cache := {}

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
		var d: Array = ["linen", TEAM[int(key.right(1))], 0.88, 0.0, 3.0] if team else DEFS.get(key, DEFS.stone)
		m.albedo_color = d[1]
		m.roughness = d[2]
		m.metallic = d[3]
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

# ---- riders: many materials collapsed into one surface per part (one draw call)

const PACKED_SHADER := """
shader_type spatial;
uniform sampler2D grain : source_color, repeat_enable, filter_linear_mipmap;
uniform sampler2D bump : hint_normal, repeat_enable, filter_linear_mipmap;
varying vec3 op;
varying vec3 on;
void vertex() { op = VERTEX; on = abs(NORMAL); }
void fragment() {
	vec2 uv = (on.x > on.y && on.x > on.z) ? op.zy : (on.y > on.z ? op.xz : op.xy);
	float g = texture(grain, uv * 3.0).g;
	ALBEDO = COLOR.rgb * (0.85 + g * 2.0);
	EMISSION = ALBEDO * 0.1; // soft fill so the shaded side stays readable
	SPECULAR = 0.3;
	NORMAL_MAP = texture(bump, uv * 3.0).rgb;
	NORMAL_MAP_DEPTH = 0.7;
	ROUGHNESS = UV2.x;
	METALLIC = UV2.y;
}
"""

static var _packed: ShaderMaterial
static var _meshes := {}

static func packed_material() -> ShaderMaterial:
	if _packed == null:
		var shader := Shader.new()
		shader.code = PACKED_SHADER
		_packed = ShaderMaterial.new()
		_packed.shader = shader
		_packed.set_shader_parameter("grain", tex("leather_albedo.jpg"))
		_packed.set_shader_parameter("bump", tex("leather_normal.jpg"))
	return _packed

static func pack(mi: MeshInstance3D, team: int) -> void:
	var id := "%s:%d" % [mi.mesh.get_rid(), team]
	if not _meshes.has(id):
		var verts := PackedVector3Array()
		var normals := PackedVector3Array()
		var colors := PackedColorArray()
		var params := PackedVector2Array()
		var indices := PackedInt32Array()
		for i in mi.mesh.get_surface_count():
			var key: String = mi.mesh.surface_get_material(i).resource_name
			var d: Array = DEFS.get(key, ["", TEAM[team], 0.85, 0.0, 1.0])
			var color: Color = d[1]
			# textured tints were authored as multipliers over a mid-toned photo
			if d[0] == "leather" or d[0] == "wood":
				color = color * Color(0.36, 0.25, 0.18)
			if key == "bristle":
				color = Color(0.56, 0.4, 0.2)
			if key == "wood":
				color = Color(0.4, 0.23, 0.11)
			if key == "leather":
				color = Color(0.42, 0.24, 0.13)
			if key == "steel":
				color = Color(0.46, 0.47, 0.52)
			if key == "cloth":
				color = Color(0.34, 0.26, 0.2)
			color = Color(color.r, color.g, color.b).srgb_to_linear()
			var a := mi.mesh.surface_get_arrays(i)
			var base := verts.size()
			verts.append_array(a[Mesh.ARRAY_VERTEX])
			normals.append_array(a[Mesh.ARRAY_NORMAL])
			for v in a[Mesh.ARRAY_VERTEX].size():
				colors.append(color)
				params.append(Vector2(d[2], d[3]))
			for n: int in a[Mesh.ARRAY_INDEX]:
				indices.append(base + n)
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = verts
		arrays[Mesh.ARRAY_NORMAL] = normals
		arrays[Mesh.ARRAY_COLOR] = colors
		arrays[Mesh.ARRAY_TEX_UV2] = params
		arrays[Mesh.ARRAY_INDEX] = indices
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		_meshes[id] = mesh
	mi.mesh = _meshes[id]
	for i in mi.get_surface_override_material_count():
		mi.set_surface_override_material(i, null)
	mi.material_override = packed_material()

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
	float rocky = clamp(smoothstep(0.1, 0.3, steep + n * 0.12) + smoothstep(30.0, 52.0, wp.y + n * 30.0), 0.0, 1.0);
	float snow = smoothstep(62.0, 84.0, wp.y + n * 40.0) * (1.0 - smoothstep(0.35, 0.65, steep + n * 0.2));
	ALBEDO = mix(mix(g, r, rocky), vec3(0.8, 0.84, 0.92), snow);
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
