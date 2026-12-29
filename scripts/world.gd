class_name World
extends Node3D
## 3D presentation of a Sim.

const TRAIL := [Color(1.0, 0.42, 0.18), Color(0.45, 0.75, 1.0)]
var sim: Sim
var camera: Camera3D
var views: Array = [] # per rider: {root, pivot, parts..., trail}
var ball_node: Node3D
var hazard_nodes: Array = []
var wisp_node: Node3D
var crowd: ShaderMaterial
var streaks: CPUParticles3D
var high := true
var quality := 2
var cine := 2.4
var cam_look := 0.0
var t := 0.0
var shake := 0.0
var excite := 0.0
var celebrate := -1.0 # >= 0 during the victory celebration
var _shower := 0.0
var cam_yaw := 0.0
var _dot_cache := {}

const ROBE_SHADER := """
shader_type spatial;
render_mode cull_disabled;
uniform sampler2D cloth : source_color, repeat_enable, filter_linear_mipmap;
uniform sampler2D bump : hint_normal, repeat_enable;
uniform vec4 tint : source_color;
uniform vec4 inside : source_color;
uniform float speed = 0.0;
uniform float phase = 0.0;
uniform int number = -1;
uniform vec4 ink : source_color;
varying vec3 op;
float digit(vec2 p, int d) { // seven-segment numeral in a unit box
	if (p.x < 0.0 || p.x > 1.0 || p.y < 0.0 || p.y > 1.0) return 0.0;
	int m[10] = {63, 6, 91, 79, 102, 109, 125, 7, 127, 111};
	bool top = p.y < 0.5;
	bool on = (p.y < 0.15 && (m[d] & 1) > 0) || (p.x > 0.74 && top && (m[d] & 2) > 0) || (p.x > 0.74 && !top && (m[d] & 4) > 0)
		|| (p.y > 0.85 && (m[d] & 8) > 0) || (p.x < 0.26 && !top && (m[d] & 16) > 0) || (p.x < 0.26 && top && (m[d] & 32) > 0)
		|| (abs(p.y - 0.5) < 0.08 && (m[d] & 64) > 0);
	return on ? 1.0 : 0.0;
}
void vertex() {
	op = VERTEX;
	float k = COLOR.r * COLOR.r;
	float wave = sin(TIME * (4.0 + speed * 10.0) - COLOR.r * 8.0 + phase + VERTEX.x * 9.0);
	VERTEX.y += (wave + 1.0) * k * (0.01 + speed * 0.04) + k * max(speed - 0.35, 0.0) * 0.16 + k * 0.03;
	VERTEX.x += sin(TIME * 3.3 - COLOR.r * 5.0 + phase) * k * 0.04;
}
void fragment() {
	vec2 uv = op.xz * 4.0 + vec2(0.0, op.y * 2.0);
	ALBEDO = texture(cloth, uv).rgb * (FRONT_FACING ? tint.rgb : inside.rgb) * 1.15;
	NORMAL_MAP = texture(bump, uv).rgb;
	ROUGHNESS = 0.92;
	SPECULAR = 0.15;
	if (number >= 0 && FRONT_FACING) {
		vec2 q = vec2((1.0 - UV.x - 0.5) / 0.13, (UV.y - 0.24) / 0.24);
		float mark = number < 10 ? digit(q + vec2(0.5, 0.0), number)
			: max(digit(q + vec2(1.1, 0.0), number / 10), digit(q - vec2(0.1, 0.0), number % 10));
		ALBEDO = mix(ALBEDO, ink.rgb, mark);
	}
}
"""

static func model(asset: String, parent: Node, team := 0) -> Node3D:
	var node: Node3D = load("res://assets/%s.glb" % asset).instantiate()
	Mats.apply(node, team)
	parent.add_child(node)
	return node

