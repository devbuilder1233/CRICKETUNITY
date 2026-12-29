extends Node
## GameManager autoload: match state (innings/overs/runs/wickets/target/free
## hits/focus/stamina), last-12 telemetry, outcome resolution, mode rules and
## World Cup progression. Pure logic here so headless tests can drive it.

const SQUAD_PATHS := [
	"res://data/squads/india.tres", "res://data/squads/australia.tres",
	"res://data/squads/england.tres", "res://data/squads/south_africa.tres",
	"res://data/squads/new_zealand.tres", "res://data/squads/pakistan.tres",
	"res://data/squads/west_indies.tres", "res://data/squads/sri_lanka.tres",
]
const MODES := {
	"world_cup": {"label": "World Cup", "overs": 5, "wickets": 10},
	"quick2": {"label": "Quick Match 2 Overs", "overs": 2, "wickets": 10},
	"quick5": {"label": "Quick Match 5 Overs", "overs": 5, "wickets": 10},
	"quick10": {"label": "Quick Match 10 Overs", "overs": 10, "wickets": 10},
	"super_over": {"label": "Super Over Blitz", "overs": 1, "wickets": 2},
	"daily": {"label": "Daily Challenge", "overs": 3, "wickets": 5},
}
const SHOTS := ["Cover Drive", "Pull", "Sweep", "Scoop", "Straight Drive", "Defend"]

var squads: Array = []
var rng := RandomNumberGenerator.new()

# Match state
var mode := "quick5"
var stage := "group"  # group / quarter / semi / final
var pitch := "Flat Track"
var night := false
var player_team: SquadData
var ai_team: SquadData
var player_bats_first := true
var innings := 1
var overs_total := 5
var wickets_total := 10
var target := 0
var score := 0
var wickets := 0
var balls_bowled := 0  # legal balls this innings
var free_hit := false
var focus := 0.0  # 0..100, POWER SURGE at 100
var stamina := 100.0
var striker := 0
var non_striker := 1
var next_batter := 2
var bowler_idx := 10
var signature_ready := false
var dot_streak := 0
var batting_card: Array = []  # {name, runs, balls, out}
var bowling_card: Array = []  # {name, balls, runs, wickets}
var wagon: Array = []  # {angle, runs}
var this_over: Array = []
var commentary: Array = []
var innings_scores: Array = []
var match_over := false
var player_won := false
var result_text := ""
# Player match tallies (for career/trophies)
var tally := {"runs": 0, "wickets": 0, "sixes": 0, "fours": 0,
	"yorker_wickets": 0, "direct_hits": 0, "hat_trick": false}
var _consec_wickets := 0
# Telemetry for AdaptiveAI
var last12_shot_angles: Array = []
var last12_bowling_lengths: Array = []

func _ready() -> void:
	rng.randomize()
	load_squads()

func load_squads() -> void:
	if not squads.is_empty():
		return
	for p in SQUAD_PATHS:
		var s: Resource = load(p)
		if s:
			squads.append(s)

func squad_by_name(n: String) -> SquadData:
	load_squads()
	for s in squads:
		if s.team_name == n:
			return s
	return squads[0] if not squads.is_empty() else null

func player_batting() -> bool:
	return (innings == 1) == player_bats_first

func balls_left() -> int:
	return MatchRulesEngine.balls_left(overs_total, balls_bowled)

func overs_text() -> String:
	return MatchRulesEngine.overs_text(balls_bowled)

func required_rate() -> float:
	if target <= 0 or balls_left() <= 0:
		return 0.0
	return float(target - score) / (float(balls_left()) / 6.0)

func start_match(p_mode: String, p_team: SquadData, opp: SquadData,
		bat_first: bool, p_stage: String = "group", p_pitch: String = "",
		p_night: bool = false, daily_target: int = 0) -> void:
	mode = p_mode
	stage = p_stage
	player_team = p_team
	ai_team = opp
	player_bats_first = bat_first
	pitch = p_pitch if p_pitch != "" else BallPhysics.PITCHES[rng.randi() % 4]
	night = p_night or pitch == "Night Dew"
	overs_total = int(MODES[mode].overs)
	wickets_total = int(MODES[mode].wickets)
	innings = 1
	target = 0
	focus = 0.0
	stamina = 100.0
	signature_ready = false
	dot_streak = 0
	_consec_wickets = 0
	tally = {"runs": 0, "wickets": 0, "sixes": 0, "fours": 0,
		"yorker_wickets": 0, "direct_hits": 0, "hat_trick": false}
	innings_scores.clear()
	match_over = false
	player_won = false
	result_text = ""
	_reset_innings()
	if mode == "daily" and daily_target > 0:
		# Daily Challenge: one-innings chase, 2x rewards.
		innings = 2
		player_bats_first = false
		target = daily_target
		innings_scores.append({"team": ai_team.team_name, "score": daily_target - 1,
			"wickets": 6, "overs": "3.0"})

