extends RefCounted
class_name ChomuClientServerArchitectureFramework
## Server-authoritative, reliable ordered packet router. Peer 1 is always the server.
## Call poll() once per tick for ENet, or exchange drain_outgoing()/receive() for
## another transport. Sender IDs passed to receive() MUST come from the transport.
## Payloads are JSON data; queues, peers, nesting and encoded packet bytes are bounded.

signal peer_joined(peer_id: int)
signal peer_left(peer_id: int)
signal packet_received(sender_id: int, channel: int, payload: Dictionary)

const SERVER: int = 1
const BROADCAST: int = 0
const MAX_PEERS: int = 32
const MAX_QUEUE: int = 128
const MAX_BYTES: int = 16384

var _role: String = "closed"
var _local_id: int = 0
var _peers: Array = []
var _channels: Array = [0]
var _sequence: int = 0
var _seen: Dictionary = {}
var _outgoing: Array = []
var _inbox: Array = []
var _transport: ENetMultiplayerPeer

## Begin a session without a transport. role is "host" (ID 1) or "client" (ID > 1).
## Channels are application message types, independent of ENet transfer channels.
func configure(role: String, local_id: int, channels: Array = [0]) -> bool:
	if role not in ["host", "client"] or (role == "host" and local_id != SERVER) or (role == "client" and local_id <= SERVER):
		return false
	if channels.is_empty() or channels.size() > 64:
		return false
	var unique: Array = []
	for value in channels:
		if typeof(value) != TYPE_INT or value < 0 or value > 65535 or value in unique:
			return false
		unique.append(value)
	close()
	_role = role
	_local_id = local_id
	_channels = unique
	if role == "client":
		_peers.append(SERVER)
	return true

## Start a UDP ENet server. Returns a Godot Error code.
func host(port: int, channels: Array = [0], bind_address: String = "*") -> int:
	if port < 1 or port > 65535:
		return ERR_INVALID_PARAMETER
	if not configure("host", SERVER, channels):
		return ERR_INVALID_PARAMETER
	var peer := ENetMultiplayerPeer.new()
	peer.set_bind_ip(bind_address)
	var result: int = peer.create_server(port, MAX_PEERS)
	if result != OK:
		close()
		return result
	_attach(peer)
	return OK

## Start an asynchronous ENet connection. poll() updates the assigned client ID.
func connect_to_host(address: String, port: int, channels: Array = [0]) -> int:
	if address.is_empty() or port < 1 or port > 65535:
		return ERR_INVALID_PARAMETER
	if not configure("client", 2, channels):
		return ERR_INVALID_PARAMETER
	var peer := ENetMultiplayerPeer.new()
	var result: int = peer.create_client(address, port)
	if result != OK:
		close()
		return result
	_local_id = peer.get_unique_id()
	_attach(peer)
	return OK

func _attach(peer: ENetMultiplayerPeer) -> void:
	_transport = peer
	_transport.peer_connected.connect(_on_connected)
	_transport.peer_disconnected.connect(_on_disconnected)

func _on_connected(peer_id: int) -> void:
	if _role == "host":
		add_peer(peer_id)

func _on_disconnected(peer_id: int) -> void:
	if _role == "client" and peer_id == SERVER:
		close()
	else:
		remove_peer(peer_id)

## Register an authenticated connection on a host. Duplicate joins are rejected.
func add_peer(peer_id: int) -> bool:
	if _role != "host" or peer_id <= SERVER or peer_id in _peers or _peers.size() >= MAX_PEERS:
		return false
	_peers.append(peer_id)
	_peers.sort()
	peer_joined.emit(peer_id)
	return true

## Remove a connection and its queued traffic and replay counters.
func remove_peer(peer_id: int) -> bool:
	if peer_id not in _peers:
		return false
	_peers.erase(peer_id)
	_outgoing = _outgoing.filter(func(item: Dictionary) -> bool: return int(item["peer"]) != peer_id and int(item["packet"]["sender"]) != peer_id)
	for key in _seen.keys():
		if str(key).begins_with(str(peer_id) + ":"):
			_seen.erase(key)
	peer_left.emit(peer_id)
	return true

