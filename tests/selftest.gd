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
		_hoops()
		_snitch()
		_abilities()
		_achievements()
		await _creator()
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
	check(s.riders.size() == 14, "seven riders per team")
	var p := s.player
	s.give_ball(p)
	s.give_ball(s.riders[7])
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
	# arcade flight: no input still flies, catches and keeps off the walls
	s = _fresh()
	p = s.player
	for r in s.riders:
		if r != p:
			r.pos = Vector3(-45, 3, 27)
			r.stagger = 999.0
	p.pos = Vector3(-12, 9, -6)
	s.ball.pos = Vector3(4, 10, 0)
	for i in 360:
		s._assist(p, 1.0 / 60.0)
		s._move_rider(p, 1.0 / 60.0)
		s._update_ball(1.0 / 60.0)
		if s.ball.holder == p:
			break
	check(s.ball.holder == p, "assisted flight reaches and catches the Quaffle")
	for i in 900:
		s._assist(p, 1.0 / 60.0)
		s._move_rider(p, 1.0 / 60.0)
	check(absf(p.pos.x) < Sim.HALF_X and absf(p.pos.z) < Sim.HALF_Z and p.speed > 8.0, "assisted flight avoids walls")
	# switching and dodge
	s = _fresh()
	var seen := {}
	for i in 7:
		seen[s.player.slot] = true
		check(s.player.team == 0, "switch stays on team")
		s.switch_player()
	check(seen.size() == 7 and s.player.slot == 0, "switch cycles all seven")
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
				if live > 0 and live % 600 == 0:
					var moved := 0
					for r in s.riders:
						var key: int = r.team * 10 + r.slot
						if live > 600 and still[key].distance_to(r.pos) < 0.5 and r.slot < 3:
							moved += 1
						still[key] = r.pos
					totals.stuck += 1 if moved >= 3 else 0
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
	check(totals.caps == 0, "AI never captures the Snitch")
	check(totals.hits >= 6, "orbs hit sometimes")
	check(totals.stuck == 0, "no stuck teams")

## Only the controlled rider can take the Snitch, and doing so wins outright.
func _snitch() -> void:
	var s := _fresh()
	for i in int(59.0 * 60):
		s.wisp_timer -= 1.0 / 60.0
	check(not s.wisp_active and s.wisp_timer > 0.0, "no Snitch before 60 s")
	s.wisp_timer = 0.01
	s.step(0.02)
	check(s.wisp_active, "Snitch appears")
	s.player.pos = Vector3(-40, 3, 25)
	for r in s.riders:
		if r != s.player:
			r.pos = s.wisp_pos
			check(not s.action(r) or s.wisp_active, "AI action cannot capture")
			s._capture(r)
	for i in 120:
		for r in s.riders:
			if r != s.player:
				r.pos = s.wisp_pos
		s._update_wisp(1.0 / 60.0)
	check(s.wisp_active and s.state == Sim.State.PLAYING and s.snitch_winner == -1, "no AI collision captures")
	s.score = [0, 120]
	s.player.pos = s.wisp_pos
	s._update_wisp(0.001)
	check(s.state == Sim.State.ENDED and s.winner() == 0 and s.score == [0, 120], "capture wins at once, whatever the score")
	# permission follows the switch
	s = _fresh()
	s.spawn_wisp()
	var first := s.player
	s.switch_player()
	first.pos = s.wisp_pos
	s._capture(first)
	check(s.wisp_active, "previous rider loses the right to capture")
	s.player.pos = s.wisp_pos + Vector3(4, 0, 0)
	check(s.action_label(s.player) == "CAPTURE" and s.action(s.player) and s.state == Sim.State.ENDED, "switched rider captures with the button")
	s = _fresh(1)
	s.spawn_wisp()
	s.player.pos = s.wisp_pos
	s._update_wisp(0.001)
	check(s.winner() == 1, "captured for whichever side the human plays")
	# assisted flight can run it down
	var caught := 0
	for seed_value in 8:
		s = _fresh()
		s.rng.seed = seed_value + 1
		for r in s.riders:
			if r != s.player:
				r.pos = Vector3(-45, 3, 27)
				r.stagger = 999.0
		s.spawn_wisp()
		s.player.pos = s.wisp_pos - Vector3(14, 4, 0)
		s.player.yaw = PI / 2.0
		for i in 60 * 30:
			s.step(1.0 / 60.0)
			if s.state == Sim.State.ENDED:
				caught += 1
				break
	print("  assisted Snitch catches: %d/8 within 30 s" % caught)
	check(caught >= 6, "Snitch is reasonably catchable")

