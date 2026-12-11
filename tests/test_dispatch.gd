extends RefCounted


class FakeDefinition extends RefCounted:
	var services: Array = []
	var required_units: int = 1

	func _init(p_services: Array = [], p_required_units: int = 1) -> void:
		services = p_services
		required_units = p_required_units


class FakeIncident extends RefCounted:
	var id: int = 0
	var position: Vector2 = Vector2.ZERO
	var road_node: int = -1
	var definition: FakeDefinition = null

	func _init(
		p_id: int = 0,
		p_position: Vector2 = Vector2.ZERO,
		p_definition: FakeDefinition = null,
		p_road_node: int = -1
	) -> void:
		id = p_id
		position = p_position
		definition = p_definition
		road_node = p_road_node


func _make_network() -> RoadNetwork:
	var city := CityMapData.from_dict({
		"id": "dispatch-test",
		"display_name": "Dispatch Test City",
		"bounds": {"x": 0, "y": 0, "w": 1000, "h": 1000},
		"roads": [
			{"class": "primary", "name": "Main Street", "points": [[0, 0], [500, 0], [500, 500]]},
		],
	})
	var network := RoadNetwork.new()
	network.build_from_city(city)
	return network


func _make_units() -> Dictionary:
	return {
		1: Unit.create(1, "police", 0, Vector2(0, 0)),
		2: Unit.create(2, "police", 0, Vector2(480, 0)),
		3: Unit.create(3, "ambulance", 1, Vector2(500, 500)),
		4: Unit.create(4, "fire", 1, Vector2(500, 500)),
	}


func test_nearest_available() -> String:
	var units := _make_units()
	var engine := DispatchEngine.new(_make_network(), units)
	if engine.nearest_available("police", Vector2(450, 0)) != 2:
		return "expected the closest police unit (2)"
	var exclude: Array[int] = [2]
	if engine.nearest_available("police", Vector2(450, 0), exclude) != 1:
		return "an excluded unit should not be picked"
	var second: Unit = units[2]
	second.state = Unit.STATE_EN_ROUTE
	if engine.nearest_available("police", Vector2(450, 0)) != 1:
		return "busy units should be skipped"
	if engine.nearest_available("fire", Vector2(450, 0)) != 4:
		return "expected the fire unit (4)"
	if engine.nearest_available("ambulance", Vector2(450, 0)) != 3:
		return "expected the ambulance unit (3)"
	return ""


func test_straight_line_fallback_without_road_graph() -> String:
	var engine := DispatchEngine.new(RoadNetwork.new(), _make_units())
	if engine.nearest_available("police", Vector2(100, 0)) != 1:
		return "without a road graph the straight-line closest unit should win"
	if engine.nearest_available("police", Vector2(400, 0)) != 2:
		return "unit 2 should be closest around x=400"
	return ""


func test_suggest_for_incident() -> String:
	var engine := DispatchEngine.new(_make_network(), _make_units())
	var definition := FakeDefinition.new(["police", "ambulance"], 2)
	var incident := FakeIncident.new(7, Vector2(490, 0), definition)
	var suggested := engine.suggest_for_incident(incident)
	if suggested.size() != 2:
		return "expected 2 suggested units, got %d" % suggested.size()
	if not suggested.has(2):
		return "expected the nearest police unit (2), got %s" % suggested
	if not suggested.has(3):
		return "expected the ambulance unit (3), got %s" % suggested
	var extra_definition := FakeDefinition.new(["police"], 2)
	var extra_incident := FakeIncident.new(8, Vector2(0, 0), extra_definition)
	var both := engine.suggest_for_incident(extra_incident)
	if both.size() != 2:
		return "required_units should pull a second police unit, got %d" % both.size()
	return ""


