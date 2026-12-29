class_name Hud
extends Control
## Scoreboard, markers and multitouch controls, drawn in one canvas item.

signal pause_pressed

const NAVY := Color(0.05, 0.08, 0.18, 0.82)
const GOLD := Color(0.95, 0.76, 0.32)
const TEAM := [Color(0.82, 0.16, 0.18), Color(0.25, 0.55, 0.95)]

var sim: Sim
var world: World
var safe := Rect2()
var stick_id := -1
var stick_origin := Vector2.ZERO
var stick := Vector2.ZERO
var held := {} # touch index -> button name
var buttons := {} # name -> [center, radius]
var banner := ""
var banner_t := 0.0
var hint := ""

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	resized.connect(layout)
	layout()

func layout() -> void:
	safe = Rect2(Vector2.ZERO, size)
	if OS.has_feature("android"):
		var win := Vector2(DisplayServer.window_get_size())
		var area := Rect2(DisplayServer.get_display_safe_area())
		if win.x > 0 and area.size.x > 0:
			var k := size / win
			safe = safe.intersection(Rect2(area.position * k, area.size * k))
	var e := safe.end
	buttons = {
		"action": [e - Vector2(130, 130), 74.0], "pass": [e - Vector2(292, 90), 54.0],
		"boost": [e - Vector2(108, 302), 56.0], "dodge": [e - Vector2(264, 232), 50.0],
		"up": [e - Vector2(422, 172), 48.0], "down": [e - Vector2(422, 62), 48.0],
		"switch": [e - Vector2(90, 440), 46.0], "pause": [Vector2(e.x - 52, safe.position.y + 48), 34.0],
	}
	if stick_id < 0:
		stick_origin = Vector2(safe.position.x + 170, e.y - 170)

func release_all() -> void:
	stick_id = -1
	stick = Vector2.ZERO
	held.clear()
	layout()

func button_at(p: Vector2) -> String:
	for n in buttons:
		if p.distance_to(buttons[n][0]) <= buttons[n][1] + 8.0:
			return n
	return ""

func touch(index: int, pos: Vector2, pressed: bool) -> void:
	if not pressed:
		if index == stick_id:
			stick_id = -1
			stick = Vector2.ZERO
			layout()
		held.erase(index)
		return
	var b := button_at(pos)
	if b != "":
		held[index] = b
		press(b)
	elif pos.x < size.x * 0.45 and pos.y > size.y * 0.25 and stick_id < 0:
		stick_id = index
		stick_origin = pos
		stick = Vector2.ZERO

func drag(index: int, pos: Vector2) -> void:
	if index == stick_id:
		stick = ((pos - stick_origin) / 90.0).limit_length(1.0)

func press(b: String) -> void:
	if b == "pause":
		pause_pressed.emit()
		return
	if sim == null or sim.player == null:
		return
	match b:
		"action": sim.action(sim.player)
		"pass": sim.secondary(sim.player)
		"dodge": sim.dodge(sim.player)
		"switch": sim.switch_player()
		"boost":
			if sim.player.stamina > 5.0:
				Audio.play("boost")

func _input(event: InputEvent) -> void:
	if not is_visible_in_tree() or get_tree().paused:
		return
	if event is InputEventScreenTouch:
		touch(event.index, event.position, event.pressed)
	elif event is InputEventScreenDrag:
		drag(event.index, event.position)
	elif event is InputEventKey and event.pressed and not event.echo:
		var keys := {KEY_E: "action", KEY_Q: "pass", KEY_F: "dodge", KEY_TAB: "switch", KEY_ESCAPE: "pause"}
		if keys.has(event.keycode):
			press(keys[event.keycode])
			get_viewport().set_input_as_handled()

## Writes joystick, held buttons and debug keys into the controlled rider.
func apply_input() -> void:
	if sim == null or sim.player == null:
		return
	var p := sim.player
	var key := func(a, b): return Input.is_physical_key_pressed(a) or Input.is_physical_key_pressed(b)
	var sens: float = Store.get_setting("sensitivity")
	var turn: float = stick.x * sens
	var thr: float = -stick.y * 1.25
	if key.call(KEY_A, KEY_LEFT):
		turn -= 1.0
	if key.call(KEY_D, KEY_RIGHT):
		turn += 1.0
	if key.call(KEY_W, KEY_UP):
		thr += 1.0
	if key.call(KEY_S, KEY_DOWN):
		thr -= 1.0
	p.turn = clampf(turn, -1.0, 1.0)
	p.throttle = clampf(thr, -1.0, 1.0)
	var v := held.values()
	p.climb = float(v.has("up") or key.call(KEY_SPACE, KEY_SPACE)) - float(v.has("down") or key.call(KEY_C, KEY_CTRL))
	p.boost = v.has("boost") or key.call(KEY_SHIFT, KEY_SHIFT)

func show_banner(text: String, secs := 2.0) -> void:
	banner = text
	banner_t = secs

func _process(delta: float) -> void:
	banner_t = maxf(0.0, banner_t - delta)
	queue_redraw()

func _text(p: Vector2, s: String, fs: int, color := Color.WHITE, width := 600.0) -> void:
	var font := ThemeDB.fallback_font
	var at := p - Vector2(width / 2.0, 0)
	draw_string_outline(font, at, s, HORIZONTAL_ALIGNMENT_CENTER, width, fs, 6, Color(0, 0, 0, 0.7))
	draw_string(font, at, s, HORIZONTAL_ALIGNMENT_CENTER, width, fs, color)

