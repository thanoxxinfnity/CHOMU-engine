extends RefCounted

const Impl := preload("res://addons/chomu_systems/sheet/subtitle_timing_synchronization_parser.gd")


func run(t: Node) -> void:
	var parser = Impl.new()
	var srt: String = "\ufeff2\r\n00:00:02,000 --> 00:00:03,500\r\nनमस्ते\r\nsecond line\r\n \r\n1\r\n00:00:00,125 --> 00:00:02,000\r\nHello"
	var result: Dictionary = parser.parse(srt)
	var cues: Array = parser.get_cues()
	t.check("S-22 SRT normalization", result["ok"] and cues.size() == 2 and cues[0]["start_ms"] == 125 and cues[1]["text"] == "नमस्ते\nsecond line" and cues[0]["id"] == "1", "BOM, CRLF, Unicode, multiline text and stable chronological output")
	t.check("S-22 exact display boundaries", parser.get_active_cues(124).is_empty() and _ids(parser.get_active_cues(125)) == ["1"] and _ids(parser.get_active_cues(1999)) == ["1"] and _ids(parser.get_active_cues(2000)) == ["2"] and parser.get_active_cues(3500).is_empty(), "Starts included, ends excluded; adjacent dialogue does not flicker or overlap")

	var vtt: String = "WEBVTT Example\nKind: captions\n\nNOTE commentary\nnot dialogue\n\nSTYLE\n::cue { color: lime; }\n\nREGION\nid:bottom\n\nvoice-a\n00:01.000 --> 00:03.000 align:start position:10%\n<v Narrator>One</v>\n\nvoice-b\n00:00:02.000 --> 00:00:04.000\nTwo\n"
	result = parser.parse(vtt)
	t.check("S-22 WebVTT overlaps", result["ok"] and parser.get_cue_count() == 2 and _ids(parser.get_active_cues(2500)) == ["voice-a", "voice-b"] and parser.get_cues()[0]["text"] == "<v Narrator>One</v>", "Header metadata and non-cue blocks skipped; both timestamp forms and settings accepted")

	parser.synchronize(2500)
	var before: Dictionary = parser.save_state()
	var rejected: bool = true
	var invalid_sources: Array[String] = ["1\n00:61:00,000 --> 01:02:00,000\nBad", "1\n00:00:01,000 --> 00:00:01,000\nBad", "1\n00:00:02,000 --> 00:00:01,000\nBad", "1\n00:00:aa,000 --> 00:00:02,000\nBad", "1\n00:00:01,00 --> 00:00:02,000\nBad", "1\n00:00:01,000 --> 00:00:02,000", "1\n00:00:01,000 --> 00:00:02,000\nValid\n\n2\ninvalid\nBad"]
	for source in invalid_sources:
		result = parser.parse(source, "srt")
		rejected = rejected and not result["ok"] and not str(result["error"]).is_empty() and parser.save_state() == before
	result = parser.parse("anything", "unsupported")
	rejected = rejected and not result["ok"] and parser.save_state() == before
	result = parser.parse("00:01.000 --> 00:02.000\nMissing header", "vtt")
	rejected = rejected and not result["ok"] and parser.save_state() == before
	t.check("S-22 malformed input atomicity", rejected, "Timestamp bounds, required text and format checks preserve playback atomically")

	var input_cues: Array = [{"id": "later", "start_ms": 2000, "end_ms": 3000, "text": "Later"}, {"id": "long", "start_ms": 0, "end_ms": 5000, "text": "Long"}, {"id": "tie", "start_ms": 0, "end_ms": 1000, "text": "Tie"}]
	result = parser.set_cues(input_cues)
	input_cues[1]["text"] = "mutated"
	var detached: Array = parser.get_cues()
	detached[0]["text"] = "also mutated"
	t.check("S-22 dialogue array layout", result["ok"] and _ids(parser.get_cues()) == ["long", "tie", "later"] and _ids(parser.get_active_cues(2500)) == ["long", "later"] and _ids(parser.get_active_cues(4500)) == ["long"] and parser.get_cues()[0]["text"] == "Long", "Stable equal-start sorting, nested overlap lookup and detached data")

	var first: Dictionary = parser.synchronize(500)
	var repeat: Dictionary = parser.synchronize(500)
	var forward: Dictionary = parser.synchronize(2500)
	var backward: Dictionary = parser.synchronize(500)
	var stopped: Dictionary = parser.synchronize(-1)
	t.check("S-22 synchronization transitions", _ids(first["entered"]) == ["long", "tie"] and repeat["entered"].is_empty() and repeat["exited"].is_empty() and _ids(forward["entered"]) == ["later"] and _ids(forward["exited"]) == ["tie"] and _ids(backward["entered"]) == ["tie"] and _ids(backward["exited"]) == ["later"] and _ids(stopped["exited"]) == ["long", "tie"] and stopped["active"].is_empty(), "Forward playback, repeat, backward seek and stop use real active membership")

	parser.set_offset_ms(500)
	var delayed: bool = parser.get_active_cues(499).is_empty() and _ids(parser.get_active_cues(500)) == ["long", "tie"]
	parser.synchronize(500)
	parser.set_offset_ms(-2000)
	var offset_change: Dictionary = parser.synchronize(500)
	var query_before: Dictionary = parser.save_state()
	parser.get_active_cues(4500)
	t.check("S-22 audio offset and pure queries", delayed and _ids(offset_change["entered"]) == ["later"] and _ids(offset_change["exited"]) == ["tie"] and parser.save_state() == query_before and parser.get_active_cues(-1).is_empty(), "Positive delay, negative anticipation, offset transitions and queries without side effects")

	var saved: Dictionary = parser.save_state()
	var restored = Impl.new()
	var json_state: Dictionary = JSON.parse_string(JSON.stringify(saved))
	var loaded: bool = restored.load_state(json_state)
	var resumed: Dictionary = restored.synchronize(500)
	saved["cues"][0]["text"] = "changed save"
	var broken: Dictionary = restored.save_state()
	broken["cues"][0]["end_ms"] = 0
	var restored_before: Dictionary = restored.save_state()
	var invalid_state: bool = not restored.load_state(broken) and restored.save_state() == restored_before
	broken = restored.save_state()
	broken["version"] = 99
	invalid_state = invalid_state and not restored.load_state(broken) and restored.save_state() == restored_before
	broken = restored.save_state()
	broken["audio_time_ms"] = 0.5
	invalid_state = invalid_state and not restored.load_state(broken) and restored.save_state() == restored_before
	t.check("S-22 saved timeline restoration", loaded and resumed["entered"].is_empty() and resumed["exited"].is_empty() and restored.get_offset_ms() == -2000 and restored.get_cues()[0]["text"] == "Long" and invalid_state, "JSON round trip resumes active cues; malformed state is rejected atomically")

	var validated_before: Dictionary = parser.save_state()
	var invalid_arrays: Array = [[{"start_ms": 0.5, "end_ms": 20, "text": "fraction"}], [{"start_ms": -1, "end_ms": 20, "text": "negative"}], [{"start_ms": 1, "end_ms": 2, "text": 7}], ["not a cue"]]
	var arrays_rejected: bool = true
	for invalid in invalid_arrays:
		result = parser.set_cues(invalid)
		arrays_rejected = arrays_rejected and not result["ok"] and parser.save_state() == validated_before
	result = parser.set_cues([])
	var empty_step: Dictionary = parser.synchronize(200)
	t.check("S-22 validation and empty timelines", arrays_rejected and result["ok"] and parser.get_cue_count() == 0 and empty_step["active"].is_empty() and empty_step["exited"].is_empty(), "Malformed arrays preserve state; empty input safely resets membership")

	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 220047
	var generated: Array = []
	for cue_index in range(512):
		var start_ms: int = rng.randi_range(0, 20000)
		generated.append({"id": str(cue_index), "start_ms": start_ms, "end_ms": start_ms + rng.randi_range(1, 3000), "text": "Line %d" % cue_index})
	result = parser.set_cues(generated)
	parser.set_offset_ms(137)
	var ordered: Array = parser.get_cues()
	var matches_reference: bool = result["ok"]
	for query_index in range(160):
		var audio_ms: int = rng.randi_range(0, 24000)
		var expected: Array = []
		for cue in ordered:
			if cue["start_ms"] <= audio_ms - 137 and audio_ms - 137 < cue["end_ms"]:
				expected.append(cue["id"])
		matches_reference = matches_reference and _ids(parser.get_active_cues(audio_ms)) == expected
	t.check("S-22 seeded timeline reference", matches_reference, "512 shuffled cues and 160 deterministic seeks match a brute-force interval oracle")


func _ids(cues: Array) -> Array:
	var output: Array = []
	for cue in cues:
		output.append(cue["id"])
	return output
