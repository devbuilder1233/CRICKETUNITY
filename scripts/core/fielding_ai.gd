class_name FieldingAI
extends RefCounted
## Fielding logic: chase/intercept point, dive decision, throw to the
## stumps and boundary save. Pure/static; used by GameManager outcome
## resolution and by main.gd to animate the nearest fielder.

const BOUNDARY_R := 42.0
const STUMPS := Vector3(0, 0.36, 10.06)

## Intercept point for a ball travelling from `ball_pos` with `ball_vel`:
## lead the ball by the fielder's closing time (capped), so the fielder
## runs to where the ball will be, not where it is.
static func intercept_point(fielder_pos: Vector3, ball_pos: Vector3,
		ball_vel: Vector3, fielder_speed: float = 7.0) -> Vector3:
	var dist := fielder_pos.distance_to(ball_pos)
	var lead := clampf(dist / maxf(fielder_speed, 0.1), 0.0, 1.6)
	var p := ball_pos + ball_vel * lead * 0.72
	p.y = 0.0
	# Never chase beyond the rope.
	var flat := Vector2(p.x, p.z)
	if flat.length() > BOUNDARY_R:
		flat = flat.normalized() * BOUNDARY_R
		p.x = flat.x
		p.z = flat.y
	return p

static func nearest_fielder(fielders: Array, ball_pos: Vector3) -> int:
	var best := -1
	var best_d := INF
	for i in fielders.size():
		var d: float = (fielders[i] as Node3D).position.distance_squared_to(ball_pos)
		if d < best_d:
			best_d = d
			best = i
	return best

## Dive when the ball will pass within reach but the fielder cannot get
## his body behind it in time.
static func should_dive(fielder_pos: Vector3, ball_pos: Vector3,
		ball_vel: Vector3) -> bool:
	var to_ball := ball_pos - fielder_pos
	to_ball.y = 0.0
	var dist := to_ball.length()
	if dist < 0.6 or dist > 3.2:
		return false
	var closing := -ball_vel.normalized().dot(to_ball.normalized()) \
		if ball_vel.length() > 0.1 else 0.0
	return closing > -0.35  # ball not already running away from him

## Throw to the stumps: release velocity (with arc) + direct-hit chance
## from distance/angle. Keeper's end by default.
static func throw_to_stumps(from_pos: Vector3, skill: float = 0.7) -> Dictionary:
	var delta := STUMPS - from_pos
	var dist := Vector2(delta.x, delta.z).length()
	var flight := clampf(dist / 22.0, 0.35, 1.8)
	var vel := delta / flight
	vel.y = 0.5 * 9.8 * flight  # lob so it arrives at stump height
	var hit_chance := clampf(skill * (1.15 - dist / 55.0), 0.05, 0.92)
	return {"velocity": vel, "flight_time": flight, "hit_chance": hit_chance,
		"target": STUMPS}

## Boundary save: can a boundary rider cut off a shot heading for the
## rope? Returns saved + runs conceded (4 if not saved, 1-2 if saved).
static func boundary_save(shot_range_m: float, tactics: String,
		plugged: bool, roll: float) -> Dictionary:
	if shot_range_m <= BOUNDARY_R - 6.0:
		return {"saved": false, "runs": 2}  # never reaching the rope anyway
	var chance := 0.18
	if tactics == "Boundary":
		chance += 0.42
	elif tactics == "Balanced":
		chance += 0.18
	if plugged:
		chance += 0.30
	var saved := roll < chance
	return {"saved": saved, "runs": (1 if roll < chance * 0.5 else 2) if saved else 4}
