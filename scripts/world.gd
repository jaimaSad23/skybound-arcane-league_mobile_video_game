class_name World
extends Node3D
## 3D presentation of a Sim.

const TRAIL := [Color(1.0, 0.25, 0.2), Color(0.35, 0.7, 1.0)]
var sim: Sim
var camera: Camera3D
var views: Array = [] # per rider: {root, pivot, head, arm_l, arm_r, cape, trail}
var ball_node: Node3D
var hazard_nodes: Array = []
var wisp_node: Node3D
var marker: MeshInstance3D
var high := true
var t := 0.0
var shake := 0.0
var cam_yaw := 0.0
static var _vcol: StandardMaterial3D
static var _glow := {}

static func vertex_material() -> StandardMaterial3D:
	if _vcol == null:
		_vcol = StandardMaterial3D.new()
		_vcol.vertex_color_use_as_albedo = true
		_vcol.roughness = 0.85
	return _vcol

static func glow(c: Color) -> StandardMaterial3D:
	if not _glow.has(c):
		var m := StandardMaterial3D.new()
		m.albedo_color = c
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		if c.a < 1.0:
			m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_glow[c] = m
	return _glow[c]

static func model(asset: String, parent: Node) -> Node3D:
	var node: Node3D = load("res://assets/%s.glb" % asset).instantiate()
	for mesh in node.find_children("*", "MeshInstance3D", true, false):
		mesh.material_override = vertex_material()
	parent.add_child(node)
	return node

func build(p_sim: Sim, p_high: bool) -> void:
	sim = p_sim
	high = p_high
	_environment()
	var stadium := model("stadium", self)
	if not high:
		var scenery := stadium.find_child("Scenery*", true, false)
		if scenery != null:
			scenery.visible = false
	for team in 2:
		for i in 3:
			var hoop := model("hoop", self)
			hoop.position = Sim.hoop_pos(team, i)
			var pole: Node3D = hoop.find_child("Pole*", true, false)
			pole.scale.y = Sim.HOOPS[i].y - Sim.RING_R
	for r in sim.riders:
		var root := Node3D.new()
		add_child(root)
		var pivot := Node3D.new()
		root.add_child(pivot)
		var m := model("rider_crimson" if r.team == 0 else "rider_frost", pivot)
		m.scale = Vector3.ONE * 1.25
		var v := {"root": root, "pivot": pivot}
		for part in ["Head", "ArmL", "ArmR", "Cape"]:
			v[part] = m.find_child(part + "*", true, false)
		v.trail = _trail(root, TRAIL[r.team], 0.16)
		v.trail.position = Vector3(0, -0.1, -1.6)
		views.append(v)
	ball_node = model("ball", self)
	for h in sim.hazards:
		var n := model("hazard", self)
		_trail(n, Color(0.7, 0.3, 1.0), 0.3).emitting = true
		hazard_nodes.append(n)
	wisp_node = model("wisp", self)
	_trail(wisp_node, Color(1.0, 0.85, 0.25), 0.22).emitting = true
	wisp_node.visible = false
	marker = MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.inner_radius = 1.55
	torus.outer_radius = 1.75
	marker.mesh = torus
	marker.material_override = glow(Color(1.0, 0.85, 0.3, 0.75))
	add_child(marker)
	camera = Camera3D.new()
	camera.fov = 70
	camera.far = 600
	add_child(camera)
	camera.current = true
	if sim.player != null:
		cam_yaw = sim.player.yaw
		camera.position = sim.player.pos - sim.player.forward() * 9.0 + Vector3(0, 3.5, 0)
	sync(0.0)

func _environment() -> void:
	var sky_mat := ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = Color(0.16, 0.32, 0.66)
	sky_mat.sky_horizon_color = Color(0.98, 0.76, 0.55)
	sky_mat.ground_horizon_color = Color(0.72, 0.64, 0.56)
	sky_mat.ground_bottom_color = Color(0.2, 0.22, 0.2)
	var sky := Sky.new()
	sky.sky_material = sky_mat
	sky.radiance_size = Sky.RADIANCE_SIZE_32
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.6, 0.65, 0.82)
	env.ambient_light_energy = 0.75
	env.fog_enabled = true
	env.fog_mode = Environment.FOG_MODE_DEPTH
	env.fog_light_color = Color(0.82, 0.72, 0.68)
	env.fog_depth_begin = 110.0
	env.fog_depth_end = 520.0
	env.fog_sky_affect = 0.0
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-45, 35, 0)
	sun.light_color = Color(1.0, 0.92, 0.78)
	sun.light_energy = 1.1
	sun.shadow_enabled = high
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
	sun.directional_shadow_max_distance = 70.0
	add_child(sun)

func _trail(parent: Node3D, color: Color, size: float) -> CPUParticles3D:
	var p := CPUParticles3D.new()
	var mesh := BoxMesh.new()
	mesh.size = Vector3.ONE * size
	mesh.material = glow(color)
	p.mesh = mesh
	p.amount = 24 if high else 10
	p.lifetime = 0.45
	p.local_coords = false
	p.spread = 25.0
	p.initial_velocity_min = 0.2
	p.initial_velocity_max = 1.0
	p.gravity = Vector3.ZERO
	var curve := Curve.new()
	curve.add_point(Vector2(0, 1))
	curve.add_point(Vector2(1, 0))
	p.scale_amount_curve = curve
	p.emitting = false
	parent.add_child(p)
	return p

