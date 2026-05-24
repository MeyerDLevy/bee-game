extends Node3D

const KNOCKBACK_STRENGTH := 35.0
const SWING_FORWARD_DURATION := 0.12
const SWING_RETURN_DURATION := 0.18
const IMPACT_DELAY := 0.08
const SWING_PITCH_DEG := -110.0
const UPWARD_BIAS := 0.4

@onready var hit_area: Area3D = $HitArea
@onready var rest_rotation: Vector3 = rotation
# Walk up the tree: BatonRig -> Head -> Player. We use this to identify
# self-hits (don't whack yourself) and to derive authority.
@onready var owner_player: Node3D = get_parent().get_parent()

var is_swinging := false
var already_hit: Array[Node] = []

func _ready() -> void:
	hit_area.monitoring = false

# Entry point — called by player.gd on input. Only the local (authority) player
# initiates a swing; we then broadcast to all peers so everyone sees the animation.
func swing() -> void:
	if not owner_player.is_multiplayer_authority():
		return
	_play_swing.rpc()

# Runs on every peer (including the swinger via call_local). All peers play the
# same animation locally; only the authority runs hit detection.
@rpc("authority", "reliable", "call_local")
func _play_swing() -> void:
	if is_swinging:
		return
	is_swinging = true
	already_hit.clear()
	# Only the authority needs the hit area active — they own hit detection.
	hit_area.monitoring = owner_player.is_multiplayer_authority()

	var tween := create_tween()
	tween.tween_property(self, "rotation:x", deg_to_rad(SWING_PITCH_DEG), SWING_FORWARD_DURATION)
	tween.tween_property(self, "rotation:x", rest_rotation.x, SWING_RETURN_DURATION)

	if owner_player.is_multiplayer_authority():
		await get_tree().create_timer(IMPACT_DELAY).timeout
		for body in hit_area.get_overlapping_bodies():
			_try_hit(body)

	await tween.finished
	hit_area.monitoring = false
	is_swinging = false

# Authority-only. Decide who got hit, where to send the knockback.
func _try_hit(body: Node) -> void:
	if not owner_player.is_multiplayer_authority():
		return
	if body == owner_player:
		return  # don't whack yourself
	if already_hit.has(body):
		return
	already_hit.append(body)

	var dir: Vector3 = (body.global_position - global_position).normalized()
	dir += Vector3.UP * UPWARD_BIAS
	dir = dir.normalized()
	var impulse: Vector3 = dir * KNOCKBACK_STRENGTH

	if body.is_in_group("dummies"):
		# Dummy lives in the static scene tree — its authority is the host (peer 1).
		# Route the hit there; the host applies the impulse and physics propagates.
		body.rpc_id(body.get_multiplayer_authority(), "take_hit", impulse)
	elif body.is_in_group("player"):
		# Player is authoritative on its owning peer. Tell that peer they got hit.
		body.rpc_id(body.get_multiplayer_authority(), "take_knockback", impulse)