## Puts a look (profile) and house colours on a rider model; returns the animated materials.
static func dress_rider(m: Node3D, side: int, look: Dictionary) -> Dictionary:
	var shader := Shader.new()
	shader.code = ROBE_SHADER
	var house: Dictionary = Houses.get_side(side)
	var robe := ShaderMaterial.new()
	robe.shader = shader
	robe.set_shader_parameter("cloth", Mats.tex("linen_albedo.jpg"))
	robe.set_shader_parameter("bump", Mats.tex("linen_normal.jpg"))
	robe.set_shader_parameter("tint", house.primary)
	robe.set_shader_parameter("inside", house.primary.darkened(0.35) if house.metal else house.trim)
	var lining: ShaderMaterial = robe.duplicate()
	lining.set_shader_parameter("tint", house.trim)
	lining.set_shader_parameter("inside", house.trim)
	robe.set_shader_parameter("number", int(look.number))
	robe.set_shader_parameter("ink", house.trim)
	var hair := []
	for mi: MeshInstance3D in m.find_children("*", "MeshInstance3D", true, false):
		if mi.name.begins_with("Hair"):
			mi.visible = mi.name == "Hair%d" % int(look.hair)
		Mats.dress(mi, side, look)
		for i in mi.mesh.get_surface_count():
			var key: String = mi.mesh.surface_get_material(i).resource_name
			if key == "robe" or key == "lining":
				mi.set_surface_override_material(i, robe if key == "robe" else lining)
			elif key.begins_with("hair") and mi.visible:
				hair.append(mi.get_surface_override_material(i))
	return {"robes": [robe, lining], "hair": hair}

static func rider_asset(look: Dictionary) -> String:
	return "rider_" + ("f" if int(look.sex) == 1 else "m")

func build(p_sim: Sim, p_quality: int) -> void:
	sim = p_sim
	quality = p_quality
	high = quality > 0
	Mats.reset()
	Scenery.environment(self, quality)
	var stadium := model("stadium", self)
	if quality == 0:
		for mi: MeshInstance3D in stadium.find_children("*", "MeshInstance3D", true, false):
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	Scenery.pitch(self)
	Scenery.pennants(self)
	Scenery.forest(self, quality)
	crowd = Scenery.crowd(self, quality)
	for team in 2:
		for i in 3:
			var hoop := model("hoop", self)
			hoop.position = Sim.hoop_pos(team, i)
			var drop: float = Sim.HOOPS[i].y
			for mi: MeshInstance3D in hoop.find_children("*", "MeshInstance3D", true, false):
				for k in mi.mesh.get_surface_count():
					if mi.mesh.surface_get_material(k).resource_name == "gold":
						mi.set_surface_override_material(k, Mats.get_mat("hoop_gold"))
			hoop.find_child("Pole*", true, false).scale.y = drop - 1.06
			hoop.find_child("Base*", true, false).position.y = -drop
	for r in sim.riders:
		var root := Node3D.new()
		add_child(root)
		var pivot := Node3D.new()
		pivot.scale = Vector3.ONE * 1.05 # 1.75 m riders, 1.5 m brooms
		root.add_child(pivot)
		var look := Profile.look(r, r == sim.player)
		var m: Node3D = load("res://assets/%s.glb" % rider_asset(look)).instantiate()
		pivot.add_child(m)
		var broom := int(Store.get_setting("broom")) if r == sim.player else (r.slot + r.team) % 3
		model("broom_%d" % broom, pivot)
		var v := {"root": root, "pivot": pivot, "bones": {}}
		var skel: Skeleton3D = m.find_children("*", "Skeleton3D", true, false)[0]
		v.skel = skel
		for i in skel.get_bone_count():
			var g := skel.get_bone_global_rest(i).basis.get_rotation_quaternion()
			v.bones[skel.get_bone_name(i)] = [i, skel.get_bone_rest(i).basis.get_rotation_quaternion(), g, Vector3.ZERO]
		var mats := dress_rider(m, r.team, look)
		v.robes = mats.robes
		v.hair = mats.hair
		for mat: ShaderMaterial in v.robes:
			mat.set_shader_parameter("phase", views.size() * 1.7)
		var house: Dictionary = Houses.get_side(r.team)
		v.trail = _trail(root, Color(house.ui, 0.6), 0.12)
		v.trail.position = Vector3(0, 0.0, -0.9)
		views.append(v)
	ball_node = model("ball", self)
	for h in sim.hazards:
		var n := model("hazard", self)
		_trail(n, Color(0.3, 0.3, 0.34, 0.45), 0.2).emitting = true
		hazard_nodes.append(n)
	wisp_node = model("wisp", self)
	_trail(wisp_node, Color(1.0, 0.8, 0.35), 0.13).emitting = true
	var halo := MeshInstance3D.new()
	var quad := QuadMesh.new()
	quad.size = Vector2(0.55, 0.55)
	quad.material = _dot(Color(1.0, 0.7, 0.25, 0.55))
	halo.mesh = quad
	wisp_node.add_child(halo)
	var light := OmniLight3D.new()
	light.light_color = Color(1.0, 0.75, 0.35)
	light.light_energy = 2.0
	light.omni_range = 3.5
	wisp_node.add_child(light)
	wisp_node.visible = false
	camera = Camera3D.new()
	camera.fov = 62
	camera.far = 900
	add_child(camera)
	camera.current = true
	streaks = _trail(camera, Color(0.9, 0.92, 1.0, 0.35), 0.05)
	streaks.local_coords = true
	streaks.position = Vector3(0, 0, -14)
	streaks.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE_SURFACE
	streaks.emission_sphere_radius = 7.0
	streaks.direction = Vector3(0, 0, 1)
	streaks.spread = 0.0
	streaks.initial_velocity_min = 45.0
	streaks.initial_velocity_max = 60.0
	streaks.lifetime = 0.3
	if sim.player != null:
		cam_yaw = sim.player.yaw
		camera.position = sim.player.pos - sim.player.forward() * 3.6 + Vector3(0, 1.6, 0)
	sync(0.0)

