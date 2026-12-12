extends RefCounted
## Headless tests for AudioManager and the generated WAV assets.
##
## Nothing here needs an audio device: the manager skips playback on the dummy
## driver, and the WAV checks read the files with FileAccess.

const WAV_HEADER_BYTES := 44


func test_sound_declarations_are_complete() -> String:
	if AudioManager.SOUNDS.is_empty():
		return "SOUNDS should declare at least one sound"
	for id in AudioManager.known_ids():
		var entry: Dictionary = AudioManager.SOUNDS[id]
		var path := str(entry.get("path", ""))
		if not path.begins_with("res://audio/"):
			return "%s should live under res://audio/, got '%s'" % [id, path]
		if not path.ends_with(".wav"):
			return "%s should point at a .wav file" % id
		var linear := float(entry.get("volume", -1.0))
		if linear < 0.0 or linear > 1.0:
			return "%s has an out-of-range volume %.2f" % [id, linear]
		if str(entry.get("category", "")).is_empty():
			return "%s should declare a bus-like category" % id
	return ""


func test_sound_files_exist_and_are_valid_wav() -> String:
	for id in AudioManager.known_ids():
		var path := AudioManager.sound_path(id)
		if not FileAccess.file_exists(path):
			return "%s: missing %s (run tools/generate_audio.py)" % [id, path]
		var file := FileAccess.open(path, FileAccess.READ)
		if file == null:
			return "%s: could not open %s" % [id, path]
		var bytes := file.get_buffer(file.get_length())
		file.close()
		var problem := _wav_problem(bytes)
		if not problem.is_empty():
			return "%s (%s): %s" % [id, path, problem]
	return ""


func test_id_validation_and_categories() -> String:
	if AudioManager.has_sound(""):
		return "the empty id should not be a sound"
	if AudioManager.has_sound("no_such_sound"):
		return "unknown ids should not be declared"
	if not AudioManager.sound_path("no_such_sound").is_empty():
		return "unknown ids should have no path"
	if not AudioManager.sound_category("no_such_sound").is_empty():
		return "unknown ids should have no category"
	var expected := {
		"dispatch_beep": "ui",
		"radio_squelch": "sfx",
		"siren_loop": "sfx",
		"alarm_chime": "ui",
		"city_ambience": "ambience",
		"call_alert": "ui",
		"unit_arrived": "sfx",
		"action_success": "sfx",
		"action_fail": "ui",
		"call_resolved": "ui",
		"call_failed": "ui",
		"hospital_arrival": "sfx",
	}
	for key in expected.keys():
		var id := str(key)
		if not AudioManager.has_sound(id):
			return "expected sound %s to be declared" % id
		var actual := AudioManager.sound_category(id)
		if actual != str(expected[key]):
			return "%s should belong to '%s', got '%s'" % [id, expected[key], actual]
	return ""


func test_volume_clamping() -> String:
	var cases: Array[Array] = [[-2.0, 0.0], [0.0, 0.0], [0.35, 0.35], [1.0, 1.0], [3.0, 1.0]]
	for entry in cases:
		var actual := AudioManager.clamp_volume(float(entry[0]))
		if not is_equal_approx(actual, float(entry[1])):
			return "clamp_volume(%f) = %f, expected %f" % [entry[0], actual, entry[1]]
	var manager := AudioManager.new()
	var result := ""
	if not is_equal_approx(manager.volume("sfx"), 1.0):
		result = "categories should default to full volume"
	else:
		manager.set_volume("sfx", 2.0)
		if not is_equal_approx(manager.volume("sfx"), 1.0):
			result = "set_volume should clamp above 1.0"
		manager.set_volume("sfx", -1.0)
		if result.is_empty() and not is_equal_approx(manager.volume("sfx"), 0.0):
			result = "set_volume should clamp below 0.0"
		manager.set_volume("ambience", 0.25)
		if result.is_empty() and not is_equal_approx(manager.volume("ambience"), 0.25):
			result = "set_volume should store the linear value"
	manager.free()
	return result


