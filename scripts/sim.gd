class_name Sim
extends RefCounted
## Pure match simulation: no nodes, so it runs headless in tests.

const HALF_X := 50.0
const HALF_Z := 30.0
const FLOOR := 1.4
const CEIL := 30.0
const GOAL_X := 42.0
const HOOPS := [Vector2(-9, 10), Vector2(0, 15), Vector2(9, 11)] # (z, y)
const RING_R := 1.0 # 2 m hoops
const GRAVITY := 6.0
const MATCH_TIME := 180.0
const WISP_DELAY := 60.0
const TEAM_SIZE := 7 # every rider can do everything

enum State { COUNTDOWN, PLAYING, GOAL, ENDED }

class Rider:
	var team := 0
	var slot := 0
	var pos := Vector3.ZERO
	var yaw := 0.0
	var speed := 0.0
	var vy := 0.0
	var stamina := 100.0
	var stagger := 0.0
	var immune := 0.0
	var dodge_t := 0.0
	var dodge_dir := 1.0
	var evaded := false # this dodge already counted
	var action_cd := 0.0
	var catch_cd := 0.0
	var turn := 0.0
	var throttle := 0.0
	var climb := 0.0
	var boost := false
	var boosting := false
	var anim := ""
	var anim_t := 0.0
	var ai_t := 0.0
	var goal := Vector3.ZERO
	var face := Vector3.ZERO
	var station := false
	var in_turn := 0.0 # player's raw input; assists turn it into turn/climb/throttle
	var in_climb := 0.0
	var in_thrust := 0.0

	func forward() -> Vector3:
		return Vector3(sin(yaw), 0, cos(yaw))

class Ball:
	var pos := Vector3(0, 10, 0)
	var vel := Vector3.ZERO
	var holder: Rider = null
	var thrower: Rider = null
	var pass_to: Rider = null
	var free_t := 0.0
	var shot_id := 0
	var by_human := false # released by the controlled rider

class Hazard:
	var pos := Vector3.ZERO
	var vel := Vector3.ZERO
	var target: Rider = null
	var owner := -1
	var rest := 6.0
	var t := 0.0

var rng := RandomNumberGenerator.new()
var riders: Array[Rider] = []
var ball := Ball.new()
var hazards: Array[Hazard] = []
var wisp_active := false
var wisp_pos := Vector3(0, 20, 0)
var wisp_vel := Vector3.ZERO
var wisp_goal := Vector3(0, 18, 0)
var wisp_timer := WISP_DELAY
var wisp_burst := 0.0
var wisp_burst_cd := 4.0
var score := [0, 0]
var time_left := MATCH_TIME
var state := State.COUNTDOWN
var state_t := 3.0
var overtime := false
var training := false
var snitch_winner := -1 # a caught Snitch decides the match, whatever the score
var mine := {"goals": 0, "passes": 0, "intercepts": 0, "dodges": 0, "snitch": 0} # the human, this match
var trailed := false # the player's side has been behind
var arcade := true # automatic flight and steering assists for the player
var look := 0.0 # camera aim offset from the player's heading, radians
var elapsed := 0.0
var player: Rider = null
var player_team := 0
var difficulty := 1
var events: Array = [] # [name, position, team]
var stats := {"goals": 0, "passes": 0, "saves": 0, "captures": 0, "hits": 0}
var _saved_shot := -1
var _rolled := {}

func setup(p_team: int, p_diff: int, p_training := false, demo := false, seed_value := 0) -> void:
	if seed_value == 0:
		rng.randomize()
	else:
		rng.seed = seed_value
	player_team = p_team
	difficulty = p_diff
	training = p_training
	riders.clear()
	for team in 2:
		if training and team != player_team:
			continue
		for i in TEAM_SIZE:
			var r := Rider.new()
			r.team = team
			r.slot = i
			riders.append(r)
	hazards.clear()
	if not training:
		for i in 2:
			hazards.append(Hazard.new())
	player = null
	if not demo:
		for r in riders:
			if r.team == player_team and r.slot == 0:
				player = r
	reset_positions(-1)
	if training:
		state = State.PLAYING
		ball.pos = player.pos + player.forward() * 16.0
		ball.pos.y = 8.0

static func dir_of(team: int) -> float:
	return 1.0 if team == 0 else -1.0