func _dot(color: Color) -> StandardMaterial3D:
	if not _dot_cache.has(color):
		var g := Gradient.new()
		g.set_color(0, Color.WHITE)
		g.set_color(1, Color(1, 1, 1, 0))
		var tex := GradientTexture2D.new()
		tex.gradient = g
		tex.fill = GradientTexture2D.FILL_RADIAL
		tex.fill_from = Vector2(0.5, 0.5)
		tex.fill_to = Vector2(0.5, 0.0)
		tex.width = 64
		tex.height = 64
		var m := StandardMaterial3D.new()
		m.albedo_texture = tex
		m.albedo_color = color
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		m.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
		m.billboard_keep_scale = true
		_dot_cache[color] = m
	return _dot_cache[color]

func _trail(parent: Node3D, color: Color, size: float) -> CPUParticles3D:
	var p := CPUParticles3D.new()
	var mesh := QuadMesh.new()
	mesh.size = Vector2.ONE * size
	mesh.material = _dot(color)
	p.mesh = mesh
	p.amount = 40 if high else 16
	p.lifetime = 0.45
	p.local_coords = false
	p.spread = 30.0
	p.initial_velocity_min = 0.1
	p.initial_velocity_max = 0.8
	p.gravity = Vector3.ZERO
	var curve := Curve.new()
	curve.add_point(Vector2(0, 1))
	curve.add_point(Vector2(1, 0))
	p.scale_amount_curve = curve
	p.emitting = false
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(p)
	return p

func burst(at: Vector3, color: Color, amount: int) -> void:
	var p := _trail(self, color, 0.6)
	p.position = at
	p.amount = amount if high else amount / 2
	p.lifetime = 1.1
	p.one_shot = true
	p.explosiveness = 0.95
	p.spread = 180.0
	p.initial_velocity_min = 4.0
	p.initial_velocity_max = 13.0
	p.gravity = Vector3(0, -8, 0)
	p.finished.connect(p.queue_free)
	p.emitting = true

