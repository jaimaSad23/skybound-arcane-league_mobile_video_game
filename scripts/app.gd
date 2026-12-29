extends Node
## Screen flow: menus, match, pause, results, training.

const FONT := preload("res://assets/im_fell.ttf") # buttons and text
const TITLE_FONT := preload("res://assets/cinzel_decorative.ttf") # headings
const DIFFICULTIES := ["Easy", "Normal", "Hard"]
const TRAINING := [
	"1/6  You fly on your own. Drag the LEFT stick to steer",
	"2/6  Drag the RIGHT side up or down to climb and dive",
	"3/6  Hold BOOST for a burst of speed",
	"4/6  Fly into the Quaffle to catch it",
	"5/6  Face the far hoops and tap SHOOT",
	"6/6  Tap SWITCH to fly as another rider",
	"Training complete! Pause to return to the menu",
]

var sim: Sim
var world: World
var hud: Hud
var ui: CanvasLayer
var screen: Control
var screen_name := ""
var mode := "demo"
const IVORY := Color(0.93, 0.9, 0.82)
const GOLD := Color(0.9, 0.75, 0.45)
const QUALITY := ["Low", "Medium", "High"]
var team := 0 # the player's side; house colours come from Houses
var difficulty := 1
var train_step := 0
var _count := 0
var _recorded := false
var toasts: CanvasLayer
var toast_queue: Array = []
var toast_busy := false
var _chant_t := 20.0
const CELEBRATION := 5.5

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
	toasts = CanvasLayer.new()
	toasts.layer = 3
	add_child(toasts)
	start_world("demo")
	var args := OS.get_cmdline_user_args()
	var testing := args.has("--selftest") or args.has("--shots")
	if testing:
		show_start()
		var t: Node = load("res://tests/selftest.gd").new()
		t.shots = args.has("--shots")
		add_child(t)
	else:
		show_screen("splash")

## First launch goes to the character creator.
func show_start() -> void:
	show_screen("main" if Store.data.profile.created else "creator")

func start_world(p_mode: String) -> void:
	mode = p_mode
	get_tree().paused = false
	if world != null:
		remove_child(world)
		world.queue_free()
	Houses.current = [int(Store.get_setting("house")), int(Store.get_setting("rival"))]
	var quality := int(Store.get_setting("quality"))
	get_viewport().scaling_3d_scale = [0.67, 0.82, 1.0][quality]
	get_viewport().msaa_3d = Viewport.MSAA_2X if quality == 2 else Viewport.MSAA_DISABLED
	Audio.set_music("menu" if mode == "demo" else ("opening" if mode == "match" else "match"))
	sim = Sim.new()
	sim.arcade = int(Store.get_setting("controls")) == 0
	sim.setup(team, difficulty, mode == "training", mode == "demo")
	world = World.new()
	world.process_mode = Node.PROCESS_MODE_PAUSABLE
	add_child(world)
	world.build(sim, quality)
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
	world.intro_t = 0.0
	hud.visible = false
	show_screen("intro")

func end_intro() -> void:
	if world.intro_t < 0.0:
		return
	world.intro_t = -1.0
	close_screen()
	hud.visible = true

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
		"intro": end_intro()
		"splash": show_start()
		"celebrate": show_results()
		"creator":
			if Store.data.profile.created:
				to_menu()
			else:
				get_tree().quit()
		"difficulty": show_screen("rival")
		"settings":
			show_screen("pause" if get_tree().paused else "main")
		_: show_screen("main")

func _physics_process(delta: float) -> void:
	if sim == null or get_tree().paused:
		return
	if world.intro_t >= 0.0:
		world.intro_t += delta
		if world.intro_t >= World.INTRO:
			end_intro()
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
		var flying := mode != "demo" and sim.player != null and sim.state != Sim.State.ENDED
		if mode == "match" and sim.state == Sim.State.PLAYING and world.intro_t < 0.0:
			_chant_t -= delta
			if _chant_t <= 0.0:
				_chant_t = randf_range(22.0, 38.0)
				Audio.react("chant")
		if mode != "demo" and sim.state != Sim.State.ENDED:
			# the opening fanfare hands over to play; a loose Snitch changes the music
			if Audio.track != "opening" or not Audio.music.playing:
				Audio.set_music("snitch" if sim.wisp_active else "match")
		Audio.atmosphere(mode != "demo", sim.player.speed if flying else 0.0)

