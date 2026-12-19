extends RefCounted
class_name SurfaceWorldSaveStore

## Versioned, crash-conscious file storage for the production SurfaceWorld.
## The caller owns game-state validation and restore; this class owns envelope and file replacement.
const FORMAT_ID: String = "2126.surface_world"
const FORMAT_VERSION: int = 1
const MAX_SAVE_BYTES: int = 16 * 1024 * 1024

static func build_envelope(payload: Dictionary, saved_at_unix: int) -> Dictionary:
	var payload_copy: Dictionary = payload.duplicate(true)
	return {
		"format_id": FORMAT_ID,
		"format_version": FORMAT_VERSION,
		"saved_at_unix": saved_at_unix,
		"payload_sha256": _canonical_payload_text(payload_copy).sha256_text(),
		"payload": payload_copy
	}

static func encode_envelope(envelope: Dictionary) -> String:
	return JSON.stringify(envelope, "\t", true, true)

static func decode_envelope(content: String) -> Dictionary:
	if content.is_empty() or content.to_utf8_buffer().size() > MAX_SAVE_BYTES:
		return {"ok": false, "reason": "empty_or_oversized_file"}
	var parser := JSON.new()
	var parse_error: int = parser.parse(content)
	if parse_error != OK:
		return {"ok": false, "reason": "invalid_json", "message": parser.get_error_message()}
	var raw_envelope: Variant = parser.data
	if not (raw_envelope is Dictionary):
		return {"ok": false, "reason": "invalid_envelope_type"}
	var format_id: Variant = raw_envelope.get("format_id", null)
	var format_version: Variant = raw_envelope.get("format_version", null)
	var saved_at: Variant = raw_envelope.get("saved_at_unix", null)
	var payload: Variant = raw_envelope.get("payload", null)
	if not (format_id is String) or str(format_id) != FORMAT_ID:
		return {"ok": false, "reason": "unsupported_format_id"}
	if not _is_integer_value(format_version) or int(format_version) != FORMAT_VERSION:
		return {"ok": false, "reason": "unsupported_format_version"}
	if not _is_integer_value(saved_at) or int(saved_at) <= 0:
		return {"ok": false, "reason": "invalid_saved_at"}
	if not (payload is Dictionary):
		return {"ok": false, "reason": "invalid_payload_type"}
	var payload_hash: Variant = raw_envelope.get("payload_sha256", null)
	if not (payload_hash is String) or str(payload_hash).length() != 64:
		return {"ok": false, "reason": "invalid_payload_checksum"}
	if str(payload_hash) != _canonical_payload_text(payload).sha256_text():
		return {"ok": false, "reason": "payload_checksum_mismatch"}
	return {
		"ok": true,
		"saved_at_unix": int(saved_at),
		"payload": payload.duplicate(true),
		"envelope": raw_envelope.duplicate(true)
	}

static func read_valid_file(path: String, payload_validator: Callable) -> Dictionary:
	if not _is_supported_user_path(path):
		return {"ok": false, "reason": "unsupported_save_path"}
	if _has_symlink_in_save_family(path):
		return {"ok": false, "reason": "path_symlink", "path": path}
	if not FileAccess.file_exists(path):
		return {"ok": false, "reason": "file_missing"}
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return {"ok": false, "reason": "file_open_failed", "error": FileAccess.get_open_error()}
	var byte_count: int = file.get_length()
	if byte_count <= 0 or byte_count > MAX_SAVE_BYTES:
		file.close()
		return {"ok": false, "reason": "invalid_file_size", "bytes": byte_count}
	var raw_text: String = file.get_as_text()
	file.close()
	var decoded: Dictionary = decode_envelope(raw_text)
	if not bool(decoded.get("ok", false)):
		decoded["path"] = path
		return decoded
	if not payload_validator.is_valid():
		return {"ok": false, "reason": "payload_validator_unavailable", "path": path}
	var payload: Dictionary = decoded["payload"]
	var validation_result: Variant = payload_validator.call(payload)
	if validation_result is Dictionary:
		if not bool(validation_result.get("ok", false)):
			return {"ok": false, "reason": "payload_validation_failed", "validation": validation_result.duplicate(true), "path": path}
	elif not (validation_result is bool) or not bool(validation_result):
		return {"ok": false, "reason": "payload_validation_failed", "path": path}
	return {
		"ok": true,
		"path": path,
		"raw_text": raw_text,
		"saved_at_unix": int(decoded["saved_at_unix"]),
		"payload": payload.duplicate(true),
		"envelope": decoded["envelope"].duplicate(true)
	}

