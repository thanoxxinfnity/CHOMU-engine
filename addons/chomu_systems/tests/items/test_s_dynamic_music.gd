extends RefCounted
const Impl := preload("res://addons/chomu_systems/sheet/dynamic_music.gd")

func run(t: Node) -> void:
	var music := Impl.new()
	music.automatic = false
	t.add_child(music)
	var stream := AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_8_BITS
	stream.mix_rate = 8000
	stream.data = PackedByteArray()
	var samples := PackedByteArray()
	samples.resize(8000)
	stream.data = samples
	stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
	stream.loop_end = 8000
	var score: Dictionary = {
		"calm": {"layers": [{"id": "bed", "stream": stream, "gain_db": -6.020599913},
			{"id": "pulse", "stream": stream, "intensity_from": 0.25, "intensity_to": 0.75}]},
		"combat": {"layers": [{"id": "drums", "stream": stream}]},
		"danger": {"layers": [{"id": "alarm"}]}
	}
	var configured: bool = music.configure(score, 120.0, 4)
	music.request_cue("calm", 0.0, 0.0)
	music.set_intensity(0.5)
	var mix: Dictionary = music.get_mix()
	t.check("S-87 layer gains", configured and is_equal_approx(mix["gains"]["calm"]["bed"], 0.5) and is_equal_approx(mix["gains"]["calm"]["pulse"], 0.5), "dB amplitude and intensity ramp")
	var bed: AudioStreamPlayer = music.get_child(0)
	var pulse: AudioStreamPlayer = music.get_child(1)
	t.check("S-87 audio integration", bed.playing and pulse.playing and is_equal_approx(bed.volume_linear, 0.5), "real looping players use computed mix")
	music.advance(0.25)
	music.request_cue("combat", 4.0, 2.0)
	music.advance(1.5)
	mix = music.get_mix()
	t.check("S-87 bar quantization", is_equal_approx(mix["beat"], 3.5) and mix["target"] == "calm" and not mix["weights"].has("combat"), "request waits until beat four")
	var events: Array[String] = []
	music.cue_started.connect(func(cue_id: String): events.append("start:" + cue_id))
	music.transition_finished.connect(func(cue_id: String): events.append("end:" + cue_id))
	music.advance(0.75)
	mix = music.get_mix()
	t.check("S-87 crossfade golden", mix["beat"] == 5.0 and mix["weights"] == {"calm": 0.5, "combat": 0.5} and events == ["start:combat"], "large step crosses boundary and advances fade one beat")
	music.advance(0.5)
	t.check("S-87 fade completion", music.get_mix()["weights"] == {"combat": 1.0} and not bed.playing and events == ["start:combat", "end:combat"], "outgoing players stop and completion fires once")
	music.request_cue("calm", 0.0, 2.0)
	music.advance(0.25)
	var before: Dictionary = music.get_mix()
	music.request_cue("danger", 0.0, 2.0)
	mix = music.get_mix()
	var continuous: bool = mix["weights"]["combat"] == before["weights"]["combat"] and mix["weights"]["calm"] == before["weights"]["calm"]
	music.advance(0.5)
	mix = music.get_mix()
	t.check("S-87 interrupted fade", continuous and mix["weights"] == {"combat": 0.375, "calm": 0.125, "danger": 0.5}, "retarget captures current weights without a jump")
	music.request_cue("calm", 4.0, 2.0)
	var snapshot: Dictionary = music.save_state()
	var restored := Impl.new()
	restored.automatic = false
	t.add_child(restored)
	restored.configure(score, 120.0, 4)
	var loaded: bool = restored.load_state(snapshot)
	music.advance(2.75)
	for index in 11:
		restored.advance(0.25)
	t.check("S-87 save load continuation", loaded and music.save_state() == restored.save_state(), "pending boundary, active fade, intensity and cue ages survive; update partition is deterministic")
	var original: Dictionary = music.save_state()
	var invalid: Dictionary = original.duplicate(true)
	invalid["pending"] = {"cue": "missing", "beat": 100.0, "fade": 1.0}
	var rejected: bool = not music.load_state(invalid)
	rejected = rejected and not music.configure({"broken": {"layers": [{"id": "x", "intensity_from": 0.8, "intensity_to": 0.2}]}})
	rejected = rejected and not music.request_cue("missing")
	music.advance(-1.0)
	t.check("S-87 invalid input atomic", rejected and original == music.save_state(), "invalid score, snapshot, cue and negative time leave state intact")
	music.request_cue("", 0.0, 1.0)
	music.advance(0.5)
	var all_stopped: bool = true
	for child in music.get_children():
		if child is AudioStreamPlayer and child.playing:
			all_stopped = false
	t.check("S-87 fade to silence", music.get_mix()["weights"].is_empty() and all_stopped, "silence is a quantizable destination")
	music.free()
	restored.free()
	# AudioServer releases stopped playback objects on its next mixing cycle.
	await t.get_tree().create_timer(0.1).timeout