static func hoop_pos(attacking_team: int, i: int) -> Vector3:
	return Vector3(GOAL_X * dir_of(attacking_team), HOOPS[i].y, HOOPS[i].x)

func reset_positions(kickoff_team: int) -> void:
	var spots := [Vector3(8, 9, -9), Vector3(8, 9, 9), Vector3(5, 12, 0), Vector3(36, 11, 0), Vector3(18, 14, -14), Vector3(18, 14, 14), Vector3(20, 21, 8)]
	for r in riders:
		var d := dir_of(r.team)
		var s: Vector3 = spots[r.slot]
		r.pos = Vector3(-d * s.x, s.y, s.z * d)
		r.yaw = d * PI / 2.0
		r.speed = 0.0
		r.vy = 0.0
		r.stagger = 0.0
		r.stamina = 100.0
		r.dodge_t = 0.0
		r.catch_cd = 0.0
		r.goal = r.pos
		r.station = false
	ball.holder = null
	ball.thrower = null
	ball.pass_to = null
	ball.vel = Vector3.ZERO
	ball.pos = Vector3(0, 9, 0)
	ball.free_t = 5.0
	if kickoff_team >= 0:
		for r in riders:
			if r.team == kickoff_team and r.slot == 3:
				ball.holder = r
				ball.pos = r.pos
	for i in hazards.size():
		var h := hazards[i]
		h.pos = Vector3(0, 22, -20 if i == 0 else 20)
		h.vel = Vector3.ZERO
		h.target = null
		h.owner = -1
		h.rest = 4.0 + i * 3.0

func emit(kind: String, at: Vector3, team := -1) -> void:
	events.append([kind, at, team])

func step(dt: float) -> void:
	match state:
		State.ENDED:
			return
		State.COUNTDOWN:
			state_t -= dt
			if state_t <= 0.0:
				state = State.PLAYING
				emit("start", Vector3.ZERO)
			return
		State.GOAL:
			state_t -= dt
			if state_t <= 0.0:
				reset_positions(_kickoff)
				state = State.COUNTDOWN
				state_t = 1.5
			return
	if not training:
		elapsed += dt
		if not overtime:
			time_left = max(0.0, time_left - dt)
		if not wisp_active:
			wisp_timer -= dt
			if wisp_timer <= 0.0:
				spawn_wisp()
	if arcade and player != null:
		_assist(player, dt)
	SimAI.update(self, dt)
	for r in riders:
		_move_rider(r, dt)
	_collide_riders()
	_update_ball(dt)
	for h in hazards:
		_update_hazard(h, dt)
	if wisp_active:
		_update_wisp(dt)
	if state == State.PLAYING and not training and not overtime and time_left <= 0.0:
		if score[0] == score[1]:
			overtime = true
			emit("overtime", Vector3.ZERO)
		else:
			_finish()

var _kickoff := 0

func _finish() -> void:
	state = State.ENDED
	emit("end", Vector3.ZERO, winner())

func winner() -> int:
	if snitch_winner >= 0:
		return snitch_winner
	if score[0] == score[1]:
		return -1
	return 0 if score[0] > score[1] else 1

## Which way a rider is aiming: their heading, or where the player is looking.
func facing(r: Rider) -> Vector3:
	var a := r.yaw + (look if r == player else 0.0)
	return Vector3(sin(a), 0, cos(a))

## Back at their own hoops, a rider reaches further for the ball.
func guarding(r: Rider) -> bool:
	return r.pos.x * -dir_of(r.team) > GOAL_X - 8.0

## Targeting assist: a Snitch roughly ahead, or close by, is worth chasing.
func _hunting(r: Rider) -> bool:
	if not wisp_active:
		return false
	var to := wisp_pos - r.pos
	return to.length() < 14.0 or (to.length() < 40.0 and facing(r).dot(to.normalized()) > 0.3)

## Where the controlled rider should be heading right now; also drives the HUD objective.
func objective(r: Rider) -> Vector3:
	var d := dir_of(r.team)
	if ball.holder == r:
		var i := aim_hoop(r)
		return hoop_pos(r.team, i if i >= 0 else 1) - Vector3(d * 6.0, 0, 0)
	if _hunting(r):
		return wisp_pos
	if ball.holder == null:
		return ball.pos + ball.vel * 0.25
	if ball.holder.team == r.team:
		return Vector3(clampf(ball.holder.pos.x + d * 12.0, -34, 34), ball.holder.pos.y, clampf(-ball.holder.pos.z, -12, 12))
	return ball.holder.pos

