class_name BallCollisionGuard
extends Node3D
## Anti-tunneling guard for fast deliveries (140+ km/h = ~39-44 m/s, i.e.
## ~0.65-0.74 m per 60 Hz frame -- far more than a bat is thick).
##
## Every ball-flight step is split into sub-steps of at most MAX_STEP metres
## and each sub-step is swept with the real Godot 4.8 physics query
## PhysicsDirectSpaceState3D.cast_motion_into(parameters, result), reusing one
## PhysicsShapeQueryParameters3D, one SphereShape3D and one
## PhysicsCastMotionResult3D for the guard's whole lifetime, so the hot path
## allocates nothing. A hit clamps the ball to the contact point instead of
## letting it pass through the bat / stumps.
##
## Collision layers: bat + stumps bodies live on layer 2 ("bat_stumps");
## the ball query mask scans only that layer.

const BAT_LAYER := 2
const BALL_RADIUS := 0.14
const MAX_STEP := 0.09  # metres per sub-step; < bat thickness + ball diameter

var _params := PhysicsShapeQueryParameters3D.new()
var _result := PhysicsCastMotionResult3D.new()
var _sphere := SphereShape3D.new()

# Results of the last sweep (members, not a Dictionary, to avoid allocation).
var hit := false
var contact_point := Vector3.ZERO
var contact_fraction := 1.0  # fraction of the whole from->to segment
var sub_steps_used := 0

func _init() -> void:
	_sphere.radius = BALL_RADIUS
	_params.shape = _sphere
	_params.collision_mask = 1 << (BAT_LAYER - 1)
	_params.collide_with_bodies = true
	_params.collide_with_areas = false

## Build a static collision body (bat blade / stumps) on the bat layer.
static func make_static_box(parent: Node, pos: Vector3, size: Vector3, body_name: String) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.name = body_name
	body.collision_layer = 1 << (BAT_LAYER - 1)
	body.collision_mask = 0
	body.position = pos
	var cs := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	cs.shape = shape
	body.add_child(cs)
	parent.add_child(body)
	return body

## Sweep the ball sphere from `from` to `to`. Returns true on contact;
## contact_point / contact_fraction then describe where it stopped.
## Must be called while inside the tree (needs the physics space).
func sweep(from: Vector3, to: Vector3) -> bool:
	hit = false
	contact_fraction = 1.0
	contact_point = to
	var delta := to - from
	var dist := delta.length()
	sub_steps_used = maxi(1, int(ceil(dist / MAX_STEP)))
	if dist < 0.0001:
		return false
	var space := get_world_3d().direct_space_state
	var step := delta / float(sub_steps_used)
	_params.motion = step
	for i in sub_steps_used:
		var start := from + step * float(i)
		_params.transform = Transform3D(Basis.IDENTITY, start)
		space.cast_motion_into(_params, _result)
		if _result.safe_fraction < 1.0:
			hit = true
			var local := clampf(_result.safe_fraction, 0.0, 1.0)
			contact_point = start + step * local
			contact_fraction = (float(i) + local) / float(sub_steps_used)
			return true
	return false
