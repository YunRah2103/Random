extends RefCounted


func _make_network() -> RoadNetwork:
	var city := CityMapData.from_dict({
		"id": "unit-test",
		"display_name": "Unit Test City",
		"bounds": {"x": 0, "y": 0, "w": 400, "h": 400},
		"roads": [
			{"class": "primary", "name": "Main Street", "points": [[0, 0], [100, 0], [200, 0]]},
		],
	})
	var network := RoadNetwork.new()
	network.build_from_city(city)
	return network


func test_service_defaults() -> String:
	var police := Unit.create(1, "police", 10, Vector2.ZERO)
	if not is_equal_approx(police.speed_kph, 70.0):
		return "police speed should be 70 kph, got %f" % police.speed_kph
	if police.crew != 2 or police.crew_max != 2:
		return "police crew should be 2/2, got %d/%d" % [police.crew, police.crew_max]
	if police.equipment.is_empty():
		return "police unit should carry equipment"
	var fire := Unit.create(2, "fire", 10, Vector2.ZERO)
	if not is_equal_approx(fire.speed_kph, 45.0) or fire.crew != 4:
		return "fire defaults should be 45 kph and 4 crew"
	var ambulance := Unit.create(3, "ambulance", 10, Vector2.ZERO)
	if not is_equal_approx(ambulance.speed_kph, 65.0) or ambulance.crew != 2:
		return "ambulance defaults should be 65 kph and 2 crew"
	if not police.is_available():
		return "a new unit should be available"
	return ""


func test_movement_along_path() -> String:
	var network := _make_network()
	var unit := Unit.create(1, "police", 0, Vector2.ZERO)
	unit.speed_kph = 60.0
	unit.state = Unit.STATE_EN_ROUTE
	unit.assign_path(network.shortest_path(0, 2))
	if unit.path.size() != 3:
		return "expected a 3-node path, got %d" % unit.path.size()
	# 60 kph = 1000 m per game minute, so 0.15 min covers 150 m.
	unit.tick(0.15, network)
	if not is_equal_approx(unit.path_travelled, 150.0):
		return "expected 150 m travelled, got %f" % unit.path_travelled
	if unit.path_index != 1:
		return "expected path_index 1, got %d" % unit.path_index
	if not unit.position.is_equal_approx(Vector2(150, 0)):
		return "expected position (150, 0), got %s" % unit.position
	if unit.state != Unit.STATE_EN_ROUTE:
		return "unit should still be en route, state is %s" % unit.state
	unit.tick(0.1, network)
	if unit.state != Unit.STATE_ON_SCENE:
		return "path exhaustion should move the unit on scene, state is %s" % unit.state
	if unit.path_index != 2:
		return "expected path_index 2 after arrival, got %d" % unit.path_index
	if not unit.position.is_equal_approx(Vector2(200, 0)):
		return "unit should stop at the path end, got %s" % unit.position
	return ""


func test_fatigue_reduces_speed_and_recovers() -> String:
	var unit := Unit.create(1, "police", 0, Vector2.ZERO)
	if not is_equal_approx(unit.effective_speed(), 70.0):
		return "a fresh unit should run at full speed, got %f" % unit.effective_speed()
	unit.fatigue = 100.0
	if not is_equal_approx(unit.effective_speed(), 70.0 * 0.7):
		return "max fatigue should slow the unit by 30%%, got %f" % unit.effective_speed()
	unit.fatigue = 50.0
	if not is_equal_approx(unit.effective_speed(), 70.0 * 0.85):
		return "half fatigue should slow the unit by 15%%, got %f" % unit.effective_speed()
	unit.fatigue = 0.0
	unit.state = Unit.STATE_EN_ROUTE
	unit.tick(10.0, null)
	if unit.fatigue <= 0.0:
		return "working should raise fatigue"
	var raised := unit.fatigue
	unit.state = Unit.STATE_RESTING
	unit.tick(10.0, null)
	if unit.fatigue >= raised:
		return "resting should lower fatigue"
	if unit.fatigue < 0.0 or unit.fatigue > Unit.MAX_FATIGUE:
		return "fatigue should stay within 0-100, got %f" % unit.fatigue
	return ""


func test_returning_unit_goes_idle_at_path_end() -> String:
	var network := _make_network()
	var unit := Unit.create(1, "police", 0, Vector2(200, 0))
	unit.state = Unit.STATE_RETURNING
	unit.assign_path(network.shortest_path(2, 0))
	unit.tick(1.0, network)
	if unit.state != Unit.STATE_IDLE:
		return "a returning unit should go idle when its path ends, state is %s" % unit.state
	if not unit.position.is_equal_approx(Vector2(0, 0)):
		return "returning unit should end at the station node, got %s" % unit.position
	return ""


func test_availability() -> String:
	var unit := Unit.create(1, "ambulance", 5, Vector2.ZERO)
	if not unit.is_available():
		return "an idle unit with crew should be available"
	unit.state = Unit.STATE_EN_ROUTE
	if unit.is_available():
		return "an en route unit should not be available"
	unit.state = Unit.STATE_IDLE
	unit.crew = 0
	if unit.is_available():
		return "a unit without crew should not be available"
	return ""


func test_dict_round_trip() -> String:
	var unit := Unit.create(12, "fire", 3, Vector2(42.5, -17.25))
	unit.state = Unit.STATE_EN_ROUTE
	unit.fatigue = 37.5
	unit.crew = 3
	unit.target_incident_id = 9
	unit.assign_path(PackedInt32Array([4, 5, 6]))
	unit.path_index = 1
	unit.path_travelled = 55.5
	var restored := Unit.from_dict(unit.to_dict())
	if restored.id != unit.id or restored.service != unit.service:
		return "round trip lost the unit identity"
	if restored.unit_name != unit.unit_name or restored.station_id != unit.station_id:
		return "round trip lost the name or station"
	if not restored.position.is_equal_approx(unit.position):
		return "round trip lost the position"
	if restored.state != unit.state or restored.target_incident_id != unit.target_incident_id:
		return "round trip lost the state or target"
	if not is_equal_approx(restored.speed_kph, unit.speed_kph):
		return "round trip lost the speed"
	if not is_equal_approx(restored.fatigue, unit.fatigue):
		return "round trip lost the fatigue"
	if restored.crew != unit.crew or restored.crew_max != unit.crew_max:
		return "round trip lost the crew"
	if restored.equipment != unit.equipment:
		return "round trip lost the equipment"
	if restored.path != unit.path or restored.path_index != unit.path_index:
		return "round trip lost the path state"
	if not is_equal_approx(restored.path_travelled, unit.path_travelled):
		return "round trip lost the travelled distance"
	return ""


func test_station_units_round_trip() -> String:
	var station := Station.create(4, "Central", "police", Vector2(12, 34))
	station.add_unit(7)
	station.add_unit(8)
	station.add_unit(7)
	if station.unit_count() != 2:
		return "station should not duplicate units, got %d" % station.unit_count()
	if not station.remove_unit(7):
		return "an existing unit should be removable"
	if station.remove_unit(99):
		return "an unknown unit should not be removable"
	var restored := Station.from_dict(station.to_dict())
	if restored.id != station.id or restored.name != station.name or restored.service != station.service:
		return "station round trip lost its identity"
	if not restored.position.is_equal_approx(station.position):
		return "station round trip lost its position"
	if restored.unit_ids != station.unit_ids:
		return "station round trip lost its unit ids"
	return ""
