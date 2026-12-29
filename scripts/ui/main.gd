extends Node3D
## Cricket Unity Godot v1.1 - portrait World Cup cricket.
## Menu -> mode -> team -> toss -> bat/bowl innings -> result -> rewards.
## Match HUD keeps the top 65% clear; all controls live in the bottom 35%.

var stadium: Stadium
var audio: AudioManager
var ui: CanvasLayer
var root: Control
var screen_box: VBoxContainer
var hud: Control
var score_label: Label
var sub_label: Label
var banner: Label
var commentary_label: Label
var controls_box: VBoxContainer
var reticle: Label
var ring_bar: TextureProgressBar
var focus_bar: ProgressBar
var pause_overlay: Control

var screen := "menu"
var pending_mode := "quick5"
var selected_team: SquadData
var footwork := "FRONT"
var shot_mode := "GROUND"
var surge_armed := false
var match_state := "idle"  # bat_incoming, bat_flight, bowl_aim, bowl_ring, bowl_swipe, qte, run_chance, busy
var ball_t := 0.0
var ball_dur := 0.95
var ball_from := Vector3.ZERO
var ball_to := Vector3.ZERO
var ball_swing := 0.0
var drag_start := Vector2.ZERO
var drag_vec := Vector2.ZERO
var dragging := false
var aim_length := "good"
var aim_pos := Vector2(0.5, 0.42)  # fraction of viewport
var ring_value := 100.0
var ring_dur := 1.4
var bowl_accuracy := 0.0
var bowl_swing := 0.0
var signature_choice := ""
var tactics := "Balanced"
var pending_outcome: Dictionary = {}
var qte_kind := ""
var qte_meter: ProgressBar
var ball_contact := false  # guard stopped the ball at bat/stumps this delivery
var qte_timer := 0.0
var run_stage := 0
var run_timer := 0.0
var toss_choice := ""
var daily_reward := 0

const NAVY := Color(0.02, 0.08, 0.22, 0.92)
const GOLD := Color(1, 0.82, 0.2)
const GREEN := Color(0.1, 0.65, 0.3)

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	audio = AudioManager.new()
	add_child(audio)
	audio.enabled = bool(SaveManager.data.settings.audio)
	_build_stadium()
	_build_ui()
	daily_reward = SaveManager.claim_daily_login()
	show_menu()
	if not bool(SaveManager.data.tutorial_done):
		show_tutorial(0)
	elif daily_reward > 0:
		show_daily_popup()
	_handle_shot_args()

func _build_stadium() -> void:
	if stadium:
		stadium.queue_free()
	stadium = Stadium.new()
	stadium.process_mode = Node.PROCESS_MODE_PAUSABLE
	add_child(stadium)
	stadium.build(str(SaveManager.data.settings.graphics))
	var ball_col: Color = {"White Ball": Color.WHITE, "Red Ball": Color(0.75, 0.08, 0.1),
		"Pink Ball": Color(0.98, 0.45, 0.65)}.get(str(SaveManager.data.equipped_ball), Color.WHITE)
	stadium.set_ball_color(ball_col)
	match str(SaveManager.data.settings.graphics):
		"Low": get_viewport().scaling_3d_scale = 0.62
		"High": get_viewport().scaling_3d_scale = 1.0
		_: get_viewport().scaling_3d_scale = 0.85

func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_PAUSED and screen == "match" and not GameManager.match_over:
		pause_game(true)

func pause_game(on: bool) -> void:
	get_tree().paused = on
	if pause_overlay:
		pause_overlay.visible = on

func vibrate(ms: int = 40) -> void:
	if bool(SaveManager.data.settings.haptics):
		Input.vibrate_handheld(ms)

# --- UI helpers ---------------------------------------------------------------
func _build_ui() -> void:
	ui = CanvasLayer.new()
	add_child(ui)
	root = Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui.add_child(root)
	# Safe-area insets (notch / gesture bar).
	var safe := DisplayServer.get_display_safe_area()
	var win := DisplayServer.window_get_size()
	if win.x > 0 and safe.size.x > 0 and safe.size.x <= win.x and safe.size.y <= win.y:
		root.offset_left = clampf(safe.position.x * 720.0 / float(win.x), 0.0, 80.0)
		root.offset_top = clampf(safe.position.y * 1280.0 / float(win.y), 0.0, 120.0)
		root.offset_right = clampf(-float(win.x - safe.end.x) * 720.0 / float(win.x), -80.0, 0.0)
		root.offset_bottom = clampf(-float(win.y - safe.end.y) * 1280.0 / float(win.y), -120.0, 0.0)
	screen_box = VBoxContainer.new()
	screen_box.set_anchors_preset(Control.PRESET_FULL_RECT)
	screen_box.offset_left = 36
	screen_box.offset_right = -36
	screen_box.offset_top = 30
	screen_box.offset_bottom = -30
	screen_box.add_theme_constant_override("separation", 14)
	root.add_child(screen_box)
	_build_hud()
	_build_pause()

func clear_screen() -> void:
	for c in screen_box.get_children():
		c.queue_free()
	screen_box.visible = true
	hud.visible = false

func lbl(text: String, size: int = 30, color: Color = Color.WHITE,
		align: HorizontalAlignment = HORIZONTAL_ALIGNMENT_CENTER) -> Label:
	var l := Label.new()
	l.text = text
	l.horizontal_alignment = align
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.8))
	l.add_theme_constant_override("shadow_offset_x", 2)
	l.add_theme_constant_override("shadow_offset_y", 2)
	return l

func btn(text: String, cb: Callable, color: Color = Color(0.08, 0.35, 0.75),
		height: int = 76, font: int = 30) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(0, height)
	b.clip_text = true
	b.add_theme_font_size_override("font_size", font)
	var sb := StyleBoxFlat.new()
	sb.bg_color = color
	sb.corner_radius_top_left = 18; sb.corner_radius_top_right = 18
	sb.corner_radius_bottom_left = 18; sb.corner_radius_bottom_right = 18
	sb.border_color = Color(1, 1, 1, 0.35)
	sb.set_border_width_all(2)
	b.add_theme_stylebox_override("normal", sb)
	var sb2 := sb.duplicate() as StyleBoxFlat
	sb2.bg_color = color.lightened(0.25)
	b.add_theme_stylebox_override("pressed", sb2)
	b.add_theme_stylebox_override("hover", sb2)
	b.pressed.connect(func() -> void:
		audio.play("click")
		cb.call())
	return b

func spacer(h: int) -> Control:
	var c := Control.new()
	c.custom_minimum_size = Vector2(0, h)
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return c

func panel_box() -> VBoxContainer:
	var p := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = NAVY
	sb.set_corner_radius_all(22)
	sb.set_content_margin_all(22)
	p.add_theme_stylebox_override("panel", sb)
	screen_box.add_child(p)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 12)
	p.add_child(v)
	return v

func back_button() -> void:
	screen_box.add_child(btn("‹  BACK", show_menu, Color(0.25, 0.28, 0.38), 64, 26))