static func write_atomic(path: String, envelope_text: String, payload_validator: Callable, rename_operation: Callable = Callable(), entry_inspector: Callable = Callable()) -> Dictionary:
	if not _is_supported_save_base_path(path):
		return {"ok": false, "phase": "path_preflight", "reason": "unsupported_save_path"}
	if envelope_text.is_empty() or not payload_validator.is_valid():
		return {"ok": false, "phase": "preflight", "reason": "invalid_write_arguments"}
	if _has_symlink_in_save_family(path):
		return {"ok": false, "phase": "path_symlink", "reason": "save_paths_must_not_traverse_symbolic_links"}
	var interrupted: Dictionary = recover_interrupted_write(path, payload_validator, rename_operation, entry_inspector)
	if not bool(interrupted.get("ok", false)):
		return {"ok": false, "phase": "interrupted_write_recovery", "reason": str(interrupted.get("reason", "recovery_failed")), "recovery_required": true}
	if not _remove_file_if_present(path + ".restore.tmp") or not _remove_file_if_present(path + ".bak.tmp"):
		return {"ok": false, "phase": "stale_temp_cleanup", "reason": "stale_recovery_temp_could_not_be_removed"}
	var absolute_path: String = ProjectSettings.globalize_path(path)
	var parent_path: String = absolute_path.get_base_dir()
	var make_directory_error: int = DirAccess.make_dir_recursive_absolute(parent_path)
	if make_directory_error != OK and not DirAccess.dir_exists_absolute(parent_path):
		return {"ok": false, "phase": "directory", "reason": "save_directory_unavailable", "error": make_directory_error}
	if DirAccess.dir_exists_absolute(absolute_path):
		return {"ok": false, "phase": "preflight", "reason": "save_path_is_directory"}
	var temp_path: String = path + ".tmp"
	if not _remove_file_if_present(temp_path):
		return {"ok": false, "phase": "temp_cleanup", "reason": "stale_temp_could_not_be_removed"}
	var temp_file := FileAccess.open(temp_path, FileAccess.WRITE)
	if temp_file == null:
		return {"ok": false, "phase": "temp_write", "reason": "temp_open_failed", "error": FileAccess.get_open_error()}
	temp_file.store_string(envelope_text)
	temp_file.flush()
	var write_error: int = temp_file.get_error()
	temp_file.close()
	if write_error != OK:
		_remove_file_if_present(temp_path)
		return {"ok": false, "phase": "temp_write", "reason": "temp_flush_failed", "error": write_error}
	var verified_temp: Dictionary = read_valid_file(temp_path, payload_validator)
	if not bool(verified_temp.get("ok", false)):
		_remove_file_if_present(temp_path)
		return {"ok": false, "phase": "temp_verify", "reason": str(verified_temp.get("reason", "temp_validation_failed")), "validation": verified_temp.get("validation", {})}

	var backup_path: String = path + ".bak"
	var backup_temp_path: String = backup_path + ".tmp"
	var previous_path: String = path + ".previous"
	var primary_exists: bool = FileAccess.file_exists(path)
	var primary_valid: Dictionary = {"ok": false, "reason": "primary_missing"}
	var backup_archive_path: String = ""
	if primary_exists:
		primary_valid = read_valid_file(path, payload_validator)
		if bool(primary_valid.get("ok", false)):
			if not _remove_file_if_present(backup_temp_path):
				_remove_file_if_present(temp_path)
				return {"ok": false, "phase": "backup_prepare", "reason": "stale_backup_temp_could_not_be_removed"}
			var copy_error: int = DirAccess.copy_absolute(absolute_path, ProjectSettings.globalize_path(backup_temp_path))
			if copy_error != OK:
				_remove_file_if_present(temp_path)
				return {"ok": false, "phase": "backup_copy", "reason": "primary_backup_copy_failed", "error": copy_error}
			var verified_backup: Dictionary = read_valid_file(backup_temp_path, payload_validator)
			if not bool(verified_backup.get("ok", false)) or str(verified_backup.get("raw_text", "")) != str(primary_valid.get("raw_text", "")):
				_remove_file_if_present(backup_temp_path)
				_remove_file_if_present(temp_path)
				return {"ok": false, "phase": "backup_verify", "reason": "primary_backup_verification_failed"}
			if FileAccess.file_exists(backup_path):
				var old_backup_report: Dictionary = read_valid_file(backup_path, payload_validator)
				if bool(old_backup_report.get("ok", false)):
					if not _remove_file_if_present(backup_path):
						_remove_file_if_present(backup_temp_path)
						_remove_file_if_present(temp_path)
						return {"ok": false, "phase": "backup_replace", "reason": "old_valid_backup_could_not_be_replaced"}
				else:
					var backup_archive_allocation: Dictionary = _unique_corrupt_archive_path(backup_path, -1, entry_inspector)
					if not bool(backup_archive_allocation.get("ok", false)):
						_remove_file_if_present(backup_temp_path)
						_remove_file_if_present(temp_path)
						return {"ok": false, "phase": "backup_archive_preflight", "reason": str(backup_archive_allocation.get("reason", "archive_path_inspection_failed"))}
					backup_archive_path = str(backup_archive_allocation.get("path", ""))
					var backup_archive_error: int = _rename_path(backup_path, backup_archive_path, rename_operation)
					if backup_archive_error != OK:
						_remove_file_if_present(backup_temp_path)
						_remove_file_if_present(temp_path)
						return {"ok": false, "phase": "backup_archive", "reason": "corrupt_backup_could_not_be_preserved", "error": backup_archive_error}
			elif DirAccess.dir_exists_absolute(ProjectSettings.globalize_path(backup_path)):
				_remove_file_if_present(backup_temp_path)
				_remove_file_if_present(temp_path)
				return {"ok": false, "phase": "backup_replace", "reason": "backup_path_is_directory"}
			var backup_rename_error: int = _rename_path(backup_temp_path, backup_path, rename_operation)
			if backup_rename_error != OK:
				_remove_file_if_present(backup_temp_path)
				_remove_file_if_present(temp_path)
				return {"ok": false, "phase": "backup_replace", "reason": "verified_backup_promotion_failed", "error": backup_rename_error}
	if primary_exists:
		if not _remove_file_if_present(previous_path):
			_remove_file_if_present(temp_path)
			return {"ok": false, "phase": "previous_cleanup", "reason": "stale_previous_file_could_not_be_removed"}
		var move_primary_error: int = _rename_path(path, previous_path, rename_operation)
		if move_primary_error != OK:
			_remove_file_if_present(temp_path)
			return {"ok": false, "phase": "primary_stage", "reason": "primary_could_not_be_staged", "error": move_primary_error}
	var promote_error: int = _rename_path(temp_path, path, rename_operation)
	if promote_error != OK:
		var rollback_error: int = OK
		if FileAccess.file_exists(previous_path):
			rollback_error = _rename_path(previous_path, path, rename_operation)
		_remove_file_if_present(temp_path)
		return {
			"ok": false,
			"phase": "primary_promote",
			"reason": "new_primary_promotion_failed",
			"error": promote_error,
			"recovery_required": rollback_error != OK,
			"rollback_error": rollback_error,
			"previous_path": previous_path,
			"backup_path": backup_path
		}
	var archive_path: String = ""
	var cleanup_warning: String = ""
	if FileAccess.file_exists(previous_path):
		if bool(primary_valid.get("ok", false)):
			if not _remove_file_if_present(previous_path):
				cleanup_warning = "old_primary_cleanup_failed"
		else:
			var archive_allocation: Dictionary = _unique_corrupt_archive_path(path, -1, entry_inspector)
			if not bool(archive_allocation.get("ok", false)):
				return {"ok": false, "phase": "previous_archive_preflight", "reason": str(archive_allocation.get("reason", "archive_path_inspection_failed")), "recovery_required": true}
			archive_path = str(archive_allocation.get("path", ""))
			var archive_error: int = _rename_path(previous_path, archive_path, rename_operation)
			if archive_error != OK:
				archive_path = previous_path
				cleanup_warning = "corrupt_primary_archive_rename_failed"
	return {
		"ok": true,
		"phase": "complete",
		"backup_path": backup_path if bool(primary_valid.get("ok", false)) else "",
		"backup_archive_path": backup_archive_path if bool(primary_valid.get("ok", false)) else "",
		"archive_path": archive_path,
		"warning": cleanup_warning
	}

