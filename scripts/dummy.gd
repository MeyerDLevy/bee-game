extends RigidBody3D

# Two-state networked dummy:
#  - net_frozen=true: client computes position from the local carrier ship's
#    transform (deterministic, smooth, no sync cost on position).
#  - net_frozen=false: client dead-reckons from net_position + net_velocity
#    (same pattern as the player).
# Host is authoritative; only the host's _physics_process advances real physics.

@export var net_frozen: bool = true
@export var net_position: Vector3
@export var net_velocity: Vector3
@export var net_rotation: Vector3
@export var net_angular_velocity: Vector3

var spawn_local_position: Vector3
var spawn_local_basis: Basis
var carrier: Node3D = null

const POS_CORRECTION := 0.15
const ROT_CORRECTION := 0.2

func _ready() -> void:
	spawn_local_position = position
	spawn_local_basis = transform.basis
	# Search up for a parent in the "ships" group — works for both moving
	# (AnimatableBody3D driveable ships) and static (StaticBody3D platforms).
	var p := get_parent()
	while p and not p.is_in_group("ships"):
		p = p.get_parent()
	if p is Node3D:
		carrier = p as Node3D
	freeze_mode = FREEZE_MODE_KINEMATIC
	freeze = true
	add_to_group("dummies")
	if is_multiplayer_authority():
		net_position = global_position
		net_velocity = Vector3.ZERO
		net_frozen = true

func _physics_process(delta: float) -> void:
	if is_multiplayer_authority():
		# Host owns physics. When frozen, glue to the carrier in local space.
		if freeze and carrier:
			var local_pose := Transform3D(spawn_local_basis, spawn_local_position)
			global_transform = carrier.global_transform * local_pose
		# Publish state to clients each tick.
		net_frozen = freeze
		net_position = global_position
		net_rotation = global_transform.basis.get_euler()
		if freeze:
			net_velocity = Vector3.ZERO
			net_angular_velocity = Vector3.ZERO
		else:
			net_velocity = linear_velocity
			net_angular_velocity = angular_velocity
	else:
		# Clients keep the body kinematic and drive its transform manually.
		freeze = true
		freeze_mode = FREEZE_MODE_KINEMATIC
		if net_frozen and carrier:
			# Deterministic parent tracking — uses LOCAL ship transform (smooth)
			# rather than synced net position (would jitter).
			var local_pose := Transform3D(spawn_local_basis, spawn_local_position)
			global_transform = carrier.global_transform * local_pose
		else:
			# Dead reckon position from authoritative net state.
			global_position += net_velocity * delta
			global_position += (net_position - global_position) * POS_CORRECTION
			# Dead reckon rotation: extrapolate from angular velocity, then
			# correct toward authoritative euler via shortest-path lerp.
			var euler: Vector3 = rotation + net_angular_velocity * delta
			rotation = Vector3(
				lerp_angle(euler.x, net_rotation.x, ROT_CORRECTION),
				lerp_angle(euler.y, net_rotation.y, ROT_CORRECTION),
				lerp_angle(euler.z, net_rotation.z, ROT_CORRECTION)
			)

# RPC entry point for incoming hits — invoked via baton.gd's _try_hit.
@rpc("any_peer", "reliable")
func take_hit(impulse: Vector3) -> void:
	if not is_multiplayer_authority():
		return
	freeze = false
	sleeping = false
	apply_central_impulse(impulse)

func respawn() -> void:
	if not is_multiplayer_authority():
		return
	linear_velocity = Vector3.ZERO
	angular_velocity = Vector3.ZERO
	freeze_mode = FREEZE_MODE_KINEMATIC
	freeze = true
	sleeping = true
	if carrier:
		var local_pose := Transform3D(spawn_local_basis, spawn_local_position)
		global_transform = carrier.global_transform * local_pose
	else:
		transform = Transform3D(spawn_local_basis, spawn_local_position)
