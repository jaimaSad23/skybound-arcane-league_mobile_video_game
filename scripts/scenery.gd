class_name Scenery
extends RefCounted
## Sky, sun, pitch, forest and crowd.

const PITCH_SHADER := """
shader_type spatial;
uniform sampler2D albedo : source_color, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D normal : hint_normal, repeat_enable, filter_linear_mipmap;
varying vec3 wp;
void vertex() { wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }
void fragment() {
	vec2 p = wp.xz;
	vec3 c = texture(albedo, p * 0.14).rgb;
	float wide = texture(albedo, p * 0.011).g;
	float blades = texture(albedo, p * 0.55).g;
	c *= vec3(0.66, 0.9, 0.52) * (0.72 + wide * 0.85) * (0.75 + blades * 0.7);
	c *= mix(0.9, 1.08, smoothstep(-0.2, 0.2, sin(p.x * 0.698)));
	c = mix(c, c * vec3(1.15, 1.0, 0.72), smoothstep(0.34, 0.5, texture(albedo, p * 0.031).r) * 0.35);
	ALBEDO = c;
	NORMAL_MAP = texture(normal, p * 0.14).rgb;
	ROUGHNESS = 0.95;
	SPECULAR = 0.2;
}
"""

const CROWD_SHADER := """
shader_type spatial;
render_mode cull_disabled, diffuse_lambert;
uniform sampler2D atlas : source_color, filter_linear_mipmap;
uniform float excite = 0.0;
varying flat float frame;
void vertex() {
	frame = INSTANCE_CUSTOM.x;
	float beat = TIME * (2.0 + excite * 7.0) + INSTANCE_CUSTOM.y * 40.0;
	float wave = max(0.0, sin(beat));
	// on their feet: leaping, stretching tall and swaying
	VERTEX.y += wave * (0.03 + excite * 0.45) + (1.0 - UV.y) * excite * 0.35 * wave;
	VERTEX.x += sin(beat * 0.5) * excite * 0.18 * (1.0 - UV.y);
}
void fragment() {
	vec4 t = texture(atlas, vec2((UV.x + frame) * 0.25, UV.y));
	float grey = 1.0 - step(0.09, abs(t.r - t.b));
	ALBEDO = t.rgb * mix(vec3(1.0), COLOR.rgb, grey * step(0.12, t.r)) * 0.85;
	ALPHA = t.a;
	ALPHA_SCISSOR_THRESHOLD = 0.5;
	NORMAL = normalize((VIEW_MATRIX * vec4(0.0, 0.8, 0.0, 0.0)).xyz + VIEW * 0.6);
}
"""

static func environment(parent: Node, quality: int) -> void:
	var high := quality > 0
	var sky_mat := PanoramaSkyMaterial.new()
	sky_mat.panorama = Mats.tex("sky.hdr")
	var sky := Sky.new()
	sky.sky_material = sky_mat
	sky.radiance_size = Sky.RADIANCE_SIZE_128 if high else Sky.RADIANCE_SIZE_64
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.sky_rotation = Vector3(0, deg_to_rad(SKY_YAW), 0)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_sky_contribution = 0.3
	env.ambient_light_color = Color(0.72, 0.6, 0.48)
	env.ambient_light_energy = 1.1
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.tonemap_exposure = 0.92
	env.fog_enabled = true
	env.fog_mode = Environment.FOG_MODE_DEPTH
	env.fog_light_color = Color(0.56, 0.62, 0.72)
	env.fog_depth_begin = 90.0
	env.fog_depth_end = 720.0
	env.fog_depth_curve = 0.8
	env.fog_sky_affect = 0.0
	env.glow_enabled = quality == 2
	env.glow_intensity = 0.5
	env.glow_bloom = 0.04
	env.glow_hdr_threshold = 1.1
	env.adjustment_enabled = true
	env.adjustment_contrast = 1.06
	env.adjustment_saturation = 0.92
	var we := WorldEnvironment.new()
	we.environment = env
	parent.add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-SUN_PITCH, SUN_YAW, 0)
	sun.light_color = Color(1.0, 0.82, 0.6)
	sun.light_energy = 1.25
	sun.shadow_opacity = 0.72
	sun.shadow_enabled = high
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
	sun.directional_shadow_max_distance = 60.0 if quality == 2 else 40.0
	sun.shadow_blur = 2.4
	parent.add_child(sun)

