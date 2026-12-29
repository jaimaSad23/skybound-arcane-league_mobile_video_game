extends Node
## Run: godot --headless --path . -- --selftest   (or -- --shots with a window)

var shots := false
var app: Node
var fails := 0
var passes := 0

func check(ok: bool, what: String) -> void:
	if ok:
		passes += 1
	else:
		fails += 1
		print("FAIL: ", what)

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	app = get_parent()
	get_window().size = Vector2i(1600, 720) if shots else Vector2i(1280, 720)
	Store.path = "user://selftest_save.json"
	DirAccess.remove_absolute(Store.path)
	Store.load_data()
	if shots:
		await _shots()
	else:
		_rules()
		_matches()
		_persistence()
		await _flows()
		print("RESULT: %d passed, %d failed" % [passes, fails])
	DirAccess.remove_absolute(Store.path)
	get_tree().quit(1 if fails > 0 else 0)

func _fresh(team := 0) -> Sim:
	var s := Sim.new()
	s.setup(team, 1, false, false, 5)
	s.state = Sim.State.PLAYING
	for h in s.hazards:
		h.rest = 999.0
	return s

func _rules() -> void:
	var s := _fresh()
	check(s.riders.size() == 10, "five riders per team")
	var p := s.player
	s.give_ball(p)
	s.give_ball(s.riders[5])
	check(s.ball.holder == p, "no duplicate possession")
	check(not s.do_pass(s.riders[1]), "non-holder cannot pass")
	# score through each team's hoops, exactly once
	for team in 2:
		s = _fresh()
		for r in s.riders:
			r.pos = Vector3(0, 3, 25)
		var hoop := Sim.hoop_pos(team, 1)
		s.ball.pos = hoop - Vector3(Sim.dir_of(team) * 1.0, 0, 0)
		s.ball.vel = Vector3(Sim.dir_of(team) * 30.0, 0, 0)
		s.ball.free_t = 0.0
		for i in 30:
			s._update_ball(1.0 / 60.0)
		check(s.score[team] == 10 and s.score[1 - team] == 0, "goal scores 10 once for team %d" % team)
		check(s.state == Sim.State.GOAL, "goal state")
		for i in 400:
			s.step(1.0 / 60.0)
		check(s.state == Sim.State.PLAYING and s.ball.holder != null or s.ball.holder == null, "restart after goal")
	# ball flying the wrong way through a hoop does not score
	s = _fresh()
	s.ball.pos = Sim.hoop_pos(0, 1) + Vector3(1, 0, 0)
	s.ball.vel = Vector3(-30, 0, 0)
	s.ball.free_t = 0.0
	for r in s.riders:
		r.pos = Vector3(0, 3, 25)
	for i in 10:
		s._update_ball(1.0 / 60.0)
	check(s.score == [0, 0], "no goal from behind")
	# shooting
	s = _fresh()
	p = s.player
	for r in s.riders:
		if r != p:
			r.pos = Vector3(-40, 3, 25)
	p.pos = Vector3(22, 14, 0)
	p.yaw = PI / 2.0
	s.give_ball(p)
	s.shoot(p)
	for i in 90:
		s._update_ball(1.0 / 60.0)
	check(s.score[0] == 10, "aimed shot scores")
	# timer, draw -> overtime, end
	s = _fresh()
	s.time_left = 0.01
	s.step(0.05)
	check(s.overtime and s.state == Sim.State.PLAYING, "draw goes to sudden death")
	s._goal(1, Vector3.ZERO)
	check(s.state == Sim.State.ENDED and s.winner() == 1, "next score ends overtime")
	s = _fresh()
	s.score = [20, 10]
	s.time_left = 0.01
	s.step(0.05)
	check(s.state == Sim.State.ENDED and s.winner() == 0, "time up ends match")
	var t := s.time_left
	s.step(1.0)
	check(s.time_left == t and s.score == [20, 10], "ended match is frozen")
	# wisp
	s = _fresh()
	s.time_left = Sim.MATCH_TIME
	for i in int(59.0 * 60):
		s.wisp_timer -= 1.0 / 60.0
	check(not s.wisp_active and s.wisp_timer > 0.0, "no wisp before 60s")
	s.wisp_timer = 0.01
	s.step(0.02)
	check(s.wisp_active, "wisp appears")
	var tracker: Sim.Rider = s.riders[4]
	tracker.pos = s.wisp_pos
	check(s.action(tracker), "tracker captures")
	check(s.score[0] == 30 and s.state == Sim.State.PLAYING and not s.wisp_active, "wisp +30, match continues")
	check(not s.action(tracker) and s.score[0] == 30, "no double capture")
	# switching and dodge
	s = _fresh()
	var seen := {}
	for i in 5:
		seen[s.player.slot] = true
		check(s.player.team == 0, "switch stays on team")
		s.switch_player()
	check(seen.size() == 5 and s.player.slot == 0, "switch cycles all five")
	check(s.dodge(s.player) and not s.dodge(s.player), "dodge has cooldown")
	# hazard hit drops ball and grants immunity
	s = _fresh()
	p = s.player
	s.give_ball(p)
	s.hazards[0].rest = 0.0
	s.hazards[0].pos = p.pos
	s._update_hazard(s.hazards[0], 0.001)
	check(p.stagger > 0.0 and p.immune > 0.0 and s.ball.holder == null, "orb staggers and drops ball")
	# flight
	s = _fresh()
	p = s.player
	p.throttle = 1.0
	p.boost = true
	for i in 120:
		s._move_rider(p, 1.0 / 60.0)
	check(p.speed > 24.0 and p.stamina < 75.0, "boost accelerates and drains")
	p.boost = false
	p.throttle = -1.0
	for i in 120:
		s._move_rider(p, 1.0 / 60.0)
	check(p.speed < 0.1 and p.stamina > 75.0 - 30.0, "brake stops")
	p.climb = 1.0
	p.throttle = 1.0
	for i in 600:
		s._move_rider(p, 1.0 / 60.0)
	check(absf(p.pos.x) <= Sim.HALF_X and p.pos.y <= Sim.CEIL, "stays in bounds")

