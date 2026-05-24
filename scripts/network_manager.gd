extends Node

# Autoload. Singleton name: NetworkManager
# Phase 1 networking: localhost-only, listen-server topology, hardcoded port.

const PORT := 9999
const MAX_PEERS := 8
const LOCALHOST := "127.0.0.1"

signal server_started
signal connected_to_server
signal connection_failed
signal player_connected(peer_id: int)
signal player_disconnected(peer_id: int)
signal server_disconnected

func _ready() -> void:
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	multiplayer.connected_to_server.connect(_on_connected_ok)
	multiplayer.connection_failed.connect(_on_connection_failed)
	multiplayer.server_disconnected.connect(_on_server_disconnected)

func host_game() -> Error:
	var peer := ENetMultiplayerPeer.new()
	var err := peer.create_server(PORT, MAX_PEERS)
	if err != OK:
		push_error("Failed to host: %s" % err)
		return err
	multiplayer.multiplayer_peer = peer
	server_started.emit()
	print("[net] Hosting on port %d" % PORT)
	return OK

func join_game(address: String = LOCALHOST) -> Error:
	var peer := ENetMultiplayerPeer.new()
	var err := peer.create_client(address, PORT)
	if err != OK:
		push_error("Failed to join: %s" % err)
		return err
	multiplayer.multiplayer_peer = peer
	print("[net] Joining %s:%d" % [address, PORT])
	return OK

func disconnect_from_game() -> void:
	if multiplayer.multiplayer_peer:
		multiplayer.multiplayer_peer.close()
	multiplayer.multiplayer_peer = null

func is_host() -> bool:
	return multiplayer.multiplayer_peer != null and multiplayer.is_server()

func _on_peer_connected(peer_id: int) -> void:
	print("[net] Peer connected: %d" % peer_id)
	player_connected.emit(peer_id)

func _on_peer_disconnected(peer_id: int) -> void:
	print("[net] Peer disconnected: %d" % peer_id)
	player_disconnected.emit(peer_id)

func _on_connected_ok() -> void:
	print("[net] Connected to server as peer %d" % multiplayer.get_unique_id())
	connected_to_server.emit()

func _on_connection_failed() -> void:
	push_error("[net] Connection failed")
	connection_failed.emit()
	multiplayer.multiplayer_peer = null

func _on_server_disconnected() -> void:
	print("[net] Server disconnected")
	server_disconnected.emit()
	multiplayer.multiplayer_peer = null
