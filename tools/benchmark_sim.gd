extends SceneTree
## Headless performance harness for the simulation layer.
##
## Run from the project root:
##   godot --headless --path . -s tools/benchmark_sim.gd
##
## The harness builds a large synthetic city, seeds a heavy incident load,
## dispatches units and times 3000 simulation ticks of sim.tick(0.1).
## It prints a table of timing, cache, load and memory measurements, then
## exits with code 0 when the run completes.

const CITY_SEED := 11
const CITY_SIZE := Vector2(3000.0, 3000.0)
const SIM_SEED := 112
const DIFFICULTY_ID := "nightmare"
const TICK_COUNT := 3000
const TICK_SECONDS := 0.1
const INITIAL_INCIDENTS := 48
const SPAWN_MULTIPLIER := 8.0
const DISPATCH_INTERVAL_TICKS := 10
const MAX_DISPATCH_EVALUATIONS := 16
const CACHE_PROBE_PAIRS := 64
const CACHE_PROBE_SEED := 9

## Budgets documented in docs/PERFORMANCE.md.
const DESKTOP_BUDGET_MS := 4.0
const ANDROID_BUDGET_MS := 8.0
const MEMORY_BUDGET_MB := 250.0
const BYTES_PER_MB := 1048576.0

var _rng := RandomNumberGenerator.new()

var _incidents_spawned := 0
var _incidents_closed := 0
var _incidents_resolved := 0
var _incidents_failed := 0
var _dispatch_passes := 0
var _dispatch_attempts := 0
var _dispatch_successes := 0
var _dispatch_usec := 0


func _initialize() -> void:
	var wall_start := Time.get_ticks_usec()
	_rng.seed = CACHE_PROBE_SEED
	var memory_before := OS.get_static_memory_usage()

	var city_start := Time.get_ticks_usec()
	var city := CityMapData.generate_synthetic(CITY_SEED, CITY_SIZE)
	var city_usec := Time.get_ticks_usec() - city_start

	var sim := Simulation.new()
	var setup_start := Time.get_ticks_usec()
	if not sim.setup(city, DIFFICULTY_ID, SIM_SEED):
		printerr("benchmark_sim: Simulation.setup() failed (empty road network?)")
		quit(1)
		return
	sim.start()
	sim.spawn_multiplier = SPAWN_MULTIPLIER
	var seeded := _seed_incidents(sim, INITIAL_INCIDENTS)
	sim.incident_created.connect(_on_incident_created)
	sim.incident_closed.connect(_on_incident_closed)
	var setup_usec := Time.get_ticks_usec() - setup_start
	var memory_after_setup := OS.get_static_memory_usage()

	var cache_probe := _probe_path_cache(sim)
	var max_cache_size := sim.network.cache_size()

	var samples: Array[int] = []
	var total_tick_usec := 0
	var peak_incidents := sim.incidents.size()
	var run_start := Time.get_ticks_usec()
	for tick_index in TICK_COUNT:
		if tick_index % DISPATCH_INTERVAL_TICKS == 0:
			var dispatch_start := Time.get_ticks_usec()
			_dispatch_pass(sim)
			_dispatch_usec += Time.get_ticks_usec() - dispatch_start
			max_cache_size = maxi(max_cache_size, sim.network.cache_size())
		var tick_start := Time.get_ticks_usec()
		sim.tick(TICK_SECONDS)
		var tick_usec := Time.get_ticks_usec() - tick_start
		samples.append(tick_usec)
		total_tick_usec += tick_usec
		peak_incidents = maxi(peak_incidents, sim.incidents.size())
	var run_usec := Time.get_ticks_usec() - run_start
	max_cache_size = maxi(max_cache_size, sim.network.cache_size())
	var memory_after := OS.get_static_memory_usage()
	var wall_usec := Time.get_ticks_usec() - wall_start

	samples.sort()
	_print_report(sim, {
		"city": city,
		"city_usec": city_usec,
		"setup_usec": setup_usec,
		"seeded": seeded,
		"samples": samples,
		"total_tick_usec": total_tick_usec,
		"run_usec": run_usec,
		"wall_usec": wall_usec,
		"peak_incidents": peak_incidents,
		"cache_probe": cache_probe,
		"max_cache_size": max_cache_size,
		"memory_before": memory_before,
		"memory_after_setup": memory_after_setup,
		"memory_after": memory_after,
	})
	quit(0)


## Inserts `count` generator-made incidents straight into the simulation and
## returns how many were created.
func _seed_incidents(sim: Simulation, count: int) -> int:
	var seeded := 0
	for _attempt in count:
		var incident: Incident = sim.generator.generate(sim.city, sim.clock.hour())
		if incident == null:
			continue
		incident.id = sim.next_incident_id
		sim.next_incident_id += 1
		sim.incidents[incident.id] = incident
		seeded += 1
	return seeded


