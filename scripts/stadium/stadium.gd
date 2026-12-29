class_name Stadium
extends Node3D
## Modular 3D stadium: outfield, worn pitch (shader), stands, MultiMesh crowd,
## floodlights, sightscreen, ad boards, stumps, articulated low-poly players.
## Pitch runs along Z: bowler end z=-10, striker end z=+10. Camera behind bowler.

const PITCH_SHADER := """
shader_type spatial;
render_mode diffuse_lambert;
uniform vec4 base : source_color = vec4(0.82, 0.68, 0.44, 1.0);
uniform float wear = 0.55;
float hash(vec2 p){ return fract(sin(dot(p, vec2(127.1,311.7))) * 43758.5453); }
void fragment(){
	float n = hash(floor(UV * vec2(90.0, 260.0)));
	float foot = smoothstep(0.75, 1.0, hash(floor(UV * vec2(24.0, 70.0))));
	vec3 col = base.rgb * (0.88 + n * 0.22);
	col = mix(col, vec3(0.62, 0.5, 0.34), foot * wear);
	float crease = step(abs(UV.y - 0.08), 0.006) + step(abs(UV.y - 0.92), 0.006)
		+ step(abs(UV.x - 0.5), 0.012) * step(abs(UV.y - 0.08), 0.03);
	col = mix(col, vec3(0.95), clamp(crease, 0.0, 1.0) * 0.85);
	ALBEDO = col;
	ROUGHNESS = 0.95;
}
"""

var sun: DirectionalLight3D
var env: WorldEnvironment
var crowd: MultiMeshInstance3D
var ball: MeshInstance3D
var coin: MeshInstance3D
var batsman: Node3D
var non_striker_node: Node3D
var bowler: Node3D
var keeper: Node3D
var fielders: Array[Node3D] = []
var bat_pivot: Node3D
var trail: Trail3D  # built-in Godot 4.8 Trail3D, one pooled instance reused all match
var ball_guard: BallCollisionGuard
var bat_body: StaticBody3D
var stumps_body: StaticBody3D
var replay_cam: Camera3D
var main_cam: Camera3D
var quality := "Medium"

const FIELD_BASE := [  # x, z around the ground
	Vector2(14, 4), Vector2(-14, 4), Vector2(20, 16), Vector2(-20, 16),
	Vector2(9, -8), Vector2(-9, -8), Vector2(24, -14), Vector2(-24, -14),
	Vector2(4, 24)]

# Shared material/mesh caches: one resource per colour/shape instead of a
# fresh material+mesh per box/cylinder (fewer state changes on ARM64).
var _mat_cache := {}
var _unit_box: BoxMesh
var _unit_cyl: CylinderMesh

func _mat(c: Color, rough: float = 0.9, emission: float = 0.0) -> StandardMaterial3D:
	var key := "%s|%.2f|%.2f" % [c.to_html(), rough, emission]
	if _mat_cache.has(key):
		return _mat_cache[key]
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = rough
	if emission > 0.0:
		m.emission_enabled = true
		m.emission = c
		m.emission_energy_multiplier = emission
	_mat_cache[key] = m
	return m

func _box(parent: Node, pos: Vector3, size: Vector3, c: Color, emission: float = 0.0) -> MeshInstance3D:
	if _unit_box == null:
		_unit_box = BoxMesh.new()
		_unit_box.size = Vector3.ONE
	var mi := MeshInstance3D.new()
	mi.mesh = _unit_box
	mi.material_override = _mat(c, 0.9, emission)
	mi.scale = size
	mi.position = pos
	parent.add_child(mi)
	return mi

func _cyl(parent: Node, pos: Vector3, radius: float, height: float, c: Color) -> MeshInstance3D:
	if _unit_cyl == null:
		_unit_cyl = CylinderMesh.new()
		_unit_cyl.top_radius = 1.0
		_unit_cyl.bottom_radius = 1.0
		_unit_cyl.height = 1.0
		_unit_cyl.radial_segments = 14
	var mi := MeshInstance3D.new()
	mi.mesh = _unit_cyl
	mi.material_override = _mat(c)
	mi.scale = Vector3(radius, height, radius)
	mi.position = pos
	parent.add_child(mi)
	return mi

