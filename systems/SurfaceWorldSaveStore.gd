extends RefCounted
class_name SurfaceWorldSaveStore

## Versioned, crash-conscious file storage for the production SurfaceWorld.
## The caller owns game-state validation and restore; this class owns envelope and file replacement.
const FORMAT_ID: String = "2126.surface_world"
const FORMAT_VERSION: int = 1
const MAX_SAVE_BYTES: int = 16 * 1024 * 1024
const PROMOTION_INTENT_FORMAT_ID: String = "2126.surface_world.promotion_intent"
const PROMOTION_INTENT_LEGACY_FORMAT_VERSION: int = 1
const PROMOTION_INTENT_FORMAT_VERSION: int = 2
const PROMOTION_INTENT_SUFFIX: String = ".promotion"
const PROMOTION_INTENT_TEMP_SUFFIX: String = ".promotion.tmp"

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
	if not (validation_result is bool) or not bool(validation_result):
		return {"ok": false, "reason": "payload_validation_failed", "path": path}
	return {
		"ok": true,
		"path": path,
		"raw_text": raw_text,
		"saved_at_unix": int(decoded["saved_at_unix"]),
		"payload": payload.duplicate(true),
		"envelope": decoded["envelope"].duplicate(true)
	}

static func write_atomic(path: String, envelope_text: String, payload_validator: Callable, rename_operation: Callable = Callable()) -> Dictionary:
	if not _is_supported_save_base_path(path):
		return {"ok": false, "phase": "path_preflight", "reason": "unsupported_save_path"}
	if envelope_text.is_empty() or not payload_validator.is_valid():
		return {"ok": false, "phase": "preflight", "reason": "invalid_write_arguments"}
	if _has_symlink_in_save_family(path):
		return {"ok": false, "phase": "path_symlink", "reason": "save_paths_must_not_traverse_symbolic_links"}
	var interrupted: Dictionary = recover_interrupted_write(path, payload_validator, rename_operation)
	if not bool(interrupted.get("ok", false)):
		return {"ok": false, "phase": "interrupted_write_recovery", "reason": str(interrupted.get("reason", "recovery_failed")), "recovery_required": true}
	if not _remove_file_if_present(path + ".restore.tmp") or not _remove_file_if_present(path + ".bak.tmp") or not _remove_file_if_present(path + PROMOTION_INTENT_TEMP_SUFFIX):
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
		return {"ok": false, "phase": "temp_verify", "reason": str(verified_temp.get("reason", "temp_validation_failed"))}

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
					backup_archive_path = _unique_corrupt_archive_path(backup_path)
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
	var promotion_intent_path: String = ""
	var first_write_candidate_path: String = ""
	var known_good_previous_raw_text: String = ""
	if bool(primary_valid.get("ok", false)):
		known_good_previous_raw_text = str(primary_valid.get("raw_text", ""))
	else:
		var existing_backup: Dictionary = read_valid_file(backup_path, payload_validator)
		if bool(existing_backup.get("ok", false)):
			known_good_previous_raw_text = str(existing_backup.get("raw_text", ""))
	if known_good_previous_raw_text.is_empty():
		first_write_candidate_path = path + ".restore.tmp"
		var candidate_copy_error: int = DirAccess.copy_absolute(
			ProjectSettings.globalize_path(temp_path),
			ProjectSettings.globalize_path(first_write_candidate_path)
		)
		if candidate_copy_error != OK:
			_remove_file_if_present(first_write_candidate_path)
			_remove_file_if_present(temp_path)
			return {"ok": false, "phase": "first_write_candidate", "reason": "first_write_candidate_copy_failed", "error": candidate_copy_error}
		var candidate_copy_report: Dictionary = read_valid_file(first_write_candidate_path, payload_validator)
		if not bool(candidate_copy_report.get("ok", false)) or str(candidate_copy_report.get("raw_text", "")) != str(verified_temp.get("raw_text", "")):
			_remove_file_if_present(first_write_candidate_path)
			_remove_file_if_present(temp_path)
			return {"ok": false, "phase": "first_write_candidate_verify", "reason": "first_write_candidate_verification_failed", "candidate_report": candidate_copy_report}
	var intent_report: Dictionary = _write_promotion_intent(
		path,
		str(verified_temp.get("raw_text", "")),
		known_good_previous_raw_text,
		rename_operation
	)
	if not bool(intent_report.get("ok", false)):
		var first_write_candidate_cleanup_succeeded: bool = true
		if not bool(intent_report.get("recovery_required", false)) and not first_write_candidate_path.is_empty():
			first_write_candidate_cleanup_succeeded = _remove_file_if_present(first_write_candidate_path)
		_remove_file_if_present(temp_path)
		return {
			"ok": false,
			"phase": "promotion_intent",
			"reason": str(intent_report.get("reason", "promotion_intent_write_failed")),
			"error": int(intent_report.get("error", OK)),
			"recovery_required": bool(intent_report.get("recovery_required", false)),
			"promotion_intent_path": str(intent_report.get("path", path + PROMOTION_INTENT_SUFFIX)),
			"first_write_candidate_path": first_write_candidate_path,
			"first_write_candidate_cleanup_succeeded": first_write_candidate_cleanup_succeeded,
			"marker_matches_expected": bool(intent_report.get("marker_matches_expected", false)),
			"marker_validation": intent_report.get("marker_validation", {})
		}
	promotion_intent_path = str(intent_report.get("path", path + PROMOTION_INTENT_SUFFIX))
	if primary_exists:
		if not _remove_file_if_present(previous_path):
			_remove_file_if_present(temp_path)
			return {
				"ok": false,
				"phase": "previous_cleanup",
				"reason": "stale_previous_file_could_not_be_removed",
				"recovery_required": not promotion_intent_path.is_empty(),
				"promotion_intent_path": promotion_intent_path
			}
		var move_primary_error: int = _rename_path(path, previous_path, rename_operation)
		if move_primary_error != OK:
			_remove_file_if_present(temp_path)
			return {
				"ok": false,
				"phase": "primary_stage",
				"reason": "primary_could_not_be_staged",
				"error": move_primary_error,
				"recovery_required": not promotion_intent_path.is_empty(),
				"promotion_intent_path": promotion_intent_path
			}
	var promote_error: int = _rename_path(temp_path, path, rename_operation)
	if promote_error != OK:
		var rollback_error: int = OK
		if FileAccess.file_exists(previous_path):
			rollback_error = _rename_path(previous_path, path, rename_operation)
		var recovery_required: bool = rollback_error != OK
		if not promotion_intent_path.is_empty() and rollback_error == OK:
			var rollback_primary: Dictionary = read_valid_file(path, payload_validator)
			var rollback_matches_previous: bool = bool(rollback_primary.get("ok", false)) and str(rollback_primary.get("raw_text", "")) == str(primary_valid.get("raw_text", ""))
			recovery_required = not rollback_matches_previous or not _remove_file_if_present(promotion_intent_path)
		_remove_file_if_present(temp_path)
		return {
			"ok": false,
			"phase": "primary_promote",
			"reason": "new_primary_promotion_failed",
			"error": promote_error,
			"recovery_required": recovery_required,
			"rollback_error": rollback_error,
			"previous_path": previous_path,
			"backup_path": backup_path,
			"promotion_intent_path": promotion_intent_path
		}
	var verified_primary: Dictionary = read_valid_file(path, payload_validator)
	var primary_matches_verified_temp: bool = bool(verified_primary.get("ok", false)) and str(verified_primary.get("raw_text", "")) == str(verified_temp.get("raw_text", ""))
	if not primary_matches_verified_temp:
		return {
			"ok": false,
			"phase": "primary_verify",
			"reason": "promoted_primary_verification_failed",
			"recovery_required": true,
			"primary_path": path,
			"previous_path": previous_path if FileAccess.file_exists(previous_path) else "",
			"backup_path": backup_path if FileAccess.file_exists(backup_path) else "",
			"verification_reason": str(verified_primary.get("reason", "")),
			"verification_error": int(verified_primary.get("error", OK)),
			"raw_text_matches_temp": primary_matches_verified_temp,
			"promotion_intent_path": promotion_intent_path,
			"first_write_candidate_path": first_write_candidate_path
		}
	if not first_write_candidate_path.is_empty() and not _remove_file_if_present(first_write_candidate_path):
		return {
			"ok": false,
			"phase": "first_write_candidate_cleanup",
			"reason": "first_write_candidate_cleanup_failed",
			"recovery_required": true,
			"primary_path": path,
			"promotion_intent_path": promotion_intent_path,
			"first_write_candidate_path": first_write_candidate_path
		}
	var archive_path: String = ""
	var cleanup_warning: String = ""
	if FileAccess.file_exists(previous_path):
		if bool(primary_valid.get("ok", false)):
			if not _remove_file_if_present(previous_path):
				cleanup_warning = "old_primary_cleanup_failed"
		else:
			archive_path = _unique_corrupt_archive_path(path)
			var archive_error: int = _rename_path(previous_path, archive_path, rename_operation)
			if archive_error != OK:
				archive_path = previous_path
				cleanup_warning = "corrupt_primary_archive_rename_failed"
	if not promotion_intent_path.is_empty() and cleanup_warning.is_empty():
		if not _remove_file_if_present(promotion_intent_path):
			cleanup_warning = "promotion_intent_cleanup_failed"
	return {
		"ok": true,
		"phase": "complete",
		"backup_path": backup_path if bool(primary_valid.get("ok", false)) else "",
		"backup_archive_path": backup_archive_path if bool(primary_valid.get("ok", false)) else "",
		"archive_path": archive_path,
		"warning": cleanup_warning,
		"promotion_intent_path": promotion_intent_path if FileAccess.file_exists(promotion_intent_path) else ""
	}

