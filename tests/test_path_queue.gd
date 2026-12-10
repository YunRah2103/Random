extends RefCounted
## Stress tests for the WorkerThreadPool path queue: every async result must equal
## the pure A* result and the shared cache must stay consistent.

const MAX_WAIT_STEPS := 20000


func _make_network() -> RoadNetwork:
	var network := RoadNetwork.new()
	network.build_from_city(CityMapData.generate_synthetic(7, Vector2(1200, 900)))
	return network


func _drain(queue: PathQueue, ids: Array[int]) -> Dictionary:
	var results := {}
	var steps := 0
	while results.size() < ids.size() and steps < MAX_WAIT_STEPS:
		for request_id in ids:
			if results.has(request_id):
				continue
			var outcome := queue.poll(request_id)
			if bool(outcome["completed"]):
				results[request_id] = outcome["path"]
		steps += 1
		if results.size() < ids.size():
			OS.delay_msec(1)
	return results


func test_request_completes_with_the_pure_astar_result() -> String:
	var network := _make_network()
	var queue := PathQueue.new(network)
	var a := network.nearest_node(Vector2(10, 10))
	var b := network.nearest_node(Vector2(1190, 890))
	var request_id := queue.request(a, b)
	if request_id < 0:
		return "request was rejected"
	var results := _drain(queue, [request_id])
	if not results.has(request_id):
		queue.shutdown()
		return "request never completed"
	var expected := network.compute_path(a, b)
	if results[request_id] != expected:
		queue.shutdown()
		return "async path differs from the pure A* result"
	if network.cached_path(a, b).is_empty():
		queue.shutdown()
		return "poll should store the completed path in the shared cache"
	queue.shutdown()
	return ""


func test_trivial_and_cached_requests_complete_without_workers() -> String:
	var network := _make_network()
	var queue := PathQueue.new(network)
	var a := network.nearest_node(Vector2(10, 10))
	var same := queue.request(a, a)
	if same < 0:
		return "trivial request was rejected"
	var trivial := queue.poll(same)
	if not bool(trivial["completed"]) or trivial["path"] != PackedInt32Array([a]):
		return "trivial path is wrong"
	var b := network.nearest_node(Vector2(600, 450))
	network.shortest_path(a, b)
	var cached := queue.request(a, b)
	var cached_outcome := queue.poll(cached)
	if not bool(cached_outcome["completed"]):
		queue.shutdown()
		return "a cached request should complete immediately"
	queue.shutdown()
	return ""


func test_concurrent_waves_are_deterministic() -> String:
	var network := _make_network()
	var queue := PathQueue.new(network, 8)
	var rng := RandomNumberGenerator.new()
	rng.seed = 99
	var pairs: Array = []
	for i in 120:
		pairs.append([
			network.nearest_node(Vector2(rng.randf() * 1200.0, rng.randf() * 900.0)),
			network.nearest_node(Vector2(rng.randf() * 1200.0, rng.randf() * 900.0)),
		])
	for wave in 3:
		var requested: Array = []
		for pair in pairs:
			var request_id := queue.request(pair[0], pair[1])
			if request_id >= 0:
				requested.append({"id": request_id, "from": pair[0], "to": pair[1]})
		var ids: Array[int] = []
		for entry in requested:
			ids.append(int(entry["id"]))
		var results := _drain(queue, ids)
		if results.size() != ids.size():
			queue.shutdown()
			return "wave %d: only %d of %d requests completed" % [wave, results.size(), ids.size()]
		for entry in requested:
			var expected := network.compute_path(int(entry["from"]), int(entry["to"]))
			if results[int(entry["id"])] != expected:
				queue.shutdown()
				return "wave %d: an async path differs from the pure A* result" % wave
	if network.cache_size() > RoadNetwork.MAX_CACHE_ENTRIES:
		queue.shutdown()
		return "the shared cache exceeded its bound (%d)" % network.cache_size()
	queue.shutdown()
	return ""


func test_cancel_discards_the_result() -> String:
	var network := _make_network()
	var queue := PathQueue.new(network)
	var a := network.nearest_node(Vector2(10, 10))
	var b := network.nearest_node(Vector2(1190, 890))
	var request_id := queue.request(a, b)
	if request_id < 0:
		return "request was rejected"
	queue.cancel(request_id)
	var results := _drain(queue, [request_id])
	if not results.has(request_id):
		queue.shutdown()
		return "a cancelled request must still be waited for"
	if not results[request_id].is_empty():
		queue.shutdown()
		return "a cancelled result should be discarded"
	if not network.cached_path(a, b).is_empty():
		queue.shutdown()
		return "a cancelled result should not be cached"
	queue.shutdown()
	return ""


func test_in_flight_tasks_stay_bounded() -> String:
	var network := _make_network()
	var queue := PathQueue.new(network, 2)
	var a := network.nearest_node(Vector2(10, 10))
	var accepted := 0
	for i in 8:
		var b := network.nearest_node(Vector2(100.0 + i * 100.0, 800.0))
		if queue.request(a, b) >= 0:
			accepted += 1
	if accepted == 0:
		queue.shutdown()
		return "no request was accepted"
	if queue.in_flight_count() > queue.max_in_flight:
		queue.shutdown()
		return "in-flight tasks (%d) exceed the cap (%d)" % [queue.in_flight_count(), queue.max_in_flight]
	queue.shutdown()
	return ""