# --- Menu / mode / team ---------------------------------------------------------
func show_menu() -> void:
	screen = "menu"
	pause_game(false)
	clear_screen()
	stadium.set_day_night(false)
	stadium.coin.visible = false
	var d := SaveManager.data
	screen_box.add_child(spacer(70))
	screen_box.add_child(lbl("CRICKET UNITY", 64, GOLD))
	screen_box.add_child(lbl("WORLD CUP  •  v1.1", 34))
	screen_box.add_child(lbl("Coins %d    Level %d    Streak %d day(s)" %
		[int(d.coins), int(d.level), int(d.streak.count)], 26, Color(0.85, 0.92, 1)))
	screen_box.add_child(spacer(16))
	var t: Dictionary = d.tournament
	var wc_label := "🏆  WORLD CUP"
	if str(t.stage) not in ["group", "eliminated", "champion"] or int(t.group_played) > 0:
		wc_label = "🏆  WORLD CUP - %s" % str(t.stage).to_upper()
	screen_box.add_child(btn(wc_label, func() -> void: choose_mode("world_cup"), GREEN, 92, 36))
	screen_box.add_child(btn("QUICK MATCH", func() -> void: show_quick(), Color(0.08, 0.35, 0.75), 84, 34))
	screen_box.add_child(btn("SUPER OVER BLITZ", func() -> void: choose_mode("super_over"), Color(0.75, 0.3, 0.08), 84, 34))
	screen_box.add_child(btn("DAILY CHALLENGE  (2x rewards)", func() -> void: choose_mode("daily"), Color(0.45, 0.2, 0.7), 84, 32))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	screen_box.add_child(row)
	for item in [["CAREER", show_career], ["LOCKER SHOP", show_shop]]:
		var b := btn(item[0], item[1], Color(0.12, 0.2, 0.4), 76, 28)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(b)
	var row2 := HBoxContainer.new()
	row2.add_theme_constant_override("separation", 12)
	screen_box.add_child(row2)
	for item in [["TROPHIES", show_trophies], ["SETTINGS", show_settings], ["HOW TO PLAY", func() -> void: show_tutorial(0)]]:
		var b := btn(item[0], item[1], Color(0.12, 0.2, 0.4), 76, 25)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row2.add_child(b)
	screen_box.add_child(lbl("Portrait 3D cricket - bat, bowl, field, lift the cup.", 24, Color(0.8, 0.88, 1)))

func show_quick() -> void:
	screen = "quick"
	clear_screen()
	screen_box.add_child(spacer(120))
	screen_box.add_child(lbl("QUICK MATCH", 48, GOLD))
	for m in ["quick2", "quick5", "quick10"]:
		var mode_name: String = m
		screen_box.add_child(btn(str(GameManager.MODES[m].label).to_upper(),
			func() -> void: choose_mode(mode_name), Color(0.08, 0.35, 0.75), 88, 34))
	back_button()

func choose_mode(m: String) -> void:
	pending_mode = m
	show_team_select()

func show_team_select() -> void:
	screen = "team"
	clear_screen()
	screen_box.add_child(lbl("CHOOSE YOUR TEAM", 44, GOLD))
	screen_box.add_child(lbl(str(GameManager.MODES[pending_mode].label), 28))
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 14)
	grid.add_theme_constant_override("v_separation", 14)
	screen_box.add_child(grid)
	for s in GameManager.squads:
		var squad: SquadData = s
		var b := btn("%s\nOVR %d" % [squad.team_name.to_upper(), squad.ovr],
			func() -> void: pick_team(squad), squad.primary.darkened(0.15), 118, 30)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		grid.add_child(b)
	back_button()

func pick_team(squad: SquadData) -> void:
	selected_team = squad
	if pending_mode == "world_cup":
		var t: Dictionary = SaveManager.data.tournament
		if str(t.stage) in ["eliminated", "champion"] or str(t.team) != squad.team_name:
			SaveManager.data.tournament = {"stage": "group", "group_wins": 0,
				"group_played": 0, "team": squad.team_name, "champion": false, "unbeaten": true}
			SaveManager.save_data()
	show_toss()

func pick_opponent() -> SquadData:
	var stage := "group"
	if pending_mode == "world_cup":
		stage = str(SaveManager.data.tournament.stage)
	var pool: Array = []
	for s in GameManager.squads:
		if s != selected_team:
			if stage in ["semi", "final"] and s.ovr < 90:
				continue
			pool.append(s)
	if pool.is_empty():
		pool = GameManager.squads.filter(func(s: Variant) -> bool: return s != selected_team)
	return pool[randi() % pool.size()]

# --- Toss -----------------------------------------------------------------------
func show_toss() -> void:
	screen = "toss"
	clear_screen()
	var opp := pick_opponent()
	GameManager.ai_team = opp
	stadium.set_kits(selected_team.primary, selected_team.secondary, opp.primary, opp.secondary)
	stadium.coin.visible = true
	stadium.coin.position = Vector3(0, 3.4, -3)
	stadium.main_cam.current = true
	screen_box.add_child(spacer(40))
	screen_box.add_child(lbl("COIN TOSS", 52, GOLD))
	screen_box.add_child(lbl("%s  vs  %s" % [selected_team.team_name, opp.team_name], 34))
	if pending_mode == "world_cup":
		screen_box.add_child(lbl("World Cup - %s" % str(SaveManager.data.tournament.stage).to_upper(), 28, GOLD))
	screen_box.add_child(spacer(330))
	screen_box.add_child(lbl("Call it:", 30))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 14)
	screen_box.add_child(row)
	for call_name in ["HEADS", "TAILS"]:
		var c: String = call_name
		var b := btn(c, func() -> void: flip_coin(c), GOLD.darkened(0.25), 92, 36)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(b)

func flip_coin(call_name: String) -> void:
	toss_choice = call_name
	audio.play("coin")
	var result := "HEADS" if randf() < 0.5 else "TAILS"
	var won := result == call_name
	var tw := create_tween()
	stadium.coin.rotation = Vector3.ZERO
	tw.tween_property(stadium.coin, "position:y", 7.5, 0.55).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.parallel().tween_property(stadium.coin, "rotation:x", TAU * 5.0 + (0.0 if result == "HEADS" else PI), 1.1)
	tw.tween_property(stadium.coin, "position:y", 3.2, 0.55).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tw.tween_callback(func() -> void: toss_result(result, won))

func toss_result(result: String, won: bool) -> void:
	clear_screen()
	screen_box.add_child(spacer(60))
	screen_box.add_child(lbl("It's %s!" % result, 52, GOLD))
	if pending_mode == "daily":
		screen_box.add_child(lbl("Daily Challenge: chase %d in 3 overs. 2x rewards!" %
			GameManager.daily_challenge_target(), 32))
		screen_box.add_child(spacer(300))
		screen_box.add_child(btn("START CHASE", func() -> void: begin_match(false), GREEN, 92, 36))
	elif won:
		screen_box.add_child(lbl("You won the toss. Choose:", 34))
		screen_box.add_child(spacer(300))
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 14)
		screen_box.add_child(row)
		for choice in [["BAT FIRST", true], ["BOWL FIRST", false]]:
			var bf: bool = choice[1]
			var b := btn(choice[0], func() -> void: begin_match(bf), GREEN, 92, 34)
			b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			row.add_child(b)
	else:
		var ai_bats := randf() < 0.6
		screen_box.add_child(lbl("%s won the toss and chose to %s." %
			[GameManager.ai_team.team_name, "bat" if ai_bats else "bowl"], 32))
		screen_box.add_child(spacer(300))
		screen_box.add_child(btn("START MATCH", func() -> void: begin_match(not ai_bats), GREEN, 92, 36))

func begin_match(bat_first: bool) -> void:
	stadium.coin.visible = false
	var stage := "group"
	if pending_mode == "world_cup":
		stage = str(SaveManager.data.tournament.stage)
	var night := pending_mode in ["world_cup", "super_over"] and randf() < 0.5
	GameManager.start_match(pending_mode, selected_team, GameManager.ai_team,
		bat_first, stage, "", night, GameManager.daily_challenge_target())
	stadium.set_day_night(GameManager.night)
	# Kits: batting team vs fielding team colours.
	var bat_team := selected_team if GameManager.player_batting() else GameManager.ai_team
	var field_team := GameManager.ai_team if GameManager.player_batting() else selected_team
	stadium.set_kits(bat_team.primary, bat_team.secondary, field_team.primary, field_team.secondary)
	screen = "match"
	screen_box.visible = false
	hud.visible = true
	show_banner("PITCH: %s%s" % [GameManager.pitch.to_upper(), " - NIGHT" if GameManager.night else ""])
	update_hud()
	next_ball()

