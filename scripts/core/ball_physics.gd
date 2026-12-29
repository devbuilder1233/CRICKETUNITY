class_name BallPhysics
extends RefCounted
## Magnus-effect ball flight: swing / seam / spin, pitch-surface modifiers, bounce.

const PITCHES := ["Green Seam", "Dusty Spin", "Flat Track", "Night Dew"]
const GRAVITY := 9.8
const MAGNUS_K := 0.012  # a = K * (omega x v)

static func pitch_modifiers(pitch: String) -> Dictionary:
	match pitch:
		"Green Seam": return {"swing": 1.5, "seam": 1.6, "spin": 0.6, "bounce": 1.1, "pace": 1.05, "bat_easy": 0.85}
		"Dusty Spin": return {"swing": 0.7, "seam": 0.8, "spin": 1.7, "bounce": 0.85, "pace": 0.92, "bat_easy": 0.9}
		"Night Dew": return {"swing": 1.35, "seam": 0.7, "spin": 0.45, "bounce": 0.9, "pace": 1.08, "bat_easy": 1.1}
		_: return {"swing": 0.8, "seam": 0.7, "spin": 0.8, "bounce": 1.0, "pace": 1.0, "bat_easy": 1.25}  # Flat Track

## Magnus acceleration for spin axis omega (rad/s vector) and velocity v.
static func magnus_accel(omega: Vector3, v: Vector3) -> Vector3:
	return MAGNUS_K * omega.cross(v)

## Spin axis for a delivery. swing_dir -1..1 (in/out), turn -1..1 (leg/off break).
static func spin_axis(swing_dir: float, turn: float, pace_spin_stat: int, pitch: String) -> Vector3:
	var m := pitch_modifiers(pitch)
	var strength := 18.0 + float(pace_spin_stat - 60) * 0.55
	return Vector3(turn * strength * float(m.spin), swing_dir * strength * float(m.swing), 0.0)

## Integrate a delivery from release to bounce point and beyond.
## Returns sampled points + lateral deviation at the batsman + bounce height.
static func simulate_delivery(release: Vector3, velocity: Vector3, omega: Vector3,
		pitch: String, steps: int = 60) -> Dictionary:
	var m := pitch_modifiers(pitch)
	var pos := release
	var vel := velocity * float(m.pace)
	var dt := 0.016
	# Sub-step so a 140+ km/h ball (~39 m/s) never moves more than ~9 cm
	# per integration step and cannot tunnel through the pitch/bat plane.
	var sub := maxi(1, int(ceil(vel.length() * dt / 0.09)))
	var sdt := dt / float(sub)
	var points: Array[Vector3] = [pos]
	var bounced := false
	var bounce_height := 0.0
	var seam_kick := 0.0
	var rng := RandomNumberGenerator.new()
	rng.seed = int(release.x * 1000.0) + steps
	for i in steps:
		for s in sub:
			var accel := Vector3(0, -GRAVITY, 0) + magnus_accel(omega, vel)
			vel += accel * sdt
			pos += vel * sdt
			if not bounced and pos.y <= 0.11:
				pos.y = 0.11
				bounced = true
				vel.y = absf(vel.y) * 0.62 * float(m.bounce)
				vel.z *= 0.86
				# Seam deviation off the pitch + spin turn after bouncing.
				seam_kick = rng.randf_range(-1.0, 1.0) * 0.55 * float(m.seam)
				vel.x += seam_kick + omega.x * 0.012 * float(m.spin)
			if bounced:
				bounce_height = maxf(bounce_height, pos.y)
		points.append(pos)
	return {"points": points, "deviation": pos.x - release.x,
		"bounce_height": bounce_height, "seam_kick": seam_kick, "end": pos}

## Exit velocity for a shot from timing quality (0..1) and Power stat.
static func exit_velocity(timing_quality: float, power_stat: int, lofted: bool) -> float:
	var base := 14.0 + float(power_stat - 60) * 0.28
	return base * (0.45 + 0.75 * timing_quality) * (1.08 if lofted else 1.0)

## Simple projectile range for a struck ball (drag-lite).
static func shot_range(speed: float, launch_deg: float) -> float:
	var a := deg_to_rad(launch_deg)
	return speed * speed * sin(2.0 * a) / GRAVITY * 0.82
