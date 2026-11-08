extends RefCounted
## Local LLM brain using the NobodyWho GDExtension (EUPL-1.2). Loaded only when the
## NobodyWhoChat class exists, so the project still runs where the addon is missing.

signal token(t: String)
signal finished(full: String)
signal ready_changed(ok: bool)

var chat = null
var busy := false

func load_model(path: String, persona: String) -> bool:
	chat = await NobodyWhoChat.create(path, {"system_prompt": persona, "n_ctx": 2048})
	ready_changed.emit(chat != null)
	return chat != null

func ask(text: String) -> void:
	if chat == null or busy:
		return
	busy = true
	var stream = await chat.ask(text)
	var full := ""
	if stream != null:
		while true:
			var t = await stream.next_token()
			if t == null:
				break
			full += str(t)
			token.emit(str(t))
	busy = false
	finished.emit(full)

func stop() -> void:
	if chat:
		chat.stop_generation()