# --- Match HUD (top 65% clear, controls bottom 35%) ------------------------------
func _build_hud() -> void:
	hud = Control.new()
	hud.set_anchors_preset(Control.PRESET_FULL_RECT)
	hud.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud.visible = false
	root.add_child(hud)
	var top := PanelContainer.new()
	top.set_anchors_preset(Control.PRESET_TOP_WIDE)
	top.offset_left = 16; top.offset_right = -16; top.offset_top = 14
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.01, 0.05, 0.14, 0.82)
	sb.set_corner_radius_all(18)
	sb.set_content_margin_all(16)
	top.add_theme_stylebox_override("panel", sb)
	hud.add_child(top)
	var tv := VBoxContainer.new()
	top.add_child(tv)
	score_label = lbl("", 40, Color.WHITE)
	tv.add_child(score_label)
	sub_label = lbl("", 25, Color(0.85, 0.92, 1))
	tv.add_child(sub_label)
	var pause_b := btn("II", func() -> void: pause_game(true), Color(0.2, 0.25, 0.4, 0.9), 56, 24)
	pause_b.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	pause_b.offset_left = -84; pause_b.offset_right = -16; pause_b.offset_top = 118
	hud.add_child(pause_b)
	banner = lbl("", 62, GOLD)
	banner.set_anchors_preset(Control.PRESET_CENTER)
	banner.offset_left = -340; banner.offset_right = 340
	banner.offset_top = -260; banner.offset_bottom = -170
	banner.modulate.a = 0.0
	hud.add_child(banner)
	commentary_label = lbl("", 28)
	commentary_label.set_anchors_preset(Control.PRESET_CENTER)
	commentary_label.offset_left = -330; commentary_label.offset_right = 330
	commentary_label.offset_top = -165; commentary_label.offset_bottom = -95
	hud.add_child(commentary_label)
	reticle = lbl("◎", 84, Color(0.3, 1, 0.4))
	reticle.visible = false
	hud.add_child(reticle)
	ring_bar = TextureProgressBar.new()
	ring_bar.texture_under = _ring_texture(Color(1, 1, 1, 0.25))
	ring_bar.texture_progress = _ring_texture(Color(0.3, 1, 0.4))
	ring_bar.fill_mode = TextureProgressBar.FILL_CLOCKWISE
	ring_bar.min_value = 0; ring_bar.max_value = 100; ring_bar.value = 100
	ring_bar.custom_minimum_size = Vector2(190, 190)
	ring_bar.set_anchors_preset(Control.PRESET_CENTER)
	ring_bar.offset_left = -95; ring_bar.offset_right = 95
	ring_bar.offset_top = -330; ring_bar.offset_bottom = -140
	ring_bar.visible = false
	hud.add_child(ring_bar)
	# Bottom 35% control deck.
	var deck := PanelContainer.new()
	deck.anchor_left = 0; deck.anchor_right = 1
	deck.anchor_top = 0.65; deck.anchor_bottom = 1
	var dsb := StyleBoxFlat.new()
	dsb.bg_color = Color(0.01, 0.05, 0.14, 0.78)
	dsb.corner_radius_top_left = 26; dsb.corner_radius_top_right = 26
	dsb.set_content_margin_all(20)
	deck.add_theme_stylebox_override("panel", dsb)
	hud.add_child(deck)
	controls_box = VBoxContainer.new()
	controls_box.add_theme_constant_override("separation", 12)
	deck.add_child(controls_box)

func _ring_texture(c: Color) -> ImageTexture:
	var img := Image.create(190, 190, false, Image.FORMAT_RGBA8)
	for y in 190:
		for x in 190:
			var d := Vector2(x - 95, y - 95).length()
			if d > 72.0 and d < 90.0:
				img.set_pixel(x, y, c)
	return ImageTexture.create_from_image(img)

func _build_pause() -> void:
	pause_overlay = PanelContainer.new()
	pause_overlay.set_anchors_preset(Control.PRESET_CENTER)
	pause_overlay.offset_left = -260; pause_overlay.offset_right = 260
	pause_overlay.offset_top = -280; pause_overlay.offset_bottom = 280
	var sb := StyleBoxFlat.new()
	sb.bg_color = NAVY
	sb.set_corner_radius_all(24)
	sb.set_content_margin_all(26)
	pause_overlay.add_theme_stylebox_override("panel", sb)
	pause_overlay.visible = false
	pause_overlay.process_mode = Node.PROCESS_MODE_ALWAYS
	root.add_child(pause_overlay)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 14)
	pause_overlay.add_child(v)
	v.add_child(lbl("PAUSED", 44, GOLD))
	v.add_child(btn("RESUME", func() -> void: pause_game(false), GREEN, 80, 32))
	v.add_child(btn("SCORECARD", func() -> void:
		pause_game(false)
		show_scorecard(true), Color(0.08, 0.35, 0.75), 80, 30))
	v.add_child(btn("QUIT TO MENU", func() -> void:
		pause_game(false)
		Engine.time_scale = 1.0
		show_menu(), Color(0.6, 0.2, 0.15), 80, 30))

func update_hud() -> void:
	var gm := GameManager
	var batting := gm.player_team if gm.player_batting() else gm.ai_team
	var you := "YOU" if gm.player_batting() else "CPU"
	score_label.text = "%s %d/%d  (%s ov)  %s" % [batting.short_name, gm.score,
		gm.wickets, gm.overs_text(), you]
	var bits: Array[String] = []
	if gm.target > 0:
		bits.append("Target %d - need %d off %d" % [gm.target, maxi(0, gm.target - gm.score), gm.balls_left()])
	else:
		bits.append("Innings %d - %s" % [gm.innings, gm.pitch])
	if gm.free_hit:
		bits.append("FREE HIT")
	bits.append("This over: %s" % (" ".join(gm.this_over) if not gm.this_over.is_empty() else "-"))
	sub_label.text = "  •  ".join(bits)
	commentary_label.text = str(gm.commentary[0]) if not gm.commentary.is_empty() else ""

func show_banner(text: String) -> void:
	banner.text = text
	banner.add_theme_font_size_override("font_size", 62 if text.length() <= 13 else 44)
	banner.modulate.a = 1.0
	banner.scale = Vector2(0.7, 0.7)
	banner.pivot_offset = banner.size * 0.5
	var tw := create_tween()
	tw.tween_property(banner, "scale", Vector2.ONE, 0.22).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_interval(1.15)
	tw.tween_property(banner, "modulate:a", 0.0, 0.4)

func clear_controls() -> void:
	for c in controls_box.get_children():
		c.queue_free()
	reticle.visible = false
	ring_bar.visible = false

func next_ball() -> void:
	if GameManager.match_over:
		show_result()
		return
	update_hud()
	stadium.main_cam.current = true
	Engine.time_scale = 1.0
	stadium.trail.emitting = false
	stadium.trail.clear()
	ball_contact = false
	stadium.ball.position = Vector3(0.4, 1.4, -9.4)
	stadium.bowler.position = Vector3(0.5, 0, -13.5)
	var plan_zone := ""
	if GameManager.player_batting():
		var plan := AdaptiveAI.bowling_plan(GameManager.last12_shot_angles, GameManager.stage)
		if bool(plan.adapt):
			plan_zone = str(plan.fielder_zone)
	stadium.set_field(tactics if not GameManager.player_batting() else "Balanced", plan_zone)
	if GameManager.player_batting():
		setup_batting()
	else:
		setup_bowling()

