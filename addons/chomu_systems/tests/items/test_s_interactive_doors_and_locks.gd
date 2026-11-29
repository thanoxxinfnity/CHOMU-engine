extends RefCounted

const Impl := preload("res://addons/chomu_systems/sheet/interactive_doors_and_locks.gd")

func run(t: Node) -> void:
	var door = Impl.new()
	var configured: bool = door.configure({"open_seconds": 1.0, "close_seconds": 0.5,
		"initially_locked": true, "required_key": "brass"})
	var denials: Array = []
	var transitions: Array = []
	var motion: Array = []
	door.access_denied.connect(func(key: String): denials.append(key))
	door.state_changed.connect(func(before: int, after: int): transitions.append([before, after]))
	door.motion_changed.connect(func(position: float, target: float): motion.append([position, target]))
	var rejected: bool = not door.request_open(["silver"])
	t.check("S-02 locked access", configured and rejected and denials == ["brass"]
		and door.get_state() == Impl.State.LOCKED and door.get_openness() == 0.0,
		"Wrong key leaves the locked door stationary")
	var accepted: bool = door.request_open(["brass"])
	door.advance(0.25)
	t.check("S-02 key and timed motion", accepted and door.get_state() == Impl.State.OPENING
		and is_equal_approx(door.get_openness(), 0.25)
		and transitions == [[Impl.State.LOCKED, Impl.State.CLOSED], [Impl.State.CLOSED, Impl.State.OPENING]]
		and motion.back() == [0.25, 1.0], "Unlock and motion signals expose real transitions")
	var refused_lock: bool = not door.lock()
	door.request_close()
	door.advance(0.125)
	t.check("S-02 reversal and lock guard", refused_lock and door.get_state() == Impl.State.CLOSED
		and door.get_openness() == 0.0 and door.lock(), "Closing reverses from current position at closing speed")
	door.unlock([], true)
	door.request_open()
	for tick in 30:
		door.advance(1.0 / 30.0)
	var reached_open: bool = door.get_state() == Impl.State.OPEN and door.get_openness() == 1.0
	door.request_close()
	for tick in 30:
		door.advance(0.5 / 30.0)
	t.check("S-02 exact travel boundaries", reached_open and door.get_state() == Impl.State.CLOSED
		and door.get_openness() == 0.0, "Thirty fractional steps reach both exact endpoints")
	door.request_open()
	door.advance(0.37)
	var saved: Dictionary = door.save_state()
	var restored = Impl.new()
	var decoded: Dictionary = JSON.parse_string(JSON.stringify(saved))
	var loaded: bool = restored.load_state(decoded)
	door.advance(0.63)
	restored.advance(0.63)
	t.check("S-02 save resume", loaded and restored.save_state() == door.save_state()
		and restored.get_state() == Impl.State.OPEN, "JSON round trip resumes in-flight movement")
	var invalid: Dictionary = saved.duplicate()
	invalid["state"] = Impl.State.LOCKED
	var before: Dictionary = restored.save_state()
	var rejected_state: bool = not restored.load_state(invalid)
	invalid = saved.duplicate()
	invalid["open_seconds"] = NAN
	var rejected_number: bool = not restored.load_state(invalid)
	var rejected_config: bool = not restored.configure({"close_seconds": 0.0})
	t.check("S-02 atomic validation", rejected_state and rejected_number and rejected_config
		and restored.save_state() == before, "Malformed state and configuration preserve the running door")
	var external = Impl.new()
	external.configure({"driver": Impl.Driver.EXTERNAL})
	external.request_open()
	external.advance(100.0)
	var waits: bool = external.get_openness() == 0.0
	var progressed: bool = external.report_openness(0.6)
	var invalid_report: bool = not external.report_openness(0.5) and not external.report_openness(INF)
	external.request_close()
	var completed: bool = external.report_openness(0.0)
	t.check("S-02 external physics animation", waits and progressed and invalid_report and completed
		and external.get_state() == Impl.State.CLOSED, "Actual driver progress controls completion and supports reversal")
	var plain = Impl.new()
	plain.lock()
	var manual_lock: bool = not plain.request_open([]) and plain.unlock([], true)
	plain.request_open()
	var unchanged: Dictionary = plain.save_state()
	plain.advance(-1.0)
	plain.advance(NAN)
	plain.advance(INF)
	var ignored: bool = plain.save_state() == unchanged
	plain.advance(10.0)
	var event_count: int = transitions.size()
	door.request_open()
	door.advance(20.0)
	t.check("S-02 manual access and idle safety", manual_lock and ignored
		and plain.get_state() == Impl.State.OPEN and transitions.size() == event_count,
		"Manual locks, invalid deltas, overshoot and repeated requests are stable")
