extends Node
## Headless tests: godot --headless --path . res://tests/test_scene.tscn
## Exit code 1 on any failure. Covers squads, physics, adaptive AI, match sim,
## save/Base64, streak, shop/upgrades/trophies, tournament + mode progression.

var passed := 0
var failed := 0

func check(cond: bool, name: String) -> void:
	if cond:
		passed += 1
	else:
		failed += 1
		print("FAIL: ", name)

func _ready() -> void:
	var sm: Node = SaveManager
	var gm: Node = GameManager
	check(sm != null and gm != null, "autoloads present")
	if sm == null or gm == null:
		get_tree().quit(1)
		return
	var backup: Dictionary = sm.data.duplicate(true)
	_test_squads(gm)
	_test_physics()
	_test_adaptive_ai()
	_test_match_sim(gm)
	_test_save(sm)
	_test_progression(gm, sm)
	_test_controllers(gm)
	await _test_anti_tunneling()
	sm.data = backup
	sm.save_data()
	print("TESTS: %d passed, %d failed" % [passed, failed])
	get_tree().quit(1 if failed > 0 else 0)

func _test_squads(gm: Node) -> void:
	gm.load_squads()
	check(gm.squads.size() == 8, "8 squads load")
	var expected := {"India": 94, "Australia": 93, "England": 91, "South Africa": 90,
		"New Zealand": 88, "Pakistan": 88, "West Indies": 87, "Sri Lanka": 85}
	for s in gm.squads:
		check(int(expected.get(s.team_name, -1)) == s.ovr, "OVR " + s.team_name)
		check(s.player_count() == 11, "11 players " + s.team_name)
		for arr in [s.timing, s.power, s.pace_spin, s.control]:
			check(arr.size() == 11, "stat array size " + s.team_name)
			for v in arr:
				check(v >= 60 and v <= 98, "stat 60-98 " + s.team_name)
		check(s.sweet_spot(0, 0) > 0.04 and s.sweet_spot(0, 99) <= 0.11, "sweet spot range")
		check(s.ring_seconds(10, 0) > 0.8, "ring seconds")

func _test_physics() -> void:
	var a := BallPhysics.magnus_accel(Vector3(0, 30, 0), Vector3(0, 0, 25))
	check(a.length() > 0.1, "Magnus accel nonzero")
	check(BallPhysics.pitch_modifiers("Green Seam").swing >
		BallPhysics.pitch_modifiers("Dusty Spin").swing, "green seam swings more")
	check(BallPhysics.pitch_modifiers("Dusty Spin").spin >
		BallPhysics.pitch_modifiers("Night Dew").spin, "dusty spins more")
	check(BallPhysics.pitch_modifiers("Flat Track").bat_easy > 1.0, "flat track batting easy")
	for pitch in BallPhysics.PITCHES:
		var sim := BallPhysics.simulate_delivery(Vector3(0.4, 2, -9.7),
			Vector3(0, -1, 24), BallPhysics.spin_axis(0.8, 0.5, 85, pitch), pitch)
		check(sim.points.size() == 61, "trajectory points " + pitch)
		check(float(sim.bounce_height) > 0.0, "ball bounces " + pitch)
	check(BallPhysics.exit_velocity(1.0, 95, true) >
		BallPhysics.exit_velocity(0.3, 65, false), "exit velocity scaling")
	check(BallPhysics.shot_range(32.0, 32.0) > 60.0, "big hit clears rope")

