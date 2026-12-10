extends SceneTree
## Minimal headless test runner.
##
## Every `tests/test_*.gd` file extends RefCounted and exposes `test_*` methods.
## A test returns "" on success or a failure message string.

const TESTS_DIR := "res://tests"

var _passed := 0
var _failed := 0


func _initialize() -> void:
	pass


func _process(_delta: float) -> bool:
	# Run once, after the SceneTree root is live, so widget tests can add Controls to
	# the tree and get their _ready() called exactly like in the running game.
	for file in DirAccess.get_files_at(TESTS_DIR):
		if file.begins_with("test_") and file.ends_with(".gd"):
			_run_file(file)
	print("")
	print("Tests: %d passed, %d failed" % [_passed, _failed])
	quit(1 if _failed > 0 else 0)
	return true


func _run_file(file: String) -> void:
	var script: GDScript = load(TESTS_DIR.path_join(file))
	if script == null or not script.can_instantiate():
		_failure(file, "<load>", "could not load test script")
		return
	var instance: RefCounted = script.new()
	for method in instance.get_method_list():
		var method_name: String = method.name
		if not method_name.begins_with("test_"):
			continue
		var result: Variant = instance.call(method_name)
		if not (result is String):
			_failure(file, method_name, "returned no result (runtime error?)")
		elif result != "":
			_failure(file, method_name, result)
		else:
			_passed += 1
			print("PASS %s :: %s" % [file, method_name])


func _failure(file: String, test: String, message: String) -> void:
	_failed += 1
	printerr("FAIL %s :: %s - %s" % [file, test, message])
