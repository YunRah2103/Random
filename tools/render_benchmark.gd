extends SceneTree
## Windowed rendering benchmark for the real game scene.
##
## Run from the project root - never with --headless:
##   godot --path . -s tools/render_benchmark.gd -- --autostart
##
## The harness boots scenes/main.tscn, lets it warm up for a fixed number of
## frames (~2 s at 60 FPS) and then records per-frame delta times for ~8 s of
## real rendering. It reports average FPS, p50/p95/p99/max frame times and
## exits with code 0 on PASS, 1 on FAIL against the 60 FPS (16.67 ms) budget.
##
## Unlike tools/benchmark_sim.gd this measures actual frames drawn by the GPU,
## so it needs a window and a display. Headless runs are rejected: the dummy
## renderer never draws anything and its "FPS" is meaningless.

const MAIN_SCENE_PATH := "res://scenes/main.tscn"

## Warmup is counted in frames, not seconds: shader compilation, font glyph
## caching and the first redraws happen in the first frames no matter how long
## they take, so a fixed frame count skips them reliably.
const WARMUP_FRAMES := 120
## Sampling runs until this many seconds of frame deltas have been recorded
## (~480 frames at 60 FPS).
const SAMPLE_SECONDS := 8.0
## Below this many samples the percentiles are not trustworthy.
const MIN_SAMPLES := 60
## 60 FPS target: 1000 ms / 60 = 16.67 ms per frame.
const FRAME_BUDGET_MS := 1000.0 / 60.0
const BYTES_PER_MB := 1048576.0

var _engine: Node = null
var _warmup_frames := 0
var _samples: Array[float] = []
var _sampled_seconds := 0.0
var _collecting := false
var _reported := false


func _initialize() -> void:
	if DisplayServer.get_name() == "headless":
		printerr("render_benchmark: rendering FPS cannot be measured headless.")
		printerr("Run it windowed: godot --path . -s tools/render_benchmark.gd -- --autostart")
		quit(1)
		return
	var packed: PackedScene = load(MAIN_SCENE_PATH) as PackedScene
	if packed == null:
		printerr("render_benchmark: could not load %s" % MAIN_SCENE_PATH)
		quit(1)
		return
	_engine = packed.instantiate()
	if _engine == null:
		printerr("render_benchmark: could not instantiate %s" % MAIN_SCENE_PATH)
		quit(1)
		return
	root.add_child(_engine)


## Frame-driven state machine: warm up, then record deltas until the sample
## window is full. Returning true ends the main loop after the report.
func _process(delta: float) -> bool:
	if _reported:
		return true
	if not _collecting:
		_warmup_frames += 1
		if _warmup_frames >= WARMUP_FRAMES:
			_collecting = true
		return false
	if delta <= 0.0 or not is_finite(delta):
		return false
	_samples.append(delta)
	_sampled_seconds += delta
	if _sampled_seconds < SAMPLE_SECONDS:
		return false
	_reported = true
	quit(_print_report())
	return true


