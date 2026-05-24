extends Node3D

# Steering wheel. Authority-side state mutation goes through _apply_* helpers;
# remote peers RPC the authority, local-authority calls apply directly (no RPC).
# Avoids the self-rpc_id behavior ambiguity that bit us before.

const MAX_ANGLE := PI
const MOUSE_SENSITIVITY := 0.008
const DECAY_RATE := 8.0  # 1/sec — wheel returns to center when released

@export var current_angle: float = 0.0
@export var grabbed_by_peer: int = 0

@onready var wheel_mesh: Node3D = $WheelMesh
@onready var knob: MeshInstance3D = $WheelMesh/Knob

var _highlight_material: StandardMaterial3D

func _ready() -> void:
	add_to_group("grabbable")
	_highlight_material = _make_highlight_material()

func _process(_delta: float) -> void:
	wheel_mesh.rotation.z = current_angle

func _physics_process(delta: float) -> void:
	# Host-only: spin back to center when not held (relative-control feel).
	if not is_multiplayer_authority():
		return
	if grabbed_by_peer == 0 and absf(current_angle) > 0.001:
		current_angle = move_toward(current_angle, 0.0, DECAY_RATE * absf(current_angle) * delta)

# Toggle a yellow emissive overlay on the knob to indicate hover/grab.
func set_highlighted(on: bool) -> void:
	if knob:
		knob.material_override = _highlight_material if on else null

static func _make_highlight_material() -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(1.0, 0.85, 0.2)
	mat.emission_enabled = true
	mat.emission = Color(1.0, 0.85, 0.2)
	mat.emission_energy_multiplier = 0.8
	return mat

# --- Public surface called by player.gd ---

func request_grab_from(peer_id: int) -> void:
	if get_multiplayer_authority() == multiplayer.get_unique_id():
		_apply_grab(peer_id)
	else:
		_net_request_grab.rpc_id(get_multiplayer_authority(), peer_id)

func release_from(peer_id: int) -> void:
	if get_multiplayer_authority() == multiplayer.get_unique_id():
		_apply_release(peer_id)
	else:
		_net_release.rpc_id(get_multiplayer_authority(), peer_id)

func apply_local_mouse(mouse_delta: Vector2) -> void:
	var amount: float = mouse_delta.x * MOUSE_SENSITIVITY
	var my_id := multiplayer.get_unique_id()
	if get_multiplayer_authority() == my_id:
		_apply_delta(my_id, amount)
	else:
		_net_apply_delta.rpc_id(get_multiplayer_authority(), my_id, amount)

# --- Authoritative state mutation (called on host only) ---

func _apply_grab(peer_id: int) -> void:
	if grabbed_by_peer != 0 and grabbed_by_peer != peer_id:
		return
	grabbed_by_peer = peer_id

func _apply_release(peer_id: int) -> void:
	if grabbed_by_peer == peer_id:
		grabbed_by_peer = 0

func _apply_delta(peer_id: int, amount: float) -> void:
	if peer_id != grabbed_by_peer:
		return
	current_angle = clampf(current_angle + amount, -MAX_ANGLE, MAX_ANGLE)

# --- RPC entry points (only used by NON-authority peers) ---

@rpc("any_peer", "reliable")
func _net_request_grab(peer_id: int) -> void:
	if is_multiplayer_authority():
		_apply_grab(peer_id)

@rpc("any_peer", "reliable")
func _net_release(peer_id: int) -> void:
	if is_multiplayer_authority():
		_apply_release(peer_id)

@rpc("any_peer", "reliable")
func _net_apply_delta(peer_id: int, amount: float) -> void:
	if is_multiplayer_authority():
		_apply_delta(peer_id, amount)