func test_unknown_id_fails_gracefully() -> String:
	var manager := AudioManager.new()
	var result := ""
	if manager.play("no_such_sound"):
		result = "play() should return false for unknown ids"
	elif manager.is_loaded("no_such_sound"):
		result = "is_loaded() should be false for unknown ids"
	elif not manager.loaded_ids().is_empty():
		result = "nothing should be loaded before a sound is requested"
	manager.stop("no_such_sound")
	manager.stop_all()
	manager.free()
	return result


func test_known_sounds_load_without_audio_device() -> String:
	var manager := AudioManager.new()
	var result := ""
	for id in AudioManager.known_ids():
		if not manager.is_loaded(id):
			result = "%s should load from %s" % [id, AudioManager.sound_path(id)]
			break
		if not manager.play(id):
			result = "play('%s') should succeed when the file exists" % id
			break
	if result.is_empty() and manager.loaded_ids().size() != AudioManager.SOUNDS.size():
		result = "expected %d loaded ids, got %d" % [AudioManager.SOUNDS.size(), manager.loaded_ids().size()]
	manager.stop_all()
	manager.free()
	return result


func test_pool_voices_in_tree() -> String:
	var manager := _spawn()
	var result := ""
	if manager._pool.size() != AudioManager.POOL_SIZE:
		result = "expected a pool of %d voices, got %d" % [AudioManager.POOL_SIZE, manager._pool.size()]
	elif manager._voice_sound.size() != AudioManager.POOL_SIZE:
		result = "every voice should track its sound id"
	elif not manager.play("dispatch_beep"):
		result = "play('dispatch_beep') should succeed in the tree"
	elif manager._pool[0].stream == null:
		result = "the voice should receive the loaded stream"
	elif manager._voice_sound[0] != "dispatch_beep":
		result = "the voice should remember which sound it plays"
	manager.stop("dispatch_beep")
	if result.is_empty() and not manager._voice_sound[0].is_empty():
		result = "stop() should release the voice"
	manager.play("alarm_chime")
	manager.stop_all()
	if result.is_empty() and not manager._voice_sound[0].is_empty():
		result = "stop_all() should clear every voice"
	_despawn(manager)
	return result


func _wav_problem(bytes: PackedByteArray) -> String:
	if bytes.size() < WAV_HEADER_BYTES:
		return "too small to be a WAV (%d bytes)" % bytes.size()
	if bytes.slice(0, 4).get_string_from_ascii() != "RIFF":
		return "missing RIFF header"
	if bytes.slice(8, 12).get_string_from_ascii() != "WAVE":
		return "missing WAVE signature"
	var has_format := false
	var data_size := 0
	var offset := 12
	while offset + 8 <= bytes.size():
		var chunk_id := bytes.slice(offset, offset + 4).get_string_from_ascii()
		var chunk_size := bytes.decode_u32(offset + 4)
		var body := offset + 8
		if chunk_id == "fmt " and chunk_size >= 16 and body + 16 <= bytes.size():
			has_format = true
			if bytes.decode_u16(body) != 1:
				return "expected PCM samples"
			if bytes.decode_u16(body + 2) != 1:
				return "expected mono audio"
			if bytes.decode_u32(body + 4) != 22050:
				return "expected 22050 Hz"
			if bytes.decode_u16(body + 14) != 16:
				return "expected 16-bit samples"
		elif chunk_id == "data":
			data_size = chunk_size
		offset = body + chunk_size + (chunk_size % 2)
	if not has_format:
		return "missing fmt chunk"
	if data_size <= 0:
		return "data chunk is empty"
	return ""


func _spawn() -> AudioManager:
	var manager := AudioManager.new()
	var root: Window = (Engine.get_main_loop() as SceneTree).root
	root.add_child(manager)
	return manager


func _despawn(manager: AudioManager) -> void:
	if manager.get_parent() != null:
		manager.get_parent().remove_child(manager)
	manager.free()