static func promote_backup(path: String, payload_validator: Callable, rename_operation: Callable = Callable()) -> Dictionary:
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
		archive_path = _unique_corrupt_archive_path(path)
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


static func _write_promotion_intent(path: String, expected_raw_text: String, previous_raw_text: String, rename_operation: Callable) -> Dictionary:
	var marker_path: String = path + PROMOTION_INTENT_SUFFIX
	var marker_temp_path: String = path + PROMOTION_INTENT_TEMP_SUFFIX
	if FileAccess.file_exists(marker_path) or DirAccess.dir_exists_absolute(ProjectSettings.globalize_path(marker_path)):
		return {"ok": false, "reason": "promotion_intent_already_exists", "recovery_required": true, "path": marker_path}
	if not _remove_file_if_present(marker_temp_path):
		return {"ok": false, "reason": "stale_promotion_intent_temp_could_not_be_removed"}
	var marker_text: String = JSON.stringify({
		"format_id": PROMOTION_INTENT_FORMAT_ID,
		"format_version": PROMOTION_INTENT_FORMAT_VERSION,
		"expected_sha256": expected_raw_text.sha256_text(),
		"previous_sha256": "" if previous_raw_text.is_empty() else previous_raw_text.sha256_text()
	}, "", true, true)
	var marker_file := FileAccess.open(marker_temp_path, FileAccess.WRITE)
	if marker_file == null:
		return {"ok": false, "reason": "promotion_intent_temp_open_failed", "error": FileAccess.get_open_error()}
	marker_file.store_string(marker_text)
	marker_file.flush()
	var write_error: int = marker_file.get_error()
	marker_file.close()
	if write_error != OK:
		_remove_file_if_present(marker_temp_path)
		return {"ok": false, "reason": "promotion_intent_temp_write_failed", "error": write_error}
	if FileAccess.get_file_as_string(marker_temp_path) != marker_text:
		_remove_file_if_present(marker_temp_path)
		return {"ok": false, "reason": "promotion_intent_temp_verification_failed"}
	var rename_error: int = _rename_path(marker_temp_path, marker_path, rename_operation)
	if rename_error != OK:
		var marker_present_after_rename_error: bool = FileAccess.file_exists(marker_path) or DirAccess.dir_exists_absolute(ProjectSettings.globalize_path(marker_path))
		if marker_present_after_rename_error:
			var marker_matches_expected: bool = false
			var marker_validation: Dictionary = {
				"file_exists": FileAccess.file_exists(marker_path),
				"parse_error": -1,
				"is_dictionary": false,
				"format_id_matches": false,
				"version_is_integer": false,
				"version_matches": false,
				"expected_sha256_matches": false,
				"previous_sha256_matches": false
			}
			if bool(marker_validation.get("file_exists", false)):
				var marker_parser := JSON.new()
				var marker_parse_error: int = marker_parser.parse(FileAccess.get_file_as_string(marker_path))
				marker_validation["parse_error"] = marker_parse_error
				marker_validation["is_dictionary"] = marker_parser.data is Dictionary
				if marker_parse_error == OK and marker_parser.data is Dictionary:
					var marker_data: Dictionary = marker_parser.data
					var marker_version_value: Variant = marker_data.get("format_version", null)
					var expected_previous_hash: String = "" if previous_raw_text.is_empty() else previous_raw_text.sha256_text()
					marker_validation["format_id_matches"] = str(marker_data.get("format_id", "")) == PROMOTION_INTENT_FORMAT_ID
					marker_validation["version_is_integer"] = _is_integer_value(marker_version_value)
					marker_validation["version_matches"] = _is_integer_value(marker_version_value) and int(marker_version_value) == PROMOTION_INTENT_FORMAT_VERSION
					marker_validation["expected_sha256_matches"] = str(marker_data.get("expected_sha256", "")) == expected_raw_text.sha256_text()
					marker_validation["previous_sha256_matches"] = str(marker_data.get("previous_sha256", "")) == expected_previous_hash
					marker_matches_expected = (
						bool(marker_validation.get("format_id_matches", false))
						and bool(marker_validation.get("version_is_integer", false))
						and bool(marker_validation.get("version_matches", false))
						and bool(marker_validation.get("expected_sha256_matches", false))
						and bool(marker_validation.get("previous_sha256_matches", false))
					)
			return {
				"ok": false,
				"reason": "promotion_intent_promotion_failed_with_marker_present",
				"error": rename_error,
				"recovery_required": true,
				"path": marker_path,
				"marker_matches_expected": marker_matches_expected,
				"marker_validation": marker_validation
			}
		if not _remove_file_if_present(marker_temp_path):
			return {
				"ok": false,
				"reason": "promotion_intent_promotion_failed_temp_cleanup_failed",
				"error": rename_error,
				"recovery_required": false,
				"path": marker_path,
				"temp_path": marker_temp_path
			}
		return {"ok": false, "reason": "promotion_intent_promotion_failed", "error": rename_error}
	if FileAccess.get_file_as_string(marker_path) != marker_text:
		return {"ok": false, "reason": "promotion_intent_verification_failed", "recovery_required": true, "path": marker_path}
	return {"ok": true, "path": marker_path}


