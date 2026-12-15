extends RefCounted
class_name SurfaceWorldSaveCoordinator

const SaveStore = preload("res://systems/SurfaceWorldSaveStore.gd")
const DEFAULT_SAVE_PATH: String = "user://saves/surface_world.save"

static func save_world(world: Node, path: String = DEFAULT_SAVE_PATH) -> Dictionary:
	if not is_instance_valid(world) or not world.has_method("serialize_stream_state_result") or not world.has_method("_run_structured_save_pipeline") or not world.has_method("_validate_saved_payload_for_store"):
		return {"ok": false, "phase": "coordinator_preflight", "reason": "world_save_contract_unavailable"}
	if not path.begins_with("user://"):
		return {"ok": false, "phase": "coordinator_preflight", "reason": "unsupported_save_path"}
	var snapshot: Variant = world.call("serialize_stream_state_result")
	if not (snapshot is Dictionary):
		return {"ok": false, "phase": "snapshot", "reason": "invalid_snapshot_result", "recovery_required": true}
	var builder := func(payload: Dictionary, saved_at_unix: int) -> Dictionary:
		return {"ok": true, "envelope": SaveStore.build_envelope(payload, saved_at_unix)}
	var writer := func(envelope: Dictionary) -> Dictionary:
		var encoded: String = SaveStore.encode_envelope(envelope)
		return SaveStore.write_atomic(path, encoded, Callable(world, "_validate_saved_payload_report"))
	return world.call("_run_structured_save_pipeline", snapshot, int(Time.get_unix_time_from_system()), builder, writer)

static func load_world(world: Node, path: String = DEFAULT_SAVE_PATH) -> Dictionary:
	if not is_instance_valid(world) or not world.has_method("restore_stream_state") or not world.has_method("_validate_saved_payload_for_store"):
		return {"ok": false, "phase": "coordinator_preflight", "reason": "world_restore_contract_unavailable"}
	if not path.begins_with("user://"):
		return {"ok": false, "phase": "coordinator_preflight", "reason": "unsupported_save_path"}
	var validator: Callable = Callable(world, "_validate_saved_payload_for_store")
	var interrupted_write_recovery: Dictionary = SaveStore.recover_interrupted_write(path, validator)
	if not bool(interrupted_write_recovery.get("ok", false)):
		return {"ok": false, "phase": "interrupted_write_recovery", "reason": str(interrupted_write_recovery.get("reason", "interrupted_write_recovery_failed")), "recovery_required": bool(interrupted_write_recovery.get("recovery_required", true)), "interrupted_write_recovery": interrupted_write_recovery}
	var report: Dictionary = SaveStore.read_valid_file(path, validator)
	var backup_recovery: Dictionary = {}
	if str(interrupted_write_recovery.get("phase", "")) == "backup_recovered":
		backup_recovery = interrupted_write_recovery.get("backup_recovery", {})
	if not bool(report.get("ok", false)):
		var read_reason: String = str(report.get("reason", "save_read_failed"))
		if not _is_recoverable_primary_read_failure(read_reason):
			return {"ok": false, "phase": "read_validation", "reason": read_reason, "recovery_required": bool(report.get("recovery_required", false))}
		backup_recovery = SaveStore.promote_backup(path, validator)
		if not bool(backup_recovery.get("ok", false)):
			return {"ok": false, "phase": "read_validation", "reason": read_reason, "recovery_required": true, "backup_recovery": backup_recovery}
		report = SaveStore.read_valid_file(path, validator)
		if not bool(report.get("ok", false)):
			return {"ok": false, "phase": "backup_reverify", "reason": str(report.get("reason", "promoted_backup_invalid")), "recovery_required": true, "backup_recovery": backup_recovery}
	var payload_value: Variant = report.get("payload", null)
	if not (payload_value is Dictionary):
		return {"ok": false, "phase": "restore_preflight", "reason": "validated_payload_unavailable"}
	if not bool(world.call("restore_stream_state", payload_value, int(Time.get_unix_time_from_system()))):
		var restore_report: Dictionary = world.call("get_last_restore_report") if world.has_method("get_last_restore_report") else {}
		return {"ok": false, "phase": "restore", "reason": "world_restore_rejected", "restore_report": restore_report, "recovery_required": true}
	var success_report: Dictionary = {"ok": true, "phase": "complete", "saved_at_unix": int(report.get("saved_at_unix", 0)), "path": path, "interrupted_write_recovery": interrupted_write_recovery}
	if bool(backup_recovery.get("ok", false)):
		success_report["recovered_from_backup"] = true
		success_report["backup_recovery"] = backup_recovery
		success_report["archive_path"] = str(backup_recovery.get("archive_path", ""))
	elif not str(interrupted_write_recovery.get("archive_path", "")).is_empty():
		success_report["archive_path"] = str(interrupted_write_recovery.get("archive_path", ""))
	return success_report

static func _is_recoverable_primary_read_failure(reason: String) -> bool:
	return reason in [
		"file_missing",
		"empty_or_oversized_file",
		"invalid_json",
		"invalid_envelope_type",
		"unsupported_format_id",
		"unsupported_format_version",
		"invalid_saved_at",
		"invalid_payload_type",
		"invalid_payload_checksum",
		"payload_checksum_mismatch",
		"invalid_file_size",
		"payload_validation_failed"
	]
