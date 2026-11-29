extends RefCounted
class_name ChomuResidencyBudget

## Partial: plans resident mip levels; Godot exposes no texture streaming hooks.
## Resident levels run from the selected top mip through mip_count - 1.
## If the budget cannot hold the coarsest mips, returns that minimum plan.

class TextureEntry:
	var id: String
	var base_bytes: int
	var mip_count: int
	var importance: float
	var screen_size: float = 1.0
	var distance: float = 1.0
	var current_mip: int = 0

	func _init(p_id: String, p_base: int, p_mips: int, p_imp: float) -> void:
		id = p_id
		base_bytes = maxi(p_base, 0)
		mip_count = maxi(p_mips, 1)
		importance = p_imp

	func get_priority() -> float:
		return screen_size * importance / maxf(distance, 0.01)

	func get_bytes_for_mip(level: int) -> int:
		# Fractional bytes are truncated independently for each mip.
		return int(float(base_bytes) / pow(4.0, float(level)))

	func get_total_bytes_resident(top_mip: int) -> int:
		var total: int = 0
		for level in range(clampi(top_mip, 0, mip_count - 1), mip_count):
			total += get_bytes_for_mip(level)
		return total

var _budget_bytes: int
var _textures: Dictionary = {} # String -> TextureEntry

func _init(p_budget_bytes: int) -> void:
	_budget_bytes = maxi(p_budget_bytes, 0)

## Adding an existing ID replaces its entry, including its view values.
func add(p_id: String, p_base_bytes: int, p_mip_count: int, p_importance: float) -> void:
	_textures[p_id] = TextureEntry.new(p_id, p_base_bytes, p_mip_count, p_importance)

func update_view(p_id: String, p_screen_size: float, p_distance: float) -> void:
	var tex: TextureEntry = _textures.get(p_id)
	if tex != null:
		tex.screen_size = p_screen_size
		tex.distance = p_distance

## Unknown IDs have zero priority.
func priority(p_id: String) -> float:
	var tex: TextureEntry = _textures.get(p_id)
	return tex.get_priority() if tex != null else 0.0

func plan() -> Dictionary:
	var plan_results: Dictionary = {}
	var resident_bytes: int = 0
	for texture_id in _textures:
		var tex: TextureEntry = _textures[texture_id]
		tex.current_mip = 0
		plan_results[texture_id] = 0
		resident_bytes += tex.get_total_bytes_resident(0)

	while resident_bytes > _budget_bytes:
		var worst_tex: TextureEntry = null
		for texture_id in _textures:
			var tex: TextureEntry = _textures[texture_id]
			if tex.current_mip >= tex.mip_count - 1:
				continue
			# Equal priorities keep insertion order for deterministic plans.
			if worst_tex == null or tex.get_priority() < worst_tex.get_priority():
				worst_tex = tex
		if worst_tex == null:
			break
		# Dropping the top mip leaves all coarser resident mips intact.
		resident_bytes -= worst_tex.get_bytes_for_mip(worst_tex.current_mip)
		worst_tex.current_mip += 1
		plan_results[worst_tex.id] = worst_tex.current_mip
	return plan_results

func _calculate_total_bytes(p_plan: Dictionary) -> int:
	var total: int = 0
	for texture_id in p_plan:
		var tex: TextureEntry = _textures.get(texture_id)
		if tex != null:
			var top_mip: int = p_plan[texture_id]
			total += tex.get_total_bytes_resident(top_mip)
	return total

func total_bytes(p_plan: Dictionary) -> int:
	return _calculate_total_bytes(p_plan)