static func promote_backup(path: String, payload_validator: Callable, rename_operation: Callable = Callable(), entry_inspector: Callable = Callable()) -> Dictionary:
	if not _is_supported_save_base_path(path):
		return {"ok": false, "phase": "path_preflight", "reason": "unsupported_save_path"}
	if _has_symlink_in_save_family(path):
		return {"ok": false, "phase": "path_symlink", "reason": "save_paths_must_not_traverse_symbolic_links"}
	var backup_path: String = path + ".bak"
	var backup_result: Dictionary = read_valid_file(backup_path, payload_validator)
	if not bool(backup_result.get("ok", false)):
		return {"ok": false, "phase": "backup_validation", "reason": str(backup_result.get("reason", "backup_invalid"))}
	var absolute_path: String = ProjectSettings.globalize_path(path)
	if DirAccess.dir_exists_absolute(absolute_path):
		return {"ok": false, "phase": "primary_preflight", "reason": "primary_path_is_directory"}
	if FileAccess.file_exists(path):
		var current_primary: Dictionary = read_valid_file(path, payload_validator)
		if bool(current_primary.get("ok", false)):
			return {"ok": false, "phase": "primary_preflight", "reason": "primary_became_valid_before_backup_promotion"}
	var temp_path: String = path + ".restore.tmp"
	if not _remove_file_if_present(temp_path):
		return {"ok": false, "phase": "restore_temp", "reason": "stale_restore_temp_could_not_be_removed"}
	var copy_error: int = DirAccess.copy_absolute(ProjectSettings.globalize_path(backup_path), ProjectSettings.globalize_path(temp_path))
	if copy_error != OK:
		return {"ok": false, "phase": "restore_temp", "reason": "backup_copy_failed", "error": copy_error}
	var verified_temp: Dictionary = read_valid_file(temp_path, payload_validator)
	if not bool(verified_temp.get("ok", false)) or str(verified_temp.get("raw_text", "")) != str(backup_result.get("raw_text", "")):
		_remove_file_if_present(temp_path)
		return {"ok": false, "phase": "restore_verify", "reason": "backup_copy_verification_failed"}
	var archive_path: String = ""
	if FileAccess.file_exists(path):
		var archive_allocation: Dictionary = _unique_corrupt_archive_path(path, -1, entry_inspector)
		if not bool(archive_allocation.get("ok", false)):
			_remove_file_if_present(temp_path)
			return {"ok": false, "phase": "corrupt_archive_preflight", "reason": str(archive_allocation.get("reason", "archive_path_inspection_failed"))}
		archive_path = str(archive_allocation.get("path", ""))
		var archive_error: int = _rename_path(path, archive_path, rename_operation)
		if archive_error != OK:
			_remove_file_if_present(temp_path)
			return {"ok": false, "phase": "corrupt_archive", "reason": "corrupt_primary_could_not_be_preserved", "error": archive_error}
	var promote_error: int = _rename_path(temp_path, path, rename_operation)
	if promote_error != OK:
		var rollback_error: int = OK
		if not archive_path.is_empty():
			rollback_error = _rename_path(archive_path, path, rename_operation)
		_remove_file_if_present(temp_path)
		return {
			"ok": false,
			"phase": "backup_promote",
			"reason": "validated_backup_promotion_failed",
			"error": promote_error,
			"recovery_required": rollback_error != OK,
			"rollback_error": rollback_error,
			"archive_path": archive_path
		}
	return {"ok": true, "phase": "backup_promoted", "archive_path": archive_path, "backup_path": backup_path}