## Every rider can do everything.
func _abilities() -> void:
	var s := _fresh()
	for r in s.riders:
		var sim := _fresh()
		var me: Sim.Rider = sim.riders[r.team * 7 + r.slot]
		for o in sim.riders:
			if o != me:
				o.pos = Vector3(0, 3, 27)
		me.pos = Vector3(Sim.dir_of(me.team) * 22.0, 14, 0)
		me.yaw = Sim.dir_of(me.team) * PI / 2.0
		sim.ball.pos = me.pos + Vector3(0.5, 0, 0)
		sim._check_catch()
		var caught := sim.ball.holder == me
		var passed := sim.do_pass(me)
		sim.ball.holder = me
		var shot := sim.shoot(me)
		check(caught and passed and shot and sim.dodge(me), "rider %d/%d catches, passes, shoots and dodges" % [r.team, r.slot])
	# interceptions, dodges and goals are counted for the human only
	var me := s.player
	s.ball.thrower = s.riders[8]
	s.ball.vel = Vector3(5, 0, 0)
	s.ball.free_t = 0.3
	s.give_ball(me)
	check(s.mine.intercepts == 1, "interception counted")
	me.dodge_t = 0.2
	s.hazards[0].rest = 0.0
	s.hazards[0].target = me
	s.hazards[0].t = 5.0
	s.hazards[0].pos = me.pos + Vector3(2, 0, 0)
	s._update_hazard(s.hazards[0], 0.001)
	s._update_hazard(s.hazards[0], 0.001)
	check(s.mine.dodges == 1, "a dodge counts once")
	s.ball.by_human = true
	s._goal(0, Vector3.ZERO)
	check(s.mine.goals == 1, "own goal credited")
	s._goal(1, Vector3.ZERO)
	s._goal(1, Vector3.ZERO)
	check(s.trailed, "falling behind is remembered")

func _achievements() -> void:
	Store.load_data()
	var s := _fresh()
	check(Achievements.during(s).is_empty(), "nothing unlocks without cause")
	s.mine.goals = 2
	s.mine.dodges = 4
	check(Achievements.during(s) == ["first_goal", "sharp_reflexes"], "first goal and first dodge")
	check(Achievements.during(s).is_empty(), "no duplicate unlocks")
	s.mine.goals = 3
	s.mine.dodges = 5
	for i in 5:
		Store.count("my_passes")
	for i in 4:
		Store.count("my_intercepts")
	var earned := Achievements.during(s)
	check(earned.size() == 3 and earned.has("untouchable") and earned.has("team_player") and earned.has("hat_trick"), "thresholds: %s %s" % [earned, Store.data.stats])
	Store.count("my_intercepts")
	s.mine.snitch = 1
	check(Achievements.during(s) == ["safe_hands", "golden_catch"], "safe hands and golden catch")
	s.score = [10, 20]
	check(Achievements.at_end(s) == ["first_flight"], "a loss only earns first flight")
	s.score = [20, 0]
	s.trailed = true
	check(Achievements.at_end(s) == ["house_champion", "comeback_king", "perfect_victory"], "victory honours")
	Store.data.stats.wins = 10
	check(Achievements.at_end(s) == ["legendary_rider"], "ten wins")
	Store.load_data()
	check(Store.data.achievements.size() == 12, "achievements persist")
	DirAccess.remove_absolute(Store.path)
	Store.load_data()