## Queue data to server (1), a connected peer, or broadcast (0).
## Hosts relay client traffic; broadcasts exclude the original sender.
func send_packet(target: int, channel: int, payload: Dictionary) -> bool:
	if _role == "closed" or channel not in _channels or not _json_safe(payload, 0):
		return false
	var packet: Dictionary = {"sender": _local_id, "target": target, "channel": channel, "sequence": _sequence + 1, "payload": payload.duplicate(true)}
	if not _valid_packet(packet) or not _route(packet):
		return false
	_sequence += 1
	return true

## Receive an envelope from an authenticated transport sender. Rejects spoofing,
## stale sequences, unknown channels, invalid destinations and queue overflow.
func receive(transport_sender: int, packet: Dictionary) -> bool:
	if not _valid_packet(packet):
		return false
	var sender: int = int(packet["sender"])
	if _role == "host":
		if transport_sender not in _peers or sender != transport_sender:
			return false
	elif _role == "client":
		if transport_sender != SERVER or sender == _local_id or int(packet["target"]) not in [BROADCAST, _local_id]:
			return false
	else:
		return false
	var key: String = "%d:%d" % [sender, int(packet["channel"])]
	if (not _seen.has(key) and _seen.size() >= (MAX_PEERS + 1) * 64) or int(packet["sequence"]) <= int(_seen.get(key, 0)):
		return false
	if not _route(packet):
		return false
	_seen[key] = int(packet["sequence"])
	return true

func _route(packet: Dictionary) -> bool:
	var target: int = int(packet["target"])
	var sender: int = int(packet["sender"])
	var recipients: Array = []
	var deliver: bool = target == _local_id or target == BROADCAST
	if _role == "client" and sender == _local_id:
		if target == _local_id:
			return false
		recipients.append(SERVER)
		deliver = false
	elif _role == "host":
		if target == BROADCAST:
			for peer_id in _peers:
				if peer_id != sender:
					recipients.append(peer_id)
		elif target != SERVER:
			if target not in _peers or target == sender:
				return false
			recipients.append(target)
	if _outgoing.size() + recipients.size() > MAX_QUEUE or (deliver and _inbox.size() >= MAX_QUEUE):
		return false
	for peer_id in recipients:
		_outgoing.append({"peer": peer_id, "packet": packet.duplicate(true)})
	if deliver:
		_inbox.append(packet.duplicate(true))
		packet_received.emit(sender, int(packet["channel"]), packet["payload"].duplicate(true))
	return true

func _valid_packet(packet: Dictionary) -> bool:
	if packet.size() != 5:
		return false
	for key in ["sender", "target", "channel", "sequence"]:
		if not packet.has(key) or not _integer(packet[key]):
			return false
	if int(packet["sender"]) < 1 or int(packet["target"]) < 0 or int(packet["sequence"]) < 1 or int(packet["channel"]) not in _channels:
		return false
	if not packet.get("payload") is Dictionary or not _json_safe(packet["payload"], 0):
		return false
	return JSON.stringify(packet).to_utf8_buffer().size() <= MAX_BYTES

func _integer(value: Variant) -> bool:
	if typeof(value) == TYPE_INT:
		return value >= -9007199254740991 and value <= 9007199254740991
	return typeof(value) == TYPE_FLOAT and is_finite(value) and value == floor(value) and abs(value) <= 9007199254740991.0

func _json_safe(value: Variant, depth: int) -> bool:
	if depth > 8:
		return false
	match typeof(value):
		TYPE_NIL, TYPE_BOOL:
			return true
		TYPE_INT:
			return _integer(value)
		TYPE_STRING:
			return value.length() <= MAX_BYTES
		TYPE_FLOAT:
			return is_finite(value)
		TYPE_ARRAY, TYPE_DICTIONARY:
			if value.size() > MAX_QUEUE:
				return false
			for key in value:
				if value is Dictionary:
					if not key is String or not _json_safe(value[key], depth + 1):
						return false
				elif not _json_safe(key, depth + 1):
					return false
			return true
	return false

## Consume owned copies of transport envelopes: {peer: int, packet: Dictionary}.
func drain_outgoing() -> Array:
	var result: Array = _outgoing.duplicate(true)
	_outgoing.clear()
	return result

## Consume received envelopes, including sender/channel/sequence/target/payload.
func drain_received() -> Array:
	var result: Array = _inbox.duplicate(true)
	_inbox.clear()
	return result