static func recover_interrupted_write(path: String, payload_validator: Callable, rename_operation: Callable = Callable(), entry_inspector: Callable = Callable()) -> Dictionary:
	if not _is_supported_save_base_path(path):
		return {"ok": false, "reason": "unsupported_save_path"}
	if _has_symlink_in_save_family(path):
		return {"ok": false, "reason": "path_symlink"}
	var previous_path: String = path + ".previous"
	if not FileAccess.file_exists(previous_path):
		if DirAccess.dir_exists_absolute(ProjectSettings.globalize_path(previous_path)):
			return {"ok": false, "reason": "previous_path_is_directory"}
		return {"ok": true, "phase": "no_interrupted_write"}
	var primary_result: Dictionary = read_valid_file(path, payload_validator)
	if bool(primary_result.get("ok", false)):
		var previous_result: Dictionary = read_valid_file(previous_path, payload_validator)
		if bool(previous_result.get("ok", false)):
			if not _remove_file_if_present(previous_path):
				return {"ok": false, "reason": "stale_previous_cleanup_failed"}
			return {"ok": true, "phase": "primary_already_valid"}
		var archive_allocation: Dictionary = _unique_corrupt_archive_path(path, -1, entry_inspector)
		if not bool(archive_allocation.get("ok", false)):
			return {"ok": false, "reason": str(archive_allocation.get("reason", "archive_path_inspection_failed")), "recovery_required": true}
		var archive_path: String = str(archive_allocation.get("path", ""))
		var archive_error: int = _rename_path(previous_path, archive_path, rename_operation)
		if archive_error != OK:
			return {"ok": false, "reason": "invalid_previous_could_not_be_archived", "error": archive_error}
		return {"ok": true, "phase": "invalid_previous_archived", "archive_path": archive_path}
	var previous_result: Dictionary = read_valid_file(previous_path, payload_validator)
	if not bool(previous_result.get("ok", false)):
		var backup_result: Dictionary = read_valid_file(path + ".bak", payload_validator)
		if not bool(backup_result.get("ok", false)):
			return {"ok": false, "reason": "neither_primary_previous_nor_backup_is_valid"}
		var invalid_previous_allocation: Dictionary = _unique_corrupt_archive_path(path, -1, entry_inspector)
		if not bool(invalid_previous_allocation.get("ok", false)):
			return {"ok": false, "reason": str(invalid_previous_allocation.get("reason", "archive_path_inspection_failed")), "recovery_required": true}
		var invalid_previous_archive: String = str(invalid_previous_allocation.get("path", ""))
		var archive_error: int = _rename_path(previous_path, invalid_previous_archive, rename_operation)
		if archive_error != OK:
			return {"ok": false, "reason": "invalid_previous_could_not_be_archived", "error": archive_error}
		var backup_recovery: Dictionary = promote_backup(path, payload_validator, rename_operation, entry_inspector)
		if not bool(backup_recovery.get("ok", false)):
			return {"ok": false, "reason": "verified_backup_recovery_failed", "recovery_required": true, "backup_recovery": backup_recovery}
		return {"ok": true, "phase": "backup_recovered", "archive_path": invalid_previous_archive, "backup_recovery": backup_recovery}
	var archive_path: String = ""
	if FileAccess.file_exists(path):
		var archive_allocation: Dictionary = _unique_corrupt_archive_path(path, -1, entry_inspector)
		if not bool(archive_allocation.get("ok", false)):
			return {"ok": false, "reason": str(archive_allocation.get("reason", "archive_path_inspection_failed")), "recovery_required": true}
		archive_path = str(archive_allocation.get("path", ""))
		var archive_error: int = _rename_path(path, archive_path, rename_operation)
		if archive_error != OK:
			return {"ok": false, "reason": "invalid_primary_could_not_be_archived", "error": archive_error}
	var restore_error: int = _rename_path(previous_path, path, rename_operation)
	if restore_error != OK:
		if not archive_path.is_empty():
			_rename_path(archive_path, path, rename_operation)
		return {"ok": false, "reason": "previous_primary_restore_failed", "error": restore_error}
	var verified_primary: Dictionary = read_valid_file(path, payload_validator)
	if not bool(verified_primary.get("ok", false)):
		return {"ok": false, "reason": "restored_previous_primary_failed_verification", "recovery_required": true}
	return {"ok": true, "phase": "previous_primary_restored", "archive_path": archive_path}