func build(p_quality: String = "Medium") -> void:
	quality = p_quality
	_build_environment()
	_build_ground()
	_build_stands()
	_build_crowd()
	_build_floodlights()
	_build_stumps()
	_build_ball_and_coin()
	_build_players()
	_build_cameras()

func _build_environment() -> void:
	sun = DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-52, -28, 0)
	sun.shadow_enabled = quality != "Low"
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
	sun.directional_shadow_max_distance = 65.0
	sun.light_energy = 1.15
	add_child(sun)
	env = WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color(0.35, 0.62, 0.95)
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color(0.75, 0.85, 1.0)
	e.ambient_light_energy = 0.55
	e.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	e.fog_enabled = quality == "High"
	e.fog_light_color = Color(0.7, 0.8, 0.95)
	e.fog_density = 0.004
	env.environment = e
	add_child(env)

func set_day_night(night: bool) -> void:
	var e := env.environment
	if night:
		e.background_color = Color(0.015, 0.03, 0.1)
		e.ambient_light_color = Color(0.55, 0.65, 0.9)
		e.ambient_light_energy = 0.75
		sun.light_energy = 0.85
		sun.light_color = Color(0.85, 0.9, 1.0)
		sun.rotation_degrees = Vector3(-68, 15, 0)
	else:
		e.background_color = Color(0.35, 0.62, 0.95)
		e.ambient_light_color = Color(0.75, 0.85, 1.0)
		e.ambient_light_energy = 0.55
		sun.light_energy = 1.15
		sun.light_color = Color(1, 0.97, 0.9)
		sun.rotation_degrees = Vector3(-52, -28, 0)

func _build_ground() -> void:
	# Outfield disc with mowing rings (alternating cylinders).
	for i in 6:
		var r := 46.0 - float(i) * 7.0
		var c := Color(0.07, 0.38, 0.14) if i % 2 == 0 else Color(0.09, 0.44, 0.16)
		_cyl(self, Vector3(0, -0.06 + float(i) * 0.012, 0), r, 0.1, c)
	# Boundary rope.
	var rope := MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.inner_radius = 41.6
	torus.outer_radius = 42.2
	torus.rings = 64
	torus.ring_segments = 8
	torus.material = _mat(Color(0.95, 0.9, 0.85))
	rope.mesh = torus
	rope.position.y = 0.12
	add_child(rope)
	# Pitch with wear shader.
	var pitch := MeshInstance3D.new()
	var pm := BoxMesh.new()
	pm.size = Vector3(3.05, 0.08, 20.12)
	var sh := Shader.new()
	sh.code = PITCH_SHADER
	var sm := ShaderMaterial.new()
	sm.shader = sh
	pm.material = sm
	pitch.mesh = pm
	pitch.position.y = 0.04
	add_child(pitch)
	# Ad boards around boundary.
	var board_cols := [Color(0.05, 0.25, 0.7), Color(0.85, 0.2, 0.15),
		Color(0.05, 0.55, 0.3), Color(0.95, 0.75, 0.1), Color(0.4, 0.15, 0.65)]
	for i in 28:
		var a := TAU * float(i) / 28.0
		var b := _box(self, Vector3(sin(a) * 44.5, 0.55, cos(a) * 44.5),
			Vector3(8.5, 1.1, 0.25), board_cols[i % board_cols.size()], 0.25)
		b.rotation.y = a
	# Sightscreens.
	_box(self, Vector3(0, 2.6, 47), Vector3(14, 5.2, 0.4), Color(0.06, 0.08, 0.12))
	_box(self, Vector3(0, 2.6, -47), Vector3(14, 5.2, 0.4), Color(0.06, 0.08, 0.12))

