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
var marker: MeshInstance3D
var crowd: ShaderMaterial
var streaks: CPUParticles3D
var high := true
var t := 0.0
var shake := 0.0
var excite := 0.0
var cam_yaw := 0.0
var _dot_cache := {}

const CAPE_SHADER := """
shader_type spatial;
render_mode cull_disabled;
uniform sampler2D cloth : source_color, repeat_enable, filter_linear_mipmap;
uniform sampler2D bump : hint_normal, repeat_enable;
uniform vec4 tint : source_color;
uniform float speed = 0.0;
uniform float phase = 0.0;
varying vec3 op;
void vertex() {
	op = VERTEX;
	float k = clamp(-VERTEX.z / 0.8, 0.0, 1.0);
	float wave = sin(TIME * (5.0 + speed * 9.0) - k * 7.0 + phase + VERTEX.x * 6.0);
	VERTEX.y += wave * k * (0.025 + speed * 0.085) + k * speed * 0.16;
	VERTEX.x += sin(TIME * 4.0 - k * 5.0 + phase) * k * 0.035;
}
void fragment() {
	ALBEDO = texture(cloth, op.xz * 2.6).rgb * tint.rgb;
	NORMAL_MAP = texture(bump, op.xz * 2.6).rgb;
	ROUGHNESS = 0.85;
	if (!FRONT_FACING) NORMAL = -NORMAL;
}
"""

static func model(asset: String, parent: Node, team := 0) -> Node3D:
	var node: Node3D = load("res://assets/%s.glb" % asset).instantiate()
	Mats.apply(node, team)
	parent.add_child(node)
	return node

func build(p_sim: Sim, p_high: bool) -> void:
	sim = p_sim
	high = p_high
	Scenery.environment(self, high)
	model("stadium", self)
	Scenery.pitch(self)
	Scenery.forest(self, high)
	crowd = Scenery.crowd(self, high)
	for team in 2:
		for i in 3:
			var hoop := model("hoop", self)
			hoop.position = Sim.hoop_pos(team, i)
			var drop: float = Sim.HOOPS[i].y
			for mi: MeshInstance3D in hoop.find_children("*", "MeshInstance3D", true, false):
				for k in mi.mesh.get_surface_count():
					if mi.mesh.surface_get_material(k).resource_name == "gold":
						mi.set_surface_override_material(k, Mats.get_mat("hoop_gold"))
			hoop.find_child("Pole*", true, false).scale.y = drop - 3.6
			hoop.find_child("Base*", true, false).position.y = -drop
	var cape_shader := Shader.new()
	cape_shader.code = CAPE_SHADER
	for r in sim.riders:
		var root := Node3D.new()
		add_child(root)
		var pivot := Node3D.new()
		root.add_child(pivot)
		var m := model("rider", pivot, r.team)
		m.scale = Vector3.ONE * 1.35
		var v := {"root": root, "pivot": pivot}
		for mi: MeshInstance3D in m.find_children("*", "MeshInstance3D", true, false):
			if not String(mi.name).begins_with("Cape"):
				Mats.pack(mi, r.team)
		for part in ["Head", "ArmL", "ArmR", "ForeL", "ForeR", "Cape"]:
			v[part] = m.find_child(part + "*", true, false)
		var cape := ShaderMaterial.new()
		cape.shader = cape_shader
		cape.set_shader_parameter("cloth", Mats.tex("linen_albedo.jpg"))
		cape.set_shader_parameter("bump", Mats.tex("linen_normal.jpg"))
		cape.set_shader_parameter("tint", Mats.TEAM[r.team])
		cape.set_shader_parameter("phase", views.size() * 1.7)
		var mesh: MeshInstance3D = v.Cape
		for i in mesh.mesh.get_surface_count():
			if mesh.mesh.surface_get_material(i).resource_name == "team":
				mesh.set_surface_override_material(i, cape)
		v.cape_mat = cape
		v.trail = _trail(root, TRAIL[r.team], 0.22)
		v.trail.position = Vector3(0, 0.0, -2.3)
		views.append(v)
	ball_node = model("ball", self)
	for h in sim.hazards:
		var n := model("hazard", self)
		_trail(n, Color(0.62, 0.25, 1.0, 0.5), 0.45).emitting = true
		hazard_nodes.append(n)
	wisp_node = model("wisp", self)
	_trail(wisp_node, Color(1.0, 0.75, 0.3), 0.6).emitting = true
	var halo := MeshInstance3D.new()
	var quad := QuadMesh.new()
	quad.size = Vector2(3.4, 3.4)
	quad.material = _dot(Color(1.0, 0.7, 0.25, 0.55))
	halo.mesh = quad
	wisp_node.add_child(halo)
	var light := OmniLight3D.new()
	light.light_color = Color(1.0, 0.75, 0.35)
	light.light_energy = 2.0
	light.omni_range = 9.0
	wisp_node.add_child(light)
	wisp_node.visible = false
	marker = MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.inner_radius = 1.12
	torus.outer_radius = 1.18
	torus.rings = 48
	marker.mesh = torus
	var ring := StandardMaterial3D.new()
	ring.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	ring.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	ring.albedo_color = Color(1.0, 0.82, 0.45, 0.45)
	marker.material_override = ring
	add_child(marker)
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
		camera.position = sim.player.pos - sim.player.forward() * 6.5 + Vector3(0, 3.0, 0)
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
			burst(at, TRAIL[team], 60)
			burst(at, Color(1, 0.85, 0.3), 40)
			shake = 0.5
		"captured":
			burst(at, Color(1, 0.85, 0.3), 70)
		"hit":
			burst(at, Color(0.75, 0.4, 1.0), 20)
			if sim.player != null and at.distance_to(sim.player.pos) < 1.0:
				shake = 0.45
		"strike", "bump", "block", "save":
			burst(at, Color(1, 1, 1), 10)