# --- Batting ----------------------------------------------------------------------
func setup_batting() -> void:
	clear_controls()
	match_state = "bat_ready"
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	controls_box.add_child(row)
	for item in [["FRONT", footwork == "FRONT"], ["BACK", footwork == "BACK"],
			["GROUND", shot_mode == "GROUND"], ["LOFT", shot_mode == "LOFT"]]:
		var name_: String = item[0]
		var b := btn(name_, func() -> void:
			if name_ in ["FRONT", "BACK"]: footwork = name_
			else: shot_mode = name_
			setup_batting(),
			GREEN if bool(item[1]) else Color(0.15, 0.22, 0.4), 72, 26)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(b)
	focus_bar = ProgressBar.new()
	focus_bar.min_value = 0; focus_bar.max_value = 100
	focus_bar.value = GameManager.focus
	focus_bar.custom_minimum_size = Vector2(0, 34)
	focus_bar.show_percentage = false
	controls_box.add_child(focus_bar)
	controls_box.add_child(lbl("Focus %d%% - swipe 360° to hit when the ball arrives!" %
		int(GameManager.focus), 25, GOLD if GameManager.focus >= 100.0 else Color.WHITE))
	var row2 := HBoxContainer.new()
	row2.add_theme_constant_override("separation", 12)
	controls_box.add_child(row2)
	var defend := btn("DEFEND", func() -> void: play_shot(0.0, true), Color(0.3, 0.32, 0.4), 80, 28)
	defend.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row2.add_child(defend)
	if GameManager.focus >= 100.0:
		var surge := btn("⚡ POWER SURGE" if not surge_armed else "⚡ SURGE ARMED!",
			func() -> void:
				surge_armed = not surge_armed
				setup_batting(), Color(0.85, 0.45, 0.05), 80, 28)
		surge.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row2.add_child(surge)
	# Bowler runs in, then ball is live.
	match_state = "bat_runup"
	var tw := create_tween()
	tw.tween_property(stadium.bowler, "position:z", -10.2, 0.75)
	tw.tween_callback(start_delivery)

func start_delivery() -> void:
	var gm := GameManager
	var pace_stat := gm.ai_team.stat(gm.ai_team.pace_spin, gm.bowler_idx)
	ball_dur = clampf(1.18 - float(pace_stat - 60) * 0.007, 0.82, 1.18)
	var plan := AdaptiveAI.bowling_plan(gm.last12_shot_angles, gm.stage)
	ball_swing = randf_range(-0.85, 0.85) * float(BallPhysics.pitch_modifiers(gm.pitch).swing)
	ball_from = Vector3(0.4, 2.0, -9.7)
	ball_to = Vector3(clampf(float(plan.line) + ball_swing * 0.35, -0.8, 0.8), 0.75, 9.1)
	ball_t = 0.0
	ball_contact = false
	stadium.trail.clear()
	stadium.trail.emitting = true  # delivery phase: trail on
	match_state = "bat_incoming"
	audio.play("whoosh")

func play_shot(angle_deg: float, defend: bool = false) -> void:
	if match_state != "bat_incoming":
		return
	match_state = "busy"
	var ideal := ball_dur * 0.94
	var error := absf(ball_t - ideal)
	var shot := "Defend" if defend else shot_name(angle_deg)
	var lofted := shot_mode == "LOFT" and not defend
	var surge := surge_armed and GameManager.focus >= 100.0
	if surge:
		GameManager.focus = 0.0
		surge_armed = false
	var out := GameManager.resolve_batting(shot, angle_deg, error, footwork, lofted, surge)
	out["lofted"] = lofted
	animate_bat_swing(angle_deg)
	audio.play("bat")
	vibrate(30 if int(out.runs) >= 4 else 15)
	finish_ball(out)

func shot_name(angle_deg: float) -> String:
	return str(BattingController.shot_for_angle(angle_deg, footwork).shot)

func animate_bat_swing(angle_deg: float) -> void:
	var pivot := stadium.bat_pivot
	if not pivot:
		return
	var tw := create_tween()
	tw.tween_property(pivot, "rotation:z", -1.9, 0.12)
	tw.tween_property(pivot, "rotation:z", 0.4, 0.35)
	tw.tween_property(pivot, "rotation:z", 0.0, 0.3)

# --- Bowling ------------------------------------------------------------------------
func setup_bowling() -> void:
	clear_controls()
	match_state = "bowl_aim"
	signature_choice = ""
	controls_box.add_child(lbl("Drag on the pitch to aim - release, then stop the ring in the green!", 25))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	controls_box.add_child(row)
	for t in ["Attacking", "Balanced", "Boundary"]:
		var tn: String = t
		var b := btn(t.to_upper(), func() -> void:
			tactics = tn
			stadium.set_field(tactics)
			setup_bowling(), GREEN if tactics == t else Color(0.15, 0.22, 0.4), 64, 23)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(b)
	if GameManager.signature_ready:
		var sigs := ["Reverse Yorker", "Knuckleball"] if GameManager.pitch != "Dusty Spin" \
			else ["Googly", "Carrom Ball"]
		var srow := HBoxContainer.new()
		srow.add_theme_constant_override("separation", 10)
		controls_box.add_child(srow)
		for s in sigs:
			var sn: String = s
			var b := btn("★ " + s.to_upper(), func() -> void:
				signature_choice = sn
				setup_bowling(), GOLD.darkened(0.3) if signature_choice == s else Color(0.5, 0.35, 0.08), 64, 23)
			b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			srow.add_child(b)
	controls_box.add_child(lbl("Stamina %d%%   Length: %s" %
		[int(GameManager.stamina), aim_length.to_upper()], 25, Color(0.85, 0.92, 1)))
	controls_box.add_child(btn("BOWL", start_ring, GREEN, 84, 34))
	update_reticle()

func update_reticle() -> void:
	reticle.visible = match_state == "bowl_aim"
	var vp := get_viewport().get_visible_rect().size
	reticle.position = Vector2(aim_pos.x * vp.x - 34, aim_pos.y * vp.y - 48)
	reticle.add_theme_color_override("font_color",
		{"yorker": Color(0.3, 1, 0.4), "good": Color(1, 0.9, 0.3),
			"bouncer": Color(1, 0.35, 0.25)}[aim_length])

func start_ring() -> void:
	if match_state != "bowl_aim":
		return
	clear_controls()
	match_state = "bowl_ring"
	var up: Dictionary = SaveManager.data.upgrades
	ring_dur = GameManager.player_team.ring_seconds(GameManager.bowler_idx, int(up.control))
	ring_value = 100.0
	ring_bar.visible = true
	ring_bar.value = 100
	controls_box.add_child(lbl("Stop the ring in the GREEN zone!", 28, GOLD))
	controls_box.add_child(btn("STOP!", stop_ring, Color(0.8, 0.25, 0.12), 110, 40))