func on_event(kind: String, at: Vector3, team: int) -> void:
	match kind:
		"goal":
			excite = 1.0
			burst(at, Houses.get_side(team).ui, 60)
			burst(at, Color(1, 0.85, 0.3), 40)
			shake = 0.5
		"captured":
			excite = 1.0
			burst(at, Color(1, 0.85, 0.3), 90)
			burst(at, Color(1, 0.97, 0.8), 50)
		"save", "intercept", "evaded", "close":
			excite = maxf(excite, 0.55)
			if kind == "save":
				burst(at, Color(1, 1, 1), 10)
		"wisp":
			excite = maxf(excite, 0.8)
		"hit":
			burst(at, Color(0.75, 0.4, 1.0), 20)
			if sim.player != null and at.distance_to(sim.player.pos) < 1.0:
				shake = 0.45
		"strike", "bump", "block":
			burst(at, Color(1, 1, 1), 10)

var held_at := Vector3.ZERO
var intro_t := -1.0 # >= 0 while the pre-match presentation runs
const INTRO := 9.0

## Two team line-ups, then the whole pitch with both sets of hoops.
func _intro_shot() -> void:
	if intro_t < 6.0:
		var side := 0 if intro_t < 3.0 else 1
		var d := Sim.dir_of(side)
		var k := fmod(intro_t, 3.0) / 3.0
		for i in sim.riders.size():
			var r: Sim.Rider = sim.riders[i]
			if r.team == side:
				var z := (r.slot - 3) * 1.75
				views[i].root.position = Vector3(-d * (10.0 + absf(r.slot - 3) * 0.7), 9.0 + (r.slot % 2) * 0.5 + sin(t * 2.0 + i) * 0.08, z)
				views[i].root.rotation.y = d * PI / 2.0
		camera.fov = 46
		camera.position = Vector3(-d * 2.2, 10.6, lerpf(-2.2, 2.2, k) * d)
		camera.look_at(Vector3(-d * 11.0, 9.4, 0))
	else:
		var k := (intro_t - 6.0) / (INTRO - 6.0)
		camera.fov = 52
		camera.position = Vector3(lerpf(-10, 10, k), 58, 64)
		camera.look_at(Vector3(0, 2, 2))

