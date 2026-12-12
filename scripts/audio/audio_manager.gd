class_name AudioManager
extends Node
## Pooled audio player for SIGNAL 112's procedural sound effects and ambience.
##
## Sounds are declared in [constant SOUNDS] as id -> file, linear volume and a
## bus-like category. A small pool of [AudioStreamPlayer] children plays them, so
## overlapping beeps never cut each other off, and category volumes act as
## linear multipliers on top of each sound's own volume.
##
## Missing files fail silently ([method play] returns false) instead of spamming
## errors, and in headless runs with the dummy audio driver playback is skipped
## while the manager still reports success, so tests never need an audio device.

const POOL_SIZE := 10
const MIN_VOLUME_DB := -80.0

const SOUNDS := {
	"dispatch_beep": {"path": "res://audio/sfx/dispatch_beep.wav", "volume": 0.9, "category": "ui"},
	"radio_squelch": {"path": "res://audio/sfx/radio_squelch.wav", "volume": 0.7, "category": "sfx"},
	"siren_loop": {"path": "res://audio/sfx/siren_loop.wav", "volume": 0.8, "category": "sfx", "loop": true},
	"alarm_chime": {"path": "res://audio/sfx/alarm_chime.wav", "volume": 0.9, "category": "ui"},
	"city_ambience": {"path": "res://audio/ambience/city_ambience.wav", "volume": 0.5, "category": "ambience", "loop": true},
	"call_alert": {"path": "res://audio/sfx/call_alert.wav", "volume": 0.9, "category": "ui"},
	"unit_arrived": {"path": "res://audio/sfx/unit_arrived.wav", "volume": 0.7, "category": "sfx"},
	"action_success": {"path": "res://audio/sfx/action_success.wav", "volume": 0.6, "category": "sfx"},
	"action_fail": {"path": "res://audio/sfx/action_fail.wav", "volume": 0.55, "category": "ui"},
	"call_resolved": {"path": "res://audio/sfx/call_resolved.wav", "volume": 0.8, "category": "ui"},
	"call_failed": {"path": "res://audio/sfx/call_failed.wav", "volume": 0.7, "category": "ui"},
	"hospital_arrival": {"path": "res://audio/sfx/hospital_arrival.wav", "volume": 0.65, "category": "sfx"},
}

var _pool: Array[AudioStreamPlayer] = []
var _voice_sound: Array[String] = []
var _next_voice := 0
var _streams: Dictionary = {}
var _missing: Dictionary = {}
var _category_volume: Dictionary = {}


func _ready() -> void:
	_ensure_pool()


## True when [param id] is one of the declared sounds.
static func has_sound(id: String) -> bool:
	return SOUNDS.has(id)


## Res path of a declared sound ("" for unknown ids).
static func sound_path(id: String) -> String:
	if not SOUNDS.has(id):
		return ""
	return str((SOUNDS[id] as Dictionary).get("path", ""))


## Bus-like category of a declared sound ("" for unknown ids).
static func sound_category(id: String) -> String:
	if not SOUNDS.has(id):
		return ""
	return str((SOUNDS[id] as Dictionary).get("category", "sfx"))


## Clamps a linear volume to the usable 0..1 range.
static func clamp_volume(linear: float) -> float:
	return clampf(linear, 0.0, 1.0)


## True when a real audio device is available. Headless CI runs the dummy
## driver, where starting players is pointless.
static func audio_output_available() -> bool:
	if DisplayServer.get_name() == "headless":
		return false
	var device := AudioServer.get_output_device().strip_edges().to_lower()
	return not device.is_empty() and device != "dummy"


## Every declared sound id, in declaration order.
static func known_ids() -> Array[String]:
	var ids: Array[String] = []
	for key in SOUNDS.keys():
		ids.append(str(key))
	return ids


## Plays a sound. Returns true when the id is known and its file loaded, false
## for unknown ids or missing files. Under the dummy driver the request is
## accepted but nothing is started.
func play(id: String) -> bool:
	var stream := _stream_for(id)
	if stream == null:
		return false
	_ensure_pool()
	var index := _pick_voice()
	var player := _pool[index]
	_voice_sound[index] = id
	player.stream = stream
	player.volume_db = _sound_volume_db(id)
	if _can_play():
		player.play()
	return true


## Stops every voice currently playing [param id].
func stop(id: String) -> void:
	for index in _pool.size():
		if _voice_sound[index] == id:
			_pool[index].stop()
			_voice_sound[index] = ""


## Stops all voices.
func stop_all() -> void:
	for index in _pool.size():
		_pool[index].stop()
		_voice_sound[index] = ""


## Sets the linear volume multiplier for a bus-like category (clamped to 0..1).
func set_volume(category: String, linear: float) -> void:
	if category.is_empty():
		return
	_category_volume[category] = clamp_volume(linear)
	for index in _pool.size():
		if _pool[index].playing and SOUNDS.has(_voice_sound[index]):
			_pool[index].volume_db = _sound_volume_db(_voice_sound[index])


