extends Node
## Screen flow: menus, match, pause, results, training.

const NAVY := Color(0.03, 0.045, 0.09, 0.82)
const GOLD := Color(0.86, 0.72, 0.45)
const FONT := preload("res://assets/cinzel.ttf")
const DIFFICULTIES := ["Easy", "Normal", "Hard"]
const TRAINING := [
	"1/7  Push the stick up to fly fast",
	"2/7  Hold UP to climb high",
	"3/7  Hold BOOST while flying",
	"4/7  Tap DODGE to barrel-roll",
	"5/7  Fly into the BALL to pick it up",
	"6/7  Face a far hoop and tap SHOOT",
	"7/7  Tap SWITCH to control a teammate",
	"Training complete! Pause to return to the menu",
]

var sim: Sim
var world: World
var hud: Hud
var ui: CanvasLayer
var screen: Control
var screen_name := ""
var mode := "demo"
var team := 0
var difficulty := 1
var train_step := 0
var _count := 0
var _recorded := false

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	get_tree().quit_on_go_back = false
	var hud_layer := CanvasLayer.new()
	add_child(hud_layer)
	hud = Hud.new()
	hud.process_mode = Node.PROCESS_MODE_PAUSABLE
	hud.pause_pressed.connect(pause_match)
	hud_layer.add_child(hud)
	ui = CanvasLayer.new()
	ui.layer = 2
	add_child(ui)
	start_world("demo")
	show_screen("main")
	for arg in OS.get_cmdline_user_args():
		if arg == "--selftest" or arg == "--shots":
			var t: Node = load("res://tests/selftest.gd").new()
			t.shots = arg == "--shots"
			add_child(t)

func start_world(p_mode: String) -> void:
	mode = p_mode
	get_tree().paused = false
	if world != null:
		remove_child(world)
		world.queue_free()
	sim = Sim.new()
	sim.setup(team, difficulty, mode == "training", mode == "demo")
	world = World.new()
	world.process_mode = Node.PROCESS_MODE_PAUSABLE
	add_child(world)
	world.build(sim, Store.get_setting("high_graphics"))
	hud.sim = sim
	hud.world = world
	hud.release_all()
	hud.visible = mode != "demo"
	hud.hint = TRAINING[0] if mode == "training" else ""
	hud.banner_t = 0.0
	train_step = 0
	_count = 0
	_recorded = false

func start_match() -> void:
	close_screen()
	start_world("match")

func start_training() -> void:
	close_screen()
	start_world("training")

func to_menu() -> void:
	start_world("demo")
	show_screen("main")

func pause_match() -> void:
	if mode == "demo" or screen != null:
		return
	get_tree().paused = true
	hud.release_all()
	show_screen("pause")

func resume() -> void:
	close_screen()
	get_tree().paused = false

func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_PAUSED or what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		if hud != null and sim != null and sim.state != Sim.State.ENDED:
			pause_match()
	elif what == NOTIFICATION_WM_GO_BACK_REQUEST:
		back()

func back() -> void:
	match screen_name:
		"main": get_tree().quit()
		"pause": resume()
		"results": to_menu()
		"": pause_match()
		"difficulty": show_screen("team")
		"settings":
			show_screen("pause" if get_tree().paused else "main")
		_: show_screen("main")

func _physics_process(delta: float) -> void:
	if sim == null or get_tree().paused:
		return
	hud.apply_input()
	sim.step(delta)
	for e in sim.events:
		_on_event(e[0], e[1], e[2])
	sim.events.clear()
	if sim.state == Sim.State.COUNTDOWN:
		var n := int(ceil(sim.state_t))
		if n != _count:
			_count = n
			if mode != "demo":
				Audio.play("count")
	if mode == "training":
		_training_step()
	if mode == "demo" and sim.state == Sim.State.ENDED:
		start_world("demo")

func _process(delta: float) -> void:
	if world != null and not get_tree().paused:
		world.sync(delta)

func _on_event(kind: String, at: Vector3, who: int) -> void:
	world.on_event(kind, at, who)
	if mode == "demo":
		return
	var mine := sim.player != null and at.distance_to(sim.player.pos) < 3.0
	match kind:
		"goal":
			Audio.play("goal")
			vibrate(120)
			hud.show_banner("GOAL!  %s  +10" % Sim.TEAM_NAMES[who])
		"captured":
			Audio.play("goal")
			vibrate(200)
			hud.show_banner("%s caught the Aether Wisp!  +30" % Sim.TEAM_NAMES[who], 3.0)
		"wisp":
			Audio.play("wisp")
			hud.show_banner("The Aether Wisp has appeared!", 2.5)
		"overtime":
			Audio.play("wisp")
			hud.show_banner("SUDDEN DEATH - next score wins", 3.0)
		"save", "block":
			Audio.play("bump")
			hud.show_banner("Saved!", 1.0)
		"hit":
			Audio.play("hit")
			if mine:
				vibrate(150)
		"start":
			Audio.play("shoot")
		"end":
			_finish_match()
		"switch":
			Audio.play("click")
		_:
			if sim.player == null or at.distance_to(sim.player.pos) < 30.0:
				Audio.play(kind)

