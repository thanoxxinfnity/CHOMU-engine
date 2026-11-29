extends Node
class_name ChomuPlayMode
## In-process multiplayer simulation. Each bot owns a seeded RNG and loopback queues.
## No sockets, headless child processes, or per-client Tracy sessions are created.

@export var speed: float = 5.0
@export var tick_dt: float = 1.0 / 60.0

class LoopbackLink:
	var to_server: Array[Dictionary] = []
	var to_client: Array[Dictionary] = []

class BotClient:
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	var link: LoopbackLink = LoopbackLink.new()
	var snapshot: Dictionary = {}
	var sent: int = 0
	var received: int = 0
	var last_ack_tick: int = -1
	var total_rtt_ticks: int = 0

var tick: int = 0
var server_players: Dictionary = {}
var _clients: Array[BotClient] = []

## Reset the session. Player/client IDs are zero-based; nonpositive counts are empty.
func start(n_clients: int, seed: int) -> void:
	tick = 0
	server_players.clear()
	_clients.clear()
	for client_id in maxi(n_clients, 0):
		var client: BotClient = BotClient.new()
		client.rng.seed = seed + client_id
		_clients.append(client)
		server_players[client_id] = Vector2.ZERO

## Run one complete input -> authoritative movement -> snapshot exchange.
func step_tick() -> void:
	tick += 1
	for client in _clients:
		var movement := Vector2(
			client.rng.randf_range(-1.0, 1.0),
			client.rng.randf_range(-1.0, 1.0)
		).limit_length(1.0)
		client.link.to_server.append({"tick": tick, "input": movement})
		client.sent += 1

	for client_id in _clients.size():
		var client: BotClient = _clients[client_id]
		for packet in client.link.to_server:
			var movement: Vector2 = packet["input"]
			var position: Vector2 = server_players[client_id]
			server_players[client_id] = position + movement * speed * tick_dt
		client.link.to_server.clear()

	for client in _clients:
		client.link.to_client.append({
			"tick": tick,
			"ack_tick": tick,
			"players": server_players.duplicate(true),
		})
	for client in _clients:
		for packet in client.link.to_client:
			client.snapshot = packet
			client.received += 1
			client.last_ack_tick = packet["ack_tick"]
			# Immediate loopback completes within this tick, so RTT is zero ticks.
			client.total_rtt_ticks += tick - client.last_ack_tick
		client.link.to_client.clear()

## Return detached statistics in client ID order.
func stats() -> Array:
	var result: Array = []
	for client in _clients:
		var average: float = 0.0
		if client.received > 0:
			average = float(client.total_rtt_ticks) / float(client.received)
		result.append({
			"sent": client.sent,
			"received": client.received,
			"last_ack_tick": client.last_ack_tick,
			"avg_rtt_ticks": average,
		})
	return result

## Return a detached copy of the latest authoritative snapshot for this client.
func client_snapshot(client_id: int) -> Dictionary:
	if client_id < 0 or client_id >= _clients.size():
		return {}
	return _clients[client_id].snapshot.duplicate(true)
