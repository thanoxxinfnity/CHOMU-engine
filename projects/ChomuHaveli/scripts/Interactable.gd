extends StaticBody3D
## Generic interactable (tijori, shrine diya, tulsi ritual). The level supplies the prompt + action.

var prompt_fn: Callable
var action_fn: Callable
var size := Vector3(0.6, 0.6, 0.6)
var solid := false

func _ready() -> void:
	collision_layer = Game.L_PICKUP | (Game.L_WORLD if solid else 0)
	collision_mask = 0
	set_meta("interact", self)
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = size
	cs.shape = bs
	cs.position.y = size.y * 0.5
	add_child(cs)

func get_prompt() -> String:
	return prompt_fn.call() if prompt_fn.is_valid() else ""

func interact(player: Node3D) -> void:
	if action_fn.is_valid():
		action_fn.call(player)
