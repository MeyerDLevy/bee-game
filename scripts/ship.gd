extends AnimatableBody3D

# Each ship instance defines its own orbit. Configure via inspector or .tscn.
@export var orbit_center: Vector3 = Vector3.ZERO
@export var orbit_radius: float = 18.0
@export var orbit_angular_speed: float = 0.25  # rad/s; sign = orbit direction
@export var orbit_start_angle: float = 0.0      # rad; where on the circle we begin
@export var spin_speed: float = 0.0             # rad/s around Y

# AUTHORITATIVE state — synced from server to clients via MultiplayerSynchronizer.
# These advance on the authority only; clients receive them via sync packets.
@export var net_orbit_angle: float = 0.0
@export var net_spin_angle: float = 0.0

# VISUAL state — what we actually render. On the authority this just mirrors
# net_*. On the client we advance it locally each tick (smooth) and slowly
# correct toward net_* (which jumps when packets arrive).
var visual_orbit_angle: float = 0.0
var visual_spin_angle: float = 0.0

# How aggressively the client snaps toward the authoritative angle.
# Low = smoother but more lag behind authority. High = snappier but jittery.
const CORRECTION_RATE := 4.0  # 1/sec — ~25% of error closed per second
const SNAP_THRESHOLD := 0.5    # rad — beyond this, snap rather than lerp

func _ready() -> void:
	sync_to_physics = true
	net_orbit_angle = orbit_start_angle
	net_spin_angle = 0.0
	visual_orbit_angle = orbit_start_angle
	visual_spin_angle = 0.0
	add_to_group("ships")

func _physics_process(delta: float) -> void:
	if is_multiplayer_authority():
		# Authority drives the net state. Visual just mirrors it.
		net_orbit_angle += orbit_angular_speed * delta
		net_spin_angle += spin_speed * delta
		visual_orbit_angle = net_orbit_angle
		visual_spin_angle = net_spin_angle
	else:
		# Client: advance locally so motion is smooth between packets...
		visual_orbit_angle += orbit_angular_speed * delta
		visual_spin_angle += spin_speed * delta
		# ...then gently correct toward the synced authoritative values.
		var orbit_err: float = net_orbit_angle - visual_orbit_angle
		var spin_err: float = net_spin_angle - visual_spin_angle
		if absf(orbit_err) > SNAP_THRESHOLD:
			visual_orbit_angle = net_orbit_angle  # too far off — snap
		else:
			visual_orbit_angle += orbit_err * CORRECTION_RATE * delta
		if absf(spin_err) > SNAP_THRESHOLD:
			visual_spin_angle = net_spin_angle
		else:
			visual_spin_angle += spin_err * CORRECTION_RATE * delta
	_apply_transform()

func _apply_transform() -> void:
	global_position = orbit_center + Vector3(
		cos(visual_orbit_angle) * orbit_radius,
		0.0,
		sin(visual_orbit_angle) * orbit_radius
	)
	rotation = Vector3(0.0, visual_spin_angle, 0.0)