func sync(dt: float) -> void:
	t += dt
	excite = maxf(0.0, excite - dt * 0.35)
	if celebrate >= 0.0:
		celebrate += dt
		excite = 1.0
		_shower -= dt
		if _shower <= 0.0 and sim.player != null:
			_shower = 0.3
			var off := Vector3(randf_range(-7, 7), randf_range(1.0, 6.0), randf_range(-7, 7))
			burst(sim.player.pos + off, [Color(1.0, 0.82, 0.3), Color(1.0, 0.96, 0.75), Houses.get_side(sim.player_team).ui][randi() % 3], 36)
	crowd.set_shader_parameter("excite", excite)
	for i in sim.riders.size():
		var r: Sim.Rider = sim.riders[i]
		var v: Dictionary = views[i]
		var root: Node3D = v.root
		root.position = r.pos + Vector3(0, sin(t * 2.3 + i) * 0.1, 0)
		root.rotation.y = r.yaw
		var pivot: Node3D = v.pivot
		var bank := r.turn * 0.65 * clampf(r.speed / 14.0, 0.2, 1.0)
		var lean := -r.vy * 0.032 + (0.16 if r.boosting else 0.0)
		if r.stagger > 0.0:
			bank = sin(r.stagger * 16.0) * 0.9
		if r.dodge_t > 0.0:
			pivot.rotation.z = -r.dodge_dir * TAU * (1.0 - r.dodge_t / 0.28)
		else:
			pivot.rotation.z = lerp_angle(pivot.rotation.z, bank, minf(1.0, dt * 7.0))
		pivot.rotation.x = lerp(pivot.rotation.x, lean, minf(1.0, dt * 6.0))
		# joint angles on top of the riding pose (zero = both hands on the handle)
		var pose := {"upperarm.L": Vector3.ZERO, "forearm.L": Vector3.ZERO, "upperarm.R": Vector3.ZERO, "forearm.R": Vector3.ZERO}
		if sim.ball.holder == r:
			pose["upperarm.R"] = Vector3(0.25, 0, -0.5)
			pose["forearm.R"] = Vector3(-0.6, 0, 0)
		if r.anim_t > 0.0:
			match r.anim:
				"throw":
					var k := 1.0 - r.anim_t / 0.45
					pose["upperarm.R"] = Vector3(lerpf(-2.2, -0.5, smoothstep(0.1, 0.7, k)), lerpf(-0.6, 0.4, k), -0.3)
					pose["forearm.R"] = Vector3(lerpf(-1.1, 0.25, k), 0, 0)
				"strike":
					var k := 1.0 - r.anim_t / 0.35
					pose["upperarm.R"] = Vector3(lerpf(-1.9, 0.3, k), lerpf(-0.9, 0.6, k), -0.4)
				"catch":
					for side in ["L", "R"]:
						pose["upperarm." + side] = Vector3(-0.85, 0, 0)
						pose["forearm." + side] = Vector3(-0.25, 0, 0)
		if (sim.state == Sim.State.ENDED and sim.winner() == r.team) or (sim.state == Sim.State.GOAL and sim._kickoff != r.team):
			pose["upperarm.R"] = Vector3(-2.3 + sin(t * 9.0 + i) * 0.22, 0, -0.25)
			pose["forearm.R"] = Vector3(-0.35, 0, 0)
		# tuck with speed and boost, lean into turns, coil for a dodge; arms counter so the hands stay on the handle
		var speed_k := clampf((r.speed - 8.0) / 16.0, 0.0, 1.0)
		var tuck := speed_k * 0.07 + (0.1 if r.boosting else 0.0) + (0.14 if r.dodge_t > 0.0 else 0.0)
		var sway := sin(t * 2.0 + i * 1.3) * 0.018
		pose["spine"] = Vector3(tuck * 0.55 + sway, 0, -r.turn * 0.16)
		pose["chest"] = Vector3(tuck * 0.45, -r.turn * 0.2, -r.turn * 0.1)
		pose["neck"] = Vector3(-tuck * 0.9 - sway, -r.turn * 0.4, r.turn * 0.12)
		for side in ["L", "R"]:
			pose["upperarm." + side] += Vector3(-tuck * 0.85, r.turn * 0.1, 0)
			var k := 1.0 if side == "L" else -1.0
			# outer knee opens in a turn, both press in and trail back at speed
			pose["thigh." + side] = Vector3(tuck * 0.35, 0, k * maxf(0.0, r.turn * k) * 0.16)
			pose["shin." + side] = Vector3(speed_k * 0.12 + sin(t * 2.1 + i) * 0.025 + clampf(r.vy * 0.018, -0.12, 0.12), 0, 0)
		if r.anim_t > 0.0 and r.anim == "throw":
			var k := 1.0 - r.anim_t / 0.45
			pose["chest"] += Vector3(lerpf(-0.18, 0.14, k), lerpf(-0.4, 0.3, k), 0)
		var blend := minf(1.0, dt * 14.0)
		var skel: Skeleton3D = v.skel
		for bone: String in pose:
			if not v.bones.has(bone):
				continue
			var b: Array = v.bones[bone]
			b[3] = (b[3] as Vector3).lerp(pose[bone], blend)
			var g: Quaternion = b[2]
			skel.set_bone_pose_rotation(b[0], b[1] * (g.inverse() * Quaternion.from_euler(b[3]) * g))
		for mat: ShaderMaterial in v.robes:
			mat.set_shader_parameter("speed", clampf(r.speed / 26.0, 0.0, 1.0))
		v.trail.emitting = r.boosting
		for mat: ShaderMaterial in v.hair:
			mat.set_shader_parameter("speed", clampf(r.speed / 20.0, 0.0, 1.0))
		if sim.ball.holder == r:
			var hand: Transform3D = skel.global_transform * skel.get_bone_global_pose(v.bones["hand.R"][0])
			held_at = hand.origin + root.global_basis * Vector3(-0.06, -0.02, 0.08)
	ball_node.position = held_at if sim.ball.holder != null else sim.ball.pos
	ball_node.rotate_x(dt * sim.ball.vel.length() * 0.4)
	for i in hazard_nodes.size():
		hazard_nodes[i].position = sim.hazards[i].pos
		hazard_nodes[i].rotation += Vector3(2.0, 3.0, 0) * dt
	wisp_node.visible = sim.wisp_active
	if intro_t >= 0.0:
		ball_node.position = Vector3(0, 10, 0)
	if sim.wisp_active:
		wisp_node.position = sim.wisp_pos
		if sim.wisp_vel.length() > 1.0:
			wisp_node.rotation.y = atan2(sim.wisp_vel.x, sim.wisp_vel.z)
		var flap := sin(t * 28.0) * 0.6
		for side in [["WingL", 1.0], ["WingR", -1.0]]:
			var wing: Node3D = wisp_node.find_child(side[0] + "*", true, false)
			wing.rotation.z = flap * side[1]
	_camera(dt)
	if intro_t >= 0.0:
		_intro_shot()