func vibrate(ms: int) -> void:
	if Store.get_setting("vibration") and OS.has_feature("android"):
		Input.vibrate_handheld(ms)

func _finish_match() -> void:
	if _recorded or mode != "match":
		return
	_recorded = true
	var mine: int = sim.score[team]
	var theirs: int = sim.score[1 - team]
	Store.record_match(mine, theirs, team, difficulty, sim.stats)
	Audio.play("victory" if mine > theirs else "defeat")
	hud.release_all()
	hud.visible = false
	show_screen("results")

func _training_step() -> void:
	var p := sim.player
	var done := false
	match train_step:
		0: done = p.speed > 15.0
		1: done = p.pos.y > 16.0
		2: done = p.boosting and p.speed > 22.0
		3: done = p.dodge_t > 0.0
		4: done = sim.ball.holder == p
		5: done = sim.score[team] > 0
		6: done = p.slot != 0
	if done:
		train_step += 1
		hud.hint = TRAINING[train_step]
		Audio.play("catch")

# ---------------------------------------------------------------- UI

func close_screen() -> void:
	if screen != null:
		ui.remove_child(screen)
		screen.queue_free()
		screen = null
	screen_name = ""

func _box(color: Color, border := GOLD) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = color
	s.border_color = border
	s.set_border_width_all(1)
	s.set_corner_radius_all(3)
	s.set_content_margin_all(10)
	return s

func _theme() -> Theme:
	var th := Theme.new()
	th.default_font = FONT
	th.default_font_size = 22
	th.set_stylebox("normal", "Button", _box(Color(0.07, 0.09, 0.16, 0.85), Color(GOLD, 0.55)))
	th.set_stylebox("hover", "Button", _box(Color(0.13, 0.17, 0.3, 0.9)))
	th.set_stylebox("pressed", "Button", _box(Color(0.5, 0.38, 0.12)))
	th.set_stylebox("focus", "Button", StyleBoxEmpty.new())
	th.set_stylebox("panel", "PanelContainer", _box(NAVY))
	th.set_color("font_color", "Label", Color(0.93, 0.93, 0.98))
	return th

func _label(parent: Node, text: String, fs := 24, color := Color(0.93, 0.93, 0.98)) -> Label:
	var l := Label.new()
	l.text = text
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.add_theme_font_size_override("font_size", fs)
	l.add_theme_color_override("font_color", color)
	parent.add_child(l)
	return l

func _button(parent: Node, text: String, action: Callable, width := 320.0) -> Button:
	var b := Button.new()
	b.text = text
	b.name = text.validate_node_name()
	b.custom_minimum_size = Vector2(width, 52)
	b.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	b.pressed.connect(func():
		Audio.play("click")
		action.call())
	parent.add_child(b)
	return b

func _row(parent: Node) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.alignment = BoxContainer.ALIGNMENT_CENTER
	h.add_theme_constant_override("separation", 16)
	parent.add_child(h)
	return h

func show_screen(n: String) -> void:
	close_screen()
	screen_name = n
	screen = CenterContainer.new()
	screen.theme = _theme()
	ui.add_child(screen)
	screen.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var panel := PanelContainer.new()
	screen.add_child(panel)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	v.custom_minimum_size.x = 460
	panel.add_child(v)
	call("_screen_" + n, v)
	screen.modulate.a = 0.0
	var tw := screen.create_tween()
	tw.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	tw.tween_property(screen, "modulate:a", 1.0, 0.25)

func _screen_main(v: VBoxContainer) -> void:
	var title := _label(v, "SKYBOUND", 68, GOLD)
	_label(v, "A R C A N E   L E A G U E", 24)
	var tw := title.create_tween().set_loops()
	tw.tween_property(title, "modulate", Color(1.3, 1.2, 1.0), 1.2)
	tw.tween_property(title, "modulate", Color.WHITE, 1.2)
	_button(v, "Play", show_screen.bind("team"))
	_button(v, "Training", start_training)
	_button(v, "How to Play", show_screen.bind("howto"))
	_button(v, "Records", show_screen.bind("records"))
	_button(v, "Settings", show_screen.bind("settings"))
	_button(v, "Quit", get_tree().quit)

func _screen_team(v: VBoxContainer) -> void:
	_label(v, "Choose your team", 40, GOLD)
	for i in 2:
		var b := _button(v, Sim.TEAM_NAMES[i], func():
			team = i
			show_screen("difficulty"), 420)
		b.add_theme_stylebox_override("normal", _box([Color(0.36, 0.05, 0.06, 0.92), Color(0.06, 0.16, 0.36, 0.92)][i]))
	_button(v, "Back", show_screen.bind("main"))

