extends CharacterBody3D

const MOVE_SPEED := 6.0
const JUMP_VELOCITY := 5.5
const GRAVITY := 18.0
const MOUSE_SENS := 0.0025

# Smoothing rate for remote players.
const SMOOTH_RATE := 18.0
const SNAP_DIST := 3.0

# Reach + collision mask for the grab-interaction raycast.
const REACH_DIST := 3.0
const INTERACTABLE_MASK := 8  # Godot Layer 4 — wheel/lever GrabZones only.

@onready var head: Node3D = $Head
@onready var baton_rig: Node3D = $Head/BatonRig
@onready var camera: Camera3D = $Head/Camera3D

var spawn_position: Vector3
var home_ship: Node3D = null

# Currently-held control (wheel or lever), null if none. While set, mouse motion
# routes to the control's apply_local_mouse and we skip walking input.
var grabbing: Node3D = null
# Updated each tick from a forward raycast — the control currently under the crosshair.
var hover_target: Node3D = null
# Tracks who's currently visually highlighted so we can toggle on change.
var _last_highlighted: Node3D = null

# Synced authoritative state — same dead-reckoning pattern as before.
@export var net_position: Vector3
@export var net_velocity: Vector3
@export var net_rotation: Vector3
@export var net_head_rotation: Vector3

const POS_CORRECTION := 0.12
const ROT_CORRECTION := 0.25

func _ready() -> void:
	spawn_position = global_position
	add_to_group("player")
	net_position = position
	net_rotation = rotation
	net_head_rotation = head.rotation
	var is_local := is_multiplayer_authority()
	camera.current = is_local
	if is_local:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		$MeshInstance3D.visible = false
	call_deferred("_find_home_ship")

func _find_home_ship() -> void:
	var ships := get_tree().get_nodes_in_group("ships")
	if ships.size() > 0:
		home_ship = ships[0]

func _unhandled_input(event: InputEvent) -> void:
	if not is_multiplayer_authority():
		return

	# Mouse motion: route to grabbed control while holding; otherwise rotate camera.
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		if grabbing != null:
			grabbing.apply_local_mouse(event.relative)
		else:
			rotate_y(-event.relative.x * MOUSE_SENS)
			head.rotate_x(-event.relative.y * MOUSE_SENS)
			head.rotation.x = clamp(head.rotation.x, deg_to_rad(-85.0), deg_to_rad(85.0))
		return

	if event.is_action_pressed("ui_cancel"):
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		return
	if event is InputEventMouseButton and event.pressed and Input.mouse_mode == Input.MOUSE_MODE_VISIBLE:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		return

	# Swing action — contextual: grab if hovering a control, swing baton otherwise.
	if event.is_action_pressed("swing"):
		if grabbing != null:
			pass  # we're already mid-grab; nothing to do on additional press
		elif hover_target != null:
			_start_grab(hover_target)
		else:
			baton_rig.swing()
	elif event.is_action_released("swing"):
		if grabbing != null:
			_end_grab()

func _start_grab(target: Node3D) -> void:
	print("[player] start_grab on: ", target.name, " (path=", target.get_path(), ")")
	grabbing = target
	target.request_grab_from(multiplayer.get_unique_id())

func _end_grab() -> void:
	if grabbing == null:
		return
	grabbing.release_from(multiplayer.get_unique_id())
	grabbing = null

func _find_hover_target() -> Node3D:
	if camera == null:
		return null
	var origin: Vector3 = camera.global_position
	var direction: Vector3 = -camera.global_transform.basis.z
	var space := get_world_3d().direct_space_state
	var query := PhysicsRayQueryParameters3D.create(
		origin,
		origin + direction * REACH_DIST,
		INTERACTABLE_MASK
	)
	var result := space.intersect_ray(query)
	if result.is_empty():
		return null
	var hit: Node = result["collider"]
	while hit != null:
		if hit.is_in_group("grabbable"):
			return hit as Node3D
		hit = hit.get_parent()
	return null

func _physics_process(delta: float) -> void:
	if not is_multiplayer_authority():
		# Remote player — dead reckoning (unchanged).
		position += net_velocity * delta
		var pos_error: Vector3 = net_position - position
		if pos_error.length() > SNAP_DIST:
			position = net_position
		else:
			position += pos_error * POS_CORRECTION
		rotation = _lerp_euler(rotation, net_rotation, ROT_CORRECTION)
		head.rotation = _lerp_euler(head.rotation, net_head_rotation, ROT_CORRECTION)
		return

	# Authority: update hover target each frame from a forward raycast.
	hover_target = _find_hover_target()
	# Highlight whichever is "active": the currently-grabbed control if any,
	# otherwise whatever the crosshair is on.
	var should_highlight: Node3D = grabbing if grabbing != null else hover_target
	if should_highlight != _last_highlighted:
		if _last_highlighted != null and _last_highlighted.has_method("set_highlighted"):
			_last_highlighted.set_highlighted(false)
		if should_highlight != null and should_highlight.has_method("set_highlighted"):
			should_highlight.set_highlighted(true)
		_last_highlighted = should_highlight

	# Platform angular velocity → rotate with the deck.
	if is_on_floor():
		var pav := get_platform_angular_velocity()
		if absf(pav.y) > 0.0001:
			rotate_y(pav.y * delta)

	# Gravity
	if not is_on_floor():
		velocity.y -= GRAVITY * delta

	# Jump (disabled while grabbing).
	if grabbing == null and Input.is_action_just_pressed("jump") and is_on_floor():
		velocity.y = JUMP_VELOCITY
		var pv := get_platform_velocity()
		velocity.x += pv.x
		velocity.z += pv.z

	# WASD input — zero if currently piloting (stay put at the helm).
	var input_dir := Vector2.ZERO
	if grabbing == null:
		input_dir = Vector2(
			Input.get_action_strength("move_right") - Input.get_action_strength("move_left"),
			Input.get_action_strength("move_back") - Input.get_action_strength("move_forward")
		)
	var direction := (transform.basis * Vector3(input_dir.x, 0.0, input_dir.y)).normalized()
	var target_vx: float = direction.x * MOVE_SPEED
	var target_vz: float = direction.z * MOVE_SPEED

	if is_on_floor():
		velocity.x = target_vx
		velocity.z = target_vz
	else:
		const AIR_ACCEL := 8.0
		if direction.length() > 0.01:
			velocity.x = move_toward(velocity.x, target_vx, AIR_ACCEL * delta)
			velocity.z = move_toward(velocity.z, target_vz, AIR_ACCEL * delta)

	move_and_slide()

	# Publish authoritative state.
	net_position = position
	net_velocity = velocity
	net_rotation = rotation
	net_head_rotation = head.rotation

func _lerp_euler(from: Vector3, to: Vector3, t: float) -> Vector3:
	return Vector3(
		lerp_angle(from.x, to.x, t),
		lerp_angle(from.y, to.y, t),
		lerp_angle(from.z, to.z, t)
	)

func respawn() -> void:
	if not is_multiplayer_authority():
		return
	if home_ship and is_instance_valid(home_ship):
		global_position = home_ship.global_position + Vector3(0, 3.0, 0)
	else:
		global_position = spawn_position
	velocity = Vector3.ZERO
	net_position = position

@rpc("any_peer", "reliable")
func take_knockback(impulse: Vector3) -> void:
	if not is_multiplayer_authority():
		return
	const KNOCKBACK_SCALE := 0.12
	velocity += impulse * KNOCKBACK_SCALE
	if velocity.y < 3.0:
		velocity.y = 3.0