func _test_adaptive_ai() -> void:
	var angles := [80.0, 95.0, 70.0, 88.0, 100.0, 60.0, 90.0, 85.0]
	var plan := AdaptiveAI.bowling_plan(angles, "final")
	check(bool(plan.adapt), "AI adapts to off-side spam")
	check(str(plan.fielder_zone) == "off_side", "fielder plugs off side")
	check(float(plan.line) < 0.0, "bowls away from favourite zone")
	var varied := [0.0, 90.0, 180.0, 270.0, 45.0, 135.0, 225.0, 315.0]
	check(not bool(AdaptiveAI.bowling_plan(varied, "group").adapt), "no adapt vs varied shots")
	var lengths := ["good", "good", "good", "good", "good", "yorker", "good", "good"]
	var bp := AdaptiveAI.batting_plan(lengths, "final")
	check(bool(bp.adapt) and str(bp.footwork) == "charge", "premeditated charge vs spammed length")
	check(float(bp.punish_bonus) > 0.0, "punish bonus")
	check(AdaptiveAI.stage_level("final") > AdaptiveAI.stage_level("semi") and
		AdaptiveAI.stage_level("semi") > AdaptiveAI.stage_level("group"), "stage difficulty scaling")
	check(AdaptiveAI.zone_of_angle(0) == "straight" and
		AdaptiveAI.zone_of_angle(90) == "off_side" and
		AdaptiveAI.zone_of_angle(270) == "leg_side", "zone mapping")

func _test_match_sim(gm: Node) -> void:
	check(GameManager.timing_tier(0.01, 0.08) == "SweetSpot", "tier sweet")
	check(GameManager.timing_tier(0.07, 0.08) == "Perfect", "tier perfect")
	check(GameManager.timing_tier(0.14, 0.08) == "Good", "tier good")
	check(GameManager.timing_tier(0.4, 0.08) == "Miss-Edge", "tier miss")
	var pak: SquadData = gm.squad_by_name("Pakistan")
	var ind: SquadData = gm.squad_by_name("India")
	gm.rng.seed = 12345
	gm.start_match("quick2", pak, ind, true, "group", "Flat Track", false)
	check(gm.player_batting() and gm.overs_total == 2, "match starts batting")
	var guard := 0
	while not gm.match_over and guard < 400:
		guard += 1
		var out: Dictionary
		if gm.player_batting():
			out = gm.resolve_batting("Cover Drive", randf() * 360.0,
				randf() * 0.16, "FRONT", randf() < 0.4, false)
		else:
			out = gm.resolve_bowling(["yorker", "good", "bouncer"][randi() % 3],
				randf_range(0.3, 1.0), randf_range(-1, 1), "", "Balanced")
		if bool(out.get("catch_chance", false)):
			out.wicket = true
			out.runs = 0
		gm.apply_ball(out)
	check(gm.match_over, "full match sim completes")
	check(gm.innings_scores.size() == 2, "both innings recorded")
	check(gm.result_text != "", "result text")
	check(gm.last12_shot_angles.size() <= 12, "telemetry capped at 12")
	# Free hit: no-ball sets it, wicket on free hit cannot happen via resolve.
	gm.start_match("quick5", pak, ind, false, "group", "Green Seam", true)
	var nb := {"runs": 1, "wicket": false, "extra": "NoBall", "legal": false,
		"commentary": "nb", "angle": 0.0}
	gm.apply_ball(nb)
	check(gm.free_hit, "free hit after no-ball")
	check(gm.balls_bowled == 0, "no-ball not a legal ball")
	# Signature unlock after 2 dots.
	gm.apply_ball({"runs": 0, "wicket": false, "extra": "", "legal": true, "commentary": ".", "angle": 0.0})
	gm.apply_ball({"runs": 0, "wicket": false, "extra": "", "legal": true, "commentary": ".", "angle": 0.0})
	check(gm.signature_ready, "signature after 2 dots")
	# Wide from missed ring.
	var wide_found := false
	for i in 40:
		var o: Dictionary = gm.resolve_bowling("good", 0.1, 0.0, "", "Balanced")
		if str(o.extra) in ["Wide", "NoBall"] and not bool(o.legal):
			wide_found = true
	check(wide_found, "missed ring gives wide/no-ball")
	# Daily challenge chase setup.
	gm.start_match("daily", pak, ind, false, "group", "", false, 50)
	check(gm.target == 50 and gm.player_batting() and gm.overs_total == 3, "daily chase setup")
	check(gm.daily_challenge_target() >= 38 and gm.daily_challenge_target() <= 65, "daily target range")
	check(int(gm.rewards().coins) > 0, "rewards positive")

