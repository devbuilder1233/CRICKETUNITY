extends Node
## SaveManager autoload: user://save_data.json persistence, Base64 export/import,
## career stats, coins, XP, upgrades, locker unlocks, trophies, 7-day login streak.

const SAVE_PATH := "user://save_data.json"
const TROPHIES := ["Hat-Trick Hero", "Century Maker", "Unbeaten Champion",
	"Six Machine", "Yorker King", "Direct-Hit Sniper"]
const BATS := {
	"Starter Bat": {"cost": 0, "perk": "Balanced timing", "timing": 0, "power": 0},
	"Power Willow": {"cost": 400, "perk": "+Power on lofted shots", "timing": 0, "power": 6},
	"Timing Pro": {"cost": 600, "perk": "Wider sweet spot", "timing": 7, "power": 0},
	"Golden Blade": {"cost": 1500, "perk": "+Timing and +Power", "timing": 5, "power": 5},
}
const BALLS := {
	"White Ball": {"cost": 0, "perk": "Day/night standard"},
	"Red Ball": {"cost": 300, "perk": "Extra seam movement"},
	"Pink Ball": {"cost": 500, "perk": "Extra swing under lights"},
}

var data: Dictionary = {}

func _ready() -> void:
	load_data()

func default_data() -> Dictionary:
	return {
		"version": 1, "coins": 250, "xp": 0, "level": 1,
		"upgrades": {"timing": 0, "power": 0, "pace_spin": 0, "control": 0},
		"unlocked_bats": ["Starter Bat"], "equipped_bat": "Starter Bat",
		"unlocked_balls": ["White Ball"], "equipped_ball": "White Ball",
		"trophies": [],
		"career": {"matches": 0, "wins": 0, "runs": 0, "wickets": 0, "sixes": 0,
			"fours": 0, "centuries": 0, "hat_tricks": 0, "yorker_wickets": 0,
			"direct_hits": 0, "world_cups": 0, "best_score": 0},
		"tournament": {"stage": "group", "group_wins": 0, "group_played": 0,
			"team": "", "champion": false, "unbeaten": true},
		"settings": {"audio": true, "haptics": true, "graphics": "Medium", "fps": 60},
		"streak": {"count": 0, "last_date": ""},
		"tutorial_done": false, "daily_done_date": "",
	}

func load_data() -> void:
	data = default_data()
	if FileAccess.file_exists(SAVE_PATH):
		var f := FileAccess.open(SAVE_PATH, FileAccess.READ)
		if f:
			var parsed: Variant = JSON.parse_string(f.get_as_text())
			if parsed is Dictionary:
				_merge(data, parsed)
	apply_settings()

func _merge(base: Dictionary, over: Dictionary) -> void:
	for k in over.keys():
		if base.get(k) is Dictionary and over[k] is Dictionary:
			_merge(base[k], over[k])
		else:
			base[k] = over[k]

func save_data() -> void:
	var f := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify(data))

func apply_settings() -> void:
	Engine.max_fps = int(data.settings.get("fps", 60))

# --- Base64 export / import -------------------------------------------------
func export_base64() -> String:
	return Marshalls.raw_to_base64(JSON.stringify(data).to_utf8_buffer())

func import_base64(code: String) -> bool:
	var cleaned := code.strip_edges()
	var re := RegEx.new()
	re.compile("^[A-Za-z0-9+/=\\s]+$")
	if cleaned == "" or re.search(cleaned) == null:
		return false
	var raw := Marshalls.base64_to_raw(cleaned)
	if raw.is_empty():
		return false
	var parsed: Variant = JSON.parse_string(raw.get_string_from_utf8())
	if not (parsed is Dictionary) or not parsed.has("coins"):
		return false
	data = default_data()
	_merge(data, parsed)
	save_data()
	apply_settings()
	return true

# --- Daily streak ------------------------------------------------------------
static func date_key(d: Dictionary) -> String:
	return "%04d-%02d-%02d" % [int(d.year), int(d.month), int(d.day)]

static func days_between(a: String, b: String) -> int:
	# Whole days from a to b for YYYY-MM-DD keys (civil date algorithm).
	return _civil(b) - _civil(a)

static func _civil(key: String) -> int:
	var p := key.split("-")
	if p.size() != 3:
		return 0
	var y := int(p[0]); var m := int(p[1]); var d := int(p[2])
	y -= 1 if m <= 2 else 0
	var era := int(floor(float(y) / 400.0))
	var yoe := y - era * 400
	var mp := (m + 9) % 12
	var doy := int((153 * mp + 2) / 5) + d - 1
	var doe := yoe * 365 + int(yoe / 4) - int(yoe / 100) + doy
	return era * 146097 + doe