func _on_event(kind: String, at: Vector3, who: int) -> void:
	world.on_event(kind, at, who)
	if mode == "demo":
		return
	var mine := sim.player != null and at.distance_to(sim.player.pos) < 3.0
	match kind:
		"goal":
			Audio.play("goal")
			Audio.react("goal")
			vibrate(120)
			hud.show_banner("GOAL!  %s  +10" % Houses.get_side(who).name)
		"captured":
			vibrate(300)
			hud.show_banner("%s CAUGHT THE GOLDEN SNITCH!" % Profile.full_name(sim.player, sim.player.slot == 0).to_upper(), 4.0)
		"wisp":
			Audio.play("wisp")
			Audio.react("wisp")
			hud.show_banner("The Golden Snitch is loose! Catch it to win", 3.0)
		"overtime":
			Audio.play("wisp")
			hud.show_banner("SUDDEN DEATH - next score wins", 3.0)
		"save", "block":
			Audio.play("bump")
			Audio.react("save")
			hud.show_banner("Saved!", 1.0)
		"intercept":
			Audio.react("applause")
		"evaded":
			Audio.react("dodge")
		"close":
			Audio.play("bump")
			Audio.react("close")
		"my_goal", "my_pass", "my_intercept", "my_dodge":
			_progress(kind)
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

## Counts what the human did and announces anything it earned.
func _progress(kind: String) -> void:
	if mode != "match":
		return
	if kind == "my_pass":
		Store.count("my_passes")
	elif kind == "my_intercept":
		Store.count("my_intercepts")
	_announce(Achievements.during(sim))

func _finish_match() -> void:
	if _recorded or mode != "match":
		return
	_recorded = true
	var won := sim.winner() == team
	var mine: int = sim.score[team]
	var theirs: int = sim.score[1 - team]
	Store.record_match(mine, theirs, team, difficulty, sim.stats, won)
	_announce(Achievements.at_end(sim))
	Audio.set_music("victory" if won else "defeat")
	hud.release_all()
	hud.visible = false
	if won:
		Audio.react("triumph")
		world.celebrate = 0.0
		show_screen("celebrate")
	else:
		show_screen("results")

func show_results() -> void:
	if screen_name == "celebrate":
		show_screen("results")

func _screen_celebrate(root: Control) -> void:
	var title := _label(root, "VICTORY!", 84, GOLD)
	title.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	title.offset_top = 60
	var why := _label(root, "%s caught the Golden Snitch" % Profile.full_name(sim.player, sim.player.slot == 0) if sim.snitch_winner >= 0 else "%s wins the match" % Houses.get_side(team).name, 30)
	why.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	why.offset_top = 170
	for l in [title, why]:
		l.add_theme_color_override("font_outline_color", Color(0.02, 0.03, 0.08))
		l.add_theme_constant_override("outline_size", 10)
	var go := _button(root, "Continue", show_results, 220)
	go.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	go.offset_left = -110
	go.offset_right = 110
	go.offset_top = -96
	go.offset_bottom = -40
	var timer := Timer.new()
	timer.wait_time = CELEBRATION
	timer.one_shot = true
	timer.autostart = true
	timer.timeout.connect(show_results)
	root.add_child(timer)

# ---- startup and achievements

