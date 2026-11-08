extends RefCounted

const ImplScript := preload("res://addons/chomu_systems/sheet/immediate_mode_retained_mode_gui_hybrid.gd")

func run(t: Node) -> void:
	var gui = ImplScript.new()
	
	# Test 1: Retained Mode Persistence
	var btn_cfg = ImplScript.ElementConfig.new()
	btn_cfg.id = "main_btn"
	btn_cfg.rect = Rect2(10, 10, 50, 20)
	btn_cfg.text = "Click Me"
	gui.upsert_retained(btn_cfg)
	
	var state = gui.get_element_state("main_btn")
	t.check("S-100 Retained element exists", state != null, "Element should be tracked in state map")
	
	# Test 2: Interaction - Hover and Click
	var events = gui.update(Vector2(15, 15), false, "")
	t.check("S-100 Hover detection", state.is_hovered == true, "Element at (15,15) should be hovered")
	
	events = gui.update(Vector2(15, 15), true, "")
	t.check("S-100 Press event", events.size() > 0 and events[0].type == "press", "Pressing button should trigger event")
	
	events = gui.update(Vector2(15, 15), false, "")
	t.check("S-100 Click event", events.size() > 0 and events[0].type == "click", "Releasing button should trigger click")
	
	# Test 3: Immediate Mode Overlay and Interception
	var imm_cfg = ImplScript.ElementConfig.new()
	imm_cfg.id = "debug_overlay"
	imm_cfg.rect = Rect2(0, 0, 100, 100) # Covers the main_btn
	gui.submit_immediate(imm_cfg)
	
	# Update with mouse over both
	events = gui.update(Vector2(15, 15), true, "")
	
	var imm_state = gui.get_element_state("debug_overlay")
	t.check("S-100 Immediate overlay hover", imm_state.is_hovered == true, "Immediate element should be hovered")
	
	# Verify that the retained button is NOT hovered and NOT receiving events
	t.check("S-100 Retained element not hovered", state.is_hovered == false, "Retained element should be occluded")
	
	var found_imm = false
	var found_btn = false
	for e in events:
		if e.id == "debug_overlay": found_imm = true
		if e.id == "main_btn": found_btn = true
	
	t.check("S-100 Immediate priority", found_imm == true, "Immediate element should intercept interaction")
	t.check("S-100 Interception", found_btn == false, "Retained element should not receive event when occluded")
	
	# Test 4: Save/Load State
	var save_data = gui.save_state()
	var gui2 = ImplScript.new()
	gui2.load_state(save_data)
	var state2 = gui2.get_element_state("main_btn")
	t.check("S-100 State restoration", state2 != null, "Retained elements should persist through save/load")
	
	# Test 5: Disabled Elements
	btn_cfg.enabled = false
	gui.upsert_retained(btn_cfg)
	events = gui.update(Vector2(15, 15), true, "")
	var found_btn_disabled = false
	for e in events:
		if e.id == "main_btn": found_btn_disabled = true
	t.check("S-100 Disabled element", found_btn_disabled == false, "Disabled elements should not trigger events")