static func _is_integer_value(value: Variant) -> bool:
	if not (value is int or value is float):
		return false
	var numeric: float = float(value)
	return is_finite(numeric) and floorf(numeric) == numeric and absf(numeric) <= 9007199254740991.0


static func _canonical_payload_text(payload: Dictionary) -> String:
	# JSON has one numeric type. Normalize only exactly integral, safely representable
	# floats so a JSON parse/re-encode boundary hashes the same as the legacy integer form.
	return JSON.stringify(_normalize_json_number_types(payload), "", true, true)


static func _normalize_json_number_types(value: Variant) -> Variant:
	if value is float:
		var numeric_value: float = float(value)
		if is_finite(numeric_value) and floorf(numeric_value) == numeric_value and absf(numeric_value) <= 9007199254740991.0:
			return int(numeric_value)
		return numeric_value
	if value is Dictionary:
		var normalized_dictionary: Dictionary = {}
		for key in value.keys():
			var child: Variant = value[key]
			if str(key) == "player_position" or str(key) == "surface_return_position":
				normalized_dictionary[key] = _normalize_spatial_position_components(child)
			else:
				normalized_dictionary[key] = _normalize_json_number_types(child)
		return normalized_dictionary
	if value is Array:
		var normalized_array: Array = []
		for item in value:
			normalized_array.append(_normalize_json_number_types(item))
		return normalized_array
	return value