func _screen_splash(root: Control) -> void:
	var back := TextureRect.new()
	back.texture = load("res://assets/branding/splash.png")
	back.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	back.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	root.add_child(back)
	back.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var motes := CPUParticles2D.new()
	motes.position = Vector2(root.get_viewport_rect().size.x / 2.0, root.get_viewport_rect().size.y * 0.6)
	motes.emission_shape = CPUParticles2D.EMISSION_SHAPE_RECTANGLE
	motes.emission_rect_extents = Vector2(root.get_viewport_rect().size.x / 2.0, 250)
	motes.amount = 60
	motes.lifetime = 2.6
	motes.preprocess = 1.2
	motes.gravity = Vector2(0, -14)
	motes.spread = 180.0
	motes.initial_velocity_min = 3.0
	motes.initial_velocity_max = 16.0
	var soft := GradientTexture2D.new() # round glows, not squares
	soft.gradient = Gradient.new()
	soft.gradient.set_color(0, Color.WHITE)
	soft.gradient.set_color(1, Color(1, 1, 1, 0))
	soft.fill = GradientTexture2D.FILL_RADIAL
	soft.fill_from = Vector2(0.5, 0.5)
	soft.fill_to = Vector2(0.5, 0.0)
	soft.width = 32
	soft.height = 32
	motes.texture = soft
	motes.scale_amount_min = 0.2
	motes.scale_amount_max = 0.6
	motes.color = Color(1.0, 0.8, 0.38, 0.75)
	root.add_child(motes)
	var skip := Button.new() # tap anywhere
	skip.flat = true
	skip.pressed.connect(show_start)
	root.add_child(skip)
	skip.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	Audio.play("chime")
	var timer := Timer.new()
	timer.wait_time = 2.5
	timer.one_shot = true
	timer.autostart = true
	timer.timeout.connect(show_start)
	root.add_child(timer)

func _screen_achievements(v: VBoxContainer) -> void:
	var got: Dictionary = Store.data.achievements
	_heading(v, "Achievements  %d / %d" % [got.size(), Achievements.LIST.size()])
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 34)
	grid.add_theme_constant_override("v_separation", 8)
	v.add_child(grid)
	for a in Achievements.LIST:
		var card := _card(grid)
		card.custom_minimum_size.x = 420
		card.add_theme_constant_override("separation", 0)
		var have := got.has(a[0])
		_label(card, a[1], 23, GOLD if have else Color(0.5, 0.52, 0.6))
		_label(card, a[2] + ("  -  " + got[a[0]] if have else ""), 15, IVORY if have else Color(0.5, 0.52, 0.6))
	_button(v, "Back", show_screen.bind("main"))

func _announce(ids: Array) -> void:
	for id in ids:
		toast_queue.append(id)
	_next_toast()

## A golden card slides down, one at a time.
func _next_toast() -> void:
	if toast_busy or toast_queue.is_empty():
		return
	toast_busy = true
	var a := Achievements.info(toast_queue.pop_front())
	var card := PanelContainer.new()
	card.theme = _theme()
	card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var box := VBoxContainer.new()
	box.custom_minimum_size.x = 340
	card.add_child(box)
	_label(box, "ACHIEVEMENT UNLOCKED", 14)
	_label(box, a[1], 27, GOLD)
	_label(box, a[2], 15)
	toasts.add_child(card)
	card.reset_size()
	var width := get_viewport().get_visible_rect().size.x # the right edge: clear of titles and buttons
	card.position = Vector2(width, 100.0)
	Audio.play("achievement")
	var tw := card.create_tween()
	tw.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	tw.tween_property(card, "position:x", width - card.size.x - 24.0, 0.4).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_interval(2.4)
	tw.tween_property(card, "modulate:a", 0.0, 0.35)
	tw.tween_callback(func():
		card.queue_free()
		toast_busy = false
		_next_toast())

func _training_step() -> void:
	var p := sim.player
	var done := false
	match train_step:
		0: done = absf(p.in_turn) > 0.5
		1: done = absf(p.in_climb) > 0.5
		2: done = p.boosting and p.speed > 20.0
		3: done = sim.ball.holder == p
		4: done = sim.score[team] > 0
		5: done = p.slot != 0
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

func _skin(file: String, margin: int, pad_x: int, pad_y: int) -> StyleBoxTexture:
	var b := StyleBoxTexture.new()
	b.texture = load("res://assets/ui/%s.png" % file)
	b.set_texture_margin_all(margin)
	b.content_margin_left = pad_x
	b.content_margin_right = pad_x
	b.content_margin_top = pad_y
	b.content_margin_bottom = pad_y
	return b