static func _recover_promotion_intent(path: String, payload_validator: Callable, rename_operation: Callable) -> Dictionary:
	var marker_path: String = path + PROMOTION_INTENT_SUFFIX
	var marker_temp_path: String = path + PROMOTION_INTENT_TEMP_SUFFIX
	if DirAccess.dir_exists_absolute(ProjectSettings.globalize_path(marker_path)):
		return {"ok": false, "handled": true, "reason": "promotion_intent_path_is_directory", "recovery_required": true}
	if not FileAccess.file_exists(marker_path):
		if DirAccess.dir_exists_absolute(ProjectSettings.globalize_path(marker_temp_path)):
			return {"ok": false, "handled": true, "reason": "promotion_intent_temp_path_is_directory", "recovery_required": true}
		if not _remove_file_if_present(marker_temp_path):
			return {"ok": false, "handled": true, "reason": "stale_promotion_intent_temp_could_not_be_removed", "recovery_required": true}
		return {"ok": true, "handled": false}
	var marker_text: String = FileAccess.get_file_as_string(marker_path)
	var parser := JSON.new()
	var parse_error: int = parser.parse(marker_text)
	if parse_error != OK or not (parser.data is Dictionary):
		return {"ok": false, "handled": true, "reason": "promotion_intent_invalid", "recovery_required": true, "marker_path": marker_path}
	var marker: Dictionary = parser.data
	var expected_hash: String = str(marker.get("expected_sha256", ""))
	var previous_hash: String = str(marker.get("previous_sha256", ""))
	var has_previous_hash: bool = not previous_hash.is_empty()
	if not marker.has("expected_sha256") or not marker.has("previous_sha256"):
		return {"ok": false, "handled": true, "reason": "promotion_intent_schema_invalid", "recovery_required": true, "marker_path": marker_path}
	var marker_version_value: Variant = marker.get("format_version", null)
	if not _is_integer_value(marker_version_value):
		return {"ok": false, "handled": true, "reason": "promotion_intent_schema_invalid", "recovery_required": true, "marker_path": marker_path}
	var marker_version: int = int(marker_version_value)
	var is_legacy_marker: bool = marker_version == PROMOTION_INTENT_LEGACY_FORMAT_VERSION
	var is_current_marker: bool = marker_version == PROMOTION_INTENT_FORMAT_VERSION
	if str(marker.get("format_id", "")) != PROMOTION_INTENT_FORMAT_ID or not (is_legacy_marker or is_current_marker) or not _is_sha256_hex(expected_hash) or (is_legacy_marker and not has_previous_hash) or (has_previous_hash and not _is_sha256_hex(previous_hash)):
		return {"ok": false, "handled": true, "reason": "promotion_intent_schema_invalid", "recovery_required": true, "marker_path": marker_path}
	var previous_path: String = path + ".previous"
	if DirAccess.dir_exists_absolute(ProjectSettings.globalize_path(path)) or DirAccess.dir_exists_absolute(ProjectSettings.globalize_path(previous_path)):
		return {"ok": false, "handled": true, "reason": "promotion_intent_save_path_is_directory", "recovery_required": true}
	var primary_result: Dictionary = read_valid_file(path, payload_validator)
	var primary_matches_expected: bool = bool(primary_result.get("ok", false)) and str(primary_result.get("raw_text", "")).sha256_text() == expected_hash
	var primary_matches_previous: bool = has_previous_hash and bool(primary_result.get("ok", false)) and str(primary_result.get("raw_text", "")).sha256_text() == previous_hash
	var previous_exists: bool = FileAccess.file_exists(previous_path)
	var previous_result: Dictionary = read_valid_file(previous_path, payload_validator) if previous_exists else {"ok": false, "reason": "previous_missing"}
	var previous_matches_expected: bool = has_previous_hash and bool(previous_result.get("ok", false)) and str(previous_result.get("raw_text", "")).sha256_text() == previous_hash
	var archive_path: String = ""
	if primary_matches_expected:
		if previous_exists:
			if previous_matches_expected:
				if not _remove_file_if_present(previous_path):
					return {"ok": false, "handled": true, "reason": "verified_promotion_previous_cleanup_failed", "recovery_required": true, "previous_path": previous_path}
			else:
				archive_path = _unique_corrupt_archive_path(path)
				var previous_archive_error: int = _rename_path(previous_path, archive_path, rename_operation)
				if previous_archive_error != OK:
					return {"ok": false, "handled": true, "reason": "unexpected_previous_could_not_be_archived", "error": previous_archive_error, "recovery_required": true, "previous_path": previous_path}
		if not _remove_file_if_present(path + ".tmp") or not _remove_file_if_present(path + ".restore.tmp") or not _remove_file_if_present(marker_temp_path):
			return {"ok": false, "handled": true, "reason": "promotion_intent_temp_cleanup_failed", "recovery_required": true, "marker_path": marker_path}
		if not _remove_file_if_present(marker_path):
			return {"ok": false, "handled": true, "reason": "promotion_intent_cleanup_failed", "recovery_required": true, "marker_path": marker_path}
		return {"ok": true, "handled": true, "phase": "promotion_committed", "archive_path": archive_path}
	if primary_matches_previous:
		if previous_exists:
			if previous_matches_expected:
				if not _remove_file_if_present(previous_path):
					return {"ok": false, "handled": true, "reason": "unpromoted_previous_cleanup_failed", "recovery_required": true, "previous_path": previous_path}
			else:
				archive_path = _unique_corrupt_archive_path(path)
				var stale_previous_archive_error: int = _rename_path(previous_path, archive_path, rename_operation)
				if stale_previous_archive_error != OK:
					return {"ok": false, "handled": true, "reason": "unpromoted_previous_archive_failed", "error": stale_previous_archive_error, "recovery_required": true, "previous_path": previous_path}
		if not _remove_file_if_present(path + ".tmp") or not _remove_file_if_present(path + ".restore.tmp") or not _remove_file_if_present(marker_temp_path):
			return {"ok": false, "handled": true, "reason": "promotion_intent_temp_cleanup_failed", "recovery_required": true, "marker_path": marker_path}
		if not _remove_file_if_present(marker_path):
			return {"ok": false, "handled": true, "reason": "promotion_intent_cleanup_failed", "recovery_required": true, "marker_path": marker_path}
		return {"ok": true, "handled": true, "phase": "previous_primary_retained", "archive_path": archive_path}
	if previous_matches_expected:
		if FileAccess.file_exists(path):
			archive_path = _unique_corrupt_archive_path(path)
			var primary_archive_error: int = _rename_path(path, archive_path, rename_operation)
			if primary_archive_error != OK:
				return {"ok": false, "handled": true, "reason": "unverified_promoted_primary_could_not_be_archived", "error": primary_archive_error, "recovery_required": true, "primary_path": path, "previous_path": previous_path}
		if not _remove_file_if_present(path + ".tmp") or not _remove_file_if_present(marker_temp_path):
			return {"ok": false, "handled": true, "reason": "promotion_intent_temp_cleanup_failed", "recovery_required": true, "marker_path": marker_path}
		if not _remove_file_if_present(marker_path):
			return {"ok": false, "handled": true, "reason": "promotion_intent_cleanup_failed", "recovery_required": true, "marker_path": marker_path}
		var recovery_report: Dictionary = recover_interrupted_write(path, payload_validator, rename_operation)
		if not bool(recovery_report.get("ok", false)):
			return {"ok": false, "handled": true, "reason": "previous_restore_after_failed_promotion_failed", "recovery_required": true, "recovery_report": recovery_report}
		return {"ok": true, "handled": true, "phase": "previous_restored_after_failed_promotion", "archive_path": archive_path, "recovery_report": recovery_report}
	if not has_previous_hash:
		return _recover_first_write_candidate(path, marker_path, marker_temp_path, expected_hash, payload_validator, rename_operation)
	var backup_path: String = path + ".bak"
	var backup_result: Dictionary = read_valid_file(backup_path, payload_validator)
	var backup_matches_previous: bool = bool(backup_result.get("ok", false)) and str(backup_result.get("raw_text", "")).sha256_text() == previous_hash
	if backup_matches_previous:
		var backup_primary_archive_path: String = ""
		var backup_previous_archive_path: String = ""
		if FileAccess.file_exists(path):
			backup_primary_archive_path = _unique_corrupt_archive_path(path)
			var backup_primary_archive_error: int = _rename_path(path, backup_primary_archive_path, rename_operation)
			if backup_primary_archive_error != OK:
				return {"ok": false, "handled": true, "reason": "unverified_primary_could_not_be_archived_before_backup_restore", "error": backup_primary_archive_error, "recovery_required": true}
		if FileAccess.file_exists(previous_path):
			backup_previous_archive_path = _unique_corrupt_archive_path(path)
			var backup_previous_archive_error: int = _rename_path(previous_path, backup_previous_archive_path, rename_operation)
			if backup_previous_archive_error != OK:
				return {"ok": false, "handled": true, "reason": "unverified_previous_could_not_be_archived_before_backup_restore", "error": backup_previous_archive_error, "recovery_required": true}
		if not _remove_file_if_present(path + ".tmp") or not _remove_file_if_present(marker_temp_path):
			return {"ok": false, "handled": true, "reason": "promotion_intent_temp_cleanup_failed", "recovery_required": true, "marker_path": marker_path}
		var backup_recovery_report: Dictionary = promote_backup(path, payload_validator, rename_operation)
		if not bool(backup_recovery_report.get("ok", false)):
			return {"ok": false, "handled": true, "reason": "known_good_backup_restore_after_failed_promotion_failed", "recovery_required": true, "backup_recovery_report": backup_recovery_report}
		if not _remove_file_if_present(marker_path):
			return {"ok": false, "handled": true, "reason": "promotion_intent_cleanup_failed_after_backup_restore", "recovery_required": true, "marker_path": marker_path}
		_remove_file_if_present(marker_temp_path)
		return {"ok": true, "handled": true, "phase": "backup_restored_after_failed_promotion", "primary_archive_path": backup_primary_archive_path, "previous_archive_path": backup_previous_archive_path, "backup_recovery_report": backup_recovery_report}
	return {"ok": false, "handled": true, "reason": "promotion_intent_has_no_matching_previous_or_backup", "recovery_required": true, "primary_report": primary_result, "previous_report": previous_result, "backup_report": backup_result, "previous_path": previous_path}