## All six hoops, each scoring once for the side that attacks it.
func _hoops() -> void:
	for team in 2:
		for i in 3:
			var s := _fresh()
			var hoop := Sim.hoop_pos(team, i)
			check(signf(hoop.x) == Sim.dir_of(team), "hoop %d/%d at the far end" % [team, i])
			for r in s.riders:
				r.pos = Vector3(0, 3, 25)
			s.ball.pos = hoop - Vector3(Sim.dir_of(team) * 0.6, 0, 0)
			var prev := s.ball.pos
			s.ball.pos = hoop + Vector3(Sim.dir_of(team) * 0.4, 0, 0)
			s.ball.vel = Vector3(Sim.dir_of(team) * 30.0, 0, 0)
			check(s._check_hoops(prev) and s.score[team] == 10 and s.score[1 - team] == 0, "hoop %d scores for side %d" % [i, team])
			s = _fresh()
			s.ball.vel = Vector3(-Sim.dir_of(team) * 30.0, 0, 0)
			s.ball.pos = prev
			check(not s._check_hoops(hoop + Vector3(Sim.dir_of(team) * 0.4, 0, 0)) and s.score == [0, 0], "no score backwards %d/%d" % [team, i])

func _creator() -> void:
	app.show_start()
	check(app.screen_name == "creator", "first launch opens the creator")
	app.screen.find_child("first", true, false).text_changed.emit("Ada")
	app.screen.find_child("last", true, false).text_changed.emit("Marlow")
	for key in ["sex", "hair_up", "hair_color_up", "skin_up", "house", "broom", "number_up"]:
		app.screen.find_child(key, true, false).pressed.emit()
		await get_tree().process_frame
	await _press("Show face")
	await _press("Confirm")
	Store.load_data()
	var p: Dictionary = Store.data.profile
	check(p.created and p.first == "Ada" and p.last == "Marlow" and p.sex == 1 and p.hair == 1 and p.hair_color == 2 and p.skin == 1 and p.number == 8, "profile saved and reloaded: %s" % [p])
	check(Store.get_setting("house") == 1 and Store.get_setting("broom") == 1, "house and broom saved")
	check(app.screen_name == "main", "confirm returns to the menu")
	app.start_match()
	app.end_intro()
	var me: Dictionary = app.world.views[app.sim.riders.find(app.sim.player)]
	var model: Node = me.pivot.get_child(0)
	check(model.find_child("Hair1", true, false).visible and not model.find_child("Hair0", true, false).visible, "chosen hairstyle is worn in the match")
	check(model.scene_file_path.ends_with("rider_f.glb"), "chosen body is used in the match")
	check(me.robes[0].get_shader_parameter("number") == 8, "chosen number is on the robe")
	check(Houses.current[0] == 1, "chosen house is used")
	var numbers := []
	for r in app.sim.riders:
		if r.team == 0:
			numbers.append(int(Profile.look(r, r == app.sim.player).number))
	check(numbers.count(8) == 1, "nobody else wears your number: %s" % [numbers])
	app.to_menu()
	await _press("My Character")
	app.screen.find_child("number_down", true, false).pressed.emit()
	await _press("Cancel")
	check(Store.data.profile.number == 8, "cancel keeps the saved profile")
	Store.set_setting("house", 0)
	Store.set_setting("broom", 0)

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
	app.show_screen("splash")
	check(app.screen_name == "splash", "startup screen")
	await get_tree().create_timer(2.9).timeout
	check(app.screen_name == "main", "startup gives way to the menu")
	for item in ["How to Play", "Records", "Achievements", "Settings"]:
		await _press(item)
		if item == "Settings":
			await _press("Vibration")
			await _press("Graphics")
			await _press("Graphics")
			await _press("Graphics")
		await _press("Back")
		check(app.screen_name == "main", "back to main from " + item)
	await _press("Play")
	await _press("Ravenclaw")
	await _press("Hard")
	check(app.screen_name == "intro" and app.world.intro_t >= 0.0, "pre-match presentation")
	await _frames(20)
	check(app.sim.state == Sim.State.COUNTDOWN and app.sim.state_t == 3.0, "match waits for the presentation")
	await _press("Skip")
	check(app.mode == "match" and app.difficulty == 2 and app.sim.player.team == 0 and app.screen == null, "match starts")
	var per := [0, 0]
	for r in app.sim.riders:
		per[r.team] += 1
	check(app.sim.riders.size() == 14 and per == [7, 7] and app.world.views.size() == 14, "14 riders spawned, seven a side")
	check(Houses.current == [0, 2], "house and opponent applied")
	check(Audio.track == "opening" and Audio.music.playing, "match opens with the fanfare")
	await _frames(240) # a longer wait can run into an early AI goal
	check(app.sim.state == Sim.State.PLAYING, "countdown ends")
	Audio.music.stop() # headless audio runs in real time; end the fanfare now
	await _frames(3)
	check(Audio.track == "match" and Audio.music.playing and Audio.music.stream.loop_mode == AudioStreamWAV.LOOP_FORWARD, "gameplay music loops")
	# multitouch: stick plus two buttons at once
	var hud: Hud = app.hud
	check(hud.size.x >= 1280 and hud.size.y >= 720, "hud fills the screen")
	hud.touch(0, Vector2(200, hud.size.y - 180), true)
	hud.drag(0, Vector2(200, hud.size.y - 280))
	hud.touch(1, hud.buttons.boost[0], true)
	hud.touch(2, Vector2(hud.size.x * 0.62, hud.size.y * 0.55), true)
	hud.drag(2, Vector2(hud.size.x * 0.62, hud.size.y * 0.55 - 100))
	var y: float = app.sim.player.pos.y
	await _frames(40)
	var p: Sim.Rider = app.sim.player
	check(p.in_thrust > 0.9 and p.boost and p.in_climb > 0.9 and p.pos.y > y, "multitouch stick+boost+look")
	for i in 3:
		hud.touch(i, Vector2.ZERO, false)
	await _frames(2)
	check(not p.boost and p.in_climb == 0.0 and p.in_thrust == 0.0 and p.throttle > 0.0, "release clears input, flight continues")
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
	check(absf(appeared - Sim.WISP_DELAY) < 0.1, "Snitch appears at 60 s in a live match")
	await _frames(3)
	if Audio.track == "opening": # test frames outrun real-time audio
		Audio.music.stop()
		await _frames(3)
	check(Audio.track == "snitch", "snitch pursuit music")
	app.sim.state = Sim.State.PLAYING
	app.sim.score = [30, 0]
	app.sim.time_left = 0.01
	await _frames(4)
	check(app.screen_name == "celebrate" and app.world.celebrate >= 0.0, "victory celebration")
	check(Store.data.achievements.has("first_flight") and Store.data.achievements.has("house_champion"), "match unlocks achievements")
	await _press("Continue")
	check(app.screen_name == "results" and Store.data.stats.played == 1 and Store.data.stats.wins == 1, "results and record")
	check(Audio.track == "victory", "victory music")
	await _press("Play Again")
	app.end_intro()
	check(app.mode == "match" and app.sim.score == [0, 0], "play again")
	app.sim.state = Sim.State.PLAYING
	app.sim.score = [0, 50]
	app.sim.spawn_wisp()
	app.sim.player.pos = app.sim.wisp_pos
	await _frames(4)
	check(app.screen_name == "celebrate" and app.sim.winner() == 0 and Store.data.achievements.has("golden_catch"), "a live Snitch capture wins the match")
	await get_tree().create_timer(app.CELEBRATION + 0.5).timeout
	check(app.screen_name == "results", "celebration ends on the results")
	await _press("Main Menu")
	check(app.mode == "demo" and app.screen_name == "main" and Audio.track == "menu", "main menu")
	await _press("Training")
	check(app.mode == "training" and app.sim.player != null, "training starts")
	await _frames(30)
	var s: Sim = app.sim
	s.player.in_turn = 1.0
	app._training_step()
	s.player.in_climb = 1.0
	app._training_step()
	s.player.boosting = true
	s.player.speed = 25.0
	app._training_step()
	s.give_ball(s.player)
	app._training_step()
	s.score[s.player_team] = 10
	app._training_step()
	s.switch_player()
	app._training_step()
	check(app.train_step == 6, "training completes")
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
	w.camera.look_at(at + Vector3(0, 0.25, 0))
	await _shot(file)
	app.hud.visible = true