func _test_save(sm: Node) -> void:
	sm.data = sm.default_data()
	sm.data.coins = 999
	sm.save_data()
	var code: String = sm.export_base64()
	check(code.length() > 20, "base64 export")
	sm.data.coins = 5
	check(sm.import_base64(code), "base64 import ok")
	check(int(sm.data.coins) == 999, "base64 roundtrip coins")
	check(not sm.import_base64("!!!not-base64!!!"), "bad base64 rejected")
	sm.load_data()
	check(int(sm.data.coins) == 999, "save/load file roundtrip")
	# Streak with injected dates.
	sm.data = sm.default_data()
	check(sm.claim_daily_login({"year": 2026, "month": 12, "day": 29}) == 50, "streak day1")
	check(sm.claim_daily_login({"year": 2026, "month": 12, "day": 29}) == 0, "same day no double")
	check(sm.claim_daily_login({"year": 2026, "month": 12, "day": 30}) == 100, "streak day2")
	check(sm.claim_daily_login({"year": 2027, "month": 1, "day": 2}) == 50, "gap resets streak")
	check(SaveManager.days_between("2026-12-31", "2027-01-01") == 1, "days_between year edge")
	# Shop / upgrades / trophies / XP.
	sm.data.coins = 5000
	check(sm.buy_item("bat", "Power Willow"), "buy bat")
	check(sm.equip_item("bat", "Power Willow"), "equip bat")
	check(int(sm.bat_bonus().power) == 6, "bat perk applies")
	check(sm.buy_item("ball", "Pink Ball") and sm.equip_item("ball", "Pink Ball"), "buy+equip ball")
	check(not sm.buy_item("bat", "Power Willow"), "no double buy")
	var before: int = int(sm.data.upgrades.timing)
	check(sm.buy_upgrade("timing") and int(sm.data.upgrades.timing) == before + 1, "upgrade +1")
	check(sm.award_trophy("Six Machine"), "award trophy")
	check(not sm.award_trophy("Six Machine"), "trophy once")
	var lvl: int = int(sm.data.level)
	sm.add_xp(10000)
	check(int(sm.data.level) > lvl, "xp levels up")
	var earned: Array = sm.record_match(true, 104, 3, 6, 8, true, 2, 1)
	check("Century Maker" in earned and "Hat-Trick Hero" in earned, "match trophies earned")

func _test_progression(gm: Node, _sm: Node) -> void:
	for m in ["world_cup", "quick2", "quick5", "quick10", "super_over", "daily"]:
		check(GameManager.MODES.has(m), "mode exists " + m)
	check(int(GameManager.MODES.super_over.wickets) == 2, "super over 2 wickets")
	var t := {"stage": "group", "group_wins": 0, "group_played": 0,
		"team": "Pakistan", "champion": false, "unbeaten": true}
	t = GameManager.next_stage(t, true)
	t = GameManager.next_stage(t, true)
	t = GameManager.next_stage(t, false)
	check(str(t.stage) == "semi", "2 group wins -> semi")
	t = GameManager.next_stage(t, true)
	check(str(t.stage) == "final", "semi win -> final")
	t = GameManager.next_stage(t, true)
	check(str(t.stage) == "champion" and bool(t.champion), "final win -> champion")
	check(not bool(t.unbeaten), "unbeaten flag lost on defeat")
	var t2 := {"stage": "group", "group_wins": 0, "group_played": 0,
		"team": "India", "champion": false, "unbeaten": true}
	t2 = GameManager.next_stage(t2, false)
	t2 = GameManager.next_stage(t2, false)
	t2 = GameManager.next_stage(t2, true)
	check(str(t2.stage) == "eliminated", "1 group win -> eliminated")