## Returns reward coins if this is a new day (0 if already claimed today).
## `today` is injectable for headless tests.
func claim_daily_login(today: Dictionary = {}) -> int:
	var d := today if not today.is_empty() else Time.get_date_dict_from_system()
	var key := date_key(d)
	var last: String = data.streak.last_date
	if last == key:
		return 0
	if last != "" and days_between(last, key) == 1:
		data.streak.count = int(data.streak.count) + 1
	else:
		data.streak.count = 1
	if int(data.streak.count) > 7:
		data.streak.count = 1  # 7-day cycle restarts
	data.streak.last_date = key
	var reward: int = 50 * int(data.streak.count)
	data.coins = int(data.coins) + reward
	save_data()
	return reward

# --- Economy / progression ---------------------------------------------------
func add_coins(n: int) -> void:
	data.coins = maxi(0, int(data.coins) + n)
	save_data()

func add_xp(n: int) -> void:
	data.xp = int(data.xp) + n
	while int(data.xp) >= int(data.level) * 200:
		data.xp = int(data.xp) - int(data.level) * 200
		data.level = int(data.level) + 1
		data.coins = int(data.coins) + 100
	save_data()

func upgrade_cost(stat: String) -> int:
	return 100 + int(data.upgrades.get(stat, 0)) * 60

## +1 to a career stat, capped so base(<=98)+upgrades never exceeds 99 effective.
func buy_upgrade(stat: String) -> bool:
	if int(data.upgrades.get(stat, 0)) >= 20:
		return false
	var cost := upgrade_cost(stat)
	if int(data.coins) < cost:
		return false
	data.coins = int(data.coins) - cost
	data.upgrades[stat] = int(data.upgrades[stat]) + 1
	save_data()
	return true

func buy_item(kind: String, item: String) -> bool:
	var catalog: Dictionary = BATS if kind == "bat" else BALLS
	var owned_key := "unlocked_bats" if kind == "bat" else "unlocked_balls"
	if not catalog.has(item) or item in data[owned_key]:
		return false
	var cost := int(catalog[item].cost)
	if int(data.coins) < cost:
		return false
	data.coins = int(data.coins) - cost
	data[owned_key].append(item)
	save_data()
	return true

func equip_item(kind: String, item: String) -> bool:
	var owned_key := "unlocked_bats" if kind == "bat" else "unlocked_balls"
	if not (item in data[owned_key]):
		return false
	data["equipped_bat" if kind == "bat" else "equipped_ball"] = item
	save_data()
	return true

func bat_bonus() -> Dictionary:
	var b: Dictionary = BATS.get(data.equipped_bat, {})
	return {"timing": int(b.get("timing", 0)), "power": int(b.get("power", 0))}

func award_trophy(name: String) -> bool:
	if name in TROPHIES and not (name in data.trophies):
		data.trophies.append(name)
		data.coins = int(data.coins) + 200
		save_data()
		return true
	return false

func record_match(won: bool, runs: int, wickets: int, sixes: int, fours: int,
		hat_trick: bool, yorker_wkts: int, direct_hits: int) -> Array:
	var c: Dictionary = data.career
	c.matches = int(c.matches) + 1
	c.wins = int(c.wins) + (1 if won else 0)
	c.runs = int(c.runs) + runs
	c.wickets = int(c.wickets) + wickets
	c.sixes = int(c.sixes) + sixes
	c.fours = int(c.fours) + fours
	c.best_score = maxi(int(c.best_score), runs)
	if runs >= 100:
		c.centuries = int(c.centuries) + 1
	if hat_trick:
		c.hat_tricks = int(c.hat_tricks) + 1
	c.yorker_wickets = int(c.yorker_wickets) + yorker_wkts
	c.direct_hits = int(c.direct_hits) + direct_hits
	var earned: Array = []
	if hat_trick and award_trophy("Hat-Trick Hero"): earned.append("Hat-Trick Hero")
	if runs >= 100 and award_trophy("Century Maker"): earned.append("Century Maker")
	if int(c.sixes) >= 25 and award_trophy("Six Machine"): earned.append("Six Machine")
	if int(c.yorker_wickets) >= 5 and award_trophy("Yorker King"): earned.append("Yorker King")
	if int(c.direct_hits) >= 3 and award_trophy("Direct-Hit Sniper"): earned.append("Direct-Hit Sniper")
	save_data()
	return earned