func _reset_innings() -> void:
	score = 0
	wickets = 0
	balls_bowled = 0
	free_hit = false
	striker = 0
	non_striker = 1
	next_batter = 2
	bowler_idx = 10
	this_over.clear()
	wagon.clear()
	var batting: SquadData = player_team if player_batting() else ai_team
	var bowling: SquadData = ai_team if player_batting() else player_team
	batting_card.clear()
	for n in batting.player_names:
		batting_card.append({"name": n, "runs": 0, "balls": 0, "out": false, "batted": false})
	batting_card[0].batted = true
	batting_card[1].batted = true
	bowling_card.clear()
	for n in bowling.player_names:
		bowling_card.append({"name": n, "balls": 0, "runs": 0, "wickets": 0})

func _push12(arr: Array, v: Variant) -> void:
	arr.append(v)
	while arr.size() > 12:
		arr.pop_front()

## Timing tiers from absolute timing error (seconds) vs sweet-spot window.
static func timing_tier(error: float, sweet: float) -> String:
	return BattingController.timing_tier(error, sweet)

## Resolve a player batting shot. angle_deg: 0 straight, 90 off side, 270 leg.
func resolve_batting(shot: String, angle_deg: float, timing_error: float,
		footwork: String, lofted: bool, surge: bool) -> Dictionary:
	_push12(last12_shot_angles, angle_deg)
	var up: Dictionary = SaveManager.data.upgrades
	var bat: Dictionary = SaveManager.bat_bonus()
	var sweet := player_team.sweet_spot(striker, int(up.timing) + int(bat.timing))
	if footwork == "BACK":
		sweet *= 1.1
	var tier := timing_tier(timing_error, sweet)
	var plan := AdaptiveAI.bowling_plan(last12_shot_angles, stage)
	var zone := AdaptiveAI.zone_of_angle(angle_deg)
	var plugged := bool(plan.adapt) and str(plan.fielder_zone) == zone
	var m := BallPhysics.pitch_modifiers(pitch)
	var power := clampi(player_team.stat(player_team.power, striker) + int(up.power) + int(bat.power), 60, 99)
	var quality := BattingController.contact_quality(tier, 0.0)
	var launch := BattingController.launch(quality, power, lofted)
	var exit_v := float(launch.exit_velocity)
	var range_m := float(launch.range)
	var out := {"tier": tier, "runs": 0, "wicket": false, "extra": "", "legal": true,
		"angle": angle_deg, "shot": shot, "exit_velocity": exit_v, "range": range_m,
		"catch_chance": false, "commentary": ""}
	var roll := rng.randf()
	if shot == "Defend":
		out.runs = 0 if roll < 0.8 else 1
		out.commentary = "Solid defence."
	elif tier == "Miss-Edge":
		if roll < 0.42 and not free_hit:
			out.wicket = true
			out.commentary = "Edged and taken! Gone."
		elif roll < 0.55:
			out.wicket = not free_hit
			out.commentary = "Bowled him!" if not free_hit else "Bowled on a free hit - not out!"
		else:
			out.runs = 0
			out.commentary = "Beaten! Swing and a miss."
	elif tier == "Good":
		if lofted and roll < 0.30:
			out.catch_chance = true
			out.commentary = "Skied it... fielder under it!"
		elif range_m > 62.0:
			# Boundary rider may save it (FieldingAI), plugged gap helps.
			var save := FieldingAI.boundary_save(range_m, "Boundary" if plugged else "Balanced", plugged, roll)
			out.runs = int(save.runs)
			if bool(save.saved):
				out.commentary = "Cut off at the rope! Saved the boundary."
		else:
			out.runs = 1 if roll < 0.55 else 2
	elif tier == "Perfect":
		if lofted and range_m > 68.0:
			out.runs = 6
		elif range_m > 58.0:
			out.runs = 4
		else:
			out.runs = 2 if roll < 0.6 else 3
	else:  # SweetSpot
		if lofted or surge:
			out.runs = 6
		elif range_m > 55.0:
			out.runs = 4
		else:
			out.runs = 3
	if surge and tier in ["Perfect", "SweetSpot"] and out.runs == 4:
		out.runs = 6
	if float(m.bat_easy) < 0.9 and tier == "Good" and out.runs == 4 and roll < 0.4:
		out.runs = 2  # tough pitch holds the ball up
	if out.commentary == "":
		out.commentary = "%s! %d run%s." % [shot, out.runs, "" if out.runs == 1 else "s"]
		if out.runs == 6: out.commentary = "SIX! Massive %s!" % shot
		if out.runs == 4: out.commentary = "FOUR! Cracking %s!" % shot
	return out