func _test_controllers(gm: Node) -> void:
	# BowlingController: pace/spin variation, bounce, crease no-ball.
	var fast := BowlingController.delivery_spec("bouncer", 95, 0.8, "", "Green Seam", 100.0)
	var slow := BowlingController.delivery_spec("yorker", 95, 0.0, "Knuckleball", "Green Seam", 100.0)
	check(float(fast.pace_kph) > float(slow.pace_kph), "bouncer quicker than knuckleball")
	var spin := BowlingController.delivery_spec("good", 90, 0.5, "Googly", "Dusty Spin", 100.0)
	check(bool(spin.spin) and float(spin.pace_kph) < float(fast.pace_kph), "spin slower than pace")
	check(float(fast.bounce_height) > 0.0, "delivery bounces")
	check(BowlingController.is_no_ball(BowlingController.CREASE_Z + 0.2), "overstep = no-ball")
	check(not BowlingController.is_no_ball(BowlingController.CREASE_Z - 0.2), "behind crease legal")
	check(str(BowlingController.judge_extra(0.05, 0.0).extra) == "NoBall", "missed ring oversteps")
	check(str(BowlingController.judge_extra(0.9, 0.0).extra) == "", "good ring legal")
	check(BowlingController.is_wide(1.4) and not BowlingController.is_wide(0.4), "wide line")
	# BattingController: sweet spot vs edge, aim, lofted vs grounded.
	check(BattingController.timing_tier(0.01, 0.08) == "SweetSpot", "bat sweet tier")
	check(BattingController.contact_quality("SweetSpot", 0.0) >
		BattingController.contact_quality("Miss-Edge", 0.35), "sweet beats edge contact")
	check(BattingController.is_edge("Good", 0.4), "far line = edge")
	check(not BattingController.is_edge("SweetSpot", 0.0), "middle = not edge")
	check(str(BattingController.shot_for_angle(90, "FRONT").shot) == "Cover Drive", "aim off side")
	check(str(BattingController.shot_for_angle(270, "BACK").shot) == "Pull", "aim leg back foot")
	check(float(BattingController.launch(1.0, 95, true).range) >
		float(BattingController.launch(1.0, 95, false).range), "lofted carries further")
	# FieldingAI: intercept leads ball, dive, throw, boundary save.
	var ip := FieldingAI.intercept_point(Vector3(20, 0, 10), Vector3(24, 0, 6), Vector3(8, 0, -4))
	check(ip.x > 24.0 and Vector2(ip.x, ip.z).length() <= 42.01, "intercept leads + inside rope")
	check(FieldingAI.should_dive(Vector3(0, 0, 0), Vector3(1.8, 0, 0.4), Vector3(0, 0, 10)), "dive when passing")
	check(not FieldingAI.should_dive(Vector3(0, 0, 0), Vector3(9, 0, 0), Vector3(10, 0, 0)), "no dive too far")
	var thr := FieldingAI.throw_to_stumps(Vector3(15, 0, 0))
	check(float(thr.hit_chance) > 0.1 and float(thr.flight_time) > 0.3, "throw to stumps")
	check(bool(FieldingAI.boundary_save(46.0, "Boundary", true, 0.05).saved), "boundary save plugged")
	check(int(FieldingAI.boundary_save(46.0, "Attacking", false, 0.99).runs) == 4, "no save = four")
	# MatchRulesEngine: overs/extras/swap/chase win-loss-tie/free hit.
	check(MatchRulesEngine.is_legal("") and not MatchRulesEngine.is_legal("Wide"), "legal ball rule")
	check(MatchRulesEngine.is_over_complete(12) and not MatchRulesEngine.is_over_complete(11), "over complete")
	check(MatchRulesEngine.overs_text(17) == "2.5", "overs text")
	check(MatchRulesEngine.innings_over(10, 10, 20, 5, 80, 0), "all out ends innings")
	check(MatchRulesEngine.innings_over(2, 10, 30, 5, 80, 0), "overs end innings")
	check(MatchRulesEngine.innings_over(2, 10, 20, 5, 101, 101), "target ends chase")
	check(not MatchRulesEngine.innings_over(2, 10, 20, 5, 90, 101), "chase continues")
	var tr := MatchRulesEngine.innings_transition(1, 120)
	check(bool(tr.swap) and int(tr.target) == 121 and int(tr.next_innings) == 2, "innings swap + target")
	check(bool(MatchRulesEngine.innings_transition(2, 121).match_over), "second innings ends match")
	check(str(MatchRulesEngine.chase_result(120, 121, 4, 10).result) == "win", "chase win")
	check(int(MatchRulesEngine.chase_result(120, 121, 4, 10).margin_wickets) == 6, "win margin wickets")
	check(str(MatchRulesEngine.chase_result(120, 119, 10, 10).result) == "loss", "chase loss")
	check(str(MatchRulesEngine.chase_result(120, 120, 10, 10).result) == "tie", "chase tie")
	check(MatchRulesEngine.next_free_hit(false, "NoBall", false), "free hit after no-ball")
	check(not MatchRulesEngine.next_free_hit(true, "", true), "free hit spent on legal ball")
	check(MatchRulesEngine.next_free_hit(true, "Wide", false), "wide keeps free hit")
	# Full chase through GameManager: innings swap then chase win.
	var pak: SquadData = gm.squad_by_name("Pakistan")
	var ind: SquadData = gm.squad_by_name("India")
	gm.start_match("quick2", pak, ind, true, "group", "Flat Track", false)
	for i in 12:
		gm.apply_ball({"runs": 1, "wicket": false, "extra": "", "legal": true, "commentary": "1", "angle": 0.0})
	check(gm.innings == 2 and gm.target == 13 and not gm.player_batting(), "gm innings swap")
	gm.apply_ball({"runs": 6, "wicket": false, "extra": "", "legal": true, "commentary": "6", "angle": 0.0})
	gm.apply_ball({"runs": 6, "wicket": false, "extra": "", "legal": true, "commentary": "6", "angle": 0.0})
	check(not gm.match_over, "chase not done at 12/13")
	gm.apply_ball({"runs": 1, "wicket": false, "extra": "", "legal": true, "commentary": "1", "angle": 0.0})
	check(gm.match_over, "chase win ends match")