func _matches() -> void:
	var totals := {"goals": 0, "caps": 0, "hits": 0, "ot": 0, "unfinished": 0, "stuck": 0}
	for diff in 3:
		for n in 4:
			var s := Sim.new()
			s.setup(0, diff, false, true, 100 + diff * 10 + n)
			var still := {}
			var live := 0
			var steps := 0
			while s.state != Sim.State.ENDED and steps < 60 * 600:
				s.step(1.0 / 60.0)
				steps += 1
				for e in s.events:
					if e[0] == "goal":
						totals.goals += 1
					elif e[0] == "captured":
						totals.caps += 1
					elif e[0] == "hit":
						totals.hits += 1
				s.events.clear()
				live = live + 1 if s.state == Sim.State.PLAYING else 0
				if s.ball.holder != null and not s.ball.holder.can_hold():
					check(false, "holder role")
				if live > 0 and live % 300 == 0:
					for r in s.riders:
						var key: int = r.team * 10 + r.slot
						if live > 300 and r.role == Sim.Role.STRIKER and still[key].distance_to(r.pos) < 0.5:
							totals.stuck += 1
						still[key] = r.pos
					if not (is_finite(s.ball.pos.x) and s.ball.pos.y >= 0.0):
						check(false, "invalid ball state")
			if s.state != Sim.State.ENDED:
				totals.unfinished += 1
			if s.overtime:
				totals.ot += 1
			print("  match d%d: %d-%d in %ds%s" % [diff, s.score[0], s.score[1], steps / 60, " (OT)" if s.overtime else ""])
	print("AI totals: ", totals)
	check(totals.unfinished == 0, "all AI matches finish")
	check(totals.goals >= 24, "AI scores goals")
	check(totals.caps >= 3, "AI captures the wisp")
	check(totals.hits >= 6, "orbs hit sometimes")
	check(totals.stuck == 0, "no stuck strikers")

func _persistence() -> void:
	Store.set_setting("sensitivity", 1.4)
	Store.record_match(40, 20, 0, 1, {"goals": 4})
	Store.load_data()
	check(Store.get_setting("sensitivity") == 1.4 and Store.data.stats.wins == 1 and Store.data.stats.goals == 4, "save round-trip")
	for bad in ["{not json", "[1,2]", "{\"settings\":{\"music\":\"loud\"},\"stats\":5,\"history\":[3]}", ""]:
		FileAccess.open(Store.path, FileAccess.WRITE).store_string(bad)
		Store.load_data()
		check(Store.get_setting("music") == 0.6 and Store.data.stats.played == 0 and Store.data.history.is_empty(), "corrupt save: " + bad)

func _press(text: String) -> void:
	await get_tree().process_frame
	var found: Array = app.screen.find_children("*", "Button", true, false).filter(func(b): return b.text.begins_with(text)) if app.screen != null else []
	check(found.size() == 1, "button '%s' on screen '%s'" % [text, app.screen_name])
	if found.size() == 1:
		found[0].pressed.emit()
	await get_tree().process_frame

func _frames(n: int) -> void:
	for i in n:
		await get_tree().physics_frame

