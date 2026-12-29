# Cricket Unity Godot — World Cup Cricket v1.0

Portrait (9:16, 720×1280) 3D cricket game built with **Godot 4.8** (GDScript,
GL Compatibility renderer). Separate from Cricket Zone / old Cricket Unity:
package `com.arham.cricketunitygodot`, version 1.0 (code 1).

## Play

Menu → mode → team → 3D coin toss → bat/bowl innings → result → rewards.

- **Modes:** World Cup (3 group games, need 2 wins → semi → final), Quick
  Match 2/5/10 overs, Super Over Blitz (1 over, 2 wickets), Daily Challenge
  (rotating chase target, 2× rewards).
- **Batting:** FRONT/BACK footwork, GROUND/LOFT, 360° swipe shots
  (Cover Drive / Pull / Sweep / Scoop / Straight Drive), 4 timing tiers
  (Miss-Edge / Good / Perfect / Sweet Spot) with particle trail, Focus meter
  → POWER SURGE at 100%, RUN → DIVE extra-run chance.
- **Bowling:** drag colour reticle on the pitch (Yorker/Good/Bouncer),
  shrinking accuracy ring (miss = Wide/No-Ball + free hit), post-release
  swipe for swing/turn, stamina, signature balls after 2 dots or a wicket
  (Reverse Yorker / Knuckleball / Googly / Carrom Ball), Field Tactics
  Attacking/Balanced/Boundary with tweened fielders.
- **Fielding QTEs:** 1.5 s catch swipe and green-zone direct-hit meter.
- **Adaptive AI:** studies your last 12 shot angles (plugs the favourite
  boundary zone, bowls away from it) and last 12 bowling lengths
  (premeditated footwork punishes a spammed length); stronger in
  semi-final/final.
- **Squads:** 8 fictional teams as `SquadData` .tres resources
  (India 94, Australia 93, England 91, South Africa 90, New Zealand 88,
  Pakistan 88, West Indies 87, Sri Lanka 85), stats 60–98
  Timing/Power/PaceSpin/Control.
- **Pitches:** Green Seam / Dusty Spin / Flat Track / Night Dew modify
  Magnus swing/seam/spin/bounce. Day/night stadium, MultiMesh crowd,
  lower-third banners, slow-mo replay (time_scale 0.35, second camera) on
  sixes/wickets, wagon wheel + scorecard.
- **Meta:** career XP + stat upgrades (+1, max 99 effective), Locker Shop
  (bats with perks, White/Red/Pink balls), 6 trophies, 7-day daily-login
  streak, 4-step skippable tutorial, settings (sound/vibration/graphics
  Low-Med-High/30-60 FPS), Base64 save export/import
  (`user://save_data.json`).

## Open on PC (Godot 4.8)

1. Install Godot **4.8** (standard, not .NET) from godotengine.org.
2. Clone the repo and check out the `muse-dev` branch:
   `git clone <repo> && cd <repo> && git checkout muse-dev`
3. Open Godot → Import → select `project.godot` → Run (F5).
   Portrait window 720×1280; mouse emulates touch.
4. Headless tests:
   `godot --headless --path . res://tests/test_scene.tscn`
   (488 checks: squads, physics, adaptive AI, full match sim, save/Base64,
   streak, shop/upgrades/trophies, tournament progression.)

## Export Android

1. Editor → Manage Export Templates → install 4.8 templates.
2. Editor Settings → Export → Android: set Java SDK + Android SDK paths.
3. Project → Export → **Android** preset (arm64 APK,
   `com.arham.cricketunitygodot`, v1.0/code 1). Signing: create your own
   keystore and point the preset's release keystore fields at it, or set
   env vars `GODOT_ANDROID_KEYSTORE_RELEASE_PATH/_USER/_PASSWORD`.
   The shipped v1.0 APK was signed with a private keystore kept outside
   this repo — future updates must use that same key to install over it.
4. **Android AAB** preset is included (arm64, Gradle build). AAB export
   needs Project → Install Android Build Template first (downloads the
   Gradle source template); it was not built in the headless VM because
   that template is not installed there.

## Honest limits

- Low-poly procedural players/stadium (no photoreal models); animation is
  tween/procedural, not motion-captured.
- Ball flight is a Magnus-curve approximation, not a full rigid-body sim.
- Verified headless + 720×1280 screenshots; not yet tested on a real phone
  (touch feel, FPS, vibration, safe-area on notched devices).
- Screenshots folder is excluded from the export and the project zip.