## Arcade flight: always moving forward, smooth banking, a gentle pull toward the objective, wall avoidance.
func _assist(r: Rider, dt: float) -> void:
	var to := objective(r) - r.pos
	var diff := wrapf(atan2(to.x, to.z) - r.yaw, -PI, PI)
	var hands_off := absf(r.in_turn) < 0.12
	var want := r.in_turn
	if hands_off and absf(diff) < 1.0:
		want = clampf(-diff * 1.8, -0.8, 0.8)
	elif not hands_off and absf(diff) < 0.45:
		want = clampf(want - diff * 0.6, -1.0, 1.0)
	var ahead := r.pos + r.forward() * 9.0
	if absf(ahead.x) > HALF_X - 1.0 or absf(ahead.z) > HALF_Z - 1.0:
		var centre := wrapf(atan2(-r.pos.x, -r.pos.z) - r.yaw, -PI, PI)
		want = clampf(want - signf(centre) * 0.9, -1.0, 1.0)
	r.turn = move_toward(r.turn, clampf(want, -1.0, 1.0), 5.0 * dt)
	if absf(r.in_climb) > 0.08:
		r.climb = r.in_climb
	elif absf(diff) < 1.2:
		r.climb = clampf(to.y / 4.0, -0.7, 0.7)
	else:
		r.climb = 0.0
	var thrust := 0.75 + r.in_thrust * (0.25 if r.in_thrust > 0.0 else 1.5)
	r.throttle = clampf(thrust, -1.0, 1.0)

func _move_rider(r: Rider, dt: float) -> void:
	r.stagger = max(0.0, r.stagger - dt)
	r.immune = max(0.0, r.immune - dt)
	r.action_cd = max(0.0, r.action_cd - dt)
	r.catch_cd = max(0.0, r.catch_cd - dt)
	r.dodge_t = max(0.0, r.dodge_t - dt)
	r.anim_t = max(0.0, r.anim_t - dt)
	var stunned := r.stagger > 0.0
	r.boosting = r.boost and not stunned and r.stamina > 1.0 and r.throttle > -0.5
	if r.boosting:
		r.stamina = max(0.0, r.stamina - 26.0 * dt)
	else:
		r.stamina = min(100.0, r.stamina + 14.0 * dt)
	var target := 6.0
	if r.throttle > 0.0:
		target = lerp(6.0, 18.0, r.throttle)
	elif r.throttle < 0.0:
		target = 6.0 * (1.0 + r.throttle)
	if r.boosting:
		target = 28.0
	if ball.holder == r:
		target *= 0.9
	if r != player:
		target *= SimAI.PARAMS.speed[_skill(r)]
	if stunned:
		target = 2.0
	r.speed = move_toward(r.speed, target, (14.0 if target > r.speed else 18.0) * dt)
	if not stunned:
		r.yaw = wrapf(r.yaw - r.turn * 2.3 * dt, -PI, PI)
	var want_vy := -3.0 if stunned else r.climb * (13.0 if r.boosting else 10.0)
	r.vy = move_toward(r.vy, want_vy, 40.0 * dt)
	var move := r.forward() * r.speed + Vector3(0, r.vy, 0)
	if r.dodge_t > 0.0:
		move += Vector3(-cos(r.yaw), 0, sin(r.yaw)) * r.dodge_dir * 22.0
	r.pos += move * dt
	var hit_wall := absf(r.pos.x) > HALF_X or absf(r.pos.z) > HALF_Z
	r.pos.x = clamp(r.pos.x, -HALF_X, HALF_X)
	r.pos.z = clamp(r.pos.z, -HALF_Z, HALF_Z)
	r.pos.y = clamp(r.pos.y, FLOOR, CEIL)
	if hit_wall:
		# recovery: slow down and swing the nose back toward the centre
		r.speed = min(r.speed, 8.0)
		var to_c := atan2(-r.pos.x, -r.pos.z)
		r.yaw = rotate_toward(r.yaw, to_c, 2.0 * dt)