func test_assign_sets_state_target_and_path() -> String:
	var network := _make_network()
	var units := _make_units()
	var engine := DispatchEngine.new(network, units)
	var incident := FakeIncident.new(42, Vector2(0, 0), FakeDefinition.new(["police"], 1))
	var selection: Array[int] = [2]
	if not engine.assign(selection, incident):
		return "assignment should succeed"
	var unit: Unit = units[2]
	if unit.state != Unit.STATE_EN_ROUTE:
		return "assigned unit should be en route, got %s" % unit.state
	if unit.target_incident_id != 42:
		return "target incident should be 42, got %d" % unit.target_incident_id
	if unit.path.is_empty():
		return "assigned unit should have a path"
	if unit.path[0] != network.nearest_node(Vector2(480, 0)):
		return "path should start at the unit's nearest node"
	if unit.path[unit.path.size() - 1] != network.nearest_node(Vector2(0, 0)):
		return "path should end at the incident node"
	return ""


func test_assign_uses_consistent_road_node() -> String:
	var network := _make_network()
	var units := _make_units()
	var engine := DispatchEngine.new(network, units)
	# road_node 0 is the node nearest to (0, 0), so it is trusted.
	var incident := FakeIncident.new(5, Vector2(0, 0), FakeDefinition.new(["fire"], 1), 0)
	var selection: Array[int] = [4]
	if not engine.assign(selection, incident):
		return "assignment with a consistent road node should succeed"
	var unit: Unit = units[4]
	if unit.path.is_empty() or unit.path[unit.path.size() - 1] != 0:
		return "path should end at the incident's road node"
	return ""


func test_assign_ignores_inconsistent_road_node() -> String:
	var network := _make_network()
	var units := _make_units()
	var engine := DispatchEngine.new(network, units)
	# road_node 0 is far from (500, 500): treat it as a foreign road index and snap the position.
	var incident := FakeIncident.new(6, Vector2(500, 500), FakeDefinition.new(["police"], 1), 0)
	var selection: Array[int] = [1]
	if not engine.assign(selection, incident):
		return "assignment should fall back to the incident position"
	var unit: Unit = units[1]
	if unit.path.is_empty() or unit.path[unit.path.size() - 1] != network.nearest_node(Vector2(500, 500)):
		return "path should end at the node nearest to the incident position"
	return ""


func test_assign_skips_units_taken_since_suggestion() -> String:
	var network := _make_network()
	var units := _make_units()
	var engine := DispatchEngine.new(network, units)
	var incident := FakeIncident.new(9, Vector2(0, 0), FakeDefinition.new(["police"], 2))
	var busy: Unit = units[1]
	busy.state = Unit.STATE_EN_ROUTE
	var selection: Array[int] = [1, 2]
	if not engine.assign(selection, incident):
		return "a mixed selection should still assign the available unit"
	if busy.state != Unit.STATE_EN_ROUTE or busy.path.size() > 0:
		return "the busy unit must not be re-tasked"
	var free: Unit = units[2]
	if free.state != Unit.STATE_EN_ROUTE:
		return "the available unit should be en route"
	return ""


func test_assign_rejects_invalid_selection() -> String:
	var network := _make_network()
	var units := _make_units()
	var engine := DispatchEngine.new(network, units)
	var incident := FakeIncident.new(1, Vector2.ZERO, FakeDefinition.new(["police"], 1))
	var empty: Array[int] = []
	if engine.assign(empty, incident):
		return "an empty selection should fail"
	var missing: Array[int] = [999]
	if engine.assign(missing, incident):
		return "an unknown unit should fail"
	var first: Unit = units[1]
	first.state = Unit.STATE_ON_SCENE
	var busy: Array[int] = [1]
	if engine.assign(busy, incident):
		return "a busy unit should fail"
	if first.state != Unit.STATE_ON_SCENE:
		return "a failed assignment must not change the unit"
	var duplicate: Array[int] = [2, 2]
	if engine.assign(duplicate, incident):
		return "a duplicate selection should fail"
	var valid: Array[int] = [2]
	if not engine.assign(valid, incident):
		return "a valid selection should still succeed"
	if engine.assign(valid, incident):
		return "assigning the same unit twice should fail"
	return ""
