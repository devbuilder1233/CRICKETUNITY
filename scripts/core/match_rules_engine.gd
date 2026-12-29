class_name MatchRulesEngine
extends RefCounted
## Match rules: overs, wickets, extras, innings swap and target chase.
## Pure/static decision functions; GameManager.apply_ball owns the state
## and asks this engine what the state means, so the rules are testable
## without a scene.

## Is this delivery a legal ball counting towards the over?
static func is_legal(extra: String) -> bool:
	return extra == ""

static func is_over_complete(legal_balls: int) -> bool:
	return legal_balls > 0 and legal_balls % 6 == 0

static func overs_text(legal_balls: int) -> String:
	return "%d.%d" % [legal_balls / 6, legal_balls % 6]

static func balls_left(overs_total: int, legal_balls: int) -> int:
	return maxi(0, overs_total * 6 - legal_balls)

## Innings ends on wickets, overs exhausted, or target reached (chase).
static func innings_over(wickets: int, wickets_total: int, legal_balls: int,
		overs_total: int, score: int, target: int) -> bool:
	if wickets >= wickets_total:
		return true
	if legal_balls >= overs_total * 6:
		return true
	return target > 0 and score >= target

## After innings 1 the target is score+1 and sides swap; after innings 2
## the match is over. Returns the transition for GameManager to apply.
static func innings_transition(innings: int, score: int) -> Dictionary:
	if innings == 1:
		return {"swap": true, "match_over": false, "target": score + 1,
			"next_innings": 2}
	return {"swap": false, "match_over": true, "target": 0, "next_innings": 2}

## Chase result from the two innings totals.
## Returns "win" / "loss" / "tie" from the chasing side's perspective
## plus the margin in runs (defending win) or wickets (chase win).
static func chase_result(first_score: int, second_score: int,
		second_wickets: int, wickets_total: int) -> Dictionary:
	var target := first_score + 1
	if second_score >= target:
		return {"result": "win", "margin_wickets": wickets_total - second_wickets,
			"margin_runs": 0, "target": target}
	if second_score == first_score:
		return {"result": "tie", "margin_wickets": 0, "margin_runs": 0,
			"target": target}
	return {"result": "loss", "margin_wickets": 0,
		"margin_runs": first_score - second_score, "target": target}

## Free hit follows a no-ball and lasts for the next legal delivery;
## a wide on a free hit keeps it alive.
static func next_free_hit(was_free_hit: bool, extra: String, legal: bool) -> bool:
	if extra == "NoBall":
		return true
	if legal:
		return false
	return was_free_hit
