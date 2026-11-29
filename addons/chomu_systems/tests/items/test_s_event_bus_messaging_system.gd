extends RefCounted
const Impl := preload("res://addons/chomu_systems/sheet/event_bus_messaging_system.gd")

class Receiver:
	extends Node
	func receive(_payload: Dictionary) -> void:
		pass

func run(t: Node) -> void:
	var bus = Impl.new(2)
	var calls: Array = []
	bus.subscribe(&"hit", func(_data: Dictionary): calls.append("low"), -1)
	bus.subscribe(&"hit", func(_data: Dictionary): calls.append("first"), 5)
	bus.subscribe(&"hit", func(_data: Dictionary): calls.append("second"), 5)
	bus.subscribe(&"other", func(_data: Dictionary): calls.append("wrong"), 99)
	var delivered: int = bus.publish(&"hit")
	t.check("S-04 priority and stable topic routing", delivered == 3 and calls == ["first", "second", "low"], str(calls))
	bus.clear_subscriptions()
	calls.clear()
	bus.subscribe(&"once", func(_data: Dictionary):
		calls.append("once")
		bus.publish(&"once", {"nested": true}), 10, true)
	bus.subscribe(&"once", func(data: Dictionary): calls.append("nested" if data.get("nested", false) else "outer"))
	delivered = bus.publish(&"once")
	t.check("S-04 once removed before recursive delivery", delivered == 2 and calls == ["once", "nested", "outer"], str(calls))
	bus.clear_subscriptions()
	calls.clear()
	var victim: Array = [0]
	bus.subscribe(&"mutate", func(_data: Dictionary):
		calls.append("controller")
		bus.unsubscribe(victim[0])
		bus.subscribe(&"mutate", func(_later: Dictionary): calls.append("new")), 10, true)
	victim[0] = bus.subscribe(&"mutate", func(_data: Dictionary): calls.append("removed"))
	bus.publish(&"mutate")
	bus.publish(&"mutate")
	t.check("S-04 mutation uses stable subscription snapshot", calls == ["controller", "new"] and not bus.unsubscribe(victim[0]), str(calls))
	bus.clear_subscriptions()
	calls.clear()
	bus.subscribe(&"copy", func(data: Dictionary): data["items"].append(99), 1)
	bus.subscribe(&"copy", func(data: Dictionary): calls.append(data["items"].duplicate()))
	var source: Dictionary = {"items": [1]}
	bus.post(&"copy", source)
	source["items"].append(2)
	bus.flush()
	bus.publish(&"copy", source)
	t.check("S-04 queued and per-listener payload isolation", calls == [[1], [1, 2]] and source["items"] == [1, 2], str(calls))
	bus.clear_subscriptions()
	calls.clear()
	var nested_flush: Array = []
	bus.subscribe(&"queue", func(data: Dictionary):
		calls.append(data["value"])
		if data["value"] == 1:
			bus.post(&"queue", {"value": 3})
			nested_flush.append(bus.flush()))
	var accepted: bool = bus.post(&"queue", {"value": 1}) and bus.post(&"queue", {"value": 2})
	var overflow: bool = bus.post(&"queue", {"value": 100})
	var first_flush: int = bus.flush(1)
	var second_flush: int = bus.flush(20)
	t.check("S-04 bounded FIFO budget and reentrant flush", accepted and not overflow and first_flush == 1 and second_flush == 2 and calls == [1, 2, 3] and nested_flush == [0], str(calls))
	bus.clear_subscriptions()
	calls.clear()
	bus.subscribe(&"queue", func(data: Dictionary):
		calls.append(data["value"])
		if data["value"] == 4:
			bus.clear_pending()
			bus.post(&"queue", {"value": 6}))
	bus.post(&"queue", {"value": 4})
	bus.post(&"queue", {"value": 5})
	first_flush = bus.flush(10)
	var remained: int = bus.pending_count()
	second_flush = bus.flush()
	t.check("S-04 callback clear and repost waits for next flush", first_flush == 1 and remained == 1 and second_flush == 1 and calls == [4, 6], str(calls))
	bus.clear_subscriptions()
	bus.post(&"save", {"value": [7]})
	var saved: Dictionary = bus.save_state()
	var restored = Impl.new(1)
	calls.clear()
	restored.subscribe(&"save", func(data: Dictionary): calls.append(data["value"][0]))
	var loaded: bool = restored.load_state(saved)
	saved["pending"][0]["payload"]["value"][0] = 999
	var state_copy: Dictionary = restored.save_state()
	state_copy["pending"].clear()
	var capacity_restored: bool = restored.post(&"save", {"value": [8]}) and not restored.post(&"save", {"value": [9]})
	restored.flush()
	t.check("S-04 state round trip owns data and keeps subscriptions", loaded and capacity_restored and calls == [7, 8] and bus.pending_count() == 1, str(calls))
	var baseline: Dictionary = bus.save_state()
	var malformed: Dictionary = baseline.duplicate(true)
	malformed["pending"][0]["sequence"] = malformed["next_sequence"]
	var rejects: bool = not bus.load_state(malformed)
	malformed = baseline.duplicate(true)
	malformed["capacity"] = 0
	rejects = rejects and not bus.load_state(malformed) and not bus.load_state({"version": 2})
	t.check("S-04 invalid restore is atomic", rejects and bus.save_state() == baseline, "Bad sequence, capacity and version leave state intact")
	bus.clear_pending()
	bus.clear_subscriptions()
	var receiver := Receiver.new()
	var stale: int = bus.subscribe(&"dead", Callable(receiver, "receive"))
	receiver.free()
	var invalid: bool = bus.subscribe(&"", func(_data: Dictionary): pass) == 0 and bus.subscribe(&"bad", Callable()) == 0
	invalid = invalid and bus.publish(&"bad", {"object": RefCounted.new()}) == -1 and not bus.post(&"bad", {"nan": NAN})
	var pruned: bool = bus.publish(&"dead") == 0 and not bus.unsubscribe(stale)
	t.check("S-04 invalid input and freed receivers are safe", invalid and pruned and bus.flush(0) == 0, "Reject unsafe payloads; prune dead targets")
	bus.clear_subscriptions()
	restored.clear_subscriptions()