func stop_ring() -> void:
	if match_state != "bowl_ring":
		return
	bowl_accuracy = clampf(1.0 - absf(ring_value - 62.0) / 62.0, 0.0, 1.0)
	clear_controls()
	match_state = "bowl_swipe"
	bowl_swing = 0.0
	controls_box.add_child(lbl("Swipe ◀ ▶ now for swing / turn!", 30, GOLD))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	controls_box.add_child(row)
	for item in [["◀ SWING IN", -0.8], ["STRAIGHT", 0.0], ["SWING OUT ▶", 0.8]]:
		var v: float = item[1]
		var b := btn(item[0], func() -> void: deliver_ball(v), Color(0.08, 0.35, 0.75), 84, 26)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(b)
	# Auto-deliver if the player does nothing.
	get_tree().create_timer(2.2).timeout.connect(func() -> void:
		if match_state == "bowl_swipe":
			deliver_ball(bowl_swing))

func deliver_ball(swing_input: float) -> void:
	if match_state != "bowl_swipe":
		return
	match_state = "busy"
	clear_controls()
	var sig := signature_choice
	if sig != "":
		GameManager.signature_ready = false
	var out := GameManager.resolve_bowling(aim_length, bowl_accuracy, swing_input, sig, tactics)
	out["angle"] = randf_range(0, 360)
	# Animate run-up + delivery with Magnus curve.
	ball_from = Vector3(0.4, 2.0, -9.7)
	var length_z: float = {"yorker": 8.7, "good": 5.2, "bouncer": 1.5}[aim_length]
	ball_to = Vector3(swing_input * 0.7, 0.8, 9.1)
	ball_swing = swing_input
	ball_dur = 0.9
	ball_t = 0.0
	ball_contact = false
	stadium.trail.clear()
	stadium.trail.emitting = true  # delivery phase: trail on
	match_state = "bowl_flight"
	pending_outcome = out
	var tw := create_tween()
	tw.tween_property(stadium.bowler, "position:z", -10.2, 0.5)
	audio.play("whoosh")
	get_tree().create_timer(1.05).timeout.connect(func() -> void:
		if match_state == "bowl_flight":
			finish_ball(pending_outcome))

# --- Ball outcome: animation, QTE, run chance, replay --------------------------------
func finish_ball(out: Dictionary) -> void:
	pending_outcome = out
	if bool(out.get("catch_chance", false)) and not GameManager.player_batting():
		start_qte("catch")
		return
	if bool(out.get("catch_chance", false)) and GameManager.player_batting():
		if randf() < 0.6 and not GameManager.free_hit:
			out.wicket = true
			out.runs = 0
			out.commentary = "Caught in the deep!"
		else:
			out.runs = 2
			out.commentary = "Dropped! Two runs."
	if bool(out.get("runout_chance", false)):
		start_qte("direct_hit")
		return
	animate_outcome(out)

func start_qte(kind: String) -> void:
	qte_kind = kind
	match_state = "qte"
	qte_timer = 1.5
	clear_controls()
	if kind == "catch":
		controls_box.add_child(lbl("CATCH! Swipe UP fast!", 36, GOLD))
		controls_box.add_child(btn("⬆ CATCH!", func() -> void: resolve_qte(true), GREEN, 110, 40))
	else:
		controls_box.add_child(lbl("DIRECT HIT! Stop in the green!", 32, GOLD))
		var meter := ProgressBar.new()
		meter.min_value = 0; meter.max_value = 100; meter.value = 0
		meter.custom_minimum_size = Vector2(0, 44)
		meter.name = "qte_meter"
		qte_meter = meter
		controls_box.add_child(meter)
		controls_box.add_child(btn("THROW!", func() -> void:
			var m := qte_meter
			resolve_qte(m != null and m.value >= 42.0 and m.value <= 68.0),
			Color(0.8, 0.25, 0.12), 100, 38))

func resolve_qte(success: bool) -> void:
	if match_state != "qte":
		return
	match_state = "busy"
	var out := pending_outcome
	if success:
		out.wicket = true
		out.runs = 0
		if qte_kind == "direct_hit":
			GameManager.tally.direct_hits += 1
			out.commentary = "DIRECT HIT! Run out!"
		else:
			out.commentary = "Taken! Brilliant catch!"
		audio.play("wicket")
		vibrate(60)
	else:
		out.runs = maxi(int(out.runs), 2 if qte_kind == "catch" else 1)
		out.commentary = "Put down!" if qte_kind == "catch" else "Missed the stumps!"
	animate_outcome(out)

func animate_outcome(out: Dictionary) -> void:
	match_state = "busy"
	clear_controls()
	commentary_label.text = str(out.commentary)
	var runs := int(out.runs)
	var angle := deg_to_rad(float(out.get("angle", 0.0)))
	# Ball flies toward the shot zone (or to stumps/keeper on a wicket).
	var dest := Vector3(0.3, 0.8, 10.2)
	if runs >= 4:
		dest = Vector3(sin(angle) * 44.0, 6.0 if runs == 6 else 0.4, 9.0 - cos(angle) * 40.0)
	elif runs > 0:
		dest = Vector3(sin(angle) * 16.0, 0.4, 9.0 - cos(angle) * 14.0)
	elif not bool(out.wicket):
		dest = Vector3(randf_range(-2, 2), 0.3, 12.0)
	stadium.trail.emitting = runs >= 4  # boundary phase keeps the trail
	if runs >= 1 and runs <= 3 and not bool(out.wicket):
		_animate_fielder_chase(dest)
	var tw := create_tween()
	tw.tween_property(stadium.ball, "position", dest, 0.85).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	if runs >= 4:
		audio.play("cheer")
	if bool(out.wicket):
		audio.play("wicket")
	# RUN -> DIVE extra-run chance on 1-3 runs while batting.
	if GameManager.player_batting() and runs >= 1 and runs <= 3 and not bool(out.wicket):
		tw.tween_callback(start_run_chance)
	else:
		tw.tween_callback(func() -> void: apply_and_continue(out))

func _animate_fielder_chase(dest: Vector3) -> void:
	# Nearest fielder chases the intercept point; dives if it will pass him.
	var idx := FieldingAI.nearest_fielder(stadium.fielders, dest)
	if idx < 0:
		return
	var f := stadium.fielders[idx]
	var vel := (dest - stadium.ball.position)
	vel.y = 0.0
	var target := FieldingAI.intercept_point(f.position, dest, vel.normalized() * 9.0)
	var dive := FieldingAI.should_dive(f.position, dest, vel)
	var tw := create_tween()
	tw.tween_property(f, "position", target, 0.8).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	if dive:
		tw.parallel().tween_property(f, "rotation:x", -1.25, 0.45)
		tw.tween_property(f, "rotation:x", 0.0, 0.5)

func start_run_chance() -> void:
	match_state = "run_chance"
	run_stage = 1
	run_timer = 1.3
	clear_controls()
	controls_box.add_child(lbl("Push for the extra run?", 28))
	controls_box.add_child(btn("RUN!", func() -> void:
		if run_stage == 1:
			run_stage = 2
			run_timer = 0.85
			clear_controls()
			controls_box.add_child(lbl("DIVE to make it!", 32, GOLD))
			controls_box.add_child(btn("DIVE!", func() -> void: finish_run(true), GREEN, 110, 40)),
		GREEN, 104, 40))

func finish_run(dived: bool) -> void:
	if match_state != "run_chance":
		return
	match_state = "busy"
	var out := pending_outcome
	if dived and randf() < 0.75:
		out.runs = int(out.runs) + 1
		out.commentary = "They steal the extra run!"
	elif dived:
		out.wicket = true
		out.commentary = "Run out going for the extra!"
	apply_and_continue(out)

func apply_and_continue(out: Dictionary) -> void:
	stadium.trail.emitting = false
	stadium.trail.clear()
	var ev := GameManager.apply_ball(out)
	update_hud()
	if str(ev.banner) != "":
		show_banner(str(ev.banner) + ("!" if str(ev.banner) in ["SIX", "FOUR", "WICKET"] else ""))
	if int(out.runs) == 6 or bool(out.wicket):
		play_replay(func() -> void: after_ball(ev))
	else:
		get_tree().create_timer(0.9).timeout.connect(func() -> void: after_ball(ev))