func sync(dt: float) -> void:
	t += dt
	excite = maxf(0.0, excite - dt * 0.35)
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
		# shoulders and elbows; zero is both hands on the handle
		var sl := Vector2.ZERO # x: shoulder, y: elbow
		var sr := Vector2.ZERO
		if sim.ball.holder == r:
			sr = Vector2(0.35, -0.5)
		if r.anim_t > 0.0:
			match r.anim:
				"throw":
					var k := 1.0 - r.anim_t / 0.45
					sr = Vector2(lerpf(-2.3, -0.5, smoothstep(0.1, 0.7, k)), lerpf(-1.2, 0.2, k))
				"strike":
					var k := 1.0 - r.anim_t / 0.35
					sr = Vector2(lerpf(-2.0, 0.2, k), lerpf(-0.9, 0.3, k))
				"catch":
					sl = Vector2(-0.9, -0.2)
					sr = Vector2(-0.9, -0.2)
		if (sim.state == Sim.State.ENDED and sim.winner() == r.team) or (sim.state == Sim.State.GOAL and sim._kickoff != r.team):
			sr = Vector2(-2.4 + sin(t * 9.0 + i) * 0.25, -0.3)
		var blend := minf(1.0, dt * 16.0)
		v.ArmL.rotation.x = lerpf(v.ArmL.rotation.x, sl.x, blend)
		v.ForeL.rotation.x = lerpf(v.ForeL.rotation.x, sl.y, blend)
		v.ArmR.rotation.x = lerpf(v.ArmR.rotation.x, sr.x, blend)
		v.ForeR.rotation.x = lerpf(v.ForeR.rotation.x, sr.y, blend)
		v.cape_mat.set_shader_parameter("speed", clampf(r.speed / 26.0, 0.0, 1.0))
		v.Head.rotation.y = lerpf(v.Head.rotation.y, -r.turn * 0.4, blend * 0.5)
		v.trail.emitting = r.boosting
	ball_node.position = sim.ball.pos
	ball_node.rotate_x(dt * sim.ball.vel.length() * 0.4)
	for i in hazard_nodes.size():
		hazard_nodes[i].position = sim.hazards[i].pos
		hazard_nodes[i].rotation += Vector3(2.0, 3.0, 0) * dt
	wisp_node.visible = sim.wisp_active
	if sim.wisp_active:
		wisp_node.position = sim.wisp_pos
		if sim.wisp_vel.length() > 1.0:
			wisp_node.rotation.y = atan2(sim.wisp_vel.x, sim.wisp_vel.z)
		var flap := sin(t * 28.0) * 0.6
		for side in [["WingL", 1.0], ["WingR", -1.0]]:
			var wing: Node3D = wisp_node.find_child(side[0] + "*", true, false)
			wing.rotation.z = flap * side[1]
	marker.visible = sim.player != null
	if sim.player != null:
		marker.position = sim.player.pos + Vector3(0, -1.0, 0)
	_camera(dt)

func _camera(dt: float) -> void:
	if camera == null:
		return
	var p := sim.player
	if p == null:
		var a := t * 0.07
		camera.position = Vector3(cos(a) * 40.0, 17 + sin(a * 1.7) * 5.0, sin(a) * 26.0)
		camera.look_at(sim.ball.pos * 0.5 + Vector3(0, 5, 0))
		return
	cam_yaw = lerp_angle(cam_yaw, p.yaw, minf(1.0, dt * 4.2))
	var fwd := Vector3(sin(cam_yaw), 0, cos(cam_yaw))
	var right := Vector3(-fwd.z, 0, fwd.x)
	var fast := clampf((p.speed - 10.0) / 18.0, 0.0, 1.0)
	# close over-the-shoulder framing that falls back and drops as speed builds
	var want := p.pos - fwd * (5.8 + fast * 1.2) + right * 0.7 + Vector3(0, 2.9 - fast * 0.4 - p.vy * 0.09, 0)
	want.x = clampf(want.x, -51.5, 51.5)
	want.z = clampf(want.z, -31.5, 31.5)
	want.y = maxf(want.y, 1.6)
	camera.position = camera.position.lerp(want, minf(1.0, dt * 11.0)) if dt > 0.0 else want
	shake = maxf(0.0, shake - dt)
	var jitter := Vector3(sin(t * 61.0), cos(t * 47.0), 0) * (shake * 0.4 + (0.035 if p.boosting else 0.0))
	camera.look_at(p.pos + fwd * 8.0 + Vector3(0, 1.0 + p.vy * 0.12, 0) + jitter)
	camera.rotate_object_local(Vector3.BACK, p.turn * 0.11 * clampf(p.speed / 16.0, 0.0, 1.0))
	camera.fov = lerpf(camera.fov, 62.0 + fast * 20.0, minf(1.0, dt * 3.5))
	streaks.emitting = p.speed > 21.0
