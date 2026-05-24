extends AnimatableBody3D

# Player-driveable hover platform. Three helm controls:
#  - Wheel:      mouse-X → yaw rate
#  - LeverAlt:   mouse-Y → vertical acceleration
#  - LeverThr:   mouse-Y → forward acceleration (in ship's local -Z direction)

# Tuning knobs.
@export var yaw_rate_scale: float = 0.6
@export var vert_accel_scale: float = 25.0
@export var fwd_accel_scale: float = 25.0
@export var vert_drag: float = 0.5
@export var horiz_drag: float = 0.5

# Network-synced state (host → clients).
@export var net_position: Vector3
@export var net_rotation: Vector3
@export var net_linear_velocity: Vector3
@export var net_yaw_velocity: float = 0.0

const POS_CORRECTION := 0.12
const ROT_CORRECTION := 0.25
const SNAP_DIST := 5.0

# Authoritative motion state — held in the script, NOT read back from
# global_position. AnimatableBody3D + sync_to_physics silently ignores
# read-after-write on global_position within the same physics frame, so we
# have to maintain our own position state (same trick the orbital ship used
# with its orbit_angle scalar).
var sim_position: Vector3 = Vector3.ZERO
var sim_yaw: float = 0.0
var linear_velocity_world: Vector3 = Vector3.ZERO
var yaw_velocity: float = 0.0

@onready var wheel: Node3D = $Wheel
@onready var lever_alt: Node3D = $LeverAlt
@onready var lever_thr: Node3D = $LeverThr

func _ready() -> void:
	# Leave sync_to_physics off — it was silently dropping our global_position
	# writes (confirmed by diagnostic: sim_position advanced but global_position
	# read back as 0 every frame). Without it, direct transform assignment works.
	# Trade-off: CharacterBody3D's moving-platform velocity inference uses the
	# transform delta per frame either way, so passengers should still ride.
	sync_to_physics = false
	add_to_group("ships")
	sim_position = global_position
	sim_yaw = rotation.y
	net_position = sim_position
	net_rotation = Vector3(0.0, sim_yaw, 0.0)

func _physics_process(delta: float) -> void:
	if is_multiplayer_authority():
		# Read helm inputs.
		yaw_velocity = wheel.current_angle * yaw_rate_scale
		var vert_accel: float = lever_alt.current_angle * vert_accel_scale
		var fwd_accel: float = lever_thr.current_angle * fwd_accel_scale

		# Forward direction in world space — use sim_yaw, not global_transform
		# (which is whatever sync_to_physics decided this frame).
		var local_forward: Vector3 = Vector3(-sin(sim_yaw), 0.0, -cos(sim_yaw))
		var accel_vec: Vector3 = local_forward * fwd_accel + Vector3(0.0, vert_accel, 0.0)
		linear_velocity_world += accel_vec * delta

		# Exponential drag — explicit Vector3 reconstruction.
		var horiz_factor: float = pow(horiz_drag, delta)
		var vert_factor: float = pow(vert_drag, delta)
		linear_velocity_world = Vector3(
			linear_velocity_world.x * horiz_factor,
			linear_velocity_world.y * vert_factor,
			linear_velocity_world.z * horiz_factor
		)

		# Advance our own state, then push as a full Transform3D assignment.
		sim_position += linear_velocity_world * delta
		sim_yaw += yaw_velocity * delta
		transform = Transform3D(Basis.from_euler(Vector3(0.0, sim_yaw, 0.0)), sim_position)

		net_position = sim_position
		net_rotation = Vector3(0.0, sim_yaw, 0.0)
		net_linear_velocity = linear_velocity_world
		net_yaw_velocity = yaw_velocity

		# Diagnostic — fires on any meaningful input or motion.
		if absf(vert_accel) > 0.05 or absf(fwd_accel) > 0.05 or linear_velocity_world.length() > 0.05 or absf(yaw_velocity) > 0.01:
			print("[ship] sim=(%.2f, %.2f, %.2f) gp=(%.2f, %.2f, %.2f) yaw=%.2f vel=(%.2f, %.2f, %.2f)" % [
				sim_position.x, sim_position.y, sim_position.z,
				global_position.x, global_position.y, global_position.z,
				sim_yaw,
				linear_velocity_world.x, linear_velocity_world.y, linear_velocity_world.z
			])
	else:
		# Client dead-reckoning: maintain sim_position locally; correct slowly.
		sim_position += net_linear_velocity * delta
		var pos_err: Vector3 = net_position - sim_position
		if pos_err.length() > SNAP_DIST:
			sim_position = net_position
		else:
			sim_position += pos_err * POS_CORRECTION

		sim_yaw += net_yaw_velocity * delta
		sim_yaw = lerp_angle(sim_yaw, net_rotation.y, ROT_CORRECTION)

		transform = Transform3D(Basis.from_euler(Vector3(0.0, sim_yaw, 0.0)), sim_position)