func after_ball(ev: Dictionary) -> void:
	if bool(ev.match_over):
		show_result()
		return
	if bool(ev.innings_over):
		show_banner("INNINGS BREAK")
		var bat_team := GameManager.player_team if GameManager.player_batting() else GameManager.ai_team
		var field_team := GameManager.ai_team if GameManager.player_batting() else GameManager.player_team
		stadium.set_kits(bat_team.primary, bat_team.secondary, field_team.primary, field_team.secondary)
		get_tree().create_timer(1.6).timeout.connect(next_ball)
		return
	next_ball()

func play_replay(done: Callable) -> void:
	# Slow-mo replay from the secondary camera.
	Engine.time_scale = 0.35
	stadium.replay_cam.current = true
	commentary_label.text = "REPLAY"
	stadium.ball.position = Vector3(0.5, 1.0, 8.8)
	var dest := stadium.ball.position + Vector3(randf_range(-14, 14), 7, -22)
	var tw := create_tween()
	tw.set_ignore_time_scale(true)
	tw.tween_property(stadium.ball, "position", dest, 1.7)
	tw.tween_callback(func() -> void:
		Engine.time_scale = 1.0
		stadium.main_cam.current = true
		done.call())

# --- Input + per-frame ------------------------------------------------------------------
func _input(event: InputEvent) -> void:
	if screen != "match" or get_tree().paused:
		return
	var vp := get_viewport().get_visible_rect().size
	if event is InputEventScreenTouch:
		var t := event as InputEventScreenTouch
		if t.pressed:
			dragging = true
			drag_start = t.position
			drag_vec = Vector2.ZERO
		else:
			if dragging:
				handle_swipe(drag_vec, t.position, vp)
			dragging = false
	elif event is InputEventScreenDrag:
		var d := event as InputEventScreenDrag
		drag_vec += d.relative
		if match_state == "bowl_aim" and d.position.y < vp.y * 0.65:
			aim_pos = Vector2(clampf(d.position.x / vp.x, 0.15, 0.85),
				clampf(d.position.y / vp.y, 0.16, 0.6))
			aim_length = "yorker" if aim_pos.y < 0.3 else ("good" if aim_pos.y < 0.46 else "bouncer")
			update_reticle()
		if match_state == "bowl_swipe":
			bowl_swing = clampf(drag_vec.x / 160.0, -1.0, 1.0)
			if absf(drag_vec.x) > 130.0:
				deliver_ball(bowl_swing)

func handle_swipe(vec: Vector2, _pos: Vector2, _vp: Vector2) -> void:
	if vec.length() < 55.0:
		return
	if match_state == "bat_incoming":
		# Screen swipe -> shot angle: up straight, right off, down behind, left leg.
		var angle := rad_to_deg(atan2(vec.x, -vec.y))
		play_shot(fposmod(angle, 360.0))
	elif match_state == "qte" and qte_kind == "catch" and vec.y < -55.0:
		resolve_qte(true)

func _process(delta: float) -> void:
	if screen == "toss" and stadium and stadium.coin.visible:
		stadium.coin.rotation.y += delta * 1.6
	if screen != "match" or get_tree().paused:
		return
	match match_state:
		"bat_incoming", "bowl_flight":
			ball_t += delta
			var f := clampf(ball_t / ball_dur, 0.0, 1.0)
			var pos := ball_from.lerp(ball_to, f)
			pos.x += sin(f * PI) * ball_swing * 0.55  # Magnus curve
			pos.y += sin(f * PI) * 0.5 - f * f * 0.4
			if f > 0.72:
				pos.y = maxf(pos.y, 0.35 + (f - 0.72) * 2.2)  # bounce up
			if ball_contact:
				pos = stadium.ball.position  # held at bat/stumps contact
			elif stadium.ball_guard.sweep(stadium.ball.position, pos):
				# Anti-tunneling: cast_motion_into sub-steps caught the
				# bat/stumps; clamp to contact instead of passing through.
				ball_contact = true
				pos = stadium.ball_guard.contact_point
			stadium.ball.position = pos
			if match_state == "bat_incoming" and ball_t > ball_dur + 0.28:
				play_shot(0.0, false)  # no shot offered: beaten
		"bowl_ring":
			ring_value -= delta * 100.0 / ring_dur
			ring_bar.value = maxf(ring_value, 0.0)
			ring_bar.modulate = Color(0.4, 1, 0.4) if ring_value >= 45.0 and ring_value <= 80.0 else Color.WHITE
			if ring_value <= 0.0:
				stop_ring()
		"qte":
			qte_timer -= delta
			var m := qte_meter
			if m:
				m.value = clampf((1.5 - qte_timer) / 1.5 * 100.0, 0, 100)
			if qte_timer <= 0.0:
				resolve_qte(false)
		"run_chance":
			run_timer -= delta
			if run_timer <= 0.0:
				if run_stage == 2:
					finish_run(false)
				else:
					match_state = "busy"
					apply_and_continue(pending_outcome)

# --- Scorecard + wagon wheel -------------------------------------------------------------
func show_scorecard(from_match: bool = false) -> void:
	screen = "scorecard"
	clear_screen()
	screen_box.add_child(lbl("SCORECARD", 44, GOLD))
	var box := panel_box()
	for s in GameManager.innings_scores:
		box.add_child(lbl("%s  %d/%d  (%s ov)" % [s.team, int(s.score), int(s.wickets), s.overs],
			28, GOLD, HORIZONTAL_ALIGNMENT_LEFT))
	var batting := GameManager.player_team if GameManager.player_batting() else GameManager.ai_team
	box.add_child(lbl("%s batting" % batting.team_name, 28, Color.WHITE, HORIZONTAL_ALIGNMENT_LEFT))
	for c in GameManager.batting_card:
		if bool(c.batted):
			box.add_child(lbl("%s%s  %d (%d)" % [c.name, " *" if c.out == false else " out",
				int(c.runs), int(c.balls)], 24, Color(0.9, 0.94, 1), HORIZONTAL_ALIGNMENT_LEFT))
	box.add_child(lbl("Bowling", 28, Color.WHITE, HORIZONTAL_ALIGNMENT_LEFT))
	for c in GameManager.bowling_card:
		if int(c.balls) > 0:
			box.add_child(lbl("%s  %d.%d-%d-%d" % [c.name, int(c.balls) / 6, int(c.balls) % 6,
				int(c.runs), int(c.wickets)], 24, Color(0.9, 0.94, 1), HORIZONTAL_ALIGNMENT_LEFT))
	screen_box.add_child(lbl("WAGON WHEEL", 30, GOLD))
	var wheel := WagonWheel.new()
	wheel.custom_minimum_size = Vector2(560, 420)
	wheel.set_shots(GameManager.wagon)
	screen_box.add_child(wheel)
	if from_match and not GameManager.match_over:
		screen_box.add_child(btn("BACK TO MATCH", func() -> void:
			screen = "match"
			screen_box.visible = false
			hud.visible = true
			update_hud(), GREEN, 80, 32))
	else:
		back_button()

