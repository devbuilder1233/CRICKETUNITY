class_name AdaptiveAI
extends RefCounted
## Learns from the player's last 12 shot angles and bowling lengths.
## Difficulty scales group -> semi-final -> final.

static func stage_level(stage: String) -> float:
	match stage:
		"final": return 1.0
		"semi": return 0.75
		"quarter": return 0.6
		_: return 0.45  # group / quick

static func zone_of_angle(angle_deg: float) -> String:
	var a := fposmod(angle_deg, 360.0)
	if a < 45.0 or a >= 315.0: return "straight"
	if a < 135.0: return "off_side"
	if a < 225.0: return "behind"
	return "leg_side"

## Plan against the player's batting: plug the favourite boundary zone,
## bowl away from it. Returns fielder shift + preferred line/length.
static func bowling_plan(shot_angles: Array, stage: String) -> Dictionary:
	var lvl := stage_level(stage)
	var counts := {"straight": 0, "off_side": 0, "behind": 0, "leg_side": 0}
	for a in shot_angles:
		counts[zone_of_angle(float(a))] += 1
	var fav := "straight"
	for z in counts.keys():
		if counts[z] > counts[fav]:
			fav = z
	var share := 0.0
	if shot_angles.size() > 0:
		share = float(counts[fav]) / float(shot_angles.size())
	# Only adapt once a pattern is real; stronger stages react earlier.
	var adapt := share >= (0.55 - 0.25 * lvl) and shot_angles.size() >= 4
	var line := 0.0
	if adapt:
		# Bowl away from the favourite zone (off-side hitter gets leg-stump line... )
		line = {"off_side": -0.7, "leg_side": 0.7, "straight": 0.6, "behind": 0.0}[fav]
	return {"favourite_zone": fav, "share": share, "adapt": adapt,
		"fielder_zone": fav if adapt else "", "line": line,
		"length_bias": "yorker" if (adapt and fav == "straight") else "good",
		"skill": lvl}

## Plan against the player's bowling: if a length is spammed, premeditate
## footwork to punish it (charge the good length, sit back for the bouncer...).
static func batting_plan(bowling_lengths: Array, stage: String) -> Dictionary:
	var lvl := stage_level(stage)
	var counts := {"yorker": 0, "good": 0, "bouncer": 0}
	for l in bowling_lengths:
		if counts.has(str(l)):
			counts[str(l)] += 1
	var spam := "good"
	for k in counts.keys():
		if counts[k] > counts[spam]:
			spam = k
	var share := 0.0
	if bowling_lengths.size() > 0:
		share = float(counts[spam]) / float(bowling_lengths.size())
	var adapt := share >= (0.6 - 0.25 * lvl) and bowling_lengths.size() >= 4
	var footwork := "neutral"
	if adapt:
		footwork = {"yorker": "deep_crease", "good": "charge", "bouncer": "back_and_pull"}[spam]
	return {"spammed_length": spam, "share": share, "adapt": adapt,
		"footwork": footwork, "punish_bonus": 0.22 * lvl if adapt else 0.0,
		"skill": lvl}
