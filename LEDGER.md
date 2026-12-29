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

- **v1.1 (code 2)** — Milestone 6: anti-tunneling physics, core loop
  hardening, ARM64 performance. Installs over v1.0 (same package + same
  signing cert, SHA-256 begins 82037118) keeping the save; menu shows v1.1.
  - Renderer switched GL Compatibility -> Mobile (forward_mobile) as
    specified; texture streaming enabled, MSAA 2x, 3D scale 0.85 default
    (Low 0.62 / High 1.0), orthogonal single-split 1024 shadows, crowd
    MultiMesh LOD 500/1400/2600 by tier, shared meshes/materials.
    Note: desktop VM has no Vulkan so local screenshots fall back to
    Compatibility (streaming warns there); Android uses Mobile/Vulkan.
  - Bugs/gaps fixed: ball was a lerped mesh with no collision bodies (fast
    deliveries could pass through the bat) -> bat/stumps StaticBody3D on
    layer 2 + BallCollisionGuard sub-stepped cast_motion_into with reused
    PhysicsCastMotionResult3D; trail was GPUParticles always available ->
    built-in Trail3D pooled, emitting only in delivery/boundary phases;
    no-ball/wide was a coin flip -> BowlingController crease/wide rules;
    boundary saves ad-hoc -> FieldingAI; rules inline -> MatchRulesEngine;
    per-box/cylinder material+mesh creation -> shared caches; per-frame
    get_node_or_null for QTE meter -> cached ref; AGENTS.md missing
    locally -> added.
  - Modules: BowlingController, BattingController, FieldingAI,
    MatchRulesEngine, BallCollisionGuard (all wired in, not dead code).
  - Verification: headless import + main scene + 667 tests pass, 0 script
    errors (incl. 135 deliveries at 140/150/160 km/h zero tunneling,
    no-ball, edge vs sweet spot, boundary save, innings swap, chase
    win/loss/tie); portrait screenshots menu (v1.1) / batting with trail /
    bowling inspected unclipped (not in repo/zip).
  - Export: Godot 4.8 templates, arm64-v8a only, ETC2/ASTC, streaming on,
    v1.1/code 2. Phone FPS/touch still untested; first test install over
    v1.0, menu v1.1, bat one over (trail + contact), bowl one over.
