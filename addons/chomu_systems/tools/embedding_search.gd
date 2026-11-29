extends RefCounted
class_name ChomuEmbeddingSearch
## Local lexical embeddings and a small single-layer HNSW-style index.
## Partial semantic search: hashed features, no learned model or synonyms.

const DIM := 256
const M := 8
const EF := 32

class NodeRecord:
	var id: Variant
	var vector: PackedFloat32Array
	var neighbors: Array[int] = []

	func _init(p_id: Variant, p_vector: PackedFloat32Array) -> void:
		id = p_id
		vector = p_vector

var _nodes: Array[NodeRecord] = []
var _entry_point: int = -1

static func embed(text: String) -> PackedFloat32Array:
	var result := PackedFloat32Array()
	result.resize(DIM)
	var cleaned := ""
	for character in text.to_lower():
		var code := character.unicode_at(0)
		if (code >= 97 and code <= 122) or (code >= 48 and code <= 57) or code >= 128:
			cleaned += character
		else:
			cleaned += " "
	for word in cleaned.split(" ", false):
		_hash_feature(result, "w:" + word, 1.5)
		for trigram in _extract_trigrams("^" + word + "$"):
			_hash_feature(result, "c:" + trigram, 0.5)
	_normalize(result)
	return result

static func _hash_feature(vector: PackedFloat32Array, feature: String, weight: float) -> void:
	var hashed: int = feature.hash() & 0xFFFFFFFF
	var bucket: int = hashed % DIM
	vector[bucket] += weight if (hashed & 256) == 0 else -weight

static func _extract_trigrams(text: String) -> Array[String]:
	var trigrams: Array[String] = []
	for i in range(maxi(0, text.length() - 2)):
		trigrams.append(text.substr(i, 3))
	return trigrams

static func _normalize(vector: PackedFloat32Array) -> void:
	var magnitude := 0.0
	for value in vector:
		magnitude += value * value
	if magnitude > 0.0:
		magnitude = sqrt(magnitude)
		for i in range(vector.size()):
			vector[i] /= magnitude

static func _cosine_similarity(a: PackedFloat32Array, b: PackedFloat32Array) -> float:
	var dot := 0.0
	for i in range(a.size()):
		dot += a[i] * b[i]
	return clampf(dot, -1.0, 1.0)

static func _l2_distance(a: PackedFloat32Array, b: PackedFloat32Array) -> float:
	var total := 0.0
	for i in range(a.size()):
		var difference := a[i] - b[i]
		total += difference * difference
	return sqrt(total)

func add(id: Variant, text: String) -> void:
	var vector := embed(text)
	var nearest := _find_nearest(vector, M)
	var inserted := _nodes.size()
	var record := NodeRecord.new(id, vector)
	_nodes.append(record)
	if _entry_point < 0:
		_entry_point = inserted
	for neighbor_idx in nearest:
		record.neighbors.append(neighbor_idx)
		_nodes[neighbor_idx].neighbors.append(inserted)
	# Remove the reverse edge as well, keeping the bounded graph undirected.
	for neighbor_idx in nearest:
		_prune(neighbor_idx)

func _prune(index: int) -> void:
	var record := _nodes[index]
	if record.neighbors.size() <= M:
		return
	var scores: Dictionary = {}
	for neighbor_idx in record.neighbors:
		scores[neighbor_idx] = _cosine_similarity(record.vector, _nodes[neighbor_idx].vector)
	record.neighbors.sort_custom(func(a: int, b: int) -> bool:
		return scores[a] > scores[b] if scores[a] != scores[b] else a < b
	)
	while record.neighbors.size() > M:
		var removed: int = record.neighbors.pop_back()
		_nodes[removed].neighbors.erase(index)

func _find_nearest(query: PackedFloat32Array, count: int) -> Array[int]:
	var candidates: Array[int] = []
	var scores: Array[float] = []
	for i in range(_nodes.size()):
		candidates.append(i)
		scores.append(_cosine_similarity(query, _nodes[i].vector))
	candidates.sort_custom(func(a: int, b: int) -> bool:
		return scores[a] > scores[b] if scores[a] != scores[b] else a < b
	)
	return candidates.slice(0, maxi(0, count))

static func _rank_before(a: Dictionary, b: Dictionary) -> bool:
	return a["score"] > b["score"] if a["score"] != b["score"] else a["idx"] < b["idx"]

func search(query: String, k: int = 5) -> Array[Dictionary]:
	if _nodes.is_empty() or k <= 0:
		return []
	var vector := embed(query)
	var breadth := maxi(EF, k)
	var first := {"idx": _entry_point, "score": _cosine_similarity(vector, _nodes[_entry_point].vector)}
	var candidates: Array[Dictionary] = [first]
	var best: Array[Dictionary] = [first]
	var visited: Dictionary = {_entry_point: true}
	while not candidates.is_empty():
		candidates.sort_custom(_rank_before)
		var current: Dictionary = candidates.pop_front()
		if best.size() >= breadth and _rank_before(best.back(), current):
			break
		var current_idx: int = current["idx"]
		for neighbor_idx in _nodes[current_idx].neighbors:
			if visited.has(neighbor_idx):
				continue
			visited[neighbor_idx] = true
			var candidate := {"idx": neighbor_idx, "score": _cosine_similarity(vector, _nodes[neighbor_idx].vector)}
			if best.size() < breadth or _rank_before(candidate, best.back()):
				candidates.append(candidate)
				best.append(candidate)
				best.sort_custom(_rank_before)
				if best.size() > breadth:
					best.pop_back()
	return _results(best, k)

func brute_force(query: String, k: int = 5) -> Array[Dictionary]:
	if k <= 0:
		return []
	var vector := embed(query)
	var ranked: Array[Dictionary] = []
	for i in range(_nodes.size()):
		ranked.append({"idx": i, "score": _cosine_similarity(vector, _nodes[i].vector)})
	ranked.sort_custom(_rank_before)
	return _results(ranked, k)

func _results(ranked: Array[Dictionary], k: int) -> Array[Dictionary]:
	var results: Array[Dictionary] = []
	for i in range(mini(k, ranked.size())):
		var index: int = ranked[i]["idx"]
		results.append({"id": _nodes[index].id, "score": ranked[i]["score"]})
	return results

func index_scene(root: Node) -> void:
	if not is_instance_valid(root):
		return
	_add_nodes_from_scene(root)

func _add_nodes_from_scene(node: Node) -> void:
	var text_parts: Array[String] = [str(node.name), node.get_class()]
	for group in node.get_groups():
		text_parts.append(str(group))
	if node.has_meta("description"):
		text_parts.append(str(node.get_meta("description")))
	add(node.get_instance_id(), " ".join(text_parts))
	for child in node.get_children():
		_add_nodes_from_scene(child)