## Prints the result table and returns the process exit code (0 = PASS).
func _print_report() -> int:
	var window_size := DisplayServer.window_get_size()
	var memory_bytes := OS.get_static_memory_usage()
	var sample_count := _samples.size()

	var sorted_samples: Array[float] = []
	sorted_samples.assign(_samples)
	sorted_samples.sort()

	var total_seconds := 0.0
	for sample in _samples:
		total_seconds += sample
	var average_ms := 0.0
	var average_fps := 0.0
	if sample_count > 0 and total_seconds > 0.0:
		average_ms = total_seconds * 1000.0 / float(sample_count)
		average_fps = float(sample_count) / total_seconds
	var p50_ms := _percentile_ms(sorted_samples, 0.50)
	var p95_ms := _percentile_ms(sorted_samples, 0.95)
	var p99_ms := _percentile_ms(sorted_samples, 0.99)
	var max_ms := _max_ms(sorted_samples)

	var enough_samples := sample_count >= MIN_SAMPLES
	var average_ok := enough_samples and average_ms <= FRAME_BUDGET_MS
	var p95_ok := enough_samples and p95_ms <= FRAME_BUDGET_MS
	var passed := average_ok and p95_ok

	print("=".repeat(78))
	print(" SIGNAL 112 - windowed rendering benchmark (real frames)")
	print("=".repeat(78))
	_row("CPU", _or_unknown(OS.get_processor_name()))
	_row("GPU", _video_adapter_name())
	_row("Renderer", _rendering_method())
	_row("Window", "%d x %d" % [window_size.x, window_size.y])
	_row("Autostart", "yes" if _has_autostart_arg() else "no (pass -- --autostart)")
	_row("Warmup", "%d frames" % WARMUP_FRAMES)
	_row("Sample window", "%.2f s" % total_seconds)
	print("-".repeat(78))
	_row("Metric", "Value", "Budget", "Status")
	print("-".repeat(78))
	_row("Frames sampled", "%d" % sample_count, "%d min" % MIN_SAMPLES, "PASS" if enough_samples else "FAIL")
	_row("Average FPS", "%.1f" % average_fps)
	_row("Average frame", "%.2f ms" % average_ms, "%.2f ms" % FRAME_BUDGET_MS, "PASS" if average_ok else "FAIL")
	_row("p50 frame", "%.2f ms" % p50_ms)
	_row("p95 frame", "%.2f ms" % p95_ms, "%.2f ms" % FRAME_BUDGET_MS, "PASS" if p95_ok else "FAIL")
	_row("p99 frame", "%.2f ms" % p99_ms)
	_row("Max frame", "%.2f ms" % max_ms)
	if memory_bytes > 0:
		_row("Memory", "%.1f MB" % (float(memory_bytes) / BYTES_PER_MB))
	else:
		_row("Memory", "not reported on this platform")
	print("-".repeat(78))
	if passed:
		print("RESULT: PASS - average and p95 frame times are within the %.2f ms (60 FPS) budget" % FRAME_BUDGET_MS)
	else:
		print("RESULT: FAIL - %s" % _failure_reason(sample_count, enough_samples, average_ms, p95_ms))
	print("")
	return 0 if passed else 1


func _failure_reason(sample_count: int, enough_samples: bool, average_ms: float, p95_ms: float) -> String:
	if not enough_samples:
		return "only %d samples collected (need %d)" % [sample_count, MIN_SAMPLES]
	var over: Array[String] = []
	if average_ms > FRAME_BUDGET_MS:
		over.append("average %.2f ms" % average_ms)
	if p95_ms > FRAME_BUDGET_MS:
		over.append("p95 %.2f ms" % p95_ms)
	return "%s over the %.2f ms (60 FPS) budget" % [" and ".join(over), FRAME_BUDGET_MS]


## GPU adapter name when the RenderingServer exposes it, "unknown" otherwise.
func _video_adapter_name() -> String:
	if RenderingServer.has_method("get_video_adapter_name"):
		return _or_unknown(str(RenderingServer.call("get_video_adapter_name")))
	return "unknown"


## Active rendering method (forward_plus, mobile or gl_compatibility).
func _rendering_method() -> String:
	if RenderingServer.has_method("get_current_rendering_method"):
		return _or_unknown(str(RenderingServer.call("get_current_rendering_method")))
	return "unknown"


## True when --autostart is on the command line, matching how scripts/main.gd
## detects it (dashes trimmed, checked in both engine and user args).
func _has_autostart_arg() -> bool:
	for arg in OS.get_cmdline_args() + OS.get_cmdline_user_args():
		if str(arg).trim_prefix("-").trim_prefix("-") == "autostart":
			return true
	return false


func _or_unknown(value: String) -> String:
	var trimmed := value.strip_edges()
	return trimmed if not trimmed.is_empty() else "unknown"


func _row(label: String, value: String, budget: String = "", status: String = "") -> void:
	print(("%-26s %-36s %-10s %s" % [label, value, budget, status]).rstrip(" "))


## Nearest-rank percentile of an already sorted sample array, in milliseconds.
func _percentile_ms(sorted_samples: Array[float], fraction: float) -> float:
	if sorted_samples.is_empty():
		return 0.0
	var index := clampi(ceili(fraction * float(sorted_samples.size())) - 1, 0, sorted_samples.size() - 1)
	return sorted_samples[index] * 1000.0


func _max_ms(sorted_samples: Array[float]) -> float:
	if sorted_samples.is_empty():
		return 0.0
	return sorted_samples[sorted_samples.size() - 1] * 1000.0