# --- Result + rewards -----------------------------------------------------------------------
func show_result() -> void:
	screen = "result"
	match_state = "idle"
	clear_screen()
	var gm := GameManager
	var rewards := gm.rewards()
	SaveManager.add_coins(int(rewards.coins))
	SaveManager.add_xp(int(rewards.xp))
	var earned := SaveManager.record_match(gm.player_won, int(gm.tally.runs),
		int(gm.tally.wickets), int(gm.tally.sixes), int(gm.tally.fours),
		bool(gm.tally.hat_trick), int(gm.tally.yorker_wickets), int(gm.tally.direct_hits))
	if gm.mode == "daily":
		SaveManager.data.daily_done_date = SaveManager.date_key(Time.get_date_dict_from_system())
		SaveManager.save_data()
	var extra := ""
	if gm.mode == "world_cup":
		var t := GameManager.next_stage(SaveManager.data.tournament, gm.player_won)
		SaveManager.data.tournament = t
		if str(t.stage) == "champion":
			SaveManager.data.career.world_cups = int(SaveManager.data.career.world_cups) + 1
			extra = "🏆 WORLD CHAMPIONS!"
			if bool(t.unbeaten) and SaveManager.award_trophy("Unbeaten Champion"):
				earned.append("Unbeaten Champion")
		elif str(t.stage) == "eliminated":
			extra = "Knocked out of the World Cup."
		else:
			extra = "World Cup: next stage - %s" % str(t.stage).to_upper()
		SaveManager.save_data()
	if gm.player_won:
		audio.play("cheer")
		vibrate(80)
	screen_box.add_child(spacer(50))
	screen_box.add_child(lbl("🏆 YOU WIN!" if gm.player_won else "MATCH LOST", 56,
		GOLD if gm.player_won else Color(1, 0.6, 0.5)))
	screen_box.add_child(lbl(gm.result_text, 32))
	if extra != "":
		screen_box.add_child(lbl(extra, 32, GOLD))
	var box := panel_box()
	for s in gm.innings_scores:
		box.add_child(lbl("%s  %d/%d  (%s ov)" % [s.team, int(s.score), int(s.wickets), s.overs], 30))
	box.add_child(lbl("Your match: %d runs, %d wickets, %d sixes" %
		[int(gm.tally.runs), int(gm.tally.wickets), int(gm.tally.sixes)], 27))
	box.add_child(lbl("Rewards: +%d coins   +%d XP" % [int(rewards.coins), int(rewards.xp)], 30, GOLD))
	for name_ in earned:
		box.add_child(lbl("★ Trophy unlocked: %s (+200 coins)" % name_, 27, GOLD))
	screen_box.add_child(btn("SCORECARD + WAGON WHEEL", func() -> void: show_scorecard(false),
		Color(0.08, 0.35, 0.75), 84, 30))
	screen_box.add_child(btn("PLAY AGAIN", func() -> void: choose_mode(gm.mode), GREEN, 84, 32))
	screen_box.add_child(btn("MAIN MENU", show_menu, Color(0.25, 0.28, 0.38), 84, 32))

# --- Career / shop / trophies / settings ------------------------------------------------------
func show_career() -> void:
	screen = "career"
	clear_screen()
	var d := SaveManager.data
	var c: Dictionary = d.career
	screen_box.add_child(lbl("CAREER", 48, GOLD))
	var box := panel_box()
	box.add_child(lbl("Level %d   XP %d/%d   Coins %d" %
		[int(d.level), int(d.xp), int(d.level) * 200, int(d.coins)], 30, GOLD))
	box.add_child(lbl("Matches %d • Wins %d • World Cups %d" %
		[int(c.matches), int(c.wins), int(c.world_cups)], 27))
	box.add_child(lbl("Runs %d • Best %d • Sixes %d • Fours %d" %
		[int(c.runs), int(c.best_score), int(c.sixes), int(c.fours)], 27))
	box.add_child(lbl("Wickets %d • Hat-tricks %d • Yorker wkts %d • Direct hits %d" %
		[int(c.wickets), int(c.hat_tricks), int(c.yorker_wickets), int(c.direct_hits)], 27))
	screen_box.add_child(lbl("UPGRADE (+1 each, max 99 effective)", 28, GOLD))
	for stat in [["timing", "Timing - bigger sweet spot"], ["power", "Power - longer hits"],
			["pace_spin", "Pace/Spin - faster, more turn"], ["control", "Control - slower ring"]]:
		var key: String = stat[0]
		screen_box.add_child(btn("%s  [+%d]  -  %d coins" %
			[stat[1], int(d.upgrades[key]), SaveManager.upgrade_cost(key)],
			func() -> void:
				if SaveManager.buy_upgrade(key):
					audio.play("coin")
				show_career(), Color(0.08, 0.4, 0.3), 72, 26))
	back_button()

func show_shop() -> void:
	screen = "shop"
	clear_screen()
	var d := SaveManager.data
	screen_box.add_child(lbl("LOCKER SHOP", 48, GOLD))
	screen_box.add_child(lbl("Coins %d" % int(d.coins), 30, GOLD))
	screen_box.add_child(lbl("BATS", 30, GOLD))
	for name_ in SaveManager.BATS.keys():
		var item: Dictionary = SaveManager.BATS[name_]
		var owned: bool = name_ in d.unlocked_bats
		var equipped: bool = str(d.equipped_bat) == name_
		var label := "%s - %s%s" % [name_, item.perk,
			"  [EQUIPPED]" if equipped else ("  [EQUIP]" if owned else "  - %d coins" % int(item.cost))]
		var n: String = name_
		screen_box.add_child(btn(label, func() -> void:
			if n in SaveManager.data.unlocked_bats:
				SaveManager.equip_item("bat", n)
			elif SaveManager.buy_item("bat", n):
				SaveManager.equip_item("bat", n)
				audio.play("coin")
			show_shop(), GREEN if equipped else Color(0.35, 0.25, 0.1), 68, 25))
	screen_box.add_child(lbl("BALLS", 30, GOLD))
	for name_ in SaveManager.BALLS.keys():
		var item: Dictionary = SaveManager.BALLS[name_]
		var owned: bool = name_ in d.unlocked_balls
		var equipped: bool = str(d.equipped_ball) == name_
		var label := "%s - %s%s" % [name_, item.perk,
			"  [EQUIPPED]" if equipped else ("  [EQUIP]" if owned else "  - %d coins" % int(item.cost))]
		var n: String = name_
		screen_box.add_child(btn(label, func() -> void:
			if n in SaveManager.data.unlocked_balls:
				SaveManager.equip_item("ball", n)
			elif SaveManager.buy_item("ball", n):
				SaveManager.equip_item("ball", n)
				audio.play("coin")
			_build_stadium()
			show_shop(), GREEN if equipped else Color(0.2, 0.2, 0.45), 68, 25))
	back_button()

func show_trophies() -> void:
	screen = "trophies"
	clear_screen()
	screen_box.add_child(lbl("TROPHY CABINET", 46, GOLD))
	var hints := {"Hat-Trick Hero": "Take 3 wickets in a row",
		"Century Maker": "Score 100 runs in a match",
		"Unbeaten Champion": "Win the World Cup unbeaten",
		"Six Machine": "Hit 25 career sixes",
		"Yorker King": "5 career yorker wickets",
		"Direct-Hit Sniper": "3 career direct-hit run outs"}
	for name_ in SaveManager.TROPHIES:
		var got: bool = name_ in SaveManager.data.trophies
		var box := panel_box()
		box.add_child(lbl("%s %s" % ["🏆" if got else "🔒", name_], 32,
			GOLD if got else Color(0.65, 0.7, 0.8), HORIZONTAL_ALIGNMENT_LEFT))
		box.add_child(lbl(hints[name_], 24, Color(0.85, 0.9, 1), HORIZONTAL_ALIGNMENT_LEFT))
	back_button()