## Resolve a player bowling delivery vs AI batsman.
## accuracy 0..1 (1 = perfect ring stop), swing_input -1..1 post-release swipe.
func resolve_bowling(length: String, accuracy: float, swing_input: float,
		signature: String, tactics: String) -> Dictionary:
	_push12(last12_bowling_lengths, length)
	var up: Dictionary = SaveManager.data.upgrades
	var pace := clampi(player_team.stat(player_team.pace_spin, bowler_idx) + int(up.pace_spin), 60, 99)
	var ai_timing := ai_team.stat(ai_team.timing, striker)
	var plan := AdaptiveAI.batting_plan(last12_bowling_lengths, stage)
	var spec := BowlingController.delivery_spec(length, pace, swing_input,
		signature, pitch, stamina)
	var out := {"runs": 0, "wicket": false, "extra": "", "legal": true,
		"length": length, "catch_chance": false, "runout_chance": false,
		"commentary": "", "pace_kph": float(spec.pace_kph),
		"bounce_height": float(spec.bounce_height), "spin": bool(spec.spin)}
	if accuracy < 0.25:
		# Missed the ring badly: judged by the crease/wide rules, not chance.
		var judged := BowlingController.judge_extra(accuracy, swing_input)
		out.extra = str(judged.extra); out.runs = 1; out.legal = false
		out.commentary = "Wide ball." if out.extra == "Wide" else "No ball! Free hit next."
		return out
	var quality := accuracy * 0.65 + clampf(absf(swing_input), 0.0, 1.0) * 0.2 \
		+ float(pace - 60) / 39.0 * 0.25
	if signature != "":
		quality += 0.22
	if stamina < 35.0:
		quality -= 0.12
	quality -= float(ai_timing - 75) * 0.004
	quality -= float(plan.punish_bonus)
	if tactics == "Attacking":
		quality += 0.05
	var roll := rng.randf()
	if quality > 0.78 and roll < 0.55:
		out.wicket = true
		out.commentary = "GONE! %s does the job!" % (signature if signature != "" else "Superb delivery")
	elif quality > 0.62 and roll < 0.30:
		out.catch_chance = true
		out.commentary = "In the air... chance!"
	elif quality < 0.38:
		out.runs = 6 if roll < 0.3 else 4
		out.commentary = "Punished! " + ("Premeditated footwork pays off." if plan.adapt else "Too easy to hit.")
		if out.runs == 4:
			var save := FieldingAI.boundary_save(46.0, tactics, false, rng.randf())
			if bool(save.saved):
				out.runs = int(save.runs)
				out.commentary = "Boundary riders cut it off."
	else:
		out.runs = [0, 1, 1, 2][rng.randi() % 4]
		if out.runs == 0:
			out.commentary = "Dot ball. Pressure builds."
		if out.runs >= 1 and rng.randf() < 0.16:
			out.runout_chance = true
			out.commentary = "Risky single - direct hit chance!"
	if out.commentary == "":
		out.commentary = "%d run%s." % [out.runs, "" if out.runs == 1 else "s"]
	return out