static func _recover_first_write_candidate(
	path: String,
	marker_path: String,
	marker_temp_path: String,
	expected_hash: String,
	payload_validator: Callable,
	rename_operation: Callable
) -> Dictionary:
	var candidate_path: String = path + ".restore.tmp"
	if DirAccess.dir_exists_absolute(ProjectSettings.globalize_path(candidate_path)):
		return {"ok": false, "handled": true, "reason": "first_write_candidate_path_is_directory", "recovery_required": true, "candidate_path": candidate_path}
	if not FileAccess.file_exists(candidate_path):
		return {"ok": false, "handled": true, "reason": "first_write_candidate_missing", "recovery_required": true, "candidate_path": candidate_path}
	var candidate_report: Dictionary = read_valid_file(candidate_path, payload_validator)
	var candidate_raw_text: String = str(candidate_report.get("raw_text", ""))
	if not bool(candidate_report.get("ok", false)) or candidate_raw_text.sha256_text() != expected_hash:
		return {"ok": false, "handled": true, "reason": "first_write_candidate_unverified", "recovery_required": true, "candidate_path": candidate_path, "candidate_report": candidate_report}
	var primary_archive_path: String = ""
	if FileAccess.file_exists(path):
		primary_archive_path = _unique_corrupt_archive_path(path)
		var primary_archive_error: int = _rename_path(path, primary_archive_path, rename_operation)
		if primary_archive_error != OK:
			return {"ok": false, "handled": true, "reason": "first_write_primary_archive_failed", "error": primary_archive_error, "recovery_required": true, "candidate_path": candidate_path}
	var previous_path: String = path + ".previous"
	var previous_archive_path: String = ""
	if FileAccess.file_exists(previous_path):
		previous_archive_path = _unique_corrupt_archive_path(path)
		var previous_archive_error: int = _rename_path(previous_path, previous_archive_path, rename_operation)
		if previous_archive_error != OK:
			return {"ok": false, "handled": true, "reason": "first_write_previous_archive_failed", "error": previous_archive_error, "recovery_required": true, "candidate_path": candidate_path, "primary_archive_path": primary_archive_path}
	var temp_path: String = path + ".tmp"
	if not _remove_file_if_present(temp_path) or not _remove_file_if_present(marker_temp_path):
		return {"ok": false, "handled": true, "reason": "first_write_restore_temp_cleanup_failed", "recovery_required": true, "candidate_path": candidate_path}
	var copy_error: int = DirAccess.copy_absolute(
		ProjectSettings.globalize_path(candidate_path),
		ProjectSettings.globalize_path(temp_path)
	)
	if copy_error != OK:
		return {"ok": false, "handled": true, "reason": "first_write_candidate_stage_failed", "error": copy_error, "recovery_required": true, "candidate_path": candidate_path}
	var verified_temp: Dictionary = read_valid_file(temp_path, payload_validator)
	if not bool(verified_temp.get("ok", false)) or str(verified_temp.get("raw_text", "")) != candidate_raw_text:
		return {"ok": false, "handled": true, "reason": "first_write_candidate_stage_verification_failed", "recovery_required": true, "candidate_path": candidate_path, "verification_report": verified_temp}
	var promote_error: int = _rename_path(temp_path, path, rename_operation)
	if promote_error != OK:
		return {"ok": false, "handled": true, "reason": "first_write_candidate_promotion_failed", "error": promote_error, "recovery_required": true, "candidate_path": candidate_path, "temp_path": temp_path}
	var verified_primary: Dictionary = read_valid_file(path, payload_validator)
	if not bool(verified_primary.get("ok", false)) or str(verified_primary.get("raw_text", "")) != candidate_raw_text or str(verified_primary.get("raw_text", "")).sha256_text() != expected_hash:
		return {"ok": false, "handled": true, "reason": "first_write_candidate_primary_verification_failed", "recovery_required": true, "candidate_path": candidate_path, "primary_path": path, "verification_report": verified_primary}
	if not _remove_file_if_present(candidate_path):
		return {"ok": false, "handled": true, "reason": "first_write_candidate_cleanup_failed", "recovery_required": true, "candidate_path": candidate_path, "primary_path": path}
	if not _remove_file_if_present(path + ".tmp") or not _remove_file_if_present(marker_temp_path):
		return {"ok": false, "handled": true, "reason": "first_write_restore_cleanup_failed", "recovery_required": true, "marker_path": marker_path}
	if not _remove_file_if_present(marker_path):
		return {"ok": false, "handled": true, "reason": "promotion_intent_cleanup_failed", "recovery_required": true, "marker_path": marker_path}
	return {
		"ok": true,
		"handled": true,
		"phase": "first_write_candidate_restored_after_failed_promotion",
		"primary_archive_path": primary_archive_path,
		"previous_archive_path": previous_archive_path
	}
