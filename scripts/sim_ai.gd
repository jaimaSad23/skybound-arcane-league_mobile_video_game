class_name SimAI
extends RefCounted
## Situational decisions (staggered) plus steering (every tick). No rider has a fixed position.

const PARAMS := {
	"react": [0.55, 0.3, 0.16],
	"speed": [0.8, 0.92, 0.97],
	"spread": [1.8, 1.3, 1.05],
	"save": [0.55, 0.72, 0.8],
	"act": [0.25, 0.5, 0.68],
}
## where a supporting rider settles, by slot: ahead of the ball (m), height, width
const SUPPORT := [Vector3(14, 12, -11), Vector3(-6, 9, 0), Vector3(14, 13, 12), Vector3(-14, 12, 0), Vector3(-10, 14, -14), Vector3(8, 16, 14), Vector3(3, 19, -18)]

static func update(s: Sim, dt: float) -> void:
	for i in s.riders.size():
		var r: Sim.Rider = s.riders[i]
		if r == s.player:
			continue
		r.ai_t -= dt
		if r.ai_t <= 0.0:
			r.ai_t = PARAMS.react[s._skill(r)] + i * 0.007
			_decide(s, r)
		_steer(s, r)

static func _nearest(s: Sim, team: int, to: Vector3, skip: Sim.Rider = null) -> Sim.Rider:
	var best: Sim.Rider = null
	for o in s.riders:
		if o.team == team and o != skip and o.stagger <= 0.0:
			if best == null or o.pos.distance_to(to) < best.pos.distance_to(to):
				best = o
	return best

static func _decide(s: Sim, r: Sim.Rider) -> void:
	var d := Sim.dir_of(r.team)
	var ball := s.ball
	var holder := ball.holder
	var skill := s._skill(r)
	var lane := 0.0 if r.slot % 3 == 1 else (-1.0 if r.slot % 3 == 0 else 1.0)
	r.station = false
	r.boost = false
	r.face = ball.pos
	# whoever is closest goes for the ball; whoever is furthest back minds the hoops
	var chaser := _nearest(s, r.team, ball.pos)
	var keeper := _nearest(s, r.team, Vector3(-d * Sim.GOAL_X, 12, 0), chaser)
	if holder == r:
		_carry(s, r, d, skill)
	elif holder == null and (ball.pass_to == r or chaser == r):
		r.goal = ball.pos + ball.vel * 0.3
		r.boost = r.pos.distance_to(r.goal) > 14.0 and r.stamina > 30.0
	elif keeper == r:
		r.station = true
		var ahead := ball.pos + ball.vel * 0.25
		var line := -d * (Sim.GOAL_X - 3.0)
		if holder == null and ball.vel.x * -d > 15.0:
			# intercept an incoming shot where it will cross the guard line
			var t: float = maxf(0.0, (line - ball.pos.x) / ball.vel.x)
			ahead = ball.pos + ball.vel * t
			r.boost = r.stamina > 20.0
		r.goal = Vector3(line, clamp(ahead.y, 9.0, 16.0), clamp(ahead.z, -9.0, 9.0))
	elif holder != null and holder.team != r.team:
		if chaser == r:
			r.goal = holder.pos + holder.forward() * 2.0
			r.boost = r.pos.distance_to(r.goal) > 10.0 and r.stamina > 40.0
			if r.pos.distance_to(holder.pos) < 4.3 and s.rng.randf() < PARAMS.act[skill] * 0.6:
				s.action(r)
		else:
			# screen the passing lanes between the carrier and our hoops
			var own := Vector3(-d * Sim.GOAL_X, 11, lane * 8.0)
			r.goal = holder.pos.lerp(own, 0.2 + 0.1 * r.slot)
			if ball.pass_to != null:
				r.goal = ball.pos.lerp(ball.pass_to.pos, 0.6)
	else:
		var at: Vector3 = holder.pos if holder != null else ball.pos
		var spot: Vector3 = SUPPORT[r.slot]
		r.goal = Vector3(clamp(at.x + d * spot.x, -36, 36), spot.y, spot.z)
	for h in s.hazards:
		var dist := r.pos.distance_to(h.pos)
		if h.owner != r.team and dist < 6.5 and holder != r and s.rng.randf() < PARAMS.act[skill] * 0.2:
			s.action(r)
		# dodge an incoming hazard
		if h.rest <= 0.0 and h.owner != r.team and dist < 4.5 and s.rng.randf() < PARAMS.act[skill] * 0.35:
			s.dodge(r)

static func _carry(s: Sim, r: Sim.Rider, d: float, skill: int) -> void:
	var hoop := Sim.hoop_pos(r.team, 1)
	if r.pos.x * d < -24.0 and s.rng.randf() < 0.4: # clear it from deep
		var mate := s.pass_target(r)
		if mate != null:
			r.yaw = atan2(mate.pos.x - r.pos.x, mate.pos.z - r.pos.z)
			s.do_pass(r, mate)
			return
	r.goal = Vector3(hoop.x - d * 8.0, 12, [-5.0, 5.0, 0.0][r.slot % 3])
	var dist := Vector2(hoop.x - r.pos.x, hoop.z - r.pos.z).length()
	r.boost = r.stamina > 45.0 and dist > 24.0
	if dist < 24.0 and r.pos.x * d < Sim.GOAL_X - 4.0:
		r.goal = hoop
		if s.aim_hoop(r) >= 0:
			s.shoot(r)
		return
	var pressured := false
	for o in s.riders:
		if o.team != r.team and o.pos.distance_to(r.pos) < 8.0:
			pressured = true
	if pressured and s.rng.randf() < 0.3 + 0.15 * skill:
		var to := s.pass_target(r)
		if to != null and to.pos.x * d > r.pos.x * d - 6.0:
			s.do_pass(r, to)

static func _steer(_s: Sim, r: Sim.Rider) -> void:
	var to := r.goal - r.pos
	var flat := Vector2(to.x, to.z).length()
	r.climb = clamp(to.y / 2.5, -1.0, 1.0)
	var look := to
	if r.station and flat < 2.5:
		look = r.face - r.pos
	var diff := wrapf(atan2(look.x, look.z) - r.yaw, -PI, PI)
	r.turn = clamp(-diff * 3.0, -1.0, 1.0)
	if r.station and flat < 2.5:
		r.throttle = -1.0
	elif absf(diff) > 1.6:
		r.throttle = -0.6
	elif r.station:
		r.throttle = clamp(flat / 10.0 - 0.3, -0.5, 1.0)
	else:
		# slow down near the target so riders turn onto it instead of orbiting
		r.throttle = 1.0 if flat > 9.0 or absf(diff) < 0.3 else 0.2
