# Cricket Unity — World Cup Cricket (Godot 4)

Architecture blueprint for the portrait 3D World Cup Cricket mobile game.
Branch `muse-dev` carries the game; `main` is the initialized base.

## Rules
- Godot 4.x, GDScript, typed variables, strict Godot 4 syntax.
- Never invent or hardcode fake `uid://` strings in `.tscn` / `.tres` files.
  Use clean `res://` paths; Godot generates valid UIDs on import.
- Portrait only: 720x1280 viewport, `canvas_items` stretch, `expand` aspect,
  `window/handheld/orientation="portrait"`.
- Match controls live in the bottom 35% thumb zone; top 65% stays clear for 3D.
- Fictional player names only. No real likenesses, logos, or copyrighted assets.
- No credentials, keystores, or signing passwords in this repository.

## Layout
- `project.godot` — portrait mobile config, ETC2/ASTC, autoloads.
- `autoload/` — `GameManager.gd` (match state + last-12 telemetry),
  `SaveManager.gd` (user://save_data.json, Base64 backup, streak, economy).
- `scenes/` — `Stadium.tscn`, `MatchHUD.tscn`, main/menu scenes.
- `scripts/` — `BallPhysics.gd` (Magnus swing/seam/spin/bounce),
  `BattingController.gd`, `BowlingController.gd`, `AdaptiveAI.gd`,
  presentation (lower-thirds, replay, wagon wheel/scorecard).
- `data/squads/*.tres` — `SquadData` resources for 8 rated squads
  (India 94, Australia 93, England 91, South Africa 90, New Zealand 88,
  Pakistan 88, West Indies 87, Sri Lanka 85); stats 60-98 scale gameplay.
- `tests/` — headless test runner (match sim, save/Base64, streak, AI, modes).
- `export_presets.cfg` — Android arm64-v8a APK + AAB presets.

## Systems
- Pitch & weather (Green Seam, Dusty Spin, Flat Track, Night Dew) modify
  swing, seam, spin deviation, and bounce coefficients.
- Adaptive AI reads the last 12 shot angles / bowling lengths: repeated
  boundary zones get a fielder + bowling away from the arc; spammed lengths
  get pre-meditated footwork. Difficulty scales Group -> Semi -> Final.
- Modes: World Cup (group + knockouts), Quick Match (2/5/10 overs),
  Super Over Blitz, Daily Challenge. Career XP upgrades, Locker Shop,
  Trophy Cabinet, 7-day login streak, 4-step Net Practice tutorial.
- Safe area via `DisplayServer.get_display_safe_area()`; auto-pause on
  `NOTIFICATION_APPLICATION_PAUSED`.

## Build
Open in Godot 4.x, run main scene. Android export uses the presets in
`export_presets.cfg`; signing keystore is kept locally, never committed.

## v1.1 / Milestone 6 notes (actual layout)
- Real paths: `scripts/autoload/{game,save}_manager.gd`,
  `scripts/core/{bowling_controller,batting_controller,fielding_ai,
  match_rules_engine,ball_collision_guard,ball_physics,adaptive_ai,
  audio_manager}.gd`, `scripts/stadium/stadium.gd`, `scripts/ui/main.gd`,
  single `scenes/main.tscn` (stadium/HUD built in code).
- Renderer: Mobile (forward_mobile), texture streaming on, ETC2/ASTC,
  MSAA 2x, arm64-v8a only. Keep graphics tiers + 30/60 FPS working.
- Anti-tunneling: bat/stumps StaticBody3D on physics layer 2; every
  delivery step sub-stepped (<=9 cm) and swept with
  `cast_motion_into` + reused `PhysicsCastMotionResult3D`
  (`BallCollisionGuard`). Never remove the sweep or its tests.
- Ball trail: built-in Godot 4.8 `Trail3D`, one pooled instance, emitting
  only during delivery/boundary phases.
- No per-frame allocations in ball flight; reuse query params/results,
  cache node refs, shared unit meshes/materials.
- Verify before export: headless import + tests
  (`godot --headless --path . res://tests/test_scene.tscn`, 667 checks)
  0 script errors; portrait screenshots unclipped (not committed).
- Updates reuse the same private keystore (outside repo) and save format
  so they install over the previous APK keeping progress.
