extends RefCounted
## Offline fallback brain: keyword replies, streamed word-by-word so the UI
## behaves exactly like the LLM version. Edit REPLIES to give your NPC a voice.

signal token(t: String)
signal finished(full: String)

var busy := false
var tree: SceneTree
const REPLIES := [
	[["hello", "hi", "hey", "namaste"], "Namaste, traveller! Welcome to the CHoMU Trading Post. Looking for something special?"],
	[["sword", "weapon", "blade"], "Ah, a fighter! My finest blade is the Ember Edge - forged in a volcano, or so the blacksmith swears. 120 gold."],
	[["potion", "heal", "health"], "Red potions heal, blue ones restore energy. The green one... I wouldn't drink that one."],
	[["price", "cost", "gold", "buy"], "Everything has a price, friend. But for you? A special CHoMU discount."],
	[["name", "who are you"], "They call me Mehra. I've run this shop for twenty winters."],
	[["quest", "job", "work", "help"], "A quest? Wolves have been stealing chickens near the old mill. Bring proof and I'll pay you well."],
	[["bye", "goodbye", "later"], "Safe travels! Come back when your pockets are heavier."],
]

func _init(t: SceneTree) -> void:
	tree = t

func ask(text: String) -> void:
	if busy:
		return
	busy = true
	var low := text.to_lower()
	var reply := "Hmm, interesting... I'm only a simple shopkeeper though. Ask me about swords, potions or quests!"
	for r in REPLIES:
		for k in r[0]:
			if k in low:
				reply = r[1]
				break
	var full := ""
	for w in reply.split(" "):
		await tree.create_timer(0.05).timeout
		full += w + " "
		token.emit(w + " ")
	busy = false
	finished.emit(full.strip_edges())

func stop() -> void:
	pass
