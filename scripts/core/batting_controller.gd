class_name BattingController
extends RefCounted
## Batting logic: timing window, directional aim, sweet-spot vs edge
## contact, lofted vs grounded. Pure/static; GameManager.resolve_batting
## and the swipe input both go through here.

## Timing tiers from absolute timing error (seconds) vs sweet-spot window.
static func timing_tier(error: float, sweet: float) -> String:
	if error <= sweet * 0.45: return "SweetSpot"
	if error <= sweet: return "Perfect"
	if error <= sweet * 2.1: return "Good"
	return "Miss-Edge"

## Contact quality 0..1 for a tier, reduced when the ball's line is far
## from the bat's middle (edge risk) and boosted on the sweet spot.
static func contact_quality(tier: String, line_offset: float) -> float:
	var q: float = {"SweetSpot": 1.0, "Perfect": 0.85, "Good": 0.55,
		"Miss-Edge": 0.18}.get(tier, 0.18)
	# line_offset: metres from bat centre; >0.25 m is a thick edge.
	q -= clampf((absf(line_offset) - 0.12) * 0.9, 0.0, 0.45)
	return clampf(q, 0.02, 1.0)

static func is_edge(tier: String, line_offset: float) -> bool:
	return tier == "Miss-Edge" or absf(line_offset) > 0.30

## Directional aim: swipe angle -> shot name + zone (0 straight, 90 off,
## 180 behind, 270 leg).
static func shot_for_angle(angle_deg: float, footwork: String) -> Dictionary:
	var zone := AdaptiveAI.zone_of_angle(angle_deg)
	var shot := "Straight Drive"
	match zone:
		"off_side": shot = "Cover Drive"
		"leg_side": shot = "Pull" if footwork == "BACK" else "Sweep"
		"behind": shot = "Scoop"
	return {"shot": shot, "zone": zone, "angle": fposmod(angle_deg, 360.0)}

## Lofted vs grounded launch: angle + exit speed + range for the contact.
static func launch(quality: float, power_stat: int, lofted: bool) -> Dictionary:
	var exit_v := BallPhysics.exit_velocity(quality, power_stat, lofted)
	var launch_deg := 32.0 if lofted else 9.0
	return {"exit_velocity": exit_v, "launch_deg": launch_deg,
		"range": BallPhysics.shot_range(exit_v, launch_deg), "lofted": lofted}
