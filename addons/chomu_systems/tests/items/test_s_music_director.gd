extends RefCounted

const Impl := preload("res://addons/chomu_systems/sheet/music_director.gd")

func run(t: Node) -> void:
	var cues: Dictionary = {
		"calm": {"duration": 8.0, "bpm": 120.0},
		"combat": {"duration": 4.0, "bpm": 120.0},
		"a": {"duration": 2.0, "weight": 1.0},
		"b": {"duration": 2.0, "weight": 3.0},
		"c": {"duration": 2.0, "weight": 6.0}}
	var states: Dictionary = {"explore": ["calm"], "fight": ["combat"], "shuffle": ["a", "b", "c"]}
	var director := Impl.new()
	var events: Array = []
	director.cue_started.connect(func(instance_id: int, cue_id: String): events.append(["start", instance_id, cue_id]))
	director.cue_finished.connect(func(instance_id: int, cue_id: String): events.append(["end", instance_id, cue_id]))
	var configured: bool = director.configure(cues, states, 34)
	cues["calm"]["duration"] = 99.0
	states["explore"].append("a")
	director.request_state("explore", 0.0)
	director.advance(0.75)
	var original: Dictionary = director.save_state()
	var invalid_config: bool = director.configure({"bad": {"duration": -1.0}}, {"bad": ["bad"]})
	t.check("F-34 configuration is validated and copied", configured and not invalid_config and director.save_state() == original and original["cues"]["calm"]["duration"] == 8.0 and original["states"]["explore"] == ["calm"], "Rejected configuration preserves state; caller mutations are isolated")

	director.request_state("fight", 2.0, "bar")
	director.advance(1.0)
	var before_boundary: bool = director.get_current_state() == "explore" and director.get_mix().size() == 1
	director.advance(1.25)
	var mix: Array = director.get_mix()
	var power: float = mix[0]["gain"] * mix[0]["gain"] + mix[1]["gain"] * mix[1]["gain"]
	t.check("F-34 bar boundary and equal power golden", before_boundary and director.get_current_state() == "fight" and mix.size() == 2 and is_equal_approx(mix[0]["position"], 3.0) and is_equal_approx(mix[1]["position"], 1.0) and is_equal_approx(mix[0]["gain"], sqrt(0.5)) and is_equal_approx(power, 1.0), "At t=3: calm@3 and combat@1, each gain sqrt(0.5)")
	director.advance(1.0)
	mix = director.get_mix()
	t.check("F-34 fade retirement and adapter events", mix.size() == 1 and mix[0]["cue"] == "combat" and mix[0]["gain"] == 1.0 and events == [["start", 1, "calm"], ["start", 2, "combat"], ["end", 1, "calm"]], str(events))

	director.advance(10.25)
	mix = director.get_mix()
	t.check("F-34 authored loops preserve musical clock", is_equal_approx(mix[0]["position"], 0.25) and mix[0]["loops"] == 3 and is_equal_approx(mix[0]["elapsed"], 12.25), "Large delta crosses three loop points")
	director.request_state("explore", 0.0, "beat")
	director.request_state("fight", 0.0, "bar")
	director.advance(0.25)
	var cancelled: bool = director.get_current_state() == "fight" and director.save_state()["pending"].is_empty()
	director.request_state("explore", 0.0, "beat")
	t.check("F-34 latest request cancels queue and exact beat starts now", cancelled and director.get_current_state() == "explore" and director.get_mix().size() == 1, "Same-state request cancels obsolete queued transition")

	director.advance(0.25)
	director.request_state("fight", 1.0, "bar")
	var restored := Impl.new()
	var json_data: Dictionary = JSON.parse_string(JSON.stringify(director.save_state()))
	var loaded: bool = restored.load_state(json_data)
	director.advance(3.25)
	for step in 13:
		restored.advance(0.25)
	t.check("F-34 JSON restore and time partition agree", loaded and restored.get_mix() == director.get_mix() and restored.get_current_state() == director.get_current_state(), "Pending bar change and complete fade survive JSON")

	var sequence: Array = []
	var same_sequence: bool = true
	var no_repeats: bool = true
	var previous: String = ""
	for step in 24:
		director.request_state("shuffle", 0.0, "immediate", true)
		restored.request_state("shuffle", 0.0, "immediate", true)
		var selected: String = director.get_mix()[0]["cue"]
		sequence.append(selected)
		same_sequence = same_sequence and selected == restored.get_mix()[0]["cue"]
		no_repeats = no_repeats and selected != previous
		previous = selected
	t.check("F-34 weighted RNG continuation and no repeats", same_sequence and no_repeats and sequence.has("a") and sequence.has("b") and sequence.has("c"), str(sequence))

	director.request_state("explore", 0.0, "immediate")
	director.request_state("fight", 2.0, "immediate")
	director.advance(0.5)
	var before: Array = director.get_mix()
	director.request_state("explore", 2.0, "immediate")
	mix = director.get_mix()
	var continuous: bool = is_equal_approx(before[0]["gain"], mix[0]["gain"]) and is_equal_approx(before[1]["gain"], mix[1]["gain"])
	director.advance(2.0)
	t.check("F-34 interrupted fades retain gains and retire", continuous and director.get_mix().size() == 1 and director.get_mix()[0]["cue"] == "calm" and director.get_mix()[0]["gain"] == 1.0, "Rapid state change has no gain discontinuity")

	original = director.save_state()
	var corrupt: Dictionary = original.duplicate(true)
	corrupt["voices"][0]["cue"] = "missing"
	var rejected: bool = not director.load_state(corrupt)
	var bad_request: bool = not director.request_state("missing") and not director.request_state("fight", -1.0) and not director.request_state("fight", 1.0, "invalid")
	var bad_clock: bool = not director.advance(-1.0) and not director.advance(INF)
	t.check("F-34 invalid inputs leave live transport intact", rejected and bad_request and bad_clock and director.save_state() == original, "Malformed snapshot and invalid time/requests are atomic")
	var external: Array = director.get_mix()
	external[0]["gain"] = 99.0
	var isolated: bool = director.get_mix()[0]["gain"] == 1.0
	director.request_state("fight", 1.0, "bar")
	director.stop()
	director.advance(100.0)
	t.check("F-34 snapshots isolated and stop cancels transport", isolated and director.get_mix().is_empty() and director.get_current_state() == "" and director.save_state()["pending"].is_empty(), "No delayed playback after stop")