static func _is_sha256_hex(value: String) -> bool:
	if value.length() != 64:
		return false
	for index in range(value.length()):
		if not "0123456789abcdef".contains(value.substr(index, 1).to_lower()):
			return false
	return true


static func recover_interrupted_write(path: String, payload_validator: Callable, rename_operation: Callable = Callable()) -> Dictionary:
	if not _is_supported_save_base_path(path):
		return {"ok": false, "reason": "unsupported_save_path"}
	if _has_symlink_in_save_family(path):
		return {"ok": false, "reason": "path_symlink"}
	var promotion_intent_report: Dictionary = _recover_promotion_intent(path, payload_validator, rename_operation)
	if bool(promotion_intent_report.get("handled", false)) or not bool(promotion_intent_report.get("ok", false)):
		return promotion_intent_report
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
		var archive_path: String = _unique_corrupt_archive_path(path)
		var archive_error: int = _rename_path(previous_path, archive_path, rename_operation)
		if archive_error != OK:
			return {"ok": false, "reason": "invalid_previous_could_not_be_archived", "error": archive_error}
		return {"ok": true, "phase": "invalid_previous_archived", "archive_path": archive_path}
	var previous_result: Dictionary = read_valid_file(previous_path, payload_validator)
	if not bool(previous_result.get("ok", false)):
		var backup_result: Dictionary = read_valid_file(path + ".bak", payload_validator)
		if not bool(backup_result.get("ok", false)):
			return {"ok": false, "reason": "neither_primary_previous_nor_backup_is_valid"}
		var invalid_previous_archive: String = _unique_corrupt_archive_path(path)
		var archive_error: int = _rename_path(previous_path, invalid_previous_archive, rename_operation)
		if archive_error != OK:
			return {"ok": false, "reason": "invalid_previous_could_not_be_archived", "error": archive_error}
		var backup_recovery: Dictionary = promote_backup(path, payload_validator, rename_operation)
		if not bool(backup_recovery.get("ok", false)):
			return {"ok": false, "reason": "verified_backup_recovery_failed", "recovery_required": true, "backup_recovery": backup_recovery}
		return {"ok": true, "phase": "backup_recovered", "archive_path": invalid_previous_archive, "backup_recovery": backup_recovery}
	var restore_temp_path: String = path + ".restore.tmp"
	if not _remove_file_if_present(restore_temp_path):
		return {
			"ok": false,
			"reason": "stale_restore_temp_could_not_be_removed",
			"recovery_required": true,
			"previous_path": previous_path,
			"restore_temp_path": restore_temp_path
		}
	if DirAccess.dir_exists_absolute(ProjectSettings.globalize_path(path)):
		_remove_file_if_present(restore_temp_path)
		return {
			"ok": false,
			"reason": "primary_path_is_directory",
			"recovery_required": true,
			"previous_path": previous_path
		}
	var copy_error: int = DirAccess.copy_absolute(
		ProjectSettings.globalize_path(previous_path),
		ProjectSettings.globalize_path(restore_temp_path)
	)
	if copy_error != OK:
		var copy_cleanup_succeeded: bool = _remove_file_if_present(restore_temp_path)
		return {
			"ok": false,
			"reason": "previous_restore_copy_failed",
			"error": copy_error,
			"recovery_required": true,
			"previous_path": previous_path,
			"restore_temp_path": restore_temp_path,
			"restore_temp_cleanup_succeeded": copy_cleanup_succeeded
		}
	var verified_restore_temp: Dictionary = read_valid_file(restore_temp_path, payload_validator)
	if not bool(verified_restore_temp.get("ok", false)) or str(verified_restore_temp.get("raw_text", "")) != str(previous_result.get("raw_text", "")):
		var verify_cleanup_succeeded: bool = _remove_file_if_present(restore_temp_path)
		return {
			"ok": false,
			"reason": "previous_restore_copy_verification_failed",
			"recovery_required": true,
			"previous_path": previous_path,
			"restore_temp_path": restore_temp_path,
			"restore_temp_cleanup_succeeded": verify_cleanup_succeeded,
			"verification_report": verified_restore_temp
		}
	var archive_path: String = ""
	if FileAccess.file_exists(path):
		archive_path = _unique_corrupt_archive_path(path)
		var archive_error: int = _rename_path(path, archive_path, rename_operation)
		if archive_error != OK:
			var archive_cleanup_succeeded: bool = _remove_file_if_present(restore_temp_path)
			return {
				"ok": false,
				"reason": "invalid_primary_could_not_be_archived",
				"error": archive_error,
				"recovery_required": true,
				"previous_path": previous_path,
				"restore_temp_path": restore_temp_path,
				"restore_temp_cleanup_succeeded": archive_cleanup_succeeded
			}
	var restore_error: int = _rename_path(restore_temp_path, path, rename_operation)
	if restore_error != OK:
		var rollback_error: int = OK
		var rollback_attempted: bool = not archive_path.is_empty()
		if rollback_attempted:
			rollback_error = _rename_path(archive_path, path, rename_operation)
		var restore_temp_cleanup_succeeded: bool = _remove_file_if_present(restore_temp_path)
		return {
			"ok": false,
			"reason": "previous_primary_restore_failed",
			"error": restore_error,
			"recovery_required": true,
			"rollback_attempted": rollback_attempted,
			"rollback_error": rollback_error,
			"archive_path": archive_path,
			"previous_path": previous_path,
			"restore_temp_path": restore_temp_path,
			"restore_temp_cleanup_succeeded": restore_temp_cleanup_succeeded
		}
	var verified_primary: Dictionary = read_valid_file(path, payload_validator)
	if not bool(verified_primary.get("ok", false)) or str(verified_primary.get("raw_text", "")) != str(previous_result.get("raw_text", "")):
		return {
			"ok": false,
			"reason": "restored_previous_primary_failed_verification",
			"recovery_required": true,
			"archive_path": archive_path,
			"previous_path": previous_path,
			"primary_path": path,
			"restore_temp_path": restore_temp_path,
			"verification_report": verified_primary
		}
	var previous_cleanup_succeeded: bool = _remove_file_if_present(previous_path)
	return {
		"ok": true,
		"phase": "previous_primary_restored",
		"archive_path": archive_path,
		"previous_path": previous_path if not previous_cleanup_succeeded else "",
		"warning": "" if previous_cleanup_succeeded else "restored_previous_cleanup_failed"
	}


