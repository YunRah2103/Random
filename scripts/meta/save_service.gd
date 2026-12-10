class_name SaveService
extends RefCounted
## Versioned JSON save slots under `user://saves/<slot>.json`.
## Writes go to a temporary file first and are then renamed into place, so a
## crash mid-save never leaves a half-written slot behind.

const SAVE_DIR := "user://saves"
const SAVE_VERSION := 1
const SAVE_EXTENSION := ".json"
const MAX_SLOT_LENGTH := 64


func save_world(state: Dictionary, slot: String) -> bool:
	if not is_valid_slot(slot):
		return false
	if not _ensure_save_dir():
		return false
	var payload := {
		"version": SAVE_VERSION,
		"saved_at": int(Time.get_unix_time_from_system()),
		"state": state,
	}
	var path := slot_path(slot)
	var temp_path := path + ".tmp"
	var file := FileAccess.open(temp_path, FileAccess.WRITE)
	if file == null:
		return false
	file.store_string(JSON.stringify(payload, "\t"))
	file.close()
	var error := DirAccess.rename_absolute(temp_path, path)
	if error != OK:
		# Some platforms refuse to rename over an existing file.
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(path)
		error = DirAccess.rename_absolute(temp_path, path)
	if error != OK:
		DirAccess.remove_absolute(temp_path)
		return false
	return true


## Returns the saved state, or an empty dictionary when the slot is missing,
## unreadable, corrupt or written by an unsupported save version.
func load_world(slot: String) -> Dictionary:
	if not is_valid_slot(slot):
		return {}
	var path := slot_path(slot)
	if not FileAccess.file_exists(path):
		return {}
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not (parsed is Dictionary):
		return {}
	var wrapper: Dictionary = parsed
	if int(wrapper.get("version", 0)) != SAVE_VERSION:
		return {}
	var state: Variant = wrapper.get("state", {})
	if not (state is Dictionary):
		return {}
	return (state as Dictionary).duplicate(true)


## Slot names of every readable save, sorted alphabetically.
func list_saves() -> Array[String]:
	var slots: Array[String] = []
	if not DirAccess.dir_exists_absolute(SAVE_DIR):
		return slots
	for file_name in DirAccess.get_files_at(SAVE_DIR):
		if not file_name.ends_with(SAVE_EXTENSION):
			continue
		var slot := file_name.trim_suffix(SAVE_EXTENSION)
		if is_valid_slot(slot):
			slots.append(slot)
	slots.sort()
	return slots


func delete_save(slot: String) -> bool:
	if not is_valid_slot(slot):
		return false
	var path := slot_path(slot)
	if not FileAccess.file_exists(path):
		return false
	return DirAccess.remove_absolute(path) == OK


func has_save(slot: String) -> bool:
	return is_valid_slot(slot) and FileAccess.file_exists(slot_path(slot))


## A slot may contain letters, digits, dashes and underscores (64 chars max).
static func is_valid_slot(slot: String) -> bool:
	if slot.is_empty() or slot.length() > MAX_SLOT_LENGTH:
		return false
	for i in slot.length():
		var code := slot.unicode_at(i)
		var is_letter := (code >= 65 and code <= 90) or (code >= 97 and code <= 122)
		var is_digit := code >= 48 and code <= 57
		var is_separator := code == 45 or code == 95  # '-' and '_'
		if not (is_letter or is_digit or is_separator):
			return false
	return not _is_reserved_name(slot)


static func slot_path(slot: String) -> String:
	return SAVE_DIR.path_join(slot + SAVE_EXTENSION)


static func _is_reserved_name(slot: String) -> bool:
	# Windows reserves these device names even when they carry an extension.
	var lower := slot.to_lower()
	if lower == "con" or lower == "prn" or lower == "aux" or lower == "nul":
		return true
	if lower.length() == 4 and (lower.begins_with("com") or lower.begins_with("lpt")):
		var digit := lower.unicode_at(3)
		return digit >= 49 and digit <= 57
	return false


func slot_metadata(slot: String) -> Dictionary:
	if not is_valid_slot(slot):
		return {}
	var path := slot_path(slot)
	if not FileAccess.file_exists(path):
		return {}
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not (parsed is Dictionary) or int(parsed.get("version", 0)) != SAVE_VERSION:
		return {}
	return {"slot": slot, "saved_at": int(parsed.get("saved_at", 0)), "state": parsed.get("state", {})}


func _ensure_save_dir() -> bool:
	if DirAccess.dir_exists_absolute(SAVE_DIR):
		return true
	return DirAccess.make_dir_recursive_absolute(SAVE_DIR) == OK
