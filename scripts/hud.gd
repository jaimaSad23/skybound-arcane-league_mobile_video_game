class_name Hud
extends Control
## Scoreboard, markers and multitouch controls, drawn in one canvas item.

signal pause_pressed

const NAVY := Color(0.035, 0.05, 0.1, 0.62)
const GOLD := Color(0.86, 0.72, 0.45)
var TEAM := [Color.RED, Color.BLUE]
const FONT := preload("res://assets/im_fell.ttf") # buttons and text
const NUMBER_FONT := preload("res://assets/cinzel_decorative.ttf") # IM Fell numerals read as letters on a scoreboard

var sim: Sim
var world: World
var safe := Rect2()
var stick_id := -1
var stick_origin := Vector2.ZERO
var stick := Vector2.ZERO
var aim_id := -1 # right-hand drag: look around and fly up or down
var aim_origin := Vector2.ZERO
var aim := Vector2.ZERO
var last_boost_tap := -1.0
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
	# arcade shows four actions; the manual scheme adds height and dodge buttons
	buttons = {
		"action": [e - Vector2(112, 112), 66.0], "pass": [e - Vector2(262, 76), 48.0],
		"boost": [e - Vector2(78, 262), 50.0], "switch": [e - Vector2(226, 216), 40.0],
		"pause": [Vector2(e.x - 42, safe.position.y + 40), 26.0],
	}
	if manual():
		buttons.merge({"up": [e - Vector2(380, 156), 40.0], "down": [e - Vector2(380, 60), 40.0], "dodge": [e - Vector2(80, 384), 38.0]})
	if stick_id < 0:
		stick_origin = Vector2(safe.position.x + 160, e.y - 150)

func manual() -> bool:
	return int(Store.get_setting("controls")) == 1

func release_all() -> void:
	stick_id = -1
	stick = Vector2.ZERO
	aim_id = -1
	aim = Vector2.ZERO
	held.clear()
	layout()

func button_at(p: Vector2) -> String:
	for n in buttons:
		if p.distance_to(buttons[n][0]) <= buttons[n][1] + 12.0:
			return n
	return ""

func touch(index: int, pos: Vector2, pressed: bool) -> void:
	if not pressed:
		if index == stick_id:
			stick_id = -1
			stick = Vector2.ZERO
			layout()
		if index == aim_id:
			aim_id = -1
			aim = Vector2.ZERO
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
	elif pos.x >= size.x * 0.45 and aim_id < 0:
		aim_id = index
		aim_origin = pos
		aim = Vector2.ZERO

func drag(index: int, pos: Vector2) -> void:
	if index == stick_id:
		stick = ((pos - stick_origin) / 74.0).limit_length(1.0)
	elif index == aim_id:
		aim = ((pos - aim_origin) / 110.0).limit_length(1.0)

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
			var now := Time.get_ticks_msec() / 1000.0
			if now - last_boost_tap < 0.32: # double tap rolls out of a bludger's path
				sim.dodge(sim.player)
			last_boost_tap = now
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
	var turn: float = signf(stick.x) * pow(absf(stick.x), 1.4) * sens # gentle near the centre
	var thr: float = -stick.y
	if key.call(KEY_A, KEY_LEFT):
		turn -= 1.0
	if key.call(KEY_D, KEY_RIGHT):
		turn += 1.0
	if key.call(KEY_W, KEY_UP):
		thr += 1.0
	if key.call(KEY_S, KEY_DOWN):
		thr -= 1.0
	var v := held.values()
	var climb := float(v.has("up") or key.call(KEY_SPACE, KEY_SPACE)) - float(v.has("down") or key.call(KEY_C, KEY_CTRL))
	if climb == 0.0 and absf(aim.y) > 0.12:
		climb = clampf(-aim.y * 1.35, -1.0, 1.0)
	sim.arcade = not manual()
	sim.look = -aim.x * 1.1
	p.in_turn = clampf(turn, -1.0, 1.0)
	p.in_climb = climb
	p.in_thrust = clampf(thr, -1.0, 1.0)
	if manual():
		p.turn = p.in_turn
		p.throttle = clampf(thr * 1.25, -1.0, 1.0)
		p.climb = climb
	p.boost = v.has("boost") or key.call(KEY_SHIFT, KEY_SHIFT)

func show_banner(text: String, secs := 2.0) -> void:
	banner = text
	banner_t = secs

func _process(delta: float) -> void:
	banner_t = maxf(0.0, banner_t - delta)
	queue_redraw()