static func _is_integer_value(value: Variant) -> bool:
	if not (value is int or value is float):
		return false
	var numeric: float = float(value)
	return is_finite(numeric) and floorf(numeric) == numeric


static func _canonical_payload_text(payload: Dictionary) -> String:
	# Sorted keys and full precision make the digest stable across JSON parse/re-encode.
	return JSON.stringify(payload, "", true, true)


static func _has_symlink_in_save_family(path: String) -> bool:
	for suffix in ["", ".tmp", ".bak", ".bak.tmp", ".previous", ".restore.tmp", PROMOTION_INTENT_SUFFIX, PROMOTION_INTENT_TEMP_SUFFIX]:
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
		if normalized_component.ends_with(".tmp") or normalized_component.ends_with(".bak") or normalized_component.ends_with(".previous") or normalized_component.ends_with(PROMOTION_INTENT_SUFFIX) or normalized_component.contains(".corrupt."):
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

static func _unique_corrupt_archive_path(path: String) -> String:
	var base_path: String = path + ".corrupt." + str(Time.get_unix_time_from_system())
	var candidate: String = base_path
	var suffix: int = 1
	while FileAccess.file_exists(candidate) or DirAccess.dir_exists_absolute(ProjectSettings.globalize_path(candidate)):
		candidate = base_path + "." + str(suffix)
		suffix += 1
	return candidate