func _theme() -> Theme:
	var th := Theme.new()
	th.default_font = FONT
	th.default_font_size = 23
	th.set_stylebox("normal", "Button", _skin("button", 18, 18, 8))
	th.set_stylebox("hover", "Button", _skin("button_hover", 18, 18, 8))
	th.set_stylebox("pressed", "Button", _skin("button_down", 18, 18, 8))
	th.set_stylebox("focus", "Button", StyleBoxEmpty.new())
	th.set_stylebox("normal", "LineEdit", _skin("button", 18, 18, 8))
	th.set_stylebox("focus", "LineEdit", StyleBoxEmpty.new())
	th.set_color("font_color", "LineEdit", IVORY)
	th.set_stylebox("panel", "PanelContainer", _skin("panel", 48, 34, 26))
	th.set_color("font_color", "Button", Color(0.96, 0.87, 0.64))
	th.set_color("font_hover_color", "Button", Color(1.0, 0.95, 0.8))
	th.set_color("font_color", "Label", IVORY)
	return th

func _label(parent: Node, text: String, fs := 22, color := IVORY) -> Label:
	var l := Label.new()
	l.text = text
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.add_theme_font_size_override("font_size", fs)
	if fs >= 27:
		l.add_theme_font_override("font", TITLE_FONT)
	l.add_theme_color_override("font_color", color)
	parent.add_child(l)
	return l

func _button(parent: Node, text: String, action: Callable, width := 300.0) -> Button:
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

func _heading(parent: Node, text: String) -> void:
	_label(parent, text, 34, GOLD)
	var rule := ColorRect.new()
	rule.color = Color(0.5, 0.36, 0.14, 0.75)
	rule.custom_minimum_size = Vector2(260, 2)
	rule.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	parent.add_child(rule)

func show_screen(n: String) -> void:
	close_screen()
	screen_name = n
	screen = Control.new()
	screen.theme = _theme()
	ui.add_child(screen)
	screen.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	if n in ["intro", "splash", "celebrate"]:
		call("_screen_" + n, screen)
		if n == "splash":
			screen.modulate.a = 1.0
		return
	var shade := TextureRect.new() # midnight vignette so the arena stays visible but calm
	var g := GradientTexture2D.new()
	g.gradient = Gradient.new()
	g.gradient.set_color(0, Color(0.02, 0.03, 0.08, 0.82 if n == "main" else 0.6))
	g.gradient.set_color(1, Color(0.02, 0.03, 0.08, 0.0 if n == "main" else 0.45))
	g.fill_to = Vector2(0.7 if n == "main" else 1.0, 0.0)
	shade.texture = g
	shade.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	screen.add_child(shade)
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 7)
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	if n == "main":
		screen.add_child(v)
		v.set_anchors_and_offsets_preset(Control.PRESET_LEFT_WIDE)
		v.offset_left = 60
		v.offset_right = 500
	else:
		var centre := CenterContainer.new()
		screen.add_child(centre)
		centre.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		var panel := PanelContainer.new()
		centre.add_child(panel)
		v.custom_minimum_size.x = 460
		panel.add_child(v)
	call("_screen_" + n, v)
	screen.modulate.a = 0.0
	var tw := screen.create_tween()
	tw.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	tw.tween_property(screen, "modulate:a", 1.0, 0.45)

## Externally designed artwork wins over the rendered logo.
static func logo_path() -> String:
	var custom := "res://assets/branding/logo_custom.png"
	return custom if ResourceLoader.exists(custom) else "res://assets/branding/logo.png"

func _screen_main(v: VBoxContainer) -> void:
	var title := TextureRect.new()
	title.name = "logo"
	title.texture = load(logo_path())
	title.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	title.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	title.custom_minimum_size = Vector2(440, 236)
	v.add_child(title)
	var tw := title.create_tween().set_loops()
	tw.tween_property(title, "modulate", Color(1.15, 1.12, 1.04), 1.8).set_trans(Tween.TRANS_SINE)
	tw.tween_property(title, "modulate", Color.WHITE, 1.8).set_trans(Tween.TRANS_SINE)
	_button(v, "Play", show_screen.bind("rival"))
	_button(v, "My Character", show_screen.bind("creator"))
	_button(v, "Training", start_training)
	_button(v, "How to Play", show_screen.bind("howto"))
	_button(v, "Records", show_screen.bind("records"))
	_button(v, "Achievements", show_screen.bind("achievements"))
	_button(v, "Settings", show_screen.bind("settings"))
	_button(v, "Quit", get_tree().quit)
	for b in v.get_children():
		if b is Button:
			b.custom_minimum_size.y = 45

func _card(parent: Node) -> VBoxContainer:
	var c := VBoxContainer.new()
	c.add_theme_constant_override("separation", 6)
	parent.add_child(c)
	return c