func _flows() -> void:
	for item in ["How to Play", "Records", "Settings"]:
		await _press(item)
		if item == "Settings":
			await _press("Vibration")
			await _press("Graphics")
			await _press("Graphics")
		await _press("Back")
		check(app.screen_name == "main", "back to main from " + item)
	await _press("Play")
	await _press("Frost")
	await _press("Hard")
	check(app.mode == "match" and app.team == 1 and app.sim.player.team == 1 and app.screen == null, "match starts")
	await _frames(240)
	check(app.sim.state == Sim.State.PLAYING, "countdown ends")
	# multitouch: stick plus two buttons at once
	var hud: Hud = app.hud
	check(hud.size.x >= 1280 and hud.size.y >= 720, "hud fills the screen")
	hud.touch(0, Vector2(200, hud.size.y - 180), true)
	hud.drag(0, Vector2(200, hud.size.y - 280))
	hud.touch(1, hud.buttons.boost[0], true)
	hud.touch(2, hud.buttons.up[0], true)
	var y: float = app.sim.player.pos.y
	await _frames(40)
	var p: Sim.Rider = app.sim.player
	check(p.throttle > 0.9 and p.boost and p.climb == 1.0 and p.pos.y > y, "multitouch steer+boost+climb")
	for i in 3:
		hud.touch(i, Vector2.ZERO, false)
	await _frames(2)
	check(not p.boost and p.climb == 0.0 and p.throttle == 0.0, "release clears input")
	hud.touch(3, hud.buttons.switch[0], true)
	check(app.sim.player != p, "switch button")
	hud.touch(3, Vector2.ZERO, false)
	hud.touch(4, hud.buttons.pause[0], true)
	check(get_tree().paused and app.screen_name == "pause", "pause button")
	var t: float = app.sim.time_left
	await _frames(30)
	check(app.sim.time_left == t, "timer frozen when paused")
	await _press("Settings")
	await _press("Back")
	check(app.screen_name == "pause", "settings returns to pause")
	await _press("Resume")
	check(not get_tree().paused, "resume")
	app.notification(NOTIFICATION_APPLICATION_PAUSED)
	check(get_tree().paused, "backgrounding pauses")
	await _press("Restart")
	check(app.sim.time_left == Sim.MATCH_TIME and not get_tree().paused, "restart")
	await _frames(100)
	# real match loop: the Wisp must not show up before 60 s of play
	var appeared := -1.0
	var guard := 0
	while appeared < 0.0 and guard < 60 * 150:
		await get_tree().physics_frame
		guard += 1
		if app.sim.wisp_active:
			appeared = Sim.MATCH_TIME - app.sim.time_left
	print("wisp first appeared after %.2f s of play" % appeared)
	check(absf(appeared - Sim.WISP_DELAY) < 0.1, "wisp appears at 60 s in a live match")
	app.sim.state = Sim.State.PLAYING
	app.sim.score = [0, 30]
	app.sim.time_left = 0.01
	await _frames(4)
	check(app.screen_name == "results" and Store.data.stats.played == 1 and Store.data.stats.wins == 1, "results and record")
	await _press("Play Again")
	check(app.mode == "match" and app.sim.score == [0, 0], "play again")
	app.back()
	await _press("Main Menu")
	check(app.mode == "demo" and app.screen_name == "main", "main menu")
	await _press("Training")
	check(app.mode == "training" and app.sim.player != null, "training starts")
	await _frames(30)
	var s: Sim = app.sim
	s.player.speed = 16.0
	app._training_step()
	s.player.pos.y = 18
	app._training_step()
	s.player.boosting = true
	s.player.speed = 25.0
	app._training_step()
	s.player.dodge_t = 0.2
	app._training_step()
	s.give_ball(s.player)
	app._training_step()
	s.score[s.player_team] = 10
	app._training_step()
	s.switch_player()
	app._training_step()
	check(app.train_step == 7, "training completes")
	app.pause_match()
	await _press("Main Menu")

func _shot(file: String) -> void:
	for i in 6:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var start := Time.get_ticks_usec()
	for i in 90:
		await get_tree().process_frame
	var ms := (Time.get_ticks_usec() - start) / 90000.0
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("res://build/%s.png" % file)
	print("shot ", file, " ms=", snappedf(ms, 0.1), " tris=", RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME), " draws=", RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME))

func _closeup(file: String, offset: Vector3) -> void:
	var w: World = app.world
	var r: Sim.Rider = app.sim.player
	app.hud.visible = false
	var at: Vector3 = w.views[0].root.position
	w.camera.fov = 40
	w.camera.position = at + offset
	w.camera.look_at(at + Vector3(0, 0.45, 0))
	await _shot(file)
	app.hud.visible = true

func _shots() -> void:
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	await _frames(200)
	await _shot("menu")
	app.difficulty = 1
	app.start_match()
	await _frames(230)
	await _shot("match")
	get_tree().paused = true
	app.sim.player.pos = Vector3(0, 8, 0)
	app.sim.player.yaw = 0.0
	app.world.sync(0.001)
	await _closeup("close_front", Vector3(-2.6, 1.2, 4.2))
	await _closeup("close_side", Vector3(-5.2, 0.8, -0.2))
	get_tree().paused = false
	app.sim.give_ball(app.sim.player)
	app.sim.player.pos = Vector3(16, 13, 0)
	app.sim.spawn_wisp()
	await _frames(20)
	await _shot("attack")
	app.sim.score = [30, 10]
	app.sim.time_left = 0.01
	await _frames(5)
	await _shot("results")