const SKY_YAW := 0.0
const SUN_YAW := 55.0
const SUN_PITCH := 34.0

static func pitch(parent: Node) -> void:
	var shader := Shader.new()
	shader.code = PITCH_SHADER
	var m := ShaderMaterial.new()
	m.shader = shader
	m.set_shader_parameter("albedo", Mats.tex("grass_albedo.jpg"))
	m.set_shader_parameter("normal", Mats.tex("grass_normal.jpg"))
	var plane := PlaneMesh.new()
	plane.size = Vector2(150, 110)
	var mi := MeshInstance3D.new()
	mi.mesh = plane
	mi.material_override = m
	mi.position.y = 0.01
	parent.add_child(mi)

## Two crossed quads standing on the origin, normals up so both sides light the same.
static func _cross_quads(w: float, h: float, planes: int) -> ArrayMesh:
	var verts := PackedVector3Array()
	var uvs := PackedVector2Array()
	var normals := PackedVector3Array()
	var idx := PackedInt32Array()
	for p in planes:
		var side := Vector3(cos(PI * p / planes), 0, sin(PI * p / planes)) * w * 0.5
		var base := verts.size()
		for c in [[-side, Vector2(0, 1)], [side, Vector2(1, 1)], [side + Vector3(0, h, 0), Vector2(1, 0)], [-side + Vector3(0, h, 0), Vector2(0, 0)]]:
			verts.append(c[0])
			uvs.append(c[1])
			normals.append(Vector3(0, 1, 0))
		for i in [0, 1, 2, 0, 2, 3]:
			idx.append(base + i)
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_INDEX] = idx
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh

static func _multi(parent: Node, mesh: Mesh, material: Material, count: int, custom: bool) -> MultiMesh:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.use_custom_data = custom
	mm.mesh = mesh
	mm.instance_count = count
	var node := MultiMeshInstance3D.new()
	node.multimesh = mm
	node.material_override = material
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(node)
	return mm

static func forest(parent: Node, quality: int) -> void:
	var data: Array = JSON.parse_string(FileAccess.get_file_as_string("res://assets/trees.json"))
	var step: int = [3, 2, 1][quality]
	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	# two species, photographed from scanned CC0 models: [sprite, share of trees, width per height]
	for kind in [["tree.png", 0, 0.62], ["tree2.png", 1, 0.62]]:
		var m := StandardMaterial3D.new()
		m.albedo_texture = Mats.tex(kind[0])
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
		m.alpha_scissor_threshold = 0.3
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
		m.vertex_color_use_as_albedo = true
		m.roughness = 1.0
		m.metallic_specular = 0.1
		m.albedo_color = Color(0.95, 1.0, 0.9)
		var picked := []
		for i in range(0, data.size(), step):
			if (i / step % 4 == 3) == (kind[1] == 1):
				picked.append(data[i])
		var mm := _multi(parent, _cross_quads(kind[2] * 0.9, 1.0, 3), m, picked.size(), false)
		for i in picked.size():
			var t: Array = picked[i]
			var h: float = t[3] * 1.1
			var basis := Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(h * rng.randf_range(0.85, 1.2), h, h))
			mm.set_instance_transform(i, Transform3D(basis, Vector3(t[0], t[1], t[2])))
			var v := rng.randf_range(0.65, 1.05)
			mm.set_instance_color(i, Color(v, v * rng.randf_range(0.95, 1.1), v * 0.92))

