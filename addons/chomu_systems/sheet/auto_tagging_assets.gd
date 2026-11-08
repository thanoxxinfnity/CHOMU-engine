extends RefCounted
class_name ChomuAutoTaggingAssets

## ChomuAutoTaggingAssets (S-62) provides a data-driven system for automatically 
## assigning tags to assets based on their properties, paths, or metadata.
## This is used in production pipelines to categorize assets for AI, 
## audio systems, or gameplay logic without manual tagging.

## Configuration for a specific tagging rule.
class TagRule:
	var tag: String = ""
	var pattern: String = "" # Regex or substring pattern for path/name
	var property_checks: Dictionary = {} # { "property_name": expected_value }
	var weight: float = 1.0 # Priority weight for overlapping rules

	func _init(_tag: String = "", _pattern: String = "", _props: Dictionary = {}, _weight: float = 1.0):
		tag = _tag
		pattern = _pattern
		property_checks = _props
		weight = _weight

	func to_dict() -> Dictionary:
		return {
			"tag": tag,
			"pattern": pattern,
			"property_checks": property_checks,
			"weight": weight
		}

	static func from_dict(d: Dictionary) -> TagRule:
		return TagRule.new(
			d.get("tag", ""),
			d.get("pattern", ""),
			d.get("property_checks", {}),
			d.get("weight", 1.0)
		)

var _rules: Array[TagRule] = []
var _asset_tags: Dictionary = {} # { asset_path: Array[String] }
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()

## Initializes the system with an optional seed for deterministic tie-breaking.
func _init(seed_val: int = 12345):
	_rng.seed = seed_val

## Adds a tagging rule to the system.
func add_rule(rule: TagRule) -> void:
	_rules.append(rule)

## Processes an asset and assigns tags based on the registered rules.
## @param asset_path: The resource path of the asset.
## @param properties: A dictionary of properties to check (e.g., file size, type, custom metadata).
## @return: The list of tags assigned to this asset.
func tag_asset(asset_path: String, properties: Dictionary = {}) -> Array[String]:
	var matched_tags: Array[String] = []
	var weights: Dictionary = {} # { tag: total_weight }

	for rule in _rules:
		var is_match := true
		
		# 1. Path/Pattern Match
		if rule.pattern != "" and not asset_path.contains(rule.pattern):
			is_match = false
		
		# 2. Property Match
		if is_match:
			for prop_name in rule.property_checks:
				var expected = rule.property_checks[prop_name]
				if not properties.has(prop_name) or properties[prop_name] != expected:
					is_match = false
					break
		
		if is_match:
			matched_tags.append(rule.tag)
			weights[rule.tag] = weights.get(rule.tag, 0.0) + rule.weight

	# Deduplicate and sort by weight (descending)
	var unique_tags: Array[String] = []
	for t in matched_tags:
		if not t in unique_tags:
			unique_tags.append(t)
	
	unique_tags.sort_custom(func(a, b): 
		var wa = weights.get(a, 0.0)
		var wb = weights.get(b, 0.0)
		if wa != wb:
			return wa > wb
		return a < b # Deterministic tie-break
	)

	_asset_tags[asset_path] = unique_tags
	return unique_tags

## Returns the tags currently assigned to an asset.
func get_tags_for_asset(asset_path: String) -> Array[String]:
	return _asset_tags.get(asset_path, [])

## Serializes the current state (rules and assigned tags) to a Dictionary.
func save_state() -> Dictionary:
	var rules_data: Array[Dictionary] = []
	for r in _rules:
		rules_data.append(r.to_dict())
	
	return {
		"rules": rules_data,
		"asset_tags": _asset_tags,
		"seed": _rng.seed
	}

## Restores the state from a Dictionary.
func load_state(data: Dictionary) -> void:
	_rng.seed = data.get("seed", 12345)
	_asset_tags = data.get("asset_tags", {})
	
	_rules.clear()
	var rules_data = data.get("rules", [])
	for rd in rules_data:
		_rules.append(TagRule.from_dict(rd))

## Clears all assigned tags.
func clear_tags() -> void:
	_asset_tags.clear()
