extends RefCounted

const Impl := preload("res://addons/chomu_systems/net/play_mode.gd")

func run(t: Node) -> void:
	var mode := Impl.new()
	var replay := Impl.new()
	t.add_child(mode)
	t.add_child(replay)
	mode.start(4, 38120)
	var initial_stats: Array = mode.stats()
	var initially_empty: bool = initial_stats.size() == 4
	for entry in initial_stats:
		initially_empty = initially_empty and entry["sent"] == 0 and entry["received"] == 0 and entry["last_ack_tick"] == -1
	t.check("F-38 fresh session", initially_empty and mode.tick == 0, "Four clients start without traffic")

	for tick_index in 120:
		mode.step_tick()
	var traffic: Array = mode.stats()
	var exchanged: bool = traffic.size() == 4
	var acknowledged: bool = true
	for entry in traffic:
		exchanged = exchanged and entry["sent"] == 120 and entry["received"] == 120
		acknowledged = acknowledged and entry["last_ack_tick"] == 120 and entry["avg_rtt_ticks"] == 0.0
	t.check("F-38 every client exchanges traffic", exchanged, "120 inputs and snapshots per client")
	t.check("F-38 acknowledgements and RTT", acknowledged, "Immediate loopback acknowledges tick 120 with zero tick RTT")
	var moved: bool = mode.server_players.size() == 4
	for position: Vector2 in mode.server_players.values():
		moved = moved and position.length() > 0.00001
	t.check("F-38 authoritative players move", moved, "All four server positions moved from the origin")
	var synchronized: bool = true
	for client_id in 4:
		var snapshot: Dictionary = mode.client_snapshot(client_id)
		synchronized = synchronized and snapshot.get("tick") == 120 and snapshot.get("players") == mode.server_players
	t.check("F-38 snapshots match server", synchronized, "Each client sees every authoritative player")

	replay.start(4, 38120)
	for tick_index in 120:
		replay.step_tick()
	t.check("F-38 deterministic replay", replay.server_players == mode.server_players, "Same seed produces identical final positions")
	replay.start(4, 38121)
	for tick_index in 120:
		replay.step_tick()
	t.check("F-38 seed controls bots", replay.server_players != mode.server_players, "A different seed changes the final positions")

	var detached_snapshot: Dictionary = mode.client_snapshot(0)
	var detached_players: Dictionary = detached_snapshot["players"]
	detached_players[0] = Vector2(999.0, 999.0)
	traffic[0]["sent"] = -1
	t.check("F-38 returned state is isolated", mode.client_snapshot(0)["players"] == mode.server_players and mode.stats()[0]["sent"] == 120, "Changing returned data cannot change the session")
	mode.start(1, 38120)
	mode.step_tick()
	t.check("F-38 restart resets session", mode.tick == 1 and mode.server_players.size() == 1 and mode.stats()[0]["received"] == 1, "Restart clears old players, counters, and queues")
	mode.start(0, 0)
	mode.step_tick()
	t.check("F-38 empty session", mode.stats().is_empty() and mode.server_players.is_empty() and mode.client_snapshot(0).is_empty(), "No clients is a valid session")
	mode.free()
	replay.free()
