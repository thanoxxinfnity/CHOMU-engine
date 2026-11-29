extends RefCounted
const Impl := preload("res://addons/chomu_systems/sheet/multi_language_localization_manager.gd")

func run(t: Node) -> void:
	var manager := Impl.new()
	var events: Array = []
	manager.locale_changed.connect(func(old: String, current: String): events.append([old, current]))
	var english: Dictionary = {"hello": "Hello {player}", "fallback": "English", "empty": "",
		"coins": {"one": "{count} coin", "other": "{count} coins"}}
	var registered: bool = manager.register_locale("EN", english)
	registered = manager.register_locale("hi", {"hello": "नमस्ते {player}"}, "zero_one_other") and registered
	registered = manager.register_locale("hi-IN", {"regional": "भारत"}, "zero_one_other") and registered
	english["hello"] = "Changed"
	t.check("S-45 catalog ownership and normalization", registered and manager.get_locales() == ["en", "hi", "hi_in"] and manager.text("hello", {"player": "A"}) == "Hello A", "catalogs copied and IDs canonicalized")
	manager.set_locale("HI-in")
	t.check("S-45 language switching and signal", manager.get_locale() == "hi_in" and events == [["", "en"], ["en", "hi_in"]], "old and new locales in order")
	t.check("S-45 regional and fallback lookup", manager.text("regional") == "भारत" and manager.text("hello", {"player": "आरव"}) == "नमस्ते आरव" and manager.text("fallback") == "English", "regional -> parent -> fallback")
	t.check("S-45 missing and empty text", manager.text("unknown", {"x": 1}) == "unknown" and manager.text("empty") == "" and manager.text("hello") == "नमस्ते {player}", "missing keys and unresolved placeholders remain usable")
	t.check("S-45 fallback plural rules", manager.text_plural("coins", 0) == "0 coins" and manager.text_plural("coins", 1) == "1 coin" and manager.text_plural("coins", -2, {"count": 99}) == "-2 coins", "fallback uses English grammar and supplied count")
	var forms: Dictionary = {"n": {"zero": "zero", "one": "one", "two": "two", "few": "few", "many": "many", "other": "other"}}
	var rules_ok: bool = true
	for row: Array in [["hi", "zero_one_other", 0, "one"], ["ja", "other", 1, "other"], ["ru", "slavic", 21, "one"], ["ru", "slavic", 12, "many"], ["ru", "slavic", -24, "few"], ["ar", "arabic", 0, "zero"], ["ar", "arabic", 2, "two"], ["ar", "arabic", 103, "few"], ["ar", "arabic", 11, "many"], ["ar", "arabic", 100, "other"]]:
		manager.register_locale(row[0], forms, row[1])
		manager.set_locale(row[0])
		rules_ok = manager.text_plural("n", row[2]) == row[3] and rules_ok
	t.check("S-45 plural language families", rules_ok, "Hindi, Japanese, Russian and Arabic boundary cases")
	manager.set_locale("hi_in")
	manager.set_fallback_locale("en")
	var saved: Dictionary = JSON.parse_string(JSON.stringify(manager.save_state()))
	var restored := Impl.new()
	var restore_events: Array = []
	restored.locale_changed.connect(func(old: String, current: String): restore_events.append([old, current]))
	var loaded: bool = restored.load_state(saved)
	t.check("S-45 complete state round trip", loaded and restored.get_locale() == "hi_in" and restored.get_fallback_locale() == "en" and restored.get_locales().size() == 6 and restored.text_plural("coins", 2) == "2 coins" and restore_events == [["", "hi_in"]], "JSON-compatible catalogs and selections restored with signal")
	var before: Dictionary = restored.save_state()
	var invalid: Dictionary = before.duplicate(true)
	invalid["catalogs"]["en"]["coins"] = {"one": "invalid"}
	var rejected: bool = not restored.load_state(invalid)
	invalid = before.duplicate(true)
	invalid["locale"] = "missing"
	rejected = not restored.load_state(invalid) and rejected
	rejected = not restored.register_locale("en", {"broken": 42}) and rejected
	rejected = not restored.set_locale("missing") and rejected
	rejected = not restored.set_fallback_locale("missing") and rejected
	t.check("S-45 transactional validation", rejected and restored.save_state() == before and restore_events.size() == 1, "invalid inputs preserve all state and emit no signal")
	saved["catalogs"]["en"]["fallback"] = "mutated"
	var snapshot: Dictionary = restored.save_state()
	snapshot["catalogs"].clear()
	restored.set_locale("hi_in")
	t.check("S-45 snapshot isolation and no-op selection", restored.text("fallback") == "English" and restored.get_locales().size() == 6 and restore_events.size() == 1, "snapshots never alias internal catalogs")
	var empty := Impl.new()
	t.check("S-45 empty state and plural default", empty.load_state(Impl.new().save_state()) and empty.text("missing") == "missing" and manager.text("n") == "other", "empty manager round trips and ordinary lookup uses other form")
