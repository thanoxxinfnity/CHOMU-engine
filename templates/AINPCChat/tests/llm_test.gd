extends SceneTree
## Headless smoke test for the local LLM brain:
##   godot --headless --path . -s res://tests/llm_test.gd -- /abs/path/model.gguf

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var path := ""
	for a in OS.get_cmdline_user_args():
		path = a
	print("[llm_test] NobodyWhoChat class exists: ", ClassDB.class_exists("NobodyWhoChat"))
	if not ClassDB.class_exists("NobodyWhoChat") or path == "":
		quit(1)
		return
	var b = load("res://scripts/NpcBrainLLM.gd").new()
	var t0 := Time.get_ticks_msec()
	var ok: bool = await b.load_model(path, "You are Mehra, a witty fantasy shopkeeper. Reply in under 30 words.")
	print("[llm_test] model loaded: ", ok, " in ", Time.get_ticks_msec() - t0, " ms")
	if not ok:
		quit(2)
		return
	t0 = Time.get_ticks_msec()
	var got := [""]
	b.finished.connect(func(full): got[0] = full)
	await b.ask("Hello! What do you sell?")
	print("[llm_test] reply (", Time.get_ticks_msec() - t0, " ms): ", got[0])
	quit(0 if got[0].length() > 0 else 3)