func _skill(r: Rider) -> int:
	return difficulty if r.team != player_team else 1

func dodge(r: Rider) -> bool:
	if r.stagger > 0.0 or r.dodge_t > 0.0 or r.stamina < 22.0:
		return false
	r.stamina -= 22.0
	r.dodge_t = 0.28
	r.evaded = false
	r.dodge_dir = -1.0 if r.turn < -0.2 else 1.0
	emit("dodge", r.pos, r.team)
	return true

func _collide_riders() -> void:
	for i in riders.size():
		for j in range(i + 1, riders.size()):
			var a := riders[i]
			var b := riders[j]
			var d := b.pos - a.pos
			var dist := d.length()
			if dist < 1.2 and dist > 0.001:
				var push := d / dist * (1.2 - dist) * 0.5
				a.pos -= push
				b.pos += push
				var closing := (a.forward() * a.speed - b.forward() * b.speed).dot(d / dist)
				if closing > 8.0:
					a.speed *= 0.6
					b.speed *= 0.6
					emit("bump", a.pos)

func _update_ball(dt: float) -> void:
	if ball.holder != null:
		var h := ball.holder
		ball.pos = h.pos + h.forward() * 0.3 + Vector3(-cos(h.yaw), 0, sin(h.yaw)) * 0.33 + Vector3(0, 0.42, 0)
		ball.vel = Vector3.ZERO
		return
	ball.free_t += dt
	var prev := ball.pos
	if ball.pass_to != null and ball.free_t < 1.8:
		var aim := ball.pass_to.pos + ball.pass_to.forward() * ball.pass_to.speed * 0.15
		ball.vel = ball.vel.lerp((aim - ball.pos).normalized() * 30.0, min(1.0, 6.0 * dt))
	elif ball.free_t < 1.6:
		ball.vel.y -= GRAVITY * dt
	else:
		# enchanted: a loose ball settles at a reachable height
		ball.vel *= max(0.0, 1.0 - 1.6 * dt)
		ball.vel.y += clamp(8.0 - ball.pos.y, -1.0, 1.0) * 12.0 * dt
	ball.pos += ball.vel * dt
	if _check_hoops(prev):
		return
	if absf(ball.pos.x) > HALF_X:
		ball.pos.x = signf(ball.pos.x) * HALF_X
		ball.vel.x *= -0.6
	if absf(ball.pos.z) > HALF_Z:
		ball.pos.z = signf(ball.pos.z) * HALF_Z
		ball.vel.z *= -0.6
	if ball.pos.y < FLOOR or ball.pos.y > CEIL:
		ball.pos.y = clamp(ball.pos.y, FLOOR, CEIL)
		ball.vel.y *= -0.6
	_check_catch()

func _check_catch() -> void:
	var best: Rider = null
	var best_d := 1e9
	var fast := ball.vel.length() > 22.0 and ball.pass_to == null
	for r in riders:
		if r.stagger > 0.0 or r.catch_cd > 0.0:
			continue
		var back := guarding(r)
		var radius := 2.4 if back else 2.0
		if back and fast:
			radius = 3.0
		if r == player:
			radius = 3.6
		var d := r.pos.distance_to(ball.pos)
		if d > radius or d >= best_d:
			continue
		var enemy_shot := fast and ball.thrower != null and ball.thrower.team != r.team
		if enemy_shot and r != player:
			# one save roll per shot per rider
			var key := "%d:%d:%d" % [ball.shot_id, r.team, r.slot]
			if not _rolled.has(key):
				var chance: float = SimAI.PARAMS.save[_skill(r)]
				if not back:
					chance *= 0.25
				_rolled[key] = rng.randf() < chance
			if not _rolled[key]:
				continue
		best = r
		best_d = d
	if best != null:
		give_ball(best)

func give_ball(r: Rider) -> void:
	if ball.holder != null:
		return
	var from := ball.thrower
	if from != null and from.team != r.team and ball.free_t < 2.5:
		var shot := ball.pass_to == null and ball.vel.length() > 18.0
		emit("save" if shot else "intercept", r.pos, r.team)
		if shot and r.team == player_team:
			stats.saves += 1
		if r == player:
			_interception(r)
	elif from != null and from.team == r.team and from != r:
		if r.team == player_team:
			stats.passes += 1
		if r == player or ball.by_human:
			mine.passes += 1
			emit("my_pass", r.pos, r.team)
	ball.holder = r
	ball.pass_to = null
	ball.thrower = null
	_rolled.clear()
	r.anim = "catch"
	r.anim_t = 0.25
	emit("catch", r.pos, r.team)

