class_name Scenery
extends RefCounted
## Sky, sun, pitch, forest and crowd.

const PITCH_SHADER := """
shader_type spatial;
uniform sampler2D albedo : source_color, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D normal : hint_normal, repeat_enable, filter_linear_mipmap;
varying vec3 wp;
void vertex() { wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }
float line(float d) { return 1.0 - smoothstep(0.12, 0.2, abs(d)); }
void fragment() {
	vec2 p = wp.xz;
	vec3 c = texture(albedo, p * 0.14).rgb;
	float wide = texture(albedo, p * 0.011).g;
	c *= vec3(0.72, 0.86, 0.5) * (0.75 + wide * 0.9);
	c *= mix(0.86, 1.1, smoothstep(-0.15, 0.15, sin(p.x * 0.698)));
	float l = line(p.x) * step(abs(p.y), 31.0) + line(length(p) - 9.0);
	l += line(abs(p.x) - 50.0) * step(abs(p.y), 31.0) + line(abs(p.y) - 31.0) * step(abs(p.x), 50.0);
	l += line(length(vec2(abs(p.x) - 42.0, p.y)) - 13.0) * step(abs(p.x), 50.0);
	ALBEDO = mix(c, vec3(0.72, 0.7, 0.6), clamp(l, 0.0, 1.0) * 0.75);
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
	float wave = max(0.0, sin(TIME * (2.0 + excite * 7.0) + INSTANCE_CUSTOM.y * 40.0));
	VERTEX.y += wave * (0.03 + excite * 0.3);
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

static func environment(parent: Node, high: bool) -> void:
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
	env.ambient_light_sky_contribution = 0.6
	env.ambient_light_color = Color(0.66, 0.56, 0.48)
	env.ambient_light_energy = 0.8
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.tonemap_exposure = 1.0
	env.fog_enabled = true
	env.fog_mode = Environment.FOG_MODE_DEPTH
	env.fog_light_color = Color(0.56, 0.62, 0.72)
	env.fog_depth_begin = 110.0
	env.fog_depth_end = 900.0
	env.fog_depth_curve = 0.8
	env.fog_sky_affect = 0.0
	env.glow_enabled = high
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
	sun.light_energy = 1.7
	sun.shadow_enabled = true
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
	sun.directional_shadow_max_distance = 55.0 if high else 30.0
	sun.shadow_blur = 1.2
	parent.add_child(sun)

const SKY_YAW := 0.0
const SUN_YAW := 55.0
const SUN_PITCH := 24.0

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

static func forest(parent: Node, high: bool) -> void:
	var data: Array = JSON.parse_string(FileAccess.get_file_as_string("res://assets/trees.json"))
	var m := StandardMaterial3D.new()
	m.albedo_texture = Mats.tex("tree.png")
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
	m.alpha_scissor_threshold = 0.4
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.vertex_color_use_as_albedo = true
	m.roughness = 1.0
	m.albedo_color = Color(0.62, 0.72, 0.6)
	var step := 1 if high else 3
	var count := data.size() / step
	var mm := _multi(parent, _cross_quads(0.5, 1.0, 3), m, count, false)
	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	for i in count:
		var t: Array = data[i * step]
		var h: float = t[3]
		var basis := Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(h * rng.randf_range(0.85, 1.15), h, h))
		mm.set_instance_transform(i, Transform3D(basis, Vector3(t[0], t[1], t[2])))
		var v := rng.randf_range(0.7, 1.1)
		mm.set_instance_color(i, Color(v, v * rng.randf_range(0.95, 1.1), v))

static func crowd(parent: Node, high: bool) -> ShaderMaterial:
	var shader := Shader.new()
	shader.code = CROWD_SHADER
	var m := ShaderMaterial.new()
	m.shader = shader
	m.set_shader_parameter("atlas", Mats.tex("crowd.png"))
	var quad := _cross_quads(0.9, 1.5, 1)
	var rng := RandomNumberGenerator.new()
	rng.seed = 9
	var places := []
	for s in [-1.0, 1.0]:
		for tier in 5:
			var x := -41.5
			while x < 41.5:
				if rng.randf() > (0.06 if high else 0.45):
					places.append([Vector3(x, 2.4 + tier * 1.7 + 0.2, s * (37.2 + tier * 2.5 + 0.45)), x])
				x += rng.randf_range(0.8, 1.05)
	var mm := _multi(parent, quad, m, places.size(), true)
	var neutral := [Color(0.55, 0.45, 0.3), Color(0.25, 0.33, 0.22), Color(0.3, 0.22, 0.35), Color(0.6, 0.55, 0.45), Color(0.22, 0.2, 0.22)]
	for i in places.size():
		var x: float = places[i][1]
		var color: Color = neutral[rng.randi() % neutral.size()]
		if rng.randf() < 0.65:
			if x < -10:
				color = Color(0.62, 0.1, 0.1)
			elif x > 10:
				color = Color(0.12, 0.26, 0.6)
		mm.set_instance_transform(i, Transform3D(Basis().scaled(Vector3.ONE * rng.randf_range(0.93, 1.06)), places[i][0]))
		mm.set_instance_color(i, color)
		mm.set_instance_custom_data(i, Color(rng.randi() % 4, rng.randf(), 0, 0))
	return m
