extends StaticBody3D
## Decorative upstairs door that never opens.

func _ready() -> void:
	collision_mask = 0
	set_meta("interact", self)

func get_prompt() -> String:
	return "Darwaza (jam)"

func interact(_player: Node3D) -> void:
	Game.play_3d("res://assets/audio/locked.ogg", global_position, -2.0, 0.7)
	if Game.hud:
		Game.hud.subtitle("Yeh darwaza jam hai... andar se kuch khuracha raha hai.", 2.5)