func _text(p: Vector2, s: String, fs: int, color := Color.WHITE, width := 600.0) -> void:
	var font: Font = NUMBER_FONT if s.replace(":", "").is_valid_int() else FONT
	var at := p - Vector2(width / 2.0, 0)
	draw_string_outline(font, at, s, HORIZONTAL_ALIGNMENT_CENTER, width, fs, 4, Color(0, 0, 0, 0.55))
	draw_string(font, at, s, HORIZONTAL_ALIGNMENT_CENTER, width, fs, color)

## Horizontal band that fades out at both ends, edged with a hairline.
func _band(r: Rect2, color: Color) -> void:
	var clear := Color(color, 0.0)
	var x := [r.position.x, r.position.x + r.size.x * 0.18, r.end.x - r.size.x * 0.18, r.end.x]
	var c := [clear, color, color, clear]
	var line := [Color(GOLD, 0.0), Color(GOLD, 0.7), Color(GOLD, 0.7), Color(GOLD, 0.0)]
	for i in 3:
		draw_polygon(PackedVector2Array([Vector2(x[i], r.position.y), Vector2(x[i + 1], r.position.y), Vector2(x[i + 1], r.end.y), Vector2(x[i], r.end.y)]),
			PackedColorArray([c[i], c[i + 1], c[i + 1], c[i]]))
		for y in [r.position.y, r.end.y]:
			draw_polyline_colors(PackedVector2Array([Vector2(x[i], y), Vector2(x[i + 1], y)]), PackedColorArray([line[i], line[i + 1]]), 1.0, true)

func _diamond(p: Vector2, r: float, color: Color) -> void:
	var pts := PackedVector2Array([p + Vector2(0, -r), p + Vector2(r * 0.75, 0), p + Vector2(0, r), p + Vector2(-r * 0.75, 0)])
	draw_colored_polygon(pts, color)
	pts.append(pts[0])
	draw_polyline(pts, Color(GOLD, 0.9), 1.5, true)

func _icon(kind: String, c: Vector2, r: float) -> void:
	var col := Color(1.0, 0.95, 0.85, 0.95)
	var w := maxf(2.0, r * 0.09)
	var u := r * 0.5
	var lines := func(points: Array) -> void:
		var pts := PackedVector2Array()
		for q: Vector2 in points:
			pts.append(c + q * u)
		draw_polyline(pts, col, w, true)
	var ring := func(o: Vector2, rad: float, from := 0.0, to := TAU) -> void:
		draw_arc(c + o * u, rad * u, from, to, 24, col, w, true)
	match kind:
		"SHOOT":
			ring.call(Vector2(0.3, -0.3), 0.6)
			lines.call([Vector2(-0.95, 0.95), Vector2(0.25, -0.25)])
			lines.call([Vector2(-0.25, -0.2), Vector2(0.3, -0.3), Vector2(0.2, 0.25)])
		"CATCH", "STEAL":
			ring.call(Vector2.ZERO, 0.34)
			ring.call(Vector2.ZERO, 0.85, 0.35, PI - 0.35)
			ring.call(Vector2.ZERO, 0.85, PI + 0.35, TAU - 0.35)
		"BLOCK":
			lines.call([Vector2(-0.7, -0.7), Vector2(0, -0.95), Vector2(0.7, -0.7), Vector2(0.55, 0.35), Vector2(0, 0.95), Vector2(-0.55, 0.35), Vector2(-0.7, -0.7)])
		"STRIKE":
			lines.call([Vector2(0.2, -1), Vector2(-0.45, 0.15), Vector2(0.05, 0.1), Vector2(-0.2, 1), Vector2(0.55, -0.2), Vector2(0.0, -0.15), Vector2(0.2, -1)])
		"CAPTURE":
			ring.call(Vector2.ZERO, 0.25)
			for s in [-1.0, 1.0]:
				lines.call([Vector2(0.3 * s, -0.05), Vector2(1.0 * s, -0.65), Vector2(0.75 * s, -0.05), Vector2(0.95 * s, 0.0), Vector2(0.3 * s, 0.2)])
		"pass":
			lines.call([Vector2(-0.8, -0.35), Vector2(0.75, -0.35), Vector2(0.4, -0.7)])
			lines.call([Vector2(0.8, 0.35), Vector2(-0.75, 0.35), Vector2(-0.4, 0.7)])
		"boost":
			for dy in [-0.45, 0.35]:
				lines.call([Vector2(-0.65, dy + 0.35), Vector2(0, dy - 0.3), Vector2(0.65, dy + 0.35)])
		"dodge":
			ring.call(Vector2.ZERO, 0.7, PI * 0.15, PI * 1.65)
			lines.call([Vector2(0.05, -0.95), Vector2(0.4, -0.62), Vector2(0.0, -0.32)])
		"up":
			lines.call([Vector2(-0.7, 0.3), Vector2(0, -0.4), Vector2(0.7, 0.3)])
		"down":
			lines.call([Vector2(-0.7, -0.3), Vector2(0, 0.4), Vector2(0.7, -0.3)])
		"switch":
			ring.call(Vector2(0, -0.4), 0.32)
			ring.call(Vector2(0, 0.85), 0.75, PI * 1.15, PI * 1.85)
			lines.call([Vector2(0.55, -0.75), Vector2(0.95, -0.35), Vector2(0.55, 0.05)])
		"pause":
			for x in [-0.3, 0.3]:
				lines.call([Vector2(x, -0.55), Vector2(x, 0.55)])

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
	else:
		if label == "QUAFFLE" or label == "SNITCH":
			draw_arc(p, 15.0, 0, TAU, 28, Color(color, 0.7), 1.5, true)
		p.y -= 26.0
	_diamond(p, 7.0, Color(color, 0.85))
	if off or label.begins_with("!") or label == "AIM":
		_text(p + Vector2(0, -12), label, 14, color, 160)