## Apply a resolved ball to match state. Returns event flags for UI/replay.
func apply_ball(out: Dictionary) -> Dictionary:
	var ev := {"innings_over": false, "match_over": false, "banner": ""}
	var runs := int(out.runs)
	var legal := bool(out.get("legal", true))
	var extra := str(out.get("extra", ""))
	score += runs
	if legal:
		balls_bowled += 1
		batting_card[striker].balls += 1
		bowling_card[bowler_idx].balls += 1
	if extra == "":
		batting_card[striker].runs += runs
	bowling_card[bowler_idx].runs += runs
	# Focus / stamina / signature tracking
	if player_batting():
		focus = clampf(focus + (14.0 if runs >= 4 else 5.0 if runs > 0 else 2.0), 0.0, 100.0)
		tally.runs += runs
		if runs == 6: tally.sixes += 1
		if runs == 4: tally.fours += 1
		wagon.append({"angle": float(out.get("angle", 0.0)), "runs": runs})
	else:
		stamina = clampf(stamina - 4.5, 0.0, 100.0)
		if legal and runs == 0 and not bool(out.wicket):
			dot_streak += 1
		else:
			dot_streak = 0
		if bool(out.wicket):
			tally.wickets += 1
			_consec_wickets += 1
			if _consec_wickets >= 3:
				tally.hat_trick = true
			if str(out.get("length", "")) == "yorker":
				tally.yorker_wickets += 1
			signature_ready = true
		elif legal:
			_consec_wickets = 0
		if dot_streak >= 2:
			signature_ready = true
	if bool(out.wicket):
		wickets += 1
		batting_card[striker].out = true
		bowling_card[bowler_idx].wickets += 1
		ev.banner = "WICKET"
		if next_batter < 11 and wickets < wickets_total:
			striker = next_batter
			batting_card[striker].batted = true
			next_batter += 1
	elif runs % 2 == 1 and extra == "":
		var t := striker; striker = non_striker; non_striker = t
	this_over.append("W" if out.wicket else ("wd" if extra == "Wide" else
		"nb" if extra == "NoBall" else str(runs)))
	commentary.push_front(str(out.commentary))
	if commentary.size() > 8:
		commentary.pop_back()
	# Free hit bookkeeping
	free_hit = MatchRulesEngine.next_free_hit(free_hit, extra, legal)
	if extra == "NoBall":
		ev.banner = "FREE HIT"
	if runs == 6: ev.banner = "SIX"
	elif runs == 4: ev.banner = "FOUR"
	# Over change
	if legal and MatchRulesEngine.is_over_complete(balls_bowled):
		this_over.clear()
		var t2 := striker; striker = non_striker; non_striker = t2
		bowler_idx = 10 if bowler_idx != 10 else 9
		stamina = clampf(stamina + 18.0, 0.0, 100.0)
	# Innings / match end
	if MatchRulesEngine.innings_over(wickets, wickets_total, balls_bowled,
			overs_total, score, target):
		ev.innings_over = true
		var batting_name := (player_team if player_batting() else ai_team).team_name
		innings_scores.append({"team": batting_name, "score": score,
			"wickets": wickets, "overs": overs_text()})
		var trans := MatchRulesEngine.innings_transition(innings, score)
		if bool(trans.swap):
			target = int(trans.target)
			innings = int(trans.next_innings)
			_reset_innings()
		else:
			match_over = true
			ev.match_over = true
			_finish_match()
	return ev

func _finish_match() -> void:
	var p_score := 0
	var a_score := 0
	for s in innings_scores:
		if s.team == player_team.team_name:
			p_score = int(s.score)
		else:
			a_score = int(s.score)
	player_won = p_score > a_score
	if p_score == a_score:
		result_text = "Match tied! Super Over decides pride."
		player_won = rng.randf() < 0.5
	elif player_won:
		result_text = "%s win by %d runs!" % [player_team.team_name, p_score - a_score] \
			if player_bats_first else "%s chase it down!" % player_team.team_name
	else:
		result_text = "%s win. %s fall short." % [ai_team.team_name, player_team.team_name]

func rewards() -> Dictionary:
	var mult := 2 if mode == "daily" else 1
	var coins: int = (120 if player_won else 45) * mult + tally.sixes * 10 + tally.wickets * 15
	var xp: int = (90 if player_won else 35) * mult + tally.runs / 2
	return {"coins": coins, "xp": xp}

## World Cup progression: 3 group games (need 2 wins) -> semi -> final.
static func next_stage(t: Dictionary, won: bool) -> Dictionary:
	var out := t.duplicate(true)
	match str(out.stage):
		"group":
			out.group_played = int(out.group_played) + 1
			out.group_wins = int(out.group_wins) + (1 if won else 0)
			if not won:
				out.unbeaten = false
			if int(out.group_played) >= 3:
				if int(out.group_wins) >= 2:
					out.stage = "semi"
				else:
					out.stage = "eliminated"
		"semi":
			out.stage = "final" if won else "eliminated"
			if not won: out.unbeaten = false
		"final":
			out.stage = "champion" if won else "eliminated"
			out.champion = won
			if not won: out.unbeaten = false
	return out

func daily_challenge_target() -> int:
	var d := Time.get_date_dict_from_system()
	var seed_v := int(d.year) * 372 + int(d.month) * 31 + int(d.day)
	return 38 + (seed_v % 28)  # 38..65 in 3 overs, rotates daily
