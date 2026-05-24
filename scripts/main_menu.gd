extends Control

@onready var host_button: Button = $Panel/VBoxContainer/HostButton
@onready var join_button: Button = $Panel/VBoxContainer/JoinButton
@onready var status_label: Label = $Panel/VBoxContainer/StatusLabel
# Resolve the autoload at runtime to dodge the editor's stale parser cache
# (autoloads added via direct project.godot edits aren't seen by the GDScript
# analyzer until an editor restart).
@onready var nm: Node = get_node("/root/NetworkManager")

func _ready() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	host_button.pressed.connect(_on_host_pressed)
	join_button.pressed.connect(_on_join_pressed)
	nm.connected_to_server.connect(_on_connected)
	nm.connection_failed.connect(_on_connection_failed)
	status_label.text = "Idle"

func _on_host_pressed() -> void:
	status_label.text = "Hosting..."
	if nm.host_game() == OK:
		_go_to_game()
	else:
		status_label.text = "Failed to host"

func _on_join_pressed() -> void:
	status_label.text = "Connecting..."
	host_button.disabled = true
	join_button.disabled = true
	if nm.join_game() != OK:
		status_label.text = "Failed to connect"
		host_button.disabled = false
		join_button.disabled = false

func _on_connected() -> void:
	_go_to_game()

func _on_connection_failed() -> void:
	status_label.text = "Connection failed"
	host_button.disabled = false
	join_button.disabled = false

func _go_to_game() -> void:
	get_tree().change_scene_to_file("res://scenes/main.tscn")