func _camera(dt: float) -> void:
	if camera == null:
		return
	var p := sim.player
	if p == null:
		# menu: slow cinematic orbit around a flier, keeping them right of the panel
		cine += dt * 0.11
		var hero: Sim.Rider = sim.riders[0]
		var want_at := hero.pos + Vector3(0, 0.7, 0)
		var eye := want_at + Vector3(cos(cine), 0.2 + sin(cine * 0.7) * 0.15, sin(cine)) * 4.2
		camera.position = camera.position.lerp(eye, minf(1.0, dt * 2.5))
		camera.fov = 46.0
		var side := (want_at - camera.position).cross(Vector3.UP).normalized()
		camera.look_at(want_at - side * 1.25)
		return
	if celebrate >= 0.0: # a slow crane around the winner
		var a := p.yaw + 2.4 + celebrate * 0.45
		var eye := p.pos + Vector3(sin(a) * (5.0 + celebrate * 0.6), 1.2 + celebrate * 0.45, cos(a) * (5.0 + celebrate * 0.6))
		camera.position = camera.position.lerp(eye, minf(1.0, dt * 3.0))
		camera.look_at(p.pos + Vector3(0, 0.4, 0))
		camera.fov = lerpf(camera.fov, 55.0, minf(1.0, dt * 3.0))
		streaks.emitting = false
		return
	cam_yaw = lerp_angle(cam_yaw, p.yaw, minf(1.0, dt * 4.2))
	cam_look = lerpf(cam_look, sim.look, minf(1.0, dt * 7.0)) # drag to look, recentres on release
	var yaw := cam_yaw + cam_look
	var fwd := Vector3(sin(yaw), 0, cos(yaw))
	var right := Vector3(-fwd.z, 0, fwd.x)
	var fast := clampf((p.speed - 10.0) / 18.0, 0.0, 1.0)
	# close over-the-shoulder framing that falls back and drops as speed builds
	var want := p.pos - fwd * (3.0 + fast * 0.8) + right * 0.55 + Vector3(0, 1.35 - fast * 0.2 - p.vy * 0.07, 0)
	want.x = clampf(want.x, -51.5, 51.5)
	want.z = clampf(want.z, -31.5, 31.5)
	want.y = maxf(want.y, 0.8)
	camera.position = camera.position.lerp(want, minf(1.0, dt * 12.0)) if dt > 0.0 else want
	shake = maxf(0.0, shake - dt)
	var jitter := Vector3(sin(t * 61.0), cos(t * 47.0), 0) * (shake * 0.25 + (0.02 if p.boosting else 0.0))
	camera.look_at(p.pos + fwd * 7.0 + Vector3(0, 0.35 + p.vy * 0.12, 0) + jitter)
	camera.rotate_object_local(Vector3.BACK, p.turn * 0.12 * clampf(p.speed / 14.0, 0.0, 1.0))
	camera.fov = lerpf(camera.fov, 62.0 + fast * 22.0, minf(1.0, dt * 3.5))
	streaks.emitting = p.speed > 21.0