func _test_anti_tunneling() -> void:
	# Real physics: bat + stumps bodies, guard sweeps 140-160 km/h
	# deliveries in single 60 Hz frame steps at many angles/lines.
	# Zero may pass the bat plane (z=8.92) without a contact.
	var holder := Node3D.new()
	add_child(holder)
	BallCollisionGuard.make_static_box(holder, Vector3(0.13, 0.62, 8.92),
		Vector3(0.42, 1.15, 0.14), "BatBody")
	BallCollisionGuard.make_static_box(holder, Vector3(0, 0.36, 10.06),
		Vector3(0.34, 0.72, 0.12), "StumpsBody")
	var guard := BallCollisionGuard.new()
	holder.add_child(guard)
	await get_tree().physics_frame
	await get_tree().physics_frame
	var tunnels := 0
	var contacts := 0
	var trials := 0
	for kph in [140.0, 150.0, 160.0]:
		var step: float = float(kph) / 3.6 / 60.0  # metres per 60 Hz frame
		for line_x in [-0.05, 0.05, 0.13, 0.21, 0.31]:
			for height in [0.25, 0.62, 1.0]:
				for phase in [0.0, 0.37, 0.71]:
					trials += 1
					var pos := Vector3(float(line_x), float(height), 8.92 - step * (2.0 + float(phase)))
					var crossed := false
					for f in 6:
						var nxt := pos + Vector3(0, 0, step)
						if guard.sweep(pos, nxt):
							contacts += 1
							if guard.contact_point.z > 8.92 + 0.07:
								tunnels += 1
							crossed = true
							break
						pos = nxt
						if pos.z > 8.92 + 0.07:
							tunnels += 1
							crossed = true
							break
					check(crossed, "delivery resolved kph=%d" % int(kph))
	check(contacts == trials, "every fast delivery contacts bat (%d/%d)" % [contacts, trials])
	check(tunnels == 0, "zero tunneling at 140-160 km/h")
	# A ball wide of the bat must NOT register a phantom contact.
	check(not guard.sweep(Vector3(1.6, 0.62, 8.2), Vector3(1.6, 0.62, 9.6)), "wide ball no contact")
	# Sub-stepping actually engages at pace.
	guard.sweep(Vector3(0.13, 0.62, 8.0), Vector3(0.13, 0.62, 8.74))
	check(guard.sub_steps_used >= 8, "sub-steps engage at 160 km/h step")
	holder.queue_free()
