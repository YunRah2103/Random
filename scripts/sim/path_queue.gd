class_name PathQueue
extends RefCounted
## Bounded background A* queue built on WorkerThreadPool.
##
## Workers only read the immutable road graph (RoadNetwork.compute_path); they never
## touch the shared path cache. Results are handed back through a Mutex and applied -
## including the cache write - on the main thread in poll(). Every started task is
## always waited for, even when cancelled, so the pool stays balanced.

var network: RoadNetwork
## Maximum number of worker tasks alive at once.
var max_in_flight: int = 4

var _mutex := Mutex.new()
var _next_id: int = 1
## Main-thread bookkeeping: id -> {from, to, task, ready?, cancelled?}
var _pending: Dictionary = {}
## Worker-written results, guarded by `_mutex`: id -> PackedInt32Array
var _results: Dictionary = {}


func _init(p_network: RoadNetwork, p_max_in_flight: int = 4) -> void:
	network = p_network
	max_in_flight = maxi(1, p_max_in_flight)


## Queues an A* request. Returns the request id, or -1 when the queue is full or
## the input is invalid. Cached and trivial paths are returned through poll()
## without starting a worker.
func request(from_node: int, to_node: int) -> int:
	if network == null or from_node < 0 or to_node < 0:
		return -1
	if from_node >= network.node_count() or to_node >= network.node_count():
		return -1
	var request_id := _next_id
	_next_id += 1
	if from_node == to_node:
		_pending[request_id] = {
			"from": from_node, "to": to_node, "task": -1,
			"ready": PackedInt32Array([from_node]),
		}
		return request_id
	var cached := network.cached_path(from_node, to_node)
	if not cached.is_empty():
		_pending[request_id] = {
			"from": from_node, "to": to_node, "task": -1, "ready": cached,
		}
		return request_id
	if in_flight_count() >= max_in_flight:
		return -1
	var task := WorkerThreadPool.add_task(
		_solve.bind(request_id, from_node, to_node), false, "signal112_path"
	)
	_pending[request_id] = {"from": from_node, "to": to_node, "task": task}
	return request_id


## Non-blocking check. On completion returns {completed: true, path: PackedInt32Array}
## and stores the path in the road network cache (main thread only).
func poll(request_id: int) -> Dictionary:
	if not _pending.has(request_id):
		return {"completed": false, "path": PackedInt32Array()}
	var entry: Dictionary = _pending[request_id]
	if bool(entry.get("cancelled", false)):
		var cancelled_task := int(entry.get("task", -1))
		if cancelled_task >= 0 and not WorkerThreadPool.is_task_completed(cancelled_task):
			return {"completed": false, "path": PackedInt32Array()}
		if cancelled_task >= 0:
			WorkerThreadPool.wait_for_task_completion(cancelled_task)
			_mutex.lock()
			_results.erase(request_id)
			_mutex.unlock()
		_pending.erase(request_id)
		return {"completed": true, "path": PackedInt32Array()}
	if entry.has("ready"):
		var ready: PackedInt32Array = entry["ready"]
		_pending.erase(request_id)
		return {"completed": true, "path": ready}
	var task := int(entry.get("task", -1))
	if task >= 0 and not WorkerThreadPool.is_task_completed(task):
		return {"completed": false, "path": PackedInt32Array()}
	if task >= 0:
		WorkerThreadPool.wait_for_task_completion(task)
	_mutex.lock()
	var path: PackedInt32Array = _results.get(request_id, PackedInt32Array())
	_results.erase(request_id)
	_mutex.unlock()
	_pending.erase(request_id)
	network.cache_path(int(entry["from"]), int(entry["to"]), path)
	return {"completed": true, "path": path}


## Polls every pending request; returns how many completed.
func poll_all() -> int:
	var completed := 0
	for request_id in _pending.keys():
		if bool(poll(request_id)["completed"]):
			completed += 1
	return completed


## The request is discarded when its worker finishes; the task is still waited for.
func cancel(request_id: int) -> void:
	if _pending.has(request_id):
		_pending[request_id]["cancelled"] = true


func pending_count() -> int:
	return _pending.size()


func in_flight_count() -> int:
	var count := 0
	for entry in _pending.values():
		if int(entry.get("task", -1)) >= 0:
			count += 1
	return count


## Blocks until every task has been waited for. Always call before discarding the queue.
func shutdown() -> void:
	for request_id in _pending.keys():
		poll(request_id)
	for request_id in _pending.keys():
		var entry: Dictionary = _pending[request_id]
		var task := int(entry.get("task", -1))
		if task >= 0:
			WorkerThreadPool.wait_for_task_completion(task)
			_mutex.lock()
			_results.erase(request_id)
			_mutex.unlock()
	_pending.clear()


func _solve(request_id: int, from_node: int, to_node: int) -> void:
	var path := network.compute_path(from_node, to_node)
	_mutex.lock()
	_results[request_id] = path
	_mutex.unlock()
