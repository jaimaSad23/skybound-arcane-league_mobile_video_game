class_name SimAI
extends RefCounted
## Role state machines (decisions, staggered) plus steering (every tick).

const PARAMS := {
	"react": [0.55, 0.3, 0.16],
	"speed": [0.8, 0.92, 0.97],
	"spread": [5.0, 3.6, 3.0],
	"save": [0.55, 0.72, 0.8],
	"act": [0.25, 0.5, 0.68],
}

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

static func _closest_striker(s: Sim, team: int, to: Vector3) -> Sim.Rider:
	var best: Sim.Rider = null
	for o in s.riders:
		if o.team == team and o.role == Sim.Role.STRIKER and o.stagger <= 0.0:
			if best == null or o.pos.distance_to(to) < best.pos.distance_to(to):
				best = o
	return best

static func _decide(s: Sim, r: Sim.Rider) -> void:
	var d := Sim.dir_of(r.team)
	var ball := s.ball
	var holder := ball.holder
	var skill := s._skill(r)
	var lane := -1.0 if r.slot == 0 else 1.0
	r.station = false
	r.boost = false
	r.face = ball.pos
	match r.role:
		Sim.Role.STRIKER:
			if holder == r:
				_carry(s, r, d, skill)
			elif holder == null:
				if ball.pass_to == r or _closest_striker(s, r.team, ball.pos) == r:
					r.goal = ball.pos + ball.vel * 0.3
					r.boost = r.pos.distance_to(r.goal) > 14.0 and r.stamina > 30.0
				else:
					r.goal = Vector3(ball.pos.x + d * 12.0, 11, lane * 10.0)
			elif holder.team == r.team:
				r.goal = Vector3(clamp(holder.pos.x + d * 14.0, -34, 34), 12, lane * 11.0)
			elif _closest_striker(s, r.team, holder.pos) == r:
				r.goal = holder.pos + holder.forward() * 2.0
				r.boost = r.pos.distance_to(r.goal) > 10.0 and r.stamina > 40.0
				if r.pos.distance_to(holder.pos) < 4.3 and s.rng.randf() < PARAMS.act[skill] * 0.6:
					s.action(r)
			else:
				r.goal = Vector3(holder.pos.x - d * 14.0, 11, lane * 8.0)
		Sim.Role.GUARDIAN:
			if holder == r:
				r.goal = Vector3(-d * 30.0, 12, 0)
				r.face = Vector3(d * 40.0, 12, 0)
				if s.rng.randf() < 0.5:
					var to := s.pass_target(r)
					if to != null:
						r.yaw = atan2(to.pos.x - r.pos.x, to.pos.z - r.pos.z)
						s.do_pass(r, to)
			elif holder == null and ball.pos.x * -d > 26.0 and ball.vel.length() < 15.0:
				r.goal = ball.pos
			else:
				r.station = true
				var ahead := ball.pos + ball.vel * 0.25
				var line := -d * (Sim.GOAL_X - 3.0)
				if holder == null and ball.vel.x * -d > 15.0:
					# intercept an incoming shot where it will cross the guard line
					var t: float = maxf(0.0, (line - ball.pos.x) / ball.vel.x)
					ahead = ball.pos + ball.vel * t
					r.boost = r.stamina > 20.0
				r.goal = Vector3(line, clamp(ahead.y, 9.0, 16.0), clamp(ahead.z, -9.0, 9.0))
		Sim.Role.SENTINEL:
			var threat: Sim.Hazard = null
			var best := 1e9
			for h in s.hazards:
				if h.owner == r.team:
					continue
				var dist := r.pos.distance_to(h.pos)
				if h.target != null and h.target.team == r.team:
					dist *= 0.5
				if dist < best:
					best = dist
					threat = h
			if threat != null:
				r.goal = threat.pos + threat.vel * 0.3
				r.boost = best > 14.0 and r.stamina > 40.0
				if r.pos.distance_to(threat.pos) < 6.5 and s.rng.randf() < PARAMS.act[skill]:
					s.action(r)
			else:
				r.goal = Vector3(ball.pos.x - d * 8.0, 15, -ball.pos.z)
		Sim.Role.TRACKER:
			if s.wisp_active:
				r.goal = s.wisp_pos + s.wisp_vel * [0.1, 0.25, 0.35][skill]
				r.boost = r.pos.distance_to(r.goal) > 7.0 and r.stamina > [60.0, 35.0, 15.0][skill]
				if r.pos.distance_to(s.wisp_pos) < 4.2 and s.rng.randf() < PARAMS.act[skill] * 0.5:
					s.action(r)
			elif r.pos.distance_to(r.goal) < 6.0 or r.goal.y < 16.0:
				r.goal = Vector3(s.rng.randf_range(-30, 30), s.rng.randf_range(18, 26), s.rng.randf_range(-20, 20))
	# dodge an incoming hazard
	for h in s.hazards:
		if h.rest <= 0.0 and h.owner != r.team and r.pos.distance_to(h.pos) < 4.5 and s.rng.randf() < PARAMS.act[skill] * 0.35:
			s.dodge(r)

static func _carry(s: Sim, r: Sim.Rider, d: float, skill: int) -> void:
	var hoop := Sim.hoop_pos(r.team, 1)
	r.goal = Vector3(hoop.x - d * 8.0, 12, (-5.0 if r.slot == 0 else 5.0))
	var dist := Vector2(hoop.x - r.pos.x, hoop.z - r.pos.z).length()
	r.boost = r.stamina > 45.0 and dist > 24.0
	if dist < 24.0 and r.pos.x * d < Sim.GOAL_X - 4.0:
		r.goal = hoop
		if s.aim_hoop(r) >= 0:
			s.shoot(r)
		return
	var pressured := false
	for o in s.riders:
		if o.team != r.team and o.can_hold() and o.pos.distance_to(r.pos) < 8.0:
			pressured = true
	if pressured and s.rng.randf() < 0.3 + 0.15 * skill:
		var to := s.pass_target(r)
		if to != null and to.role == Sim.Role.STRIKER and to.pos.x * d > r.pos.x * d - 6.0:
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