func _build_stands() -> void:
	for side in 8:
		var a := TAU * float(side) / 8.0 + PI / 8.0
		var dir := Vector3(sin(a), 0, cos(a))
		for tier in 4:
			var dist := 52.0 + float(tier) * 4.2
			var h := 2.2 + float(tier) * 2.4
			var c := Color(0.16, 0.2, 0.34).lerp(Color(0.3, 0.36, 0.55), float(tier) / 3.0)
			var seg := _box(self, dir * dist + Vector3(0, h * 0.5, 0),
				Vector3(40, h, 4.0), c)
			seg.rotation.y = a

func _build_crowd() -> void:
	var count: int = {"Low": 500, "Medium": 1400, "High": 2600}.get(quality, 1400)
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	var capsule := CapsuleMesh.new()
	capsule.radius = 0.32
	capsule.height = 1.05
	capsule.radial_segments = 6
	capsule.rings = 3
	var cm := StandardMaterial3D.new()
	cm.vertex_color_use_as_albedo = true
	cm.albedo_color = Color.WHITE
	capsule.material = cm
	mm.mesh = capsule
	mm.instance_count = count
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var palette := [Color(0.9, 0.3, 0.25), Color(0.2, 0.4, 0.9), Color(0.95, 0.85, 0.3),
		Color(0.95, 0.95, 0.95), Color(0.2, 0.75, 0.4), Color(0.95, 0.55, 0.15),
		Color(0.6, 0.3, 0.85), Color(0.25, 0.8, 0.85)]
	for i in count:
		var a := rng.randf() * TAU
		var tier := rng.randi() % 4
		var dist := 52.0 + float(tier) * 4.2 + rng.randf_range(-1.2, 1.2)
		var pos := Vector3(sin(a) * dist, 2.6 + float(tier) * 2.4, cos(a) * dist)
		var basis := Basis(Vector3.UP, a).scaled(Vector3.ONE * rng.randf_range(0.9, 1.1))
		mm.set_instance_transform(i, Transform3D(basis, pos))
		mm.set_instance_color(i, palette[rng.randi() % palette.size()])
	crowd = MultiMeshInstance3D.new()
	crowd.multimesh = mm
	crowd.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(crowd)

func _build_floodlights() -> void:
	for i in 4:
		var a := PI / 4.0 + TAU * float(i) / 4.0
		var base := Vector3(sin(a) * 58, 0, cos(a) * 58)
		_cyl(self, base + Vector3(0, 11, 0), 0.35, 22, Color(0.35, 0.38, 0.42))
		var head := _box(self, base + Vector3(0, 22.5, 0), Vector3(5.5, 2.6, 0.4),
			Color(1, 0.98, 0.9), 2.2)
		head.look_at(Vector3(0, 0, 0), Vector3.UP)

func _build_stumps() -> void:
	for end_z in [-10.06, 10.06]:
		for x in [-0.11, 0.0, 0.11]:
			_cyl(self, Vector3(x, 0.36, end_z), 0.035, 0.72, Color(0.98, 0.8, 0.15))

