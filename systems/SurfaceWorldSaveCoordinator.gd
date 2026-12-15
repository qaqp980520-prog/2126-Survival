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
	var report: Dictionary = SaveStore.read_valid_file(path, Callable(world, "_validate_saved_payload_for_store"))
	if not bool(report.get("ok", false)):
		return {"ok": false, "phase": "read_validation", "reason": str(report.get("reason", "save_read_failed")), "recovery_required": bool(report.get("recovery_required", false))}
	var payload_value: Variant = report.get("payload", null)
	if not (payload_value is Dictionary):
		return {"ok": false, "phase": "restore_preflight", "reason": "validated_payload_unavailable"}
	if not bool(world.call("restore_stream_state", payload_value, int(Time.get_unix_time_from_system()))):
		var restore_report: Dictionary = world.call("get_last_restore_report") if world.has_method("get_last_restore_report") else {}
		return {"ok": false, "phase": "restore", "reason": "world_restore_rejected", "restore_report": restore_report, "recovery_required": true}
	return {"ok": true, "phase": "complete", "saved_at_unix": int(report.get("saved_at_unix", 0)), "path": path}