## One dispatch round: rank open incidents by danger and assign the nearest
## available units to the most urgent ones. Skipped entirely while every unit
## is busy so the harness does not pay for pathfinding it cannot use.
func _dispatch_pass(sim: Simulation) -> void:
	_dispatch_passes += 1
	if sim.dispatch == null or sim.incidents.is_empty():
		return
	var has_idle_unit := false
	for unit in sim.units.values():
		if unit != null and unit.is_available():
			has_idle_unit = true
			break
	if not has_idle_unit:
		return
	var ids: Array[int] = []
	for key in sim.incidents.keys():
		if sim.incidents[key] != null:
			ids.append(int(key))
	ids.sort_custom(func(a: int, b: int) -> bool:
		var incident_a: Incident = sim.incidents[a]
		var incident_b: Incident = sim.incidents[b]
		if is_equal_approx(incident_a.danger, incident_b.danger):
			return a < b
		return incident_a.danger > incident_b.danger
	)
	var evaluated := 0
	for incident_id in ids:
		if evaluated >= MAX_DISPATCH_EVALUATIONS:
			break
		if not sim.incidents.has(incident_id):
			continue
		var incident: Incident = sim.incidents[incident_id]
		if incident == null or incident.is_finished():
			continue
		evaluated += 1
		var suggested: Array[int] = sim.dispatch.suggest_for_incident(incident)
		if suggested.is_empty():
			continue
		_dispatch_attempts += 1
		if sim.dispatch_units(incident_id, suggested):
			_dispatch_successes += 1


## Runs the same set of path queries twice on a cold cache so the second pass
## measures pure cache hits. Leaves the cache empty afterwards.
func _probe_path_cache(sim: Simulation) -> Dictionary:
	var result := {"pairs": 0, "first_pass_hits": 0, "second_pass_hits": 0}
	var network := sim.network
	if network == null or network.node_count() < 2:
		return result
	network.clear_cache()
	var pairs: Array[Vector2i] = []
	for _i in CACHE_PROBE_PAIRS:
		var from_node := _rng.randi_range(0, network.node_count() - 1)
		var to_node := _rng.randi_range(0, network.node_count() - 1)
		if from_node == to_node:
			to_node = (to_node + 1) % network.node_count()
		pairs.append(Vector2i(from_node, to_node))
	result["pairs"] = pairs.size()
	result["first_pass_hits"] = _count_cache_hits(network, pairs)
	result["second_pass_hits"] = _count_cache_hits(network, pairs)
	network.clear_cache()
	return result


## A query counts as a hit when it returned a path without growing the cache.
func _count_cache_hits(network: RoadNetwork, pairs: Array[Vector2i]) -> int:
	var hits := 0
	for pair in pairs:
		var size_before := network.cache_size()
		var path := network.shortest_path(pair.x, pair.y)
		if not path.is_empty() and network.cache_size() == size_before:
			hits += 1
	return hits