func _interception(r: Rider) -> void:
	mine.intercepts += 1
	emit("my_intercept", r.pos, r.team)

func _release(r: Rider, velocity: Vector3) -> void:
	ball.holder = null
	ball.thrower = r
	ball.by_human = r == player
	ball.vel = velocity
	ball.free_t = 0.0
	ball.shot_id += 1
	r.catch_cd = 0.8
	r.anim = "throw"
	r.anim_t = 0.45

func aim_hoop(r: Rider) -> int:
	var best := -1
	var best_score := -1e9
	for i in 3:
		var to := hoop_pos(r.team, i) - r.pos
		if Vector2(to.x, to.z).length() > 45.0:
			continue
		var flat := Vector3(to.x, 0, to.z).normalized()
		var align := facing(r).dot(flat)
		if align < (-0.1 if r == player else 0.3):
			continue
		var s := align * 10.0 - absf(to.y) * 0.1
		if r != player:
			for o in riders:
				if o.team != r.team and guarding(o):
					s += o.pos.distance_to(hoop_pos(r.team, i)) * 0.3
		if s > best_score:
			best_score = s
			best = i
	return best

func shoot(r: Rider) -> bool:
	if ball.holder != r or r.stagger > 0.0:
		return false
	var i := aim_hoop(r)
	var v: Vector3
	if i < 0:
		v = facing(r) * 30.0 + Vector3(0, 4, 0)
	else:
		var target := hoop_pos(r.team, i)
		var dist := r.pos.distance_to(target)
		var spread: float = 0.25 if r == player else SimAI.PARAMS.spread[_skill(r)]
		spread *= dist / 22.0
		target += Vector3(0, rng.randf_range(-spread, spread), rng.randf_range(-spread, spread))
		var to := target - ball.pos
		var t := to.length() / 33.0
		v = to / t + Vector3(0, 0.5 * GRAVITY * t, 0)
	_release(r, v)
	ball.pass_to = null
	emit("shoot", r.pos, r.team)
	return true

func pass_target(r: Rider) -> Rider:
	var best: Rider = null
	var best_s := -1e9
	for o in riders:
		if o == r or o.team != r.team or o.stagger > 0.0:
			continue
		var to := o.pos - r.pos
		var s := facing(r).dot(to.normalized()) * 20.0 - to.length() * 0.2
		s += clampf((o.pos.x - r.pos.x) * dir_of(r.team) * 0.3, -4.0, 8.0) # prefer someone further forward
		if s > best_s:
			best_s = s
			best = o
	return best

func do_pass(r: Rider, to: Rider = null) -> bool:
	if ball.holder != r or r.stagger > 0.0:
		return false
	if to == null:
		to = pass_target(r)
	if to == null:
		return false
	_release(r, (to.pos - ball.pos).normalized() * 30.0)
	ball.pass_to = to
	emit("pass", r.pos, r.team)
	return true

func _near_enemy_carrier(r: Rider, reach: float) -> bool:
	var h := ball.holder
	return h != null and h.team != r.team and r.pos.distance_to(h.pos) < reach

func _snitch_in_reach(r: Rider) -> bool:
	return r == player and wisp_active and r.pos.distance_to(wisp_pos) < 6.0

func _hazard_near(r: Rider) -> Hazard:
	for h in hazards:
		if h.owner != r.team and r.pos.distance_to(h.pos) < 6.5:
			return h
	return null

func _shot_incoming(r: Rider) -> bool:
	return ball.holder == null and ball.thrower != null and ball.thrower.team != r.team and ball.vel.length() > 15.0

func action_label(r: Rider) -> String:
	if _snitch_in_reach(r):
		return "CAPTURE"
	if ball.holder == r:
		return "SHOOT"
	if _near_enemy_carrier(r, 8.0):
		return "STEAL"
	if _shot_incoming(r) and r.pos.distance_to(ball.pos) < 10.0:
		return "BLOCK"
	if r.pos.distance_to(ball.pos) > 6.0 and _hazard_near(r) != null:
		return "STRIKE"
	return "CATCH"