static func crowd(parent: Node, quality: int) -> ShaderMaterial:
	var shader := Shader.new()
	shader.code = CROWD_SHADER
	var m := ShaderMaterial.new()
	m.shader = shader
	m.set_shader_parameter("atlas", Mats.tex("crowd.png"))
	var quad := _cross_quads(1.0, 1.5, 1)
	var rng := RandomNumberGenerator.new()
	rng.seed = 9
	var places := []
	for s in [-1.0, 1.0]:
		for tier in 5:
			var x := -41.5
			while x < 41.5:
				if rng.randf() > [0.5, 0.24, 0.04][quality]:
					places.append([Vector3(x, 2.4 + tier * 1.7 + 0.2, s * (37.2 + tier * 2.5 + 0.45)), x])
				x += rng.randf_range(0.8, 1.05)
	for t: Array in JSON.parse_string(FileAccess.get_file_as_string("res://assets/towers.json")):
		var right := Vector3(cos(t[3]), 0, -sin(t[3]))
		var front := Vector3(sin(t[3]), 0, cos(t[3]))
		for k in 5:
			if rng.randf() < [0.5, 0.75, 1.0][quality]:
				places.append([Vector3(t[0], t[1], t[2]) + right * (k - 2) * 0.85 + front * 1.9, t[0]])
	var mm := _multi(parent, quad, m, places.size(), true)
	var neutral := [Color(0.55, 0.45, 0.3), Color(0.25, 0.33, 0.22), Color(0.3, 0.22, 0.35), Color(0.6, 0.55, 0.45), Color(0.22, 0.2, 0.22)]
	for i in places.size():
		var x: float = places[i][1]
		var color: Color = neutral[rng.randi() % neutral.size()]
		if rng.randf() < 0.65:
			if x < -10:
				color = Houses.get_side(0).primary.lightened(0.15)
			elif x > 10:
				color = Houses.get_side(1).primary.lightened(0.15)
		mm.set_instance_transform(i, Transform3D(Basis().scaled(Vector3.ONE * rng.randf_range(0.86, 1.1)), places[i][0] + Vector3(rng.randf_range(-0.15, 0.15), rng.randf_range(-0.12, 0.1), rng.randf_range(-0.35, 0.35))))
		mm.set_instance_color(i, color)
		mm.set_instance_custom_data(i, Color(rng.randi() % 4, rng.randf(), 0, 0))
	return m

const PENNANT_SHADER := """
shader_type spatial;
render_mode cull_disabled;
uniform vec3 trim : source_color;
void vertex() {
	float k = UV.x; // pinned at the pole, free at the tip
	VERTEX.z += sin(TIME * 4.5 - UV.x * 9.0 + NODE_POSITION_WORLD.x + float(INSTANCE_ID) * 1.7) * 0.45 * k;
	VERTEX.y += sin(TIME * 3.0 - UV.x * 6.0 + float(INSTANCE_ID)) * 0.14 * k - k * k * 0.35;
	VERTEX.y *= 1.0 - k * 0.65;
}
void fragment() {
	ALBEDO = (abs(UV.y - 0.5) > 0.38 ? trim : COLOR.rgb);
	ROUGHNESS = 0.85;
}
"""

## Long house pennants streaming from masts behind the stands.
static func pennants(parent: Node) -> void:
	var cloth := PlaneMesh.new()
	cloth.size = Vector2(5.0, 1.5)
	cloth.subdivide_width = 14
	cloth.orientation = PlaneMesh.FACE_Z
	cloth.center_offset = Vector3(2.5, 0, 0)
	var shader := Shader.new()
	shader.code = PENNANT_SHADER
	var mast := CylinderMesh.new()
	mast.top_radius = 0.06
	mast.bottom_radius = 0.12
	mast.height = 8.0
	var wood := StandardMaterial3D.new()
	wood.albedo_color = Color(0.2, 0.13, 0.08)
	mast.material = wood
	for side in 2:
		var m := ShaderMaterial.new()
		m.shader = shader
		m.set_shader_parameter("trim", Houses.get_side(side).trim)
		var flags := _multi(parent, cloth, m, 10, true)
		var poles := _multi(parent, mast, null, 10, false)
		for i in 10:
			var x := (-42.0 + (i % 5) * 9.0) * (1.0 if side == 0 else -1.0)
			var z := 51.5 if i < 5 else -51.5
			flags.set_instance_transform(i, Transform3D(Basis(), Vector3(x, 18.2, z)))
			flags.set_instance_color(i, Houses.get_side(side).primary)
			poles.set_instance_transform(i, Transform3D(Basis(), Vector3(x, 15.0, z)))