func _screen_rival(v: VBoxContainer) -> void:
	_heading(v, "Choose your opponent")
	var mine := int(Store.get_setting("house"))
	_label(v, "You fly for %s" % Houses.ALL[mine].name, 20)
	var row := _row(v)
	for i in Houses.ALL.size():
		if i == mine:
			continue
		var c := _card(row)
		_button(c, Houses.ALL[i].name, func():
			Store.set_setting("rival", i)
			show_screen("difficulty"), 230)
		for bar in [[Houses.ALL[i].primary, 10], [Houses.ALL[i].trim, 4]]:
			var rect := ColorRect.new()
			rect.color = bar[0]
			rect.custom_minimum_size = Vector2(230, bar[1])
			c.add_child(rect)
	_button(v, "Back", show_screen.bind("main"))

# ---- character creator

var draft := {}
var preview_turn: Node3D
var preview_camera: Camera3D
var preview_face := false

func _screen_creator(v: VBoxContainer) -> void:
	draft = Store.data.profile.duplicate()
	draft.house = int(Store.get_setting("house"))
	draft.broom = int(Store.get_setting("broom"))
	preview_face = false
	_heading(v, "Create your flyer" if not draft.created else "Edit your flyer")
	var columns := _row(v)
	var left := _card(columns)
	_build_preview(left)
	var right := _card(columns)
	right.custom_minimum_size.x = 440
	var names := _row(right)
	for field in [["first", "First name"], ["last", "Last name"]]:
		var edit := LineEdit.new()
		edit.name = field[0]
		edit.placeholder_text = field[1]
		edit.text = draft[field[0]]
		edit.max_length = 14
		edit.custom_minimum_size = Vector2(212, 48)
		edit.text_changed.connect(func(x): draft[field[0]] = x)
		names.add_child(edit)
	var rows := [
		["Body", "sex", 2, func(): return Profile.SEXES[draft.sex]],
		["Hairstyle", "hair", 4, func(): return Profile.HAIR_NAMES[draft.sex][draft.hair]],
		["Hair colour", "hair_color", 4, func(): return Profile.HAIR_COLOR_NAMES[draft.hair_color]],
		["Skin", "skin", 4, func(): return Profile.SKIN_NAMES[draft.skin]],
		["House", "house", 4, func(): return Houses.ALL[draft.house].name],
		["Broom", "broom", 3, func(): return Houses.BROOMS[draft.broom][0]],
		["Number", "number", 100, func(): return str(int(draft.number))],
	]
	var buttons := []
	var refresh := func():
		for i in rows.size():
			buttons[i].text = "%s:  %s" % [rows[i][0], rows[i][3].call()]
		_refresh_preview()
	for item in rows:
		var row := _row(right)
		row.add_theme_constant_override("separation", 6)
		var step := func(by: int):
			draft[item[1]] = posmod(int(draft[item[1]]) + by, item[2])
			refresh.call()
		var down := _button(row, "<", step.bind(-1), 64)
		down.name = item[1] + "_down"
		var value := _button(row, item[0], step.bind(1), 300)
		value.name = item[1]
		var up := _button(row, ">", step.bind(1), 64)
		up.name = item[1] + "_up"
		for b in [down, value, up]:
			b.custom_minimum_size.y = 46
		buttons.append(value)
	var actions := _row(right)
	_button(actions, "Confirm", func():
		Store.save_profile(_draft_profile(), draft.house, draft.broom)
		to_menu(), 216)
	if draft.created:
		_button(actions, "Cancel", to_menu, 216)
	refresh.call()

func _draft_profile() -> Dictionary:
	var p := {}
	for key in Store.data.profile:
		p[key] = draft[key]
	p.first = String(p.first).strip_edges()
	p.last = String(p.last).strip_edges()
	return p

