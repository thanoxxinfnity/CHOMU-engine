extends RefCounted
const Impl := preload("res://addons/chomu_systems/sheet/client_server_architecture_framework.gd")

func run(t: Node) -> void:
	var server := Impl.new()
	var alice := Impl.new()
	var bob := Impl.new()
	var events: Array = []
	server.packet_received.connect(func(sender: int, channel: int, payload: Dictionary) -> void: events.append([sender, channel, payload]))
	var setup: bool = server.configure("host", 1, [0, 7]) and alice.configure("client", 2, [0, 7]) and bob.configure("client", 3, [0, 7])
	setup = setup and server.add_peer(2) and server.add_peer(3)
	t.check("S-68 session validation", setup and not server.add_peer(2) and not alice.add_peer(4) and not bob.configure("host", 3), "Host owns membership; invalid configuration preserves session")
	var payload: Dictionary = {"move": [1, 2], "tick": 4}
	alice.send_packet(1, 7, payload)
	payload["tick"] = 99
	var outgoing: Array = alice.drain_outgoing()
	var packet: Dictionary = outgoing[0]["packet"]
	var accepted: bool = server.receive(2, packet)
	var received: Array = server.drain_received()
	t.check("S-68 client to authority", accepted and received.size() == 1 and received[0]["payload"]["tick"] == 4 and events.size() == 1 and events[0][0] == 2, "Payload ownership and sender/channel signal")
	t.check("S-68 authentication and replay", not server.receive(3, packet) and not server.receive(2, packet) and server.drain_received().is_empty(), "Transport sender cannot impersonate another client")
	alice.send_packet(3, 7, {"chat": "hello"})
	outgoing = alice.drain_outgoing()
	accepted = server.receive(2, outgoing[0]["packet"])
	outgoing = server.drain_outgoing()
	accepted = accepted and outgoing.size() == 1 and outgoing[0]["peer"] == 3 and bob.receive(1, outgoing[0]["packet"])
	received = bob.drain_received()
	t.check("S-68 peer relay", accepted and received.size() == 1 and received[0]["sender"] == 2 and server.drain_received().is_empty(), "Server routes a private packet to its destination")
	alice.send_packet(0, 0, {"ready": true})
	outgoing = alice.drain_outgoing()
	accepted = server.receive(2, outgoing[0]["packet"])
	outgoing = server.drain_outgoing()
	t.check("S-68 broadcast routing", accepted and outgoing.size() == 1 and outgoing[0]["peer"] == 3 and server.drain_received().size() == 1, "Origin is excluded; authority receives broadcast")
	var malformed: Dictionary = packet.duplicate(true)
	malformed["sequence"] = 100
	malformed["channel"] = 99
	var rejected: bool = not server.receive(2, malformed)
	malformed["channel"] = 7
	malformed["payload"] = {"bad": Vector3.ONE}
	rejected = rejected and not server.receive(2, malformed) and not alice.send_packet(1, 7, {"large": "x".repeat(17000)}) and not alice.send_packet(88, 99, {})
	malformed["payload"] = {"ok": true}
	malformed["target"] = 99
	rejected = rejected and not server.receive(2, malformed)
	malformed["target"] = 1
	t.check("S-68 malformed packets", rejected and server.receive(2, malformed), "Rejected traffic does not consume sequence numbers")
	server.drain_received()
	server.send_packet(3, 7, {"snapshot": [1, 2, 3]})
	var state: Dictionary = server.save_state()
	var restored := Impl.new()
	accepted = restored.load_state(state)
	state["outgoing"][0]["packet"]["payload"]["snapshot"][0] = 500
	var resumed: Array = restored.drain_outgoing()
	var invalid_state: Dictionary = restored.save_state()
	invalid_state["peers"] = [2, 2]
	var before: Dictionary = restored.save_state()
	t.check("S-68 snapshot isolation and atomic load", accepted and resumed[0]["packet"]["payload"]["snapshot"][0] == 1 and not restored.load_state(invalid_state) and restored.save_state() == before and not restored.receive(2, malformed), "State restores replay protection and rejects corrupt membership")
	var bounded := Impl.new()
	bounded.configure("host", 1)
	bounded.add_peer(2)
	accepted = true
	for index in Impl.MAX_QUEUE:
		accepted = bounded.send_packet(2, 0, {"n": index}) and accepted
	var full_state: Dictionary = bounded.save_state()
	rejected = not bounded.send_packet(2, 0, {})
	bounded.drain_outgoing()
	bounded.send_packet(2, 0, {"retry": true})
	outgoing = bounded.drain_outgoing()
	t.check("S-68 bounded queue backpressure", accepted and rejected and full_state["sequence"] == Impl.MAX_QUEUE and outgoing[0]["packet"]["sequence"] == Impl.MAX_QUEUE + 1, "Overflow is atomic and retry preserves order")
	server.drain_outgoing()
	server.send_packet(2, 0, {})
	accepted = server.remove_peer(2)
	t.check("S-68 disconnect cleanup", accepted and server.drain_outgoing().is_empty() and not server.receive(2, malformed) and server.add_peer(2) and server.receive(2, packet), "Reconnect starts a fresh replay window")
	var wire_host := Impl.new()
	var wire_client := Impl.new()
	wire_host.configure("host", 1, [7])
	wire_client.configure("client", 12, [7])
	wire_host.add_peer(12)
	wire_client.send_packet(1, 7, {"ping": 42, "nested": {"flags": [true, null, 1.5]}})
	outgoing = wire_client.drain_outgoing()
	var encoded: PackedByteArray = JSON.stringify(outgoing[0]["packet"]).to_utf8_buffer()
	var decoded: Dictionary = JSON.parse_string(encoded.get_string_from_utf8())
	accepted = wire_host.receive(12, decoded)
	received = wire_host.drain_received()
	wire_host.send_packet(12, 7, {"pong": received[0]["payload"]["ping"]})
	outgoing = wire_host.drain_outgoing()
	decoded = JSON.parse_string(JSON.stringify(outgoing[0]["packet"]))
	accepted = accepted and wire_client.receive(1, decoded)
	received = wire_client.drain_received()
	wire_host.close()
	wire_client.close()
	t.check("S-68 JSON wire round trip and close", accepted and received[0]["payload"]["pong"] == 42 and wire_client.load_state(wire_host.save_state()) and not wire_client.send_packet(1, 7, {}), "Real packet codec, nested JSON, reply routing and closed snapshot")
