# LEDGER — Cricket Unity Godot

- **v1.0 (code 1)** — first build. Package `com.arham.cricketunitygodot`
  (distinct from old `com.arham.cricketunity` and Cricket Zone), portrait
  720×1280, canvas_items stretch + expand, ETC2/ASTC import on, safe-area
  insets, auto-pause on NOTIFICATION_APPLICATION_PAUSED.
- Engine: Godot 4.8, GL Compatibility. Autoloads: SaveManager, GameManager.
- Signing: own release keystore stored OUTSIDE the project/repo/zip
  (`~/workspace/cricketunity-godot-keys/` in the build VM). Never commit it;
  updates must reuse it to install over v1.0. Cert SHA-256 begins 82037118.
- Modes: World Cup group→semi→final (persisted), Quick 2/5/10,
  Super Over Blitz, Daily Challenge 2×.
- Save: `user://save_data.json` (career/coins/XP/upgrades/locker/trophies/
  streak/tournament/settings) + Base64 export/import in Settings.
- Graphics tiers Low/Medium/High (crowd count, shadows, fog, 3D scale),
  default Medium; 30/60 FPS setting.
- Content: fictional players only; clean game; English UI.
- Verification: import + headless run 0 script errors; 488 headless checks
  pass; 720×1280 screenshots (menu/toss/batting/bowling/scorecard/shop/
  career) inspected, unclipped, controls in bottom 35%.
- Not yet confirmed on Arham's phone. First test: install APK, menu shows
  v1.0, World Cup → team → toss → bat one over (swipe), bowl one over
  (drag reticle + ring).
- AAB preset present; AAB file not built (needs Gradle Android build
  template, not in VM).
