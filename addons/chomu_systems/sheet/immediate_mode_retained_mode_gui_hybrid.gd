extends RefCounted
class_name ChomuImmediateModeRetainedModeGuiHybrid

## S-100: Immediate Mode / Retained Mode GUI Hybrid
## This system implements a hybrid GUI architecture. 
## Retained Mode: Persistent elements (windows, buttons) stored in a state tree.
## Immediate Mode: Transient elements (debug overlays, tooltips) defined per-frame.
## The system manages layout, focus, and interaction state without requiring 
## a physical SceneTree for its core logic, making it headless-testable.

class ElementConfig:
	var id: String = ""
	var type: String = "panel" # "panel", "button", "slider", "label"
	var rect: Rect2 = Rect2(0, 0, 100, 20)
	var text: String = ""
	var value: float = 0.0
	var visible: bool = true
	var enabled: bool = true

class ElementState:
	var id: String = ""
	var is_hovered: bool = false
	var is_pressed: bool = false
	var focus_index: int = -1

## Main Hybrid GUI Controller
## Handles the lifecycle of both retained and immediate elements.
## Mobile-first: uses flat arrays and minimal allocations.
## Deterministic: uses a seeded RNG for any internal layout jitter or IDs.

var _rng := RandomNumberGenerator.new()
var _retained_elements: Dictionary = {} # id -> ElementConfig
var _element_states: Dictionary = {} # id -> ElementState
var _immediate_buffer: Array[ElementConfig] = []
var _focused_id: String = ""
var _mouse_pos: Vector2 = Vector2.ZERO

## Initializes the GUI system.
func _init(seed_val: int = 12345) -> void:
	_rng.seed = seed_val

## --- Retained Mode API ---

## Adds or updates a persistent GUI element.
func upsert_retained(config: ElementConfig) -> void:
	_retained_elements[config.id] = config
	if not _element_states.has(config.id):
		var state := ElementState.new()
		state.id = config.id
		_element_states[config.id] = state

## Removes a persistent GUI element.
func remove_retained(id: String) -> void:
	_retained_elements.erase(id)
	_element_states.erase(id)
	if _focused_id == id:
		_focused_id = ""

## --- Immediate Mode API ---

## Submits a transient element to be processed this frame.
## These are cleared at the end of the update cycle.
func submit_immediate(config: ElementConfig) -> void:
	_immediate_buffer.append(config)

## --- Interaction & Logic ---

## Updates the GUI state based on input.
## Returns a list of interaction events (e.g., button clicks).
func update(mouse_pos: Vector2, mouse_down: bool, focus_id: String) -> Array:
	_mouse_pos = mouse_pos
	_focused_id = focus_id
	var events: Array = []
	
	# Process Retained then Immediate (Immediate overlays Retained)
	var all_elements: Array = []
	for cfg in _retained_elements.values():
		all_elements.append(cfg)
	all_elements.append_array(_immediate_buffer)
	
	# Interaction pass (reverse order for top-most first)
	var top_element_id: String = ""
	
	# First pass: Determine which element is on top and update hover states
	for i in range(all_elements.size() - 1, -1, -1):
		var cfg := all_elements[i] as ElementConfig
		if not cfg.visible or not cfg.enabled:
			continue
			
		var state: ElementState = _get_or_create_state(cfg.id)
		var is_inside: bool = cfg.rect.has_point(_mouse_pos)
		
		# Only the top-most element that contains the mouse is "hovered"
		if is_inside and top_element_id == "":
			top_element_id = cfg.id
			state.is_hovered = true
		else:
			state.is_hovered = false
			
	# Second pass: Handle interaction for the top-most element only
	if top_element_id != "":
		# Find the config for the top element
		var top_cfg: ElementConfig = null
		for cfg in all_elements:
			if cfg.id == top_element_id:
				top_cfg = cfg
				break
		
		if top_cfg:
			var state: ElementState = _get_or_create_state(top_cfg.id)
			if mouse_down:
				if not state.is_pressed:
					events.append({"id": top_cfg.id, "type": "press", "value": top_cfg.value})
				state.is_pressed = true
			else:
				if state.is_pressed:
					# Only trigger click if mouse is still inside the element on release
					if top_cfg.rect.has_point(_mouse_pos):
						events.append({"id": top_cfg.id, "type": "click", "value": top_cfg.value})
					state.is_pressed = false
	else:
		# If nothing is on top, ensure no elements remain in a pressed state
		for state in _element_states.values():
			state.is_pressed = false
			
	# Clear immediate buffer for next frame
	_immediate_buffer.clear()
	return events

func _get_or_create_state(id: String) -> ElementState:
	if not _element_states.has(id):
		var state := ElementState.new()
		state.id = id
		_element_states[id] = state
	return _element_states[id]

## Returns the current state of an element (retained or immediate).
func get_element_state(id: String) -> ElementState:
	return _element_states.get(id, null)

## --- Persistence ---

## Serializes the retained state to a Dictionary.
func save_state() -> Dictionary:
	var data := {
		"retained": {},
		"focused_id": _focused_id
	}
	for id in _retained_elements:
		var cfg := _retained_elements[id] as ElementConfig
		data.retained[id] = {
			"type": cfg.type,
			"rect": cfg.rect,
			"text": cfg.text,
			"value": cfg.value,
			"visible": cfg.visible,
			"enabled": cfg.enabled
		}
	return data

## Restores the retained state from a Dictionary.
func load_state(data: Dictionary) -> void:
	_retained_elements.clear()
	_element_states.clear()
	_focused_id = data.get("focused_id", "")
	
	var retained := data.get("retained", {})
	for id in retained:
		var d = retained[id]
		var cfg := ElementConfig.new()
		cfg.id = id
		cfg.type = d.get("type", "panel")
		cfg.rect = d.get("rect", Rect2(0,0,100,20))
		cfg.text = d.get("text", "")
		cfg.value = d.get("value", 0.0)
		cfg.visible = d.get("visible", true)
		cfg.enabled = d.get("enabled", true)
		upsert_retained(cfg)