static func _normalize_spatial_position_components(value: Variant) -> Variant:
	if not (value is Array) or value.size() != 3:
		return _normalize_json_number_types(value)
	var normalized_position: Array = []
	for component in value:
		if component is float and is_finite(float(component)):
			# Spatial coordinates originate in Vector3 (single-precision components).
			# Re-projecting through Vector3 recovers the same representable component
			# after JSON parsing without rounding unrelated payload floats.
			normalized_position.append(float(Vector3(float(component), 0.0, 0.0).x))
		else:
			normalized_position.append(_normalize_json_number_types(component))
	return normalized_position


static func _has_symlink_in_save_family(path: String) -> bool:
	for suffix in ["", ".tmp", ".bak", ".bak.tmp", ".previous", ".restore.tmp"]:
		if _has_symlink_ancestor(ProjectSettings.globalize_path(path + suffix)):
			return true
	return false


static func _has_symlink_ancestor(path: String) -> bool:
	var user_root: String = ProjectSettings.globalize_path("user://").simplify_path()
	var candidate: String = path.simplify_path()
	while candidate != user_root:
		var parent: String = candidate.get_base_dir()
		if parent == candidate:
			return true
		if DirAccess.dir_exists_absolute(parent):
			var parent_access: DirAccess = DirAccess.open(parent)
			if parent_access == null or parent_access.is_link(candidate.get_file()):
				return true
		candidate = parent
	return false