## Context-sensitive primary action. Returns true if it had an effect.
func action(r: Rider) -> bool:
	if state != State.PLAYING or r.stagger > 0.0:
		return false
	if _snitch_in_reach(r):
		_capture(r)
		return true
	if ball.holder == r:
		return shoot(r)
	if r.action_cd > 0.0:
		return false
	r.action_cd = 0.8
	r.anim = "catch"
	r.anim_t = 0.35
	if _near_enemy_carrier(r, 4.5):
		var victim := ball.holder
		victim.stagger = 0.5
		victim.catch_cd = 1.5
		ball.holder = null
		give_ball(r)
		if r == player:
			_interception(r)
		emit("intercept", r.pos, r.team)
		emit("hit", victim.pos, r.team)
		return true
	if ball.holder == null and r.pos.distance_to(ball.pos) < (6.0 if guarding(r) else 5.0):
		var shot := _shot_incoming(r)
		r.catch_cd = 0.0
		give_ball(r)
		if shot:
			emit("block", r.pos, r.team)
		return true
	var h := _hazard_near(r)
	if h != null:
		r.anim = "strike"
		h.owner = r.team
		h.target = _hazard_pick(r.team)
		h.rest = 0.0
		h.t = 4.0
		var aim := h.target.pos if h.target != null else h.pos + r.forward() * 10.0
		h.vel = (aim - h.pos).normalized() * 26.0
		emit("strike", h.pos, r.team)
		return true
	return false

## Secondary button: pass, or ask the carrier for the ball.
func secondary(r: Rider) -> bool:
	if state != State.PLAYING:
		return false
	if ball.holder == r:
		return do_pass(r)
	if ball.holder != null and ball.holder.team == r.team:
		return do_pass(ball.holder, r)
	return false

func switch_player() -> void:
	if player == null:
		return
	var team_riders: Array = riders.filter(func(r): return r.team == player_team)
	player.boost = false
	player = team_riders[(team_riders.find(player) + 1) % team_riders.size()]
	player.boost = false
	emit("switch", player.pos, player_team)

func _check_hoops(prev: Vector3) -> bool:
	if state != State.PLAYING:
		return false
	for team in 2:
		var gx := GOAL_X * dir_of(team)
		# must cross the hoop plane travelling away from the field centre
		if not ((prev.x - gx) * dir_of(team) < 0.0 and (ball.pos.x - gx) * dir_of(team) >= 0.0):
			continue
		var k := (gx - prev.x) / (ball.pos.x - prev.x)
		var cross := prev.lerp(ball.pos, k)
		for i in 3:
			var d := Vector2(cross.z - HOOPS[i].x, cross.y - HOOPS[i].y).length()
			if d < RING_R - 0.1:
				_goal(team, cross)
				return true
			if d < RING_R + 0.3:
				ball.pos = prev
				ball.vel.x *= -0.5
				ball.pass_to = null
				emit("close", cross, team)
				return false
		for i in 3: # a near miss still draws a gasp
			if Vector2(cross.z - HOOPS[i].x, cross.y - HOOPS[i].y).length() < RING_R + 2.0 and ball.pass_to == null and ball.vel.length() > 15.0:
				emit("close", cross, team)
				break
	return false

func _goal(team: int, at: Vector3) -> void:
	score[team] += 10
	if team == player_team:
		stats.goals += 1
		if ball.by_human:
			mine.goals += 1
			emit("my_goal", at, team)
	elif score[team] > score[player_team]:
		trailed = true
	emit("goal", at, team)
	ball.thrower = null
	ball.pass_to = null
	ball.vel = Vector3.ZERO
	if training:
		ball.pos = Vector3(dir_of(team) * 16.0, 9, 0)
		ball.free_t = 5.0
		return
	if overtime:
		_finish()
		return
	_kickoff = 1 - team
	state = State.GOAL
	state_t = 2.5

func _hazard_pick(attacker: int) -> Rider:
	var pool: Array = []
	for r in riders:
		if r.team == attacker or r.stagger > 0.0 or r.immune > 0.0:
			continue
		pool.append(r)
		if ball.holder == r:
			pool.append(r)
			pool.append(r)
	return pool[rng.randi() % pool.size()] if pool.size() > 0 else null

