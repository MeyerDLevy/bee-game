extends Node3D

# Attached to the Main root in main.tscn. Coordinates player spawning.

@onready var spawner: MultiplayerSpawner = $MultiplayerSpawner
@onready var players_container: Node3D = $Players

const PLAYER_SCENE_PATH := "res://scenes/player.tscn"

func _ready() -> void:
	spawner.spawn_function = _spawn_player_node
	if multiplayer.is_server():
		# As server, spawn a player for ourselves and for any future joiners.
		var nm: Node = get_node("/root/NetworkManager")
		nm.player_connected.connect(_on_peer_connected)
		nm.player_disconnected.connect(_on_peer_disconnected)
		_spawn_player_for_peer(multiplayer.get_unique_id())

func _on_peer_connected(peer_id: int) -> void:
	# Only the server spawns; the result replicates to all clients via the spawner.
	_spawn_player_for_peer(peer_id)

func _on_peer_disconnected(peer_id: int) -> void:
	var node := players_container.get_node_or_null(str(peer_id))
	if node:
		node.queue_free()

func _spawn_player_for_peer(peer_id: int) -> void:
	spawner.spawn(peer_id)

# Custom spawn function — runs on host AND every client when spawn() is called.
# We use the peer_id payload to set authority and a unique name.
func _spawn_player_node(peer_id: int) -> Node:
	var scene: PackedScene = load(PLAYER_SCENE_PATH)
	var player: Node = scene.instantiate()
	player.name = str(peer_id)
	player.set_multiplayer_authority(peer_id)
	# Place above the first ship-group node (driveable ship preferred) so the
	# player drops onto its deck. Uses group lookup so this survives rename.
	var ship := get_tree().get_first_node_in_group("ships")
	if ship is Node3D and player is Node3D:
		(player as Node3D).position = (ship as Node3D).global_position + Vector3(0, 3.0, 0)
	return player
