class_name BowlingController
extends RefCounted
## Bowling logic: pace/spin variation, seam/swing, pitch bounce and the
## front-foot crease no-ball check. Pure/static so headless tests drive it;
## GameManager.resolve_bowling and the delivery animation both call this.

const CREASE_Z := -10.06  # popping crease at the bowler's end (stumps line)
const WIDE_LINE := 0.95   # metres from middle stump = wide for a pace ball

## Delivery specification from bowler stat + inputs. kind: pace/spin is
## derived from the pitch + signature; speed varies with length so a
## bouncer is quicker through the air than a yorker, a slower ball slower.
static func delivery_spec(length: String, pace_spin_stat: int, swing_input: float,
		signature: String, pitch: String, stamina: float) -> Dictionary:
	var m := BallPhysics.pitch_modifiers(pitch)
	var spin := pitch == "Dusty Spin" or signature in ["Googly", "Carrom Ball"]
	var base_kph := 118.0 + float(pace_spin_stat - 60) * 0.55
	if spin:
		base_kph = 78.0 + float(pace_spin_stat - 60) * 0.35
	match length:
		"bouncer": base_kph *= 1.04
		"yorker": base_kph *= 0.99
	if signature == "Knuckleball":
		base_kph *= 0.82
	elif signature == "Reverse Yorker":
		base_kph *= 1.03
	if stamina < 35.0:
		base_kph *= 0.94
	var omega := BallPhysics.spin_axis(swing_input,
		(0.9 if signature == "Googly" else -0.9 if signature == "Carrom Ball" else swing_input * 0.4),
		pace_spin_stat, pitch)
	# Bounce point + height off the pitch surface for this length.
	var bounce_z: float = {"yorker": 8.7, "good": 5.2, "bouncer": 1.5}.get(length, 5.2)
	var sim := BallPhysics.simulate_delivery(Vector3(0.4, 2.0, -9.7),
		Vector3(0, -1.2, base_kph / 3.6 * 0.62), omega, pitch)
	return {"pace_kph": base_kph * float(m.pace), "spin": spin, "omega": omega,
		"swing": swing_input * float(m.swing), "seam": float(m.seam),
		"bounce_z": bounce_z, "bounce_height": float(sim.bounce_height),
		"deviation": float(sim.deviation)}

## Front-foot crease check: no-ball if no part of the front foot lands
## behind the popping crease (foot_z beyond the crease line towards the
## batsman, i.e. greater than CREASE_Z in this scene's orientation).
static func is_no_ball(front_foot_z: float) -> bool:
	return front_foot_z > CREASE_Z

## Wide check: line beyond the wide marker and not reachable.
static func is_wide(line_x: float) -> bool:
	return absf(line_x) > WIDE_LINE

## Map the accuracy-ring result to a front-foot landing spot + line, then
## judge extras by the crease/wide rules above (instead of a coin flip).
## accuracy 1 = perfect ring stop: foot lands safely behind the crease.
## A badly missed ring oversteps; a big swing input sprays the line wide.
static func judge_extra(accuracy: float, swing_input: float) -> Dictionary:
	var foot_z := CREASE_Z - 0.35 + (1.0 - accuracy) * 0.85
	var line_x := swing_input * (0.35 + (1.0 - accuracy) * 1.1)
	if accuracy >= 0.25:
		return {"extra": "", "legal": true, "foot_z": foot_z, "line_x": line_x}
	if is_wide(line_x) and not is_no_ball(foot_z):
		return {"extra": "Wide", "legal": false, "foot_z": foot_z, "line_x": line_x}
	if is_no_ball(foot_z):
		# Overstepping takes precedence: no-ball + free hit.
		return {"extra": "NoBall", "legal": false, "foot_z": foot_z, "line_x": line_x}
	return {"extra": "Wide", "legal": false, "foot_z": foot_z, "line_x": line_x}