func _marker(world_pos: Vector3, label: String, color: Color, edge := true) -> void:
	var cam := world.camera
	var behind := cam.is_position_behind(world_pos)
	var p := cam.unproject_position(world_pos)
	var area := safe.grow(-minf(60.0, safe.size.y * 0.2))
	var off := behind or not area.has_point(p)
	if off:
		if not edge:
			return
		var local := cam.global_transform.affine_inverse() * world_pos
		var dir := Vector2(local.x, -local.y).normalized()
		p = area.get_center() + dir * area.size * 0.5
		p = p.clamp(area.position, area.end)
	draw_colored_polygon(PackedVector2Array([p + Vector2(0, -10), p + Vector2(9, 0), p + Vector2(0, 10), p + Vector2(-9, 0)]), color)
	_text(p + Vector2(0, -16), label, 18, color, 160)

func _draw() -> void:
	if sim == null or world == null or world.camera == null:
		return
	var cx := safe.get_center().x
	var top := safe.position.y
	var p := sim.player
	# world markers
	if p != null and sim.state != Sim.State.ENDED:
		if sim.ball.holder != p:
			var bc: Color = Color.WHITE if sim.ball.holder == null else TEAM[sim.ball.holder.team]
			_marker(sim.ball.pos, "BALL", bc)
		if sim.wisp_active:
			_marker(sim.wisp_pos, "WISP", GOLD)
		for h in sim.hazards:
			if h.target == p and h.rest <= 0.0:
				_marker(h.pos, "! ORB !", Color(0.9, 0.4, 1.0))
		if sim.ball.holder == p:
			var i := sim.aim_hoop(p)
			if i >= 0:
				_marker(Sim.hoop_pos(p.team, i), "AIM", GOLD)
			else:
				_marker(Sim.hoop_pos(p.team, 1), "GOAL", GOLD)
			var mate := sim.pass_target(p)
			if mate != null:
				_marker(mate.pos, "PASS", TEAM[p.team], false)
	# scoreboard
	if not sim.training:
		draw_rect(Rect2(cx - 280, top + 8, 560, 64), NAVY)
		draw_rect(Rect2(cx - 280, top + 8, 560, 64), GOLD, false, 2.0)
		_text(Vector2(cx - 180, top + 34), "PHOENIX", 20, TEAM[0], 180)
		_text(Vector2(cx - 180, top + 64), str(sim.score[0]), 30, Color.WHITE, 180)
		_text(Vector2(cx + 180, top + 34), "WOLVES", 20, TEAM[1], 180)
		_text(Vector2(cx + 180, top + 64), str(sim.score[1]), 30, Color.WHITE, 180)
		var secs := int(ceil(sim.time_left))
		_text(Vector2(cx, top + 52), "OVERTIME" if sim.overtime else "%d:%02d" % [secs / 60, secs % 60], 32, GOLD, 180)
	if sim.state == Sim.State.COUNTDOWN:
		_text(Vector2(cx, size.y * 0.42), str(int(ceil(sim.state_t))), 110, GOLD)
	elif banner_t > 0.0:
		_text(Vector2(cx, size.y * 0.3), banner, 44, GOLD, 1100)
	if hint != "":
		draw_rect(Rect2(cx - 400, top + 84, 800, 48), NAVY)
		_text(Vector2(cx, top + 116), hint, 24, Color.WHITE, 790)
	if p == null:
		return
	# role and stamina
	var bx := safe.position.x + 20
	draw_rect(Rect2(bx, top + 8, 260, 64), NAVY)
	_text(Vector2(bx + 130, top + 34), Sim.ROLE_NAMES[p.role].to_upper() + ("  (has ball)" if sim.ball.holder == p else ""), 20, TEAM[p.team], 250)
	draw_rect(Rect2(bx + 14, top + 46, 232, 16), Color(0, 0, 0, 0.6))
	draw_rect(Rect2(bx + 14, top + 46, 232 * p.stamina / 100.0, 16), Color(0.35, 0.9, 0.55) if p.stamina > 25 else Color(0.95, 0.4, 0.2))
	# touch controls
	draw_circle(stick_origin, 90, Color(0.05, 0.08, 0.18, 0.45))
	draw_arc(stick_origin, 90, 0, TAU, 40, GOLD, 3.0)
	draw_circle(stick_origin + stick * 70.0, 38, Color(0.95, 0.76, 0.32, 0.8))
	var labels := {"action": sim.action_label(p), "pass": "PASS" if sim.ball.holder == p else "CALL",
		"boost": "BOOST", "dodge": "DODGE", "up": "UP", "down": "DOWN", "switch": "SWITCH", "pause": "II"}
	var active := held.values()
	for n in buttons:
		var c: Vector2 = buttons[n][0]
		var rad: float = buttons[n][1]
		draw_circle(c, rad, Color(0.95, 0.76, 0.32, 0.6) if active.has(n) else Color(0.05, 0.08, 0.18, 0.6))
		draw_arc(c, rad, 0, TAU, 40, GOLD, 3.0)
		_text(c + Vector2(0, 8), labels[n], 26 if n == "action" else 19, Color.WHITE, rad * 2.2)
