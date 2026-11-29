extends RefCounted
const Impl := preload("res://addons/chomu_systems/physics/bond_graph.gd")

func run(t: Node) -> void:
	var graph := Impl.new()
	t.add_child(graph)
	var chunks: Array[RigidBody3D] = []
	var indices: Array[int] = []
	for index: int in range(4):
		var body := RigidBody3D.new()
		body.position.y = float(index) * 2.0
		graph.add_child(body)
		chunks.append(body)
		indices.append(graph.add_chunk(body, index == 0))
	var released: Array[int] = []
	graph.chunk_released.connect(func(index: int): released.append(index))
	graph.add_bond(0, 1, 100.0)
	graph.add_bond(1, 2, 10.0)
	graph.add_bond(2, 3, 10.0)
	t.check("F-56 registration and initial freeze", indices == [0, 1, 2, 3] and chunks[1].freeze and chunks[2].freeze and chunks[3].freeze, "sequential indices; unanchored bodies frozen")
	graph.apply_impact(3, 5.0)
	t.check("F-56 weak impact", graph.bonds_remaining() == 3 and released.is_empty() and graph.is_connected_to_anchor(3), "tower stays connected")
	graph.apply_impact(3, 10.0)
	t.check("F-56 strength equality holds", graph.bonds_remaining() == 3 and chunks[3].freeze and released.is_empty(), "breaking requires strictly greater stress")
	graph.apply_impact(3, 20.0)
	t.check("F-56 strong top impact", graph.bonds_remaining() == 2 and not graph.is_connected_to_anchor(3) and graph.is_connected_to_anchor(2), "only top bond breaks")
	t.check("F-56 release only above break", not chunks[3].freeze and chunks[2].freeze and chunks[1].freeze and released == [3], "one physical release and one signal")
	graph.apply_impact(3, 1000.0)
	t.check("F-56 detached impact is isolated", graph.bonds_remaining() == 2 and released == [3], "no propagation across broken bonds or repeated release")
	graph.apply_impact(0, 1000.0)
	t.check("F-56 anchor never released", graph.bonds_remaining() == 0 and graph.is_connected_to_anchor(0) and not released.has(0) and released.size() == 3, "anchor remains protected after all bonds break")
	graph.free()

	# The top bond survives; stress one hop down breaks the middle bond.
	# The bottom bond receives 8 * 0.5 * 0.5 == 2 and survives equality.
	var tower := Impl.new()
	t.add_child(tower)
	var upper_chunks: Array[RigidBody3D] = []
	for index: int in range(4):
		var body := RigidBody3D.new()
		tower.add_child(body)
		upper_chunks.append(body)
		tower.add_chunk(body, index == 0)
	var upper_released: Array[int] = []
	tower.chunk_released.connect(func(index: int): upper_released.append(index))
	tower.add_bond(0, 1, 2.0)
	tower.add_bond(1, 2, 3.0)
	tower.add_bond(2, 3, 100.0)
	tower.apply_impact(3, 8.0)
	t.check("F-56 attenuated stress", tower.bonds_remaining() == 2 and tower.is_connected_to_anchor(1) and not tower.is_connected_to_anchor(2), "half stress per hop breaks the middle bond")
	t.check("F-56 entire detached component releases", upper_released == [2, 3] and not upper_chunks[2].freeze and not upper_chunks[3].freeze and upper_chunks[1].freeze, "bonded upper pair releases together")
	# Reattach and weaken both lower bonds to verify propagation continues past
	# a bond marked for breaking, even at very small positive stress.
	tower.add_bond(1, 2, 0.0001)
	tower.add_bond(0, 1, 0.0001)
	tower.apply_impact(3, 0.001)
	t.check("F-56 propagation through pending breaks", tower.bonds_remaining() == 1 and not tower.is_connected_to_anchor(1) and not upper_chunks[1].freeze and upper_released == [2, 3, 1], "tiny stress reaches both lower bonds; releases remain unique")
	tower.free()