static func _is_supported_user_path(path: String) -> bool:
	if not path.begins_with("user://"):
		return false
	var relative_path: String = path.substr(7)
	if relative_path.is_empty() or relative_path.contains("..") or relative_path.contains("\\") or relative_path.begins_with("/") or relative_path.ends_with("/") or relative_path.contains("//"):
		return false
	return true


## Save base paths cannot alias the temp, backup, previous or corrupt-archive sidecars
## owned by another save family. read_valid_file() still accepts those sidecars for verification.
static func _is_supported_save_base_path(path: String) -> bool:
	if not _is_supported_user_path(path):
		return false
	var relative_path: String = path.substr(7)
	for component in relative_path.split("/"):
		var normalized_component: String = component.to_lower()
		if normalized_component.ends_with(".tmp") or normalized_component.ends_with(".bak") or normalized_component.ends_with(".previous") or normalized_component.contains(".corrupt."):
			return false
	return true

static func _rename_path(source_path: String, destination_path: String, rename_operation: Callable) -> int:
	var source_absolute: String = ProjectSettings.globalize_path(source_path)
	var destination_absolute: String = ProjectSettings.globalize_path(destination_path)
	if rename_operation.is_valid():
		return int(rename_operation.call(source_absolute, destination_absolute))
	return DirAccess.rename_absolute(source_absolute, destination_absolute)

static func _remove_file_if_present(path: String) -> bool:
	var absolute_path: String = ProjectSettings.globalize_path(path)
	if DirAccess.dir_exists_absolute(absolute_path):
		return false
	if not FileAccess.file_exists(path):
		return true
	return DirAccess.remove_absolute(absolute_path) == OK

static func _unique_corrupt_archive_path(path: String, timestamp_unix: int = -1, entry_inspector: Callable = Callable()) -> Dictionary:
	var archive_timestamp: int = timestamp_unix if timestamp_unix > 0 else int(Time.get_unix_time_from_system())
	var base_path: String = path + ".corrupt." + str(archive_timestamp)
	var suffix: int = 0
	const MAX_ARCHIVE_CANDIDATES: int = 10000
	while suffix < MAX_ARCHIVE_CANDIDATES:
		var candidate: String = base_path if suffix == 0 else base_path + "." + str(suffix)
		if FileAccess.file_exists(candidate) or DirAccess.dir_exists_absolute(ProjectSettings.globalize_path(candidate)):
			suffix += 1
			continue
		var inspection: Dictionary = _path_entry_is_symlink(candidate, entry_inspector)
		if not bool(inspection.get("ok", false)):
			return {"ok": false, "reason": "archive_candidate_inspection_failed", "candidate": candidate, "detail": str(inspection.get("reason", "unknown"))}
		if bool(inspection.get("is_link", false)):
			suffix += 1
			continue
		return {"ok": true, "path": candidate}
	return {"ok": false, "reason": "archive_candidate_limit_exceeded", "limit": MAX_ARCHIVE_CANDIDATES}

static func _path_entry_is_symlink(path: String, entry_inspector: Callable = Callable()) -> Dictionary:
	if entry_inspector.is_valid():
		var injected: Variant = entry_inspector.call(path)
		if not (injected is Dictionary):
			return {"ok": false, "reason": "invalid_injected_inspection_result"}
		return injected.duplicate(true)
	var absolute_path: String = ProjectSettings.globalize_path(path)
	var parent_directory: DirAccess = DirAccess.open(absolute_path.get_base_dir())
	if parent_directory == null:
		return {"ok": false, "reason": "archive_parent_directory_unavailable", "error": DirAccess.get_open_error()}
	return {"ok": true, "is_link": parent_directory.is_link(absolute_path.get_file())}