func _build_ball_and_coin() -> void:
	ball = MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.14
	sm.height = 0.28
	sm.radial_segments = 16
	sm.rings = 12
	sm.material = _mat(Color.WHITE, 0.45)
	ball.mesh = sm
	ball.position = Vector3(0.4, 1.4, -9.4)
	add_child(ball)
	# Built-in Trail3D (Godot 4.8): single pooled instance, emitting is
	# toggled by delivery phase from main.gd (on in flight, off otherwise).
	trail = Trail3D.new()
	trail.name = "BallTrail"
	trail.lifetime = 0.38
	trail.width = 0.22
	trail.min_section_length = 0.06
	trail.color = Color(1, 0.85, 0.25, 0.85)
	trail.material_mode = Trail3D.MATERIAL_MODE_ADD
	trail.mesh_alignment = Trail3D.MESH_ALIGNMENT_BILLBOARD
	trail.emitting = false
	ball.add_child(trail)
	# Anti-tunneling collision: bat blade + stumps as static bodies on
	# layer 2, swept by BallCollisionGuard.cast_motion_into sub-steps.
	bat_body = BallCollisionGuard.make_static_box(self,
		Vector3(0.13, 0.62, 8.92), Vector3(0.42, 1.15, 0.14), "BatBody")
	stumps_body = BallCollisionGuard.make_static_box(self,
		Vector3(0, 0.36, 10.06), Vector3(0.34, 0.72, 0.12), "StumpsBody")
	ball_guard = BallCollisionGuard.new()
	ball_guard.name = "BallCollisionGuard"
	add_child(ball_guard)
	coin = MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.85
	cm.bottom_radius = 0.85
	cm.height = 0.09
	cm.radial_segments = 32
	cm.material = _mat(Color(1, 0.82, 0.2), 0.3, 0.35)
	coin.mesh = cm
	coin.position = Vector3(0, 2.2, 0)
	coin.visible = false
	add_child(coin)

func make_player(kit: Color, trim: Color, skin: Color, with_bat: bool) -> Node3D:
	var root := Node3D.new()
	# Legs + pads
	for sx in [-0.16, 0.16]:
		_cyl(root, Vector3(sx, 0.42, 0), 0.11, 0.84, trim)
		if with_bat:
			_box(root, Vector3(sx, 0.42, 0.13), Vector3(0.2, 0.8, 0.08), Color(0.95, 0.95, 0.95))
	# Torso
	var torso := MeshInstance3D.new()
	var cap := CapsuleMesh.new()
	cap.radius = 0.27
	cap.height = 1.0
	cap.radial_segments = 12
	cap.material = _mat(kit, 0.75)
	torso.mesh = cap
	torso.position.y = 1.28
	root.add_child(torso)
	_box(root, Vector3(0, 1.32, 0.26), Vector3(0.4, 0.16, 0.04), trim)
	# Arms
	for sx in [-0.38, 0.38]:
		var arm := _cyl(root, Vector3(sx, 1.28, 0.05), 0.085, 0.72, kit)
		arm.rotation.z = 0.25 * signf(sx)
		arm.rotation.x = -0.5
	# Head + cap/helmet
	var head := MeshInstance3D.new()
	var hs := SphereMesh.new()
	hs.radius = 0.21
	hs.height = 0.42
	hs.radial_segments = 16
	hs.rings = 12
	hs.material = _mat(skin, 0.65)
	head.mesh = hs
	head.position.y = 1.98
	root.add_child(head)
	var helmet := MeshInstance3D.new()
	var hm := SphereMesh.new()
	hm.radius = 0.24
	hm.height = 0.34
	hm.radial_segments = 16
	hm.rings = 8
	hm.material = _mat(kit.darkened(0.25), 0.5)
	helmet.mesh = hm
	helmet.position.y = 2.06
	root.add_child(helmet)
	if with_bat:
		var pivot := Node3D.new()
		pivot.position = Vector3(0.42, 1.05, 0.3)
		root.add_child(pivot)
		_box(pivot, Vector3(0, -0.5, 0.08), Vector3(0.13, 0.95, 0.05), Color(0.88, 0.74, 0.5))
		_cyl(pivot, Vector3(0, 0.08, 0.08), 0.035, 0.34, Color(0.15, 0.15, 0.15))
		pivot.rotation.x = 0.5
		root.set_meta("bat_pivot", pivot)
	return root

