extends Node3D
## Demo "game" scene loaded by the CHoMU Loading Screen.
func _ready() -> void:
	print("DEMO_GAME_READY t=", Time.get_ticks_msec())

func _process(delta: float) -> void:
	$Pivot.rotate_y(delta * 0.8)