func _update_hazard(h: Hazard, dt: float) -> void:
	if h.rest > 0.0:
		h.rest -= dt
		h.vel = h.vel.lerp(Vector3(0, clamp(20.0 - h.pos.y, -4.0, 4.0), 0), min(1.0, dt))
		h.target = null
		h.owner = -1
	else:
		h.t -= dt
		if h.t <= 0.0 or h.target == null or h.target.immune > 0.0:
			h.target = _hazard_pick(h.owner)
			h.t = 5.0
		if h.target != null:
			var top: float = [13.0, 16.0, 18.0][difficulty]
			if h.owner >= 0:
				top += 6.0
			# limited turning, so a timed dodge escapes it
			h.vel = h.vel.move_toward((h.target.pos - h.pos).normalized() * top, 24.0 * dt)
	h.pos += h.vel * dt
	h.pos.x = clamp(h.pos.x, -HALF_X, HALF_X)
	h.pos.z = clamp(h.pos.z, -HALF_Z, HALF_Z)
	h.pos.y = clamp(h.pos.y, FLOOR, CEIL)
	if h.rest > 0.0:
		return
	var t := h.target
	if t != null and t.dodge_t > 0.0 and not t.evaded and t.pos.distance_to(h.pos) < 3.0:
		t.evaded = true
		emit("evaded", t.pos, t.team)
		if t == player:
			mine.dodges += 1
			emit("my_dodge", t.pos, t.team)
	for r in riders:
		if r.team == h.owner or r.immune > 0.0 or r.dodge_t > 0.0:
			continue
		if r.pos.distance_to(h.pos) < 1.2:
			_stagger(r)
			h.rest = 13.0
			h.vel = Vector3(rng.randf_range(-8, 8), 8, rng.randf_range(-8, 8))
			break

func _stagger(r: Rider) -> void:
	r.stagger = 1.3
	r.immune = 6.0
	if ball.holder == r:
		ball.holder = null
		ball.thrower = null
		ball.pass_to = null
		ball.vel = Vector3(rng.randf_range(-6, 6), 5, rng.randf_range(-6, 6))
		ball.free_t = 0.0
		r.catch_cd = 1.8
	if r.team == player_team:
		stats.hits += 1
	emit("hit", r.pos, r.team)

func spawn_wisp() -> void:
	wisp_active = true
	wisp_pos = Vector3(0, 24, rng.randf_range(-20, 20))
	wisp_vel = Vector3.ZERO
	wisp_goal = wisp_pos
	emit("wisp", wisp_pos)

func _update_wisp(dt: float) -> void:
	if wisp_pos.distance_to(wisp_goal) < 4.0:
		wisp_goal = Vector3(rng.randf_range(-36, 36), rng.randf_range(6, 25), rng.randf_range(-23, 23))
	var want := (wisp_goal - wisp_pos).normalized()
	var threat := false
	if player != null: # it only fears the one rider who can take it
		var away := wisp_pos - player.pos
		if away.length() < 10.0:
			want += away.normalized() * 0.8
			threat = true
	wisp_burst -= dt
	wisp_burst_cd -= dt
	if threat and wisp_burst_cd <= 0.0:
		wisp_burst = 0.6
		wisp_burst_cd = 5.0
	var top: float = 17.0 if wisp_burst > 0.0 else [8.0, 10.0, 12.0][difficulty]
	wisp_vel = wisp_vel.move_toward(want.normalized() * top, 40.0 * dt)
	wisp_pos += wisp_vel * dt
	wisp_pos = wisp_pos.clamp(Vector3(-40, 4, -26), Vector3(40, 27, 26))
	if player != null and player.stagger <= 0.0 and player.pos.distance_to(wisp_pos) < (3.5 if arcade else 2.5):
		_capture(player)

## Only the rider under human control can take the Snitch, and it ends the match.
func _capture(r: Rider) -> void:
	if r != player or not wisp_active or state != State.PLAYING:
		return
	wisp_active = false
	snitch_winner = r.team
	mine.snitch += 1
	stats.captures += 1
	emit("captured", wisp_pos, r.team)
	_finish()