func show_settings() -> void:
	screen = "settings"
	clear_screen()
	var s: Dictionary = SaveManager.data.settings
	screen_box.add_child(lbl("SETTINGS", 48, GOLD))
	screen_box.add_child(btn("Sound: %s" % ("ON" if bool(s.audio) else "OFF"), func() -> void:
		SaveManager.data.settings.audio = not bool(SaveManager.data.settings.audio)
		audio.enabled = bool(SaveManager.data.settings.audio)
		SaveManager.save_data()
		show_settings(), Color(0.08, 0.35, 0.75), 76, 30))
	screen_box.add_child(btn("Vibration: %s" % ("ON" if bool(s.haptics) else "OFF"), func() -> void:
		SaveManager.data.settings.haptics = not bool(SaveManager.data.settings.haptics)
		SaveManager.save_data()
		vibrate(50)
		show_settings(), Color(0.08, 0.35, 0.75), 76, 30))
	screen_box.add_child(btn("Graphics: %s" % str(s.graphics).to_upper(), func() -> void:
		var order := ["Low", "Medium", "High"]
		var i := order.find(str(SaveManager.data.settings.graphics))
		SaveManager.data.settings.graphics = order[(i + 1) % 3]
		SaveManager.save_data()
		_build_stadium()
		show_settings(), Color(0.08, 0.35, 0.75), 76, 30))
	screen_box.add_child(btn("Frame rate: %d FPS" % int(s.fps), func() -> void:
		SaveManager.data.settings.fps = 30 if int(SaveManager.data.settings.fps) == 60 else 60
		SaveManager.save_data()
		SaveManager.apply_settings()
		show_settings(), Color(0.08, 0.35, 0.75), 76, 30))
	var box := panel_box()
	box.add_child(lbl("Save transfer (Base64)", 28, GOLD))
	var code_edit := LineEdit.new()
	code_edit.placeholder_text = "Paste save code here to import"
	code_edit.custom_minimum_size = Vector2(0, 64)
	code_edit.add_theme_font_size_override("font_size", 22)
	box.add_child(code_edit)
	box.add_child(btn("EXPORT - copy my save code", func() -> void:
		code_edit.text = SaveManager.export_base64()
		DisplayServer.clipboard_set(code_edit.text)
		code_edit.placeholder_text = "Copied!", Color(0.08, 0.4, 0.3), 68, 26))
	box.add_child(btn("IMPORT pasted code", func() -> void:
		if SaveManager.import_base64(code_edit.text):
			audio.enabled = bool(SaveManager.data.settings.audio)
			show_settings()
		else:
			code_edit.text = ""
			code_edit.placeholder_text = "Invalid code - try again", Color(0.6, 0.3, 0.1), 68, 26))
	back_button()

# --- Tutorial + daily popup ---------------------------------------------------------------------
func show_tutorial(step: int) -> void:
	screen = "tutorial"
	clear_screen()
	var steps := [
		["1. BATTING", "Pick FRONT/BACK footwork and GROUND/LOFT, then SWIPE in any direction as the ball arrives: up = straight, right = cover, left = pull/sweep, down = scoop. Timing tiers: Miss-Edge, Good, Perfect, Sweet Spot!"],
		["2. BOWLING", "Drag on the pitch to aim (green yorker, yellow good length, red bouncer), stop the shrinking ring in the green, then swipe for swing/turn. Miss the ring and it's a Wide or No-Ball + free hit!"],
		["3. FIELDING + FOCUS", "Catch and direct-hit QTEs give you 1.5 seconds. Boundaries fill your Focus meter - at 100% arm POWER SURGE. After a shot, tap RUN then DIVE to steal an extra run."],
		["4. WORLD CUP", "Win 2 of 3 group games, then semi-final and final. The AI studies your last 12 shots and bowling lengths - vary your game! Earn coins, upgrade, unlock bats/balls and trophies."],
	]
	screen_box.add_child(spacer(90))
	screen_box.add_child(lbl("HOW TO PLAY", 46, GOLD))
	var box := panel_box()
	box.add_child(lbl(steps[step][0], 36, GOLD))
	box.add_child(lbl(steps[step][1], 29))
	screen_box.add_child(spacer(30))
	if step < 3:
		screen_box.add_child(btn("NEXT  (%d/4)" % (step + 1), func() -> void: show_tutorial(step + 1), GREEN, 88, 34))
	else:
		screen_box.add_child(btn("LET'S PLAY!", func() -> void:
			SaveManager.data.tutorial_done = true
			SaveManager.save_data()
			show_menu()
			if daily_reward > 0:
				show_daily_popup()
				daily_reward = 0, GREEN, 88, 34))
	screen_box.add_child(btn("SKIP", func() -> void:
		SaveManager.data.tutorial_done = true
		SaveManager.save_data()
		show_menu(), Color(0.25, 0.28, 0.38), 68, 26))

func show_daily_popup() -> void:
	var overlay := PanelContainer.new()
	overlay.set_anchors_preset(Control.PRESET_CENTER)
	overlay.offset_left = -300; overlay.offset_right = 300
	overlay.offset_top = -220; overlay.offset_bottom = 220
	var sb := StyleBoxFlat.new()
	sb.bg_color = NAVY
	sb.set_corner_radius_all(24)
	sb.set_content_margin_all(28)
	overlay.add_theme_stylebox_override("panel", sb)
	root.add_child(overlay)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 16)
	overlay.add_child(v)
	v.add_child(lbl("DAILY LOGIN", 40, GOLD))
	v.add_child(lbl("Day %d of 7 streak\n+%d coins!" %
		[int(SaveManager.data.streak.count), daily_reward], 32))
	v.add_child(btn("CLAIM", func() -> void: overlay.queue_free(), GREEN, 84, 34))
	audio.play("coin")

# --- Screenshot / test hooks -----------------------------------------------------------------------
func _handle_shot_args() -> void:
	var shot := ""
	var out_path := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("shot="):
			shot = a.trim_prefix("shot=")
		if a.begins_with("out="):
			out_path = a.trim_prefix("out=")
	if shot == "":
		return
	SaveManager.data.tutorial_done = true
	match shot:
		"menu": show_menu()
		"toss":
			selected_team = GameManager.squad_by_name("Pakistan")
			pending_mode = "world_cup"
			show_toss()
		"batting", "bowling", "scorecard":
			selected_team = GameManager.squad_by_name("Pakistan")
			pending_mode = "quick5"
			GameManager.ai_team = GameManager.squad_by_name("India")
			begin_match(shot != "bowling")
			if shot == "batting":
				# Freeze a live delivery mid-flight so the trail shows.
				start_delivery()
				ball_dur = 4.0  # slow-mo freeze so trail + controls show
				ball_t = 2.3
				stadium.ball.position = Vector3(0.25, 1.15, 1.2)
				stadium.trail.emitting = true
			if shot == "bowling":
				stadium.ball.position = Vector3(0.4, 1.4, -9.4)
				stadium.trail.emitting = false
			if shot == "scorecard":
				GameManager.wagon = [{"angle": 20, "runs": 4}, {"angle": 80, "runs": 6},
					{"angle": 265, "runs": 4}, {"angle": 340, "runs": 2}, {"angle": 120, "runs": 1}]
				GameManager.batting_card[0].runs = 34
				GameManager.batting_card[0].balls = 18
				GameManager.score = 58
				GameManager.wickets = 2
				show_scorecard(true)
		"shop": show_shop()
		"career": show_career()
	await get_tree().create_timer(1.2).timeout
	var img := get_viewport().get_texture().get_image()
	if out_path != "":
		img.save_png(out_path)
	get_tree().quit()