func burst(at: Vector3, color: Color, amount: int) -> void:
	var p := _trail(self, color, 0.35)
	p.position = at
	p.amount = amount if high else amount / 2
	p.lifetime = 1.0
	p.one_shot = true
	p.explosiveness = 0.95
	p.spread = 180.0
	p.initial_velocity_min = 4.0
	p.initial_velocity_max = 12.0
	p.gravity = Vector3(0, -8, 0)
	p.finished.connect(p.queue_free)
	p.emitting = true

func on_event(kind: String, at: Vector3, team: int) -> void:
	match kind:
		"goal":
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
	for i in sim.riders.size():
		var r: Sim.Rider = sim.riders[i]
		var v: Dictionary = views[i]
		var root: Node3D = v.root
		root.position = r.pos + Vector3(0, sin(t * 2.3 + i) * 0.12, 0)
		root.rotation.y = r.yaw
		var pivot: Node3D = v.pivot
		var bank := r.turn * 0.55 * clampf(r.speed / 14.0, 0.2, 1.0)
		var lean := -r.vy * 0.03 + (0.18 if r.boosting else 0.0)
		if r.stagger > 0.0:
			bank = sin(r.stagger * 16.0) * 0.9
		if r.dodge_t > 0.0:
			bank = -r.dodge_dir * TAU * (1.0 - r.dodge_t / 0.28)
			pivot.rotation.z = bank
		else:
			pivot.rotation.z = lerp_angle(pivot.rotation.z, bank, minf(1.0, dt * 8.0))
		pivot.rotation.x = lerp(pivot.rotation.x, lean, minf(1.0, dt * 6.0))
		var arm_l := 0.0
		var arm_r := 0.0
		if sim.ball.holder == r:
			arm_r = -0.7
		if r.anim_t > 0.0:
			match r.anim:
				"throw": arm_r = -2.6 + (0.45 - r.anim_t) * 7.0
				"strike": arm_r = -2.2 + (0.35 - r.anim_t) * 8.0
				"catch":
					arm_l = -1.5
					arm_r = -1.5
		if sim.state == Sim.State.GOAL or sim.state == Sim.State.ENDED:
			if (sim.state == Sim.State.ENDED and sim.winner() == r.team) or (sim.state == Sim.State.GOAL and sim._kickoff != r.team):
				arm_l = -2.7 + sin(t * 9.0 + i) * 0.3
				arm_r = -2.7 - sin(t * 9.0 + i) * 0.3
		v.ArmL.rotation.x = arm_l
		v.ArmR.rotation.x = arm_r
		v.Cape.rotation.x = -clampf(r.speed / 28.0, 0.0, 1.0) * 0.7 + sin(t * 7.0 + i) * 0.08
		v.Head.rotation.y = -r.turn * 0.35
		v.trail.emitting = r.boosting or (high and r.speed > 12.0)
	ball_node.position = sim.ball.pos
	ball_node.rotate_x(dt * sim.ball.vel.length() * 0.4)
	for i in hazard_nodes.size():
		hazard_nodes[i].position = sim.hazards[i].pos
		hazard_nodes[i].rotation += Vector3(3.0, 4.0, 0) * dt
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
		marker.position = sim.player.pos + Vector3(0, -1.3, 0)
		marker.rotation.y += dt * 2.0
	_camera(dt)

func _camera(dt: float) -> void:
	if camera == null:
		return
	var p := sim.player
	if p == null:
		var a := t * 0.09
		camera.position = Vector3(cos(a) * 46.0, 24, sin(a) * 30.0)
		camera.look_at(sim.ball.pos * 0.5 + Vector3(0, 6, 0))
		return
	cam_yaw = lerp_angle(cam_yaw, p.yaw, minf(1.0, dt * 5.0))
	var fwd := Vector3(sin(cam_yaw), 0, cos(cam_yaw))
	var want := p.pos - fwd * 9.0 + Vector3(0, 4.6 - p.vy * 0.08, 0)
	want.x = clampf(want.x, -51.5, 51.5)
	want.z = clampf(want.z, -31.5, 31.5)
	want.y = maxf(want.y, 2.0)
	camera.position = camera.position.lerp(want, minf(1.0, dt * 9.0)) if dt > 0.0 else want
	shake = maxf(0.0, shake - dt)
	var jitter := Vector3(sin(t * 61.0), cos(t * 47.0), 0) * shake * 0.5
	camera.look_at(p.pos + fwd * 7.0 + Vector3(0, 1.2, 0) + jitter)
	camera.rotation.z = -p.turn * 0.04
	camera.fov = lerpf(camera.fov, 70.0 + clampf((p.speed - 12.0) * 0.9, 0.0, 15.0), minf(1.0, dt * 4.0))