## Poll ENet with bounded receive work; failed sends stay queued for retry.
func poll() -> void:
	if _transport == null:
		return
	_transport.poll()
	if _transport == null:
		return
	if _transport.get_connection_status() == MultiplayerPeer.CONNECTION_DISCONNECTED:
		close()
		return
	if _transport.get_connection_status() != MultiplayerPeer.CONNECTION_CONNECTED:
		return
	for index in mini(_transport.get_available_packet_count(), MAX_QUEUE):
		var sender: int = _transport.get_packet_peer()
		var bytes: PackedByteArray = _transport.get_packet()
		if bytes.size() > MAX_BYTES:
			continue
		var parser := JSON.new()
		if parser.parse(bytes.get_string_from_utf8()) == OK and parser.data is Dictionary:
			receive(sender, parser.data)
	_transport.transfer_mode = MultiplayerPeer.TRANSFER_MODE_RELIABLE
	while not _outgoing.is_empty():
		var envelope: Dictionary = _outgoing[0]
		_transport.set_target_peer(int(envelope["peer"]))
		if _transport.put_packet(JSON.stringify(envelope["packet"]).to_utf8_buffer()) != OK:
			break
		_outgoing.pop_front()

## Snapshot logical state only. Live sockets are never serialized.
func save_state() -> Dictionary:
	return {"version": 1, "role": _role, "local_id": _local_id, "peers": _peers.duplicate(), "channels": _channels.duplicate(), "sequence": _sequence, "seen": _seen.duplicate(), "outgoing": _outgoing.duplicate(true), "inbox": _inbox.duplicate(true)}

## Restore a validated snapshot atomically, detached from any live transport.
func load_state(state: Dictionary) -> bool:
	var candidate := ChomuClientServerArchitectureFramework.new()
	if state.get("version") != 1 or not state.get("channels") is Array or not _integer(state.get("local_id")):
		return false
	var closed: bool = state.get("role") == "closed" and int(state["local_id"]) == 0
	if closed:
		if not candidate.configure("host", SERVER, state["channels"]):
			return false
		candidate.close()
	elif not candidate.configure(str(state.get("role")), int(state["local_id"]), state["channels"]):
		return false
	if not state.get("peers") is Array or not state.get("seen") is Dictionary or not state.get("outgoing") is Array or not state.get("inbox") is Array or not _integer(state.get("sequence")) or int(state["sequence"]) < 0:
		return false
	if candidate._role == "host":
		for peer_id in state["peers"]:
			if not _integer(peer_id) or not candidate.add_peer(int(peer_id)):
				return false
	elif state["peers"] != ([] if closed else [SERVER]):
		return false
	if state["outgoing"].size() > MAX_QUEUE or state["inbox"].size() > MAX_QUEUE or state["seen"].size() > (MAX_PEERS + 1) * 64:
		return false
	if closed and (not state["seen"].is_empty() or not state["outgoing"].is_empty() or not state["inbox"].is_empty() or int(state["sequence"]) != 0):
		return false
	for key in state["seen"]:
		if not key is String or not _integer(state["seen"][key]) or int(state["seen"][key]) < 1:
			return false
		var parts: PackedStringArray = key.split(":")
		if parts.size() != 2 or not parts[0].is_valid_int() or not parts[1].is_valid_int() or int(parts[0]) < 1 or int(parts[1]) not in candidate._channels:
			return false
	for packet in state["inbox"]:
		if not packet is Dictionary or not candidate._valid_packet(packet) or int(packet["target"]) not in [BROADCAST, candidate._local_id]:
			return false
	for envelope in state["outgoing"]:
		if not envelope is Dictionary or not _integer(envelope.get("peer")) or int(envelope["peer"]) not in candidate._peers or not envelope.get("packet") is Dictionary or not candidate._valid_packet(envelope["packet"]):
			return false
	close()
	_role = candidate._role
	_local_id = candidate._local_id
	_peers = candidate._peers.duplicate()
	_channels = candidate._channels.duplicate()
	_sequence = int(state["sequence"])
	_seen = state["seen"].duplicate()
	_outgoing = state["outgoing"].duplicate(true)
	_inbox = state["inbox"].duplicate(true)
	return true

## Close the socket and clear the session. Safe to call repeatedly.
func close() -> void:
	if _transport != null:
		_transport.close()
		_transport = null
	_role = "closed"
	_local_id = 0
	_peers.clear()
	_sequence = 0
	_seen.clear()
	_outgoing.clear()
	_inbox.clear()