## Pulsing halo around the hoop a shot will go for.
func _hoop_glow(at: Vector3) -> void:
	var cam := world.camera
	if cam.is_position_behind(at):
		return
	var c := cam.unproject_position(at)
	var r := maxf(8.0, c.distance_to(cam.unproject_position(at + Vector3(0, 1.1, 0))))
	var pulse := 0.75 + 0.25 * sin(Time.get_ticks_msec() / 160.0)
	for w in [[9.0, 0.16], [5.0, 0.32], [2.5, 0.95]]:
		draw_arc(c, r, 0, TAU, 48, Color(1.0, 0.82, 0.4, w[1] * pulse), w[0], true)

## Names above riders: team-mates quietly, opponents marked in their colour.
func _names(me: Sim.Rider) -> void:
	var cam := world.camera
	for i in sim.riders.size():
		var r: Sim.Rider = sim.riders[i]
		if r == me:
			continue
		var at: Vector3 = world.views[i].root.position + Vector3(0, 1.25, 0)
		var dist := cam.global_position.distance_to(at)
		if cam.is_position_behind(at) or dist < 2.5 or cam.unproject_position(at).y < safe.position.y + 100.0:
			continue
		var p := cam.unproject_position(at)
		if not get_rect().has_point(p): # far off screen the marker degenerates
			continue
		var foe := r.team != me.team
		if foe:
			_diamond(p + Vector2(0, 8), 5.0, TEAM[r.team])
		if dist < 45.0:
			var own := r.team == sim.player_team and r.slot == 0 # your own flyer after SWITCH
			var name_text := Profile.full_name(r, own).get_slice(" ", 0 if own else 1)
			var c: Color = TEAM[r.team].lightened(0.35) if foe else Color(0.9, 0.92, 0.95, 0.72)
			_text(p, name_text, 13 if foe else 12, c, 160)
		elif not foe:
			draw_circle(p, 2.5, Color(TEAM[r.team].lightened(0.4), 0.8))

func goal_text(p: Sim.Rider) -> String:
	for h in sim.hazards:
		if h.target == p and h.rest <= 0.0 and h.pos.distance_to(p.pos) < 16.0:
			return "Double-tap BOOST to dodge the Bludger"
	if sim.wisp_active:
		return "Catch the Golden Snitch to win the match!"
	if sim.ball.holder == p:
		return "Fly at the glowing hoop and tap SHOOT"
	if sim.ball.holder == null:
		return "Fly into the Quaffle to catch it"
	if sim.ball.holder.team == p.team:
		return "Get clear, then tap PASS to call for it"
	return "Close on the carrier and tap STEAL"