## Drag to turn the flyer; the face view is for choosing hair and skin.
func _build_preview(parent: Node) -> void:
	var box := SubViewportContainer.new()
	box.custom_minimum_size = Vector2(540, 430)
	box.stretch = true
	parent.add_child(box)
	var vp := SubViewport.new()
	vp.own_world_3d = true
	vp.transparent_bg = true
	vp.msaa_3d = Viewport.MSAA_4X
	box.add_child(vp)
	preview_turn = Node3D.new()
	preview_turn.rotation.y = -0.9
	vp.add_child(preview_turn)
	preview_camera = Camera3D.new()
	vp.add_child(preview_camera)
	for item in [[Vector3(-0.6, 0.6, 0), 1.25, Color(1.0, 0.9, 0.76)], [Vector3(-0.3, -2.3, 0), 0.8, Color(0.6, 0.7, 1.0)]]:
		var light := DirectionalLight3D.new()
		light.rotation = item[0]
		light.light_energy = item[1]
		light.light_color = item[2]
		vp.add_child(light)
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_CLEAR_COLOR
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color(0.5, 0.47, 0.46)
	vp.add_child(env)
	box.gui_input.connect(func(e: InputEvent):
		if e is InputEventMouseMotion and e.button_mask & MOUSE_BUTTON_MASK_LEFT:
			preview_turn.rotation.y += e.relative.x * 0.012)
	var view := _button(parent, "Show face", func(): pass, 220)
	view.name = "view"
	view.pressed.connect(func():
		preview_face = not preview_face
		view.text = "Show broom" if preview_face else "Show face"
		preview_turn.rotation.y = -0.45 if preview_face else -0.9
		_refresh_preview())
	_label(parent, "Drag to rotate", 16)

func _refresh_preview() -> void:
	for c in preview_turn.get_children():
		preview_turn.remove_child(c)
		c.queue_free()
	Houses.current[0] = int(draft.house)
	Mats.reset()
	var holder := Node3D.new()
	preview_turn.add_child(holder)
	var m := World.model(World.rider_asset(draft), holder)
	for mat: ShaderMaterial in World.dress_rider(m, 0, draft).robes:
		mat.set_shader_parameter("speed", 0.25)
	World.model("broom_%d" % int(draft.broom), holder)
	if preview_face:
		var skel: Skeleton3D = m.find_children("*", "Skeleton3D", true, false)[0]
		var head := skel.get_bone_global_rest(skel.find_bone("head")).origin
		holder.position = -head - Vector3(0, 0.07, 0.03)
		preview_camera.fov = 26
		preview_camera.position = Vector3(0, 0.03, 1.05)
		preview_camera.rotation.x = -0.02
	else:
		holder.position = Vector3(0, -0.34, 0)
		preview_camera.fov = 34
		preview_camera.position = Vector3(0, 0.25, 3.1)
		preview_camera.rotation.x = -0.08

# ---- pre-match presentation

func _screen_intro(root: Control) -> void:
	var caption := _label(root, "", 34, GOLD)
	caption.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	caption.offset_top = 36
	var roster := _label(root, "", 19)
	roster.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	roster.offset_top = -110
	roster.offset_bottom = -30
	for l in [caption, roster]:
		l.add_theme_color_override("font_outline_color", Color(0.02, 0.03, 0.08))
		l.add_theme_constant_override("outline_size", 8)
	var skip := _button(root, "Skip", end_intro, 150)
	skip.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	skip.offset_left = -190
	skip.offset_top = 30
	skip.offset_right = -40
	skip.offset_bottom = 84
	var update := func():
		var at := world.intro_t
		if at >= 6.0:
			caption.text = "%s  vs  %s" % [Houses.get_side(0).name, Houses.get_side(1).name]
			roster.text = "Three hoops at each end. Yours to defend are behind you."
			return
		var side := 0 if at < 3.0 else 1
		var names := []
		for r in sim.riders:
			if r.team == side:
				var mine: bool = r == sim.player
				names.append("%s #%d" % [Profile.full_name(r, mine), int(Profile.look(r, mine).number)])
		caption.text = Houses.get_side(side).name
		roster.text = "   ".join(names.slice(0, 4)) + "\n" + "   ".join(names.slice(4))
	update.call()
	var timer := Timer.new()
	timer.wait_time = 0.1
	timer.autostart = true
	timer.timeout.connect(update)
	root.add_child(timer)