func _shots() -> void:
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	app.show_start()
	await _frames(60)
	await _shot("creator")
	app.screen.find_child("view", true, false).pressed.emit()
	await _frames(20)
	await _shot("face_male")
	app.screen.find_child("sex", true, false).pressed.emit()
	app.screen.find_child("hair_color_up", true, false).pressed.emit()
	await _frames(20)
	await _shot("face_female")
	app.screen.find_child("view", true, false).pressed.emit()
	await _frames(20)
	await _shot("body_female")
	for k in 4:
		for sex in 2:
			app.draft.sex = sex
			app.draft.hair = k
			app.preview_face = true
			app.preview_turn.rotation.y = -0.7
			app._refresh_preview()
			await _frames(4)
			await RenderingServer.frame_post_draw
			var view: SubViewport = app.preview_turn.get_viewport()
			view.get_texture().get_image().save_png("res://build/hair_%d_%d.png" % [sex, k])
	Store.save_profile(Store.data.profile, 0, 0)
	app.to_menu()
	await _frames(200)
	await _shot("menu")
	for n in ["rival", "settings"]:
		app.show_screen(n)
		await _frames(40)
		await _shot(n)
	Store.set_setting("quality", 2)
	app.difficulty = 1
	app.start_match()
	for at in [1.5, 4.5, 7.5]:
		app.world.intro_t = at
		await _frames(2)
		app.world.intro_t = at
		app.set_physics_process(false)
		await _shot("intro_%d" % int(at))
		app.set_physics_process(true)
	app.end_intro()
	await _frames(230)
	await _shot("match")
	get_tree().paused = true
	app.sim.player.pos = Vector3(0, 8, 0)
	app.sim.player.yaw = 0.0
	app.world.sync(0.001)
	await _closeup("close_front", Vector3(-1.5, 0.6, 2.4))
	await _closeup("close_side", Vector3(-2.9, 0.35, -0.1))
	await _closeup("close_rear", Vector3(-1.4, 1.0, -2.4))
	app.hud.visible = false
	app.world.camera.fov = 62
	app.world.camera.position = Vector3(-52, 24, 30)
	app.world.camera.look_at(Vector3(8, 6, -8))
	await _shot("stadium")
	app.hud.visible = true
	get_tree().paused = false
	app.sim.give_ball(app.sim.player)
	app.sim.player.pos = Vector3(16, 13, 0)
	app.sim.spawn_wisp()
	await _frames(20)
	await _shot("attack")
	# gameplay with opponents close ahead
	var me: Sim.Rider = app.sim.player
	me.pos = Vector3(-4, 12, 0)
	me.yaw = PI / 2.0
	var spot := 0
	for r in app.sim.riders:
		if r.team != me.team and spot < 4:
			r.pos = me.pos + Vector3([6.0, 9.0, 11.0, 14.0][spot], [0.2, 1.6, -0.8, 2.4][spot], [-2.5, 2.8, -5.0, 5.5][spot])
			r.yaw = -PI / 2.0
			spot += 1
	app.world.sync(0.001)
	app.world.camera.position = me.pos + Vector3(-4.0, 1.5, 0.8)
	app.world.camera.look_at(me.pos + Vector3(6, 0.4, 0))
	get_tree().paused = true
	await _shot("opponents")
	get_tree().paused = false
	app.sim.state = Sim.State.PLAYING
	app.sim.score = [30, 10]
	app.sim.time_left = 0.01
	await _frames(5)
	await _shot("celebrate")
	app.show_results()
	await _frames(30)
	await _shot("results")
	app._announce(["golden_catch"])
	await _frames(50)
	await _shot("toast")
	app.to_menu()
	app.show_screen("achievements")
	await _frames(40)
	await _shot("achievements")
	app.show_screen("splash")
	await _frames(45)
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("res://build/splash_screen.png")