func _draw() -> void:
	if sim == null or world == null or world.camera == null:
		return
	TEAM = [Houses.get_side(0).ui, Houses.get_side(1).ui]
	var cx := safe.get_center().x
	var top := safe.position.y
	var p := sim.player
	if p != null and sim.state != Sim.State.ENDED:
		_names(p)
		if sim.ball.holder != p:
			_marker(sim.ball.pos, "QUAFFLE", Color.WHITE if sim.ball.holder == null else TEAM[sim.ball.holder.team])
		if sim.wisp_active:
			_marker(sim.wisp_pos, "SNITCH", GOLD)
		for h in sim.hazards:
			if h.target == p and h.rest <= 0.0:
				_marker(h.pos, "! BLUDGER !", Color(0.85, 0.5, 1.0))
		if sim.ball.holder == p:
			var i := sim.aim_hoop(p)
			var hoop := Sim.hoop_pos(p.team, maxi(i, 0) if i >= 0 else 1)
			_hoop_glow(hoop)
			_marker(hoop, "AIM" if i >= 0 else "GOAL", GOLD)
			var mate := sim.pass_target(p)
			if mate != null:
				_marker(mate.pos, "PASS", TEAM[p.team], false)
	if not sim.training:
		_band(Rect2(cx - 250, top + 10, 500, 44), NAVY)
		_diamond(Vector2(cx - 180, top + 32), 11.0, TEAM[0])
		_diamond(Vector2(cx + 180, top + 32), 11.0, TEAM[1])
		_text(Vector2(cx - 118, top + 38), Houses.get_side(0).name.to_upper(), 14, Color.WHITE, 120)
		_text(Vector2(cx + 118, top + 38), Houses.get_side(1).name.to_upper(), 14, Color.WHITE, 120)
		_text(Vector2(cx - 54, top + 43), str(sim.score[0]), 27, Color.WHITE, 70)
		_text(Vector2(cx + 54, top + 43), str(sim.score[1]), 27, Color.WHITE, 70)
		var secs := int(ceil(sim.time_left))
		_text(Vector2(cx, top + 40), "SUDDEN DEATH" if sim.overtime else "%d:%02d" % [secs / 60, secs % 60], 12 if sim.overtime else 21, Color(1.0, 0.9, 0.65), 90)
	if sim.state == Sim.State.COUNTDOWN:
		_text(Vector2(cx, size.y * 0.4), str(int(ceil(sim.state_t))), 96, Color(1.0, 0.92, 0.75))
	elif banner_t > 0.0:
		_band(Rect2(cx - 420, size.y * 0.2, 840, 58), Color(NAVY, 0.55 * minf(1.0, banner_t * 2.0)))
		_text(Vector2(cx, size.y * 0.2 + 39), banner, 28, Color(1.0, 0.9, 0.68, minf(1.0, banner_t * 2.0)), 1100)
	if hint == "" and p != null and sim.state == Sim.State.PLAYING and banner_t <= 0.0:
		_band(Rect2(cx - 300, top + 58, 600, 28), Color(NAVY, 0.75))
		_text(Vector2(cx, top + 78), goal_text(p), 16, Color(1.0, 0.93, 0.74), 700)
	if hint != "":
		_band(Rect2(cx - 380, top + 66, 760, 36), NAVY)
		_text(Vector2(cx, top + 90), hint, 17, Color.WHITE, 750)
	if p == null:
		return
	var bx := safe.position.x + 24
	_band(Rect2(bx - 30, top + 12, 300, 42), NAVY)
	_diamond(Vector2(bx + 8, top + 34), 12.0, TEAM[p.team])
	_text(Vector2(bx + 126, top + 32), Profile.full_name(p, p.slot == 0).get_slice(" ", 0).to_upper() + ("  -  QUAFFLE" if sim.ball.holder == p else ""), 16, Color(0.97, 0.92, 0.82), 200)
	draw_rect(Rect2(bx + 28, top + 40, 190, 5), Color(0, 0, 0, 0.45))
	draw_rect(Rect2(bx + 28, top + 40, 190 * p.stamina / 100.0, 5), Color(0.9, 0.78, 0.45) if p.stamina > 25 else Color(0.92, 0.35, 0.2))
	# touch controls
	draw_circle(stick_origin, 74, Color(0.03, 0.04, 0.08, 0.22))
	draw_arc(stick_origin, 74, 0, TAU, 56, Color(GOLD, 0.45), 1.5, true)
	draw_circle(stick_origin + stick * 56.0, 28, Color(0.95, 0.9, 0.8, 0.42))
	draw_arc(stick_origin + stick * 56.0, 28, 0, TAU, 40, Color(GOLD, 0.8), 1.5, true)
	var active := held.values()
	var label := sim.action_label(p)
	for n: String in buttons:
		var c: Vector2 = buttons[n][0]
		var rad: float = buttons[n][1]
		draw_circle(c, rad, Color(GOLD, 0.45) if active.has(n) else Color(0.03, 0.04, 0.09, 0.34))
		draw_arc(c, rad, 0, TAU, 48, Color(GOLD, 0.65), 1.5, true)
		if n == "action":
			_icon(label, c + Vector2(0, -8), rad * 0.8)
			_text(c + Vector2(0, 36), label, 12, Color.WHITE, 120)
		else:
			_icon(n, c, rad)