func _screen_difficulty(v: VBoxContainer) -> void:
	_label(v, "Choose difficulty", 40, GOLD)
	_label(v, Sim.TEAM_NAMES[team] + " - 3 minute match", 22)
	for i in 3:
		_button(v, DIFFICULTIES[i], func():
			difficulty = i
			start_match())
	_button(v, "Back", show_screen.bind("team"))

func _screen_howto(v: VBoxContainer) -> void:
	_label(v, "How to Play", 40, GOLD)
	_label(v, "\n".join([
		"Throw the ball through one of the 3 enemy hoops: 10 points.",
		"The Aether Wisp appears after 1 minute: catching it is worth 30.",
		"Draw after 3 minutes? Sudden death: next score wins.",
		"",
		"Striker: catch, steal, pass, shoot.   Guardian: block at your hoops.",
		"Sentinel: STRIKE violet hazard orbs at enemies.",
		"Tracker: chase the Wisp and CAPTURE it.",
		"",
		"Left stick: steer, up = faster, down = brake.  UP/DOWN: height.",
		"BOOST uses stamina.  DODGE evades orbs.  SWITCH changes rider.",
		"Keys: WASD, Space/C, Shift, E, Q, F, Tab, Esc.",
	]), 22)
	_button(v, "Back", show_screen.bind("main"))

func _screen_records(v: VBoxContainer) -> void:
	var s: Dictionary = Store.data.stats
	_label(v, "Records", 40, GOLD)
	_label(v, "Played %d   Wins %d   Losses %d" % [s.played, s.wins, s.losses])
	_label(v, "Goals %d   Passes %d   Saves %d   Wisps %d   Orb hits taken %d" % [s.goals, s.passes, s.saves, s.captures, s.hits], 20)
	for pair in [["Best matches", Store.data.high_scores], ["Recent", Store.data.history.slice(0, 3)]]:
		_label(v, pair[0], 24, GOLD)
		for e in pair[1]:
			_label(v, "%d - %d   %s   %s" % [e["for"], e["against"], DIFFICULTIES[clampi(int(e.get("difficulty", 1)), 0, 2)], e.get("date", "")], 20)
		if pair[1].is_empty():
			_label(v, "No matches yet", 20)
	_button(v, "Back", show_screen.bind("main"))

func _screen_settings(v: VBoxContainer) -> void:
	_label(v, "Settings", 40, GOLD)
	for item in [["Music volume", "music", 0.0, 1.0], ["Effects volume", "sfx", 0.0, 1.0], ["Steering sensitivity", "sensitivity", 0.5, 1.8]]:
		var row := _row(v)
		_label(row, item[0]).custom_minimum_size.x = 260
		var sl := HSlider.new()
		sl.min_value = item[2]
		sl.max_value = item[3]
		sl.step = 0.05
		sl.value = Store.get_setting(item[1])
		sl.custom_minimum_size = Vector2(300, 44)
		sl.value_changed.connect(func(x):
			Store.set_setting(item[1], x)
			Audio.apply_volumes())
		row.add_child(sl)
	_button(v, "Vibration: " + ("On" if Store.get_setting("vibration") else "Off"), func():
		Store.set_setting("vibration", not Store.get_setting("vibration"))
		vibrate(100)
		show_screen("settings"))
	_button(v, "Graphics: " + ("High" if Store.get_setting("high_graphics") else "Low"), func():
		Store.set_setting("high_graphics", not Store.get_setting("high_graphics"))
		if mode == "demo":
			start_world("demo")
		show_screen("settings"))
	if mode != "demo":
		_label(v, "Graphics changes apply from the next match", 18)
	_button(v, "Back", back)

func _screen_pause(v: VBoxContainer) -> void:
	_label(v, "Paused", 40, GOLD)
	_button(v, "Resume", resume)
	_button(v, "Restart", start_training if mode == "training" else start_match)
	_button(v, "Settings", show_screen.bind("settings"))
	_button(v, "Main Menu", to_menu)

func _screen_results(v: VBoxContainer) -> void:
	var won := sim.winner() == team
	_label(v, "VICTORY" if won else "DEFEAT", 64, GOLD if won else Color(0.7, 0.75, 0.9))
	_label(v, "Phoenix %d  -  %d Wolves" % [sim.score[0], sim.score[1]], 34)
	var s := sim.stats
	_label(v, "Goals %d   Passes %d   Saves %d   Wisps %d" % [s.goals, s.passes, s.saves, s.captures], 22)
	_button(v, "Play Again", start_match)
	_button(v, "Main Menu", to_menu)
