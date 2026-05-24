extends Area3D

func _ready() -> void:
	body_entered.connect(_on_body_entered)

func _on_body_entered(body: Node) -> void:
	if body.is_in_group("dummies"):
		if body.has_method("respawn"):
			body.respawn()
		else:
			body.queue_free()
	elif body.is_in_group("player"):
		if body.has_method("respawn"):
			body.respawn()