func _build_players() -> void:
	var skins := [Color(0.62, 0.42, 0.3), Color(0.85, 0.62, 0.45), Color(0.45, 0.3, 0.2),
		Color(0.95, 0.75, 0.58)]
	batsman = make_player(Color(0.08, 0.32, 0.85), Color(1, 0.55, 0.1), skins[0], true)
	batsman.position = Vector3(0.55, 0, 9.2)
	batsman.rotation.y = PI  # face bowler/camera
	add_child(batsman)
	bat_pivot = batsman.get_meta("bat_pivot")
	non_striker_node = make_player(Color(0.08, 0.32, 0.85), Color(1, 0.55, 0.1), skins[1], true)
	non_striker_node.position = Vector3(-0.9, 0, -8.6)
	add_child(non_striker_node)
	bowler = make_player(Color(0.98, 0.8, 0.1), Color(0.05, 0.35, 0.15), skins[3], false)
	bowler.position = Vector3(0.5, 0, -13.5)
	add_child(bowler)
	keeper = make_player(Color(0.98, 0.8, 0.1), Color(0.05, 0.35, 0.15), skins[2], false)
	keeper.position = Vector3(0, -0.25, 12.4)
	keeper.rotation.y = PI
	add_child(keeper)
	for i in FIELD_BASE.size():
		var f := make_player(Color(0.98, 0.8, 0.1), Color(0.05, 0.35, 0.15),
			skins[i % skins.size()], false)
		f.position = Vector3(FIELD_BASE[i].x, 0, FIELD_BASE[i].y)
		add_child(f)
		f.look_at(Vector3(0, 0, 9), Vector3.UP)
		fielders.append(f)

func set_kits(bat_kit: Color, bat_trim: Color, field_kit: Color, field_trim: Color) -> void:
	# Recolour by rebuilding player nodes in place (cheap, once per match).
	var specs := [
		[batsman, bat_kit, bat_trim, true], [non_striker_node, bat_kit, bat_trim, true],
		[bowler, field_kit, field_trim, false], [keeper, field_kit, field_trim, false]]
	for s in specs:
		var old: Node3D = s[0]
		var fresh := make_player(s[1], s[2], Color(0.7, 0.5, 0.36), s[3])
		fresh.position = old.position
		fresh.rotation = old.rotation
		add_child(fresh)
		old.queue_free()
		if old == batsman:
			batsman = fresh
			bat_pivot = fresh.get_meta("bat_pivot")
		elif old == non_striker_node: non_striker_node = fresh
		elif old == bowler: bowler = fresh
		else: keeper = fresh
	for i in fielders.size():
		var old := fielders[i]
		var fresh := make_player(field_kit, field_trim, Color(0.7, 0.5, 0.36), false)
		fresh.position = old.position
		fresh.rotation = old.rotation
		add_child(fresh)
		old.queue_free()
		fielders[i] = fresh

## Tween fielders for tactics / adaptive gap-plugging.
func set_field(tactics: String, plug_zone: String = "") -> void:
	var scale_r: float = {"Attacking": 0.55, "Balanced": 1.0, "Boundary": 1.55}.get(tactics, 1.0)
	for i in fielders.size():
		var p: Vector2 = FIELD_BASE[i] * float(scale_r)
		if plug_zone != "" and i < 2:
			# Extra fielder into the favourite boundary zone.
			p = {"off_side": Vector2(26, 10), "leg_side": Vector2(-26, 10),
				"straight": Vector2(3, -26), "behind": Vector2(6, 26)}.get(plug_zone, p)
			if i == 1:
				p.x = -p.x * 0.4
		var tw := create_tween()
		tw.tween_property(fielders[i], "position", Vector3(p.x, 0, p.y), 0.7) \
			.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)

func _build_cameras() -> void:
	main_cam = Camera3D.new()
	main_cam.position = Vector3(0, 11.5, -23.5)
	main_cam.fov = 58.0
	add_child(main_cam)
	main_cam.look_at(Vector3(0, 0.6, 6), Vector3.UP)
	main_cam.current = true
	replay_cam = Camera3D.new()
	replay_cam.position = Vector3(17, 4.5, 16)
	replay_cam.fov = 50.0
	add_child(replay_cam)
	replay_cam.look_at(Vector3(0, 1.2, 8), Vector3.UP)

func set_ball_color(c: Color) -> void:
	(ball.mesh as SphereMesh).material = _mat(c, 0.45)