func _print_report(sim: Simulation, stats: Dictionary) -> void:
	var city: CityMapData = stats["city"]
	var samples: Array[int] = stats["samples"]
	var tick_count := samples.size()
	var avg_ms := _average_ms(samples)
	var p50_ms := _percentile_ms(samples, 0.50)
	var p95_ms := _percentile_ms(samples, 0.95)
	var p99_ms := _percentile_ms(samples, 0.99)
	var max_ms := _max_ms(samples)
	var total_tick_ms := float(stats["total_tick_usec"]) / 1000.0
	var run_ms := float(stats["run_usec"]) / 1000.0
	var dispatch_ms := float(_dispatch_usec) / 1000.0
	var throughput := 0.0
	if int(stats["run_usec"]) > 0:
		throughput = float(tick_count) / (float(stats["run_usec"]) / 1000000.0)
	var memory_before := int(stats["memory_before"])
	var memory_after := int(stats["memory_after"])
	var memory_available := memory_before > 0 or memory_after > 0
	var memory_total_mb := float(memory_after) / BYTES_PER_MB
	var memory_delta_mb := float(memory_after - memory_before) / BYTES_PER_MB
	var memory_delta_text := "%.1f MB" % memory_delta_mb
	if memory_delta_mb >= 0.0:
		memory_delta_text = "+" + memory_delta_text
	var probe: Dictionary = stats["cache_probe"]
	var game_minutes := float(tick_count) * TICK_SECONDS * GameClock.MINUTES_PER_REAL_SECOND

	print("=".repeat(78))
	print(" SIGNAL 112 - headless simulation benchmark")
	print("=".repeat(78))
	_row("City", "%s (%.0f x %.0f m)" % [city.display_name, city.bounds.size.x, city.bounds.size.y])
	_row("Roads / buildings", "%d / %d" % [city.roads.size(), city.buildings.size()])
	_row("Graph nodes / edges", "%d / %d" % [sim.network.node_count(), sim.network.edge_count])
	_row("Units / stations", "%d / %d" % [sim.units.size(), sim.stations.size()])
	_row("Difficulty", "%s, spawn multiplier x%.1f" % [sim.difficulty.id, SPAWN_MULTIPLIER])
	_row("Clock", "speed %.1fx" % sim.clock.speed)
	_row("Ticks", "%d x %.1f s = %.1f game minutes" % [tick_count, TICK_SECONDS, game_minutes])
	print("-".repeat(78))
	_row("Metric", "Value", "Budget", "Status")
	print("-".repeat(78))
	_row("City generation", "%.2f ms" % (float(stats["city_usec"]) / 1000.0))
	_row("Simulation setup", "%.2f ms" % (float(stats["setup_usec"]) / 1000.0))
	_row("Seeded incidents", "%d" % int(stats["seeded"]))
	_row("Total tick time", "%.1f ms" % total_tick_ms)
	_row("Total run (tick loop)", "%.1f ms" % run_ms)
	_row("Benchmark wall time", "%.1f ms" % (float(stats["wall_usec"]) / 1000.0))
	_row("Average ms/tick", "%.3f ms" % avg_ms, "%.1f ms" % DESKTOP_BUDGET_MS, _budget_status(avg_ms))
	_row("p50 ms/tick", "%.3f ms" % p50_ms)
	_row("p95 ms/tick", "%.3f ms" % p95_ms, "%.1f ms" % DESKTOP_BUDGET_MS, _budget_status(p95_ms))
	_row("p99 ms/tick", "%.3f ms" % p99_ms)
	_row("Max ms/tick", "%.3f ms" % max_ms)
	_row("Throughput", "%.0f ticks/s" % throughput)
	_row("Dispatch overhead", "%.1f ms in %d passes" % [dispatch_ms, _dispatch_passes])
	_row("Dispatch assignment", "%d/%d assigned" % [_dispatch_successes, _dispatch_attempts])
	_row("Peak incidents", "%d" % int(stats["peak_incidents"]))
	_row("Spawned during run", "%d" % _incidents_spawned)
	_row("Closed during run", "%d (%d resolved, %d failed)" % [_incidents_closed, _incidents_resolved, _incidents_failed])
	_row("Open incidents at end", "%d" % sim.incidents.size())
	_row("Units busy at end", "%d / %d" % [sim.active_units(), sim.units.size()])
	_row("Path cache probe", "repeat %d/%d hits, first pass %d/%d" % [
		int(probe["second_pass_hits"]), int(probe["pairs"]),
		int(probe["first_pass_hits"]), int(probe["pairs"]),
	])
	_row("Path cache peak", "%d / %d entries" % [int(stats["max_cache_size"]), RoadNetwork.MAX_CACHE_ENTRIES])
	if memory_available:
		_row("Memory before", "%.1f MB" % (float(memory_before) / BYTES_PER_MB))
		_row("Memory after setup", "%.1f MB" % (float(stats["memory_after_setup"]) / BYTES_PER_MB))
		_row("Memory after run", "%.1f MB" % memory_total_mb, "%.0f MB" % MEMORY_BUDGET_MB, "PASS" if memory_total_mb <= MEMORY_BUDGET_MB else "FAIL")
		_row("Memory delta", memory_delta_text)
	else:
		_row("Memory", "not reported on this platform")
	print("-".repeat(78))
	var verdict := "PASS - within the 4 ms desktop simulation budget"
	if avg_ms > ANDROID_BUDGET_MS or p95_ms > ANDROID_BUDGET_MS or (memory_available and memory_total_mb > MEMORY_BUDGET_MB):
		verdict = "FAIL - over the 8 ms Android simulation budget or the 250 MB memory budget"
	elif avg_ms > DESKTOP_BUDGET_MS or p95_ms > DESKTOP_BUDGET_MS:
		verdict = "WARN - over the 4 ms desktop budget, within the 8 ms Android budget"
	print("RESULT: %s" % verdict)
	print("")


func _row(label: String, value: String, budget: String = "", status: String = "") -> void:
	var line := "%-26s %-36s %-10s %s" % [label, value, budget, status]
	print(line.rstrip(" "))


func _budget_status(value_ms: float) -> String:
	if value_ms <= DESKTOP_BUDGET_MS:
		return "PASS"
	if value_ms <= ANDROID_BUDGET_MS:
		return "WARN"
	return "FAIL"


## Mean tick time in milliseconds (0 when no samples were collected).
func _average_ms(samples: Array[int]) -> float:
	if samples.is_empty():
		return 0.0
	var total := 0
	for sample in samples:
		total += sample
	return float(total) / float(samples.size()) / 1000.0


## Nearest-rank percentile of an already sorted sample array.
func _percentile_ms(sorted_samples: Array[int], fraction: float) -> float:
	if sorted_samples.is_empty():
		return 0.0
	var index := clampi(ceili(fraction * float(sorted_samples.size())) - 1, 0, sorted_samples.size() - 1)
	return float(sorted_samples[index]) / 1000.0


func _max_ms(sorted_samples: Array[int]) -> float:
	if sorted_samples.is_empty():
		return 0.0
	return float(sorted_samples[sorted_samples.size() - 1]) / 1000.0


func _on_incident_created(_incident: Incident) -> void:
	_incidents_spawned += 1


func _on_incident_closed(_incident: Incident, report: Dictionary) -> void:
	_incidents_closed += 1
	if bool(report.get("success", false)):
		_incidents_resolved += 1
	else:
		_incidents_failed += 1