## Linear volume multiplier of a category (1.0 when never set).
func volume(category: String) -> float:
	return float(_category_volume.get(category, 1.0))


## True when [param id] is declared and its stream is available.
func is_loaded(id: String) -> bool:
	return _stream_for(id) != null


## Ids whose streams have been loaded so far.
func loaded_ids() -> Array[String]:
	var ids: Array[String] = []
	for key in SOUNDS.keys():
		var id := str(key)
		if _streams.has(id):
			ids.append(id)
	return ids


func _ensure_pool() -> void:
	if not _pool.is_empty():
		return
	for index in POOL_SIZE:
		var player := AudioStreamPlayer.new()
		player.name = "Voice%d" % index
		add_child(player)
		_pool.append(player)
		_voice_sound.append("")


func _can_play() -> bool:
	return is_inside_tree() and audio_output_available()


## Picks a free voice, or recycles the next one round-robin when all are busy.
func _pick_voice() -> int:
	var count := _pool.size()
	for offset in count:
		var free_index := (_next_voice + offset) % count
		if not _pool[free_index].playing:
			_next_voice = (free_index + 1) % count
			return free_index
	var reused := _next_voice
	_next_voice = (reused + 1) % count
	return reused


func _sound_volume_db(id: String) -> float:
	var entry: Dictionary = SOUNDS.get(id, {})
	var linear := float(entry.get("volume", 1.0)) * volume(str(entry.get("category", "sfx")))
	return _linear_to_db(linear)


func _linear_to_db(linear: float) -> float:
	if linear <= 0.0:
		return MIN_VOLUME_DB
	return maxf(linear_to_db(linear), MIN_VOLUME_DB)


## Loads and caches a sound once. Missing files are remembered so repeated
## play() calls stay quiet instead of retrying (and logging) every time.
func _stream_for(id: String) -> AudioStream:
	if not SOUNDS.has(id):
		return null
	if _streams.has(id):
		return _streams[id] as AudioStream
	if _missing.has(id):
		return null
	var entry: Dictionary = SOUNDS[id]
	var path := str(entry.get("path", ""))
	var stream: AudioStream = null
	if FileAccess.file_exists(path):
		stream = _load_raw_wav(path)
	if stream == null and ResourceLoader.exists(path):
		stream = load(path) as AudioStream
	if stream == null:
		_missing[id] = true
		return null
	if bool(entry.get("loop", false)) and stream is AudioStreamWAV:
		stream = _make_looping(stream as AudioStreamWAV)
	_streams[id] = stream
	return stream


## Reads a plain PCM WAV straight from disk into an AudioStreamWAV. This is the
## fast path for raw files in a dev checkout (or before Godot's import step);
## exported builds fall back to the imported resource when the raw file is absent.
func _load_raw_wav(path: String) -> AudioStreamWAV:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return null
	var bytes := file.get_buffer(file.get_length())
	file.close()
	if bytes.size() < 44:
		return null
	if bytes.slice(0, 4).get_string_from_ascii() != "RIFF":
		return null
	if bytes.slice(8, 12).get_string_from_ascii() != "WAVE":
		return null
	var wav := AudioStreamWAV.new()
	var found_format := false
	var data := PackedByteArray()
	var offset := 12
	while offset + 8 <= bytes.size():
		var chunk_id := bytes.slice(offset, offset + 4).get_string_from_ascii()
		var chunk_size := bytes.decode_u32(offset + 4)
		var body := offset + 8
		if chunk_id == "fmt " and chunk_size >= 16 and body + 16 <= bytes.size():
			if bytes.decode_u16(body) != 1:
				return null # only plain PCM
			wav.stereo = bytes.decode_u16(body + 2) == 2
			wav.mix_rate = bytes.decode_u32(body + 4)
			var bits := bytes.decode_u16(body + 14)
			if bits == 16:
				wav.format = AudioStreamWAV.FORMAT_16_BITS
			elif bits == 8:
				wav.format = AudioStreamWAV.FORMAT_8_BITS
			else:
				return null
			found_format = true
		elif chunk_id == "data":
			var available := mini(chunk_size, bytes.size() - body)
			data = bytes.slice(body, body + available)
		offset = body + chunk_size + (chunk_size % 2)
	if not found_format or data.is_empty():
		return null
	wav.data = data
	return wav


## Duplicates the imported WAV and marks it as a forward loop, so looping never
## mutates the shared imported resource.
func _make_looping(source: AudioStreamWAV) -> AudioStreamWAV:
	var wav := source.duplicate() as AudioStreamWAV
	wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
	wav.loop_begin = 0
	wav.loop_end = int(wav.get_length() * wav.mix_rate)
	return wav