func _screen_difficulty(v: VBoxContainer) -> void:
	_heading(v, "Choose difficulty")
	_label(v, "%s  vs  %s" % [Houses.ALL[int(Store.get_setting("house"))].name, Houses.ALL[int(Store.get_setting("rival"))].name], 20)
	_label(v, "3 minutes. Catch the Golden Snitch to win at once.", 17)
	for i in 3:
		_button(v, DIFFICULTIES[i], func():
			difficulty = i
			start_match())
	_button(v, "Back", show_screen.bind("rival"))

func _screen_howto(v: VBoxContainer) -> void:
	_heading(v, "How to Play")
	_label(v, "\n".join([
		"Seven a side. Throw the Quaffle through a rival hoop: 10 points.",
		"The Golden Snitch appears after a minute. Only you can catch it,",
		"and catching it wins the match, whatever the score.",
		"",
		"Every rider can do everything: fly, catch, pass, shoot, defend, dodge.",
		"Left stick steers. Drag the right side to look and climb or dive.",
		"BOOST (double tap to dodge).  SWITCH changes rider.  PASS / call.",
		"The big button does whatever helps most right now.",
		"Keys: WASD, Space/C, Shift, E, Q, F, Tab, Esc.",
	]), 20)
	_button(v, "Back", show_screen.bind("main"))

func _screen_records(v: VBoxContainer) -> void:
	var s: Dictionary = Store.data.stats
	_heading(v, "Records")
	_label(v, "Played %d   Wins %d   Losses %d" % [s.played, s.wins, s.losses])
	_label(v, "Goals %d   Passes %d   Saves %d   Snitches %d   Bludger hits %d" % [s.goals, s.passes, s.saves, s.captures, s.hits], 20)
	for pair in [["Best matches", Store.data.high_scores], ["Recent", Store.data.history.slice(0, 3)]]:
		_label(v, pair[0], 24, GOLD)
		for e in pair[1]:
			_label(v, "%d - %d   %s   %s" % [e["for"], e["against"], DIFFICULTIES[clampi(int(e.get("difficulty", 1)), 0, 2)], e.get("date", "")], 20)
		if pair[1].is_empty():
			_label(v, "No matches yet", 20)
	_button(v, "Back", show_screen.bind("main"))

func _screen_settings(v: VBoxContainer) -> void:
	_heading(v, "Settings")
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
	_button(v, "Controls: " + ("Manual" if int(Store.get_setting("controls")) == 1 else "Arcade"), func():
		Store.set_setting("controls", 1 - int(Store.get_setting("controls")))
		if not get_tree().paused:
			hud.layout()
		else:
			sim.arcade = int(Store.get_setting("controls")) == 0
			hud.layout()
		show_screen("settings"))
	_button(v, "Vibration: " + ("On" if Store.get_setting("vibration") else "Off"), func():
		Store.set_setting("vibration", not Store.get_setting("vibration"))
		vibrate(100)
		show_screen("settings"))
	_button(v, "Graphics: " + QUALITY[int(Store.get_setting("quality"))], func():
		Store.set_setting("quality", (int(Store.get_setting("quality")) + 1) % 3)
		if mode == "demo":
			start_world("demo")
		show_screen("settings"))
	if mode != "demo":
		_label(v, "Graphics changes apply from the next match", 18)
	_button(v, "Back", back)

func _screen_pause(v: VBoxContainer) -> void:
	_heading(v, "Paused")
	_button(v, "Resume", resume)
	_button(v, "Restart", start_training if mode == "training" else start_match)
	_button(v, "Settings", show_screen.bind("settings"))
	_button(v, "Main Menu", to_menu)

func _screen_results(v: VBoxContainer) -> void:
	var won := sim.winner() == team
	_label(v, "VICTORY" if won else "DEFEAT", 60, GOLD if won else Color(0.66, 0.72, 0.9))
	_label(v, "%s %d  -  %d %s" % [Houses.get_side(0).name, sim.score[0], sim.score[1], Houses.get_side(1).name], 30)
	var s := sim.stats
	_label(v, "%s  #%d" % [Profile.full_name(sim.player, true), int(Store.data.profile.number)], 22, GOLD)
	if sim.snitch_winner >= 0:
		_label(v, "Decided by the Golden Snitch", 20)
	_label(v, "Goals %d   Passes %d   Saves %d" % [s.goals, s.passes, s.saves], 22)
	_button(v, "Play Again", start_match)
	_button(v, "Main Menu", to_menu)
