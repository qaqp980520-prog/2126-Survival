extends SceneTree

const MiningNode = preload("res://systems/MineralMiningNode.gd")
const Registry = preload("res://systems/MineralVeinRegistry.gd")
const IRON_ID: String = "earth/sector-30/chunk-0/a-iron-01"
const GOLD_ID: String = "earth/sector-30/chunk-0/z-gold-01"

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	var now_unix: int = int(Time.get_unix_time_from_system())
	var registry = Registry.new()
	root.add_child(registry)
	await process_frame
	var iron = _new_vein("iron_ore", 5)
	var gold = _new_vein("gold_ore", 4)
	root.add_child(iron)
	root.add_child(gold)
	await process_frame
	iron.last_regen_unix = now_unix
	gold.last_regen_unix = now_unix
	assert(registry.register_vein(IRON_ID, iron, now_unix))
	assert(registry.register_vein(GOLD_ID, gold, now_unix))

	var selected_chunks: Array = ["earth/sector-30/chunk-0"]
	var valid_chunk_snapshot: Dictionary = registry.to_chunk_set_snapshot(selected_chunks)
	assert(not valid_chunk_snapshot.is_empty(), "Valid live records produce a chunk-set snapshot")
	assert(registry.validate_chunk_set_snapshot(selected_chunks, valid_chunk_snapshot, now_unix), "Chunk-set snapshot passes full preflight")
	# Restoring chunk-0 must preserve a newer live write in an unrelated chunk.
	var unrelated_vein = _new_vein("iron_ore", 4)
	unrelated_vein.last_regen_unix = now_unix
	root.add_child(unrelated_vein)
	await process_frame
	var unrelated_chunk: String = "earth/sector-30/chunk-9"
	var unrelated_id: String = unrelated_chunk + "/vein/unrelated-iron"
	assert(registry.register_vein(unrelated_id, unrelated_vein, now_unix), "Unrelated chunk vein registers")
	unrelated_vein.remaining_units = 7
	assert(registry.restore_chunk_set_snapshot(selected_chunks, valid_chunk_snapshot, now_unix), "Selected chunk snapshot restores successfully")
	assert(int(iron.remaining_units) == 5 and int(gold.remaining_units) == 4, "Selected chunk returns to snapshot values")
	assert(int(unrelated_vein.remaining_units) == 7, "Restore preserves newer live state in an unrelated chunk")
	var isolated_snapshot: Dictionary = registry.to_save_dict()
	assert(int(isolated_snapshot["veins"][unrelated_id]["remaining_units"]) == 7, "Unrelated live write is retained in the merged save records")
	unrelated_vein.queue_free()
	await process_frame
	var stored_records_before_invalid_capture: Dictionary = registry.get("_saved_records").duplicate(true)
	iron.max_units = 0
	var invalid_chunk_snapshot: Dictionary = registry.to_chunk_set_snapshot(selected_chunks)
	assert(not invalid_chunk_snapshot.is_empty(), "Chunk-set capture returns a local snapshot without mutating saved records")
	assert(not registry.validate_chunk_set_snapshot(selected_chunks, invalid_chunk_snapshot, now_unix), "Chunk-set preflight rejects the invalid live vein record")
	assert(registry.get("_saved_records") == stored_records_before_invalid_capture, "Rejected chunk-set preflight leaves last known-good saved records unchanged")
	iron.max_units = 8
	assert(registry.to_chunk_set_snapshot(selected_chunks) == valid_chunk_snapshot, "Valid chunk-set capture recovers after the invalid live field is corrected")

	var before: Dictionary = registry.to_save_dict()
	var invalid_late_record: Dictionary = before.duplicate(true)
	invalid_late_record["veins"][IRON_ID]["remaining_units"] = 2
	invalid_late_record["veins"][GOLD_ID]["remaining_units"] = -1
	assert(not registry.validate_save_dict(invalid_late_record, now_unix), "Validation rejects a payload when a later record is invalid")
	assert(registry.to_save_dict() == before, "Validation is side-effect-free")
	assert(not registry.restore_save_dict(invalid_late_record, now_unix), "Restore rejects the complete multi-vein payload")
	assert(int(iron.remaining_units) == 5, "Earlier valid record is not partially applied")
	assert(int(gold.remaining_units) == 4, "Invalid record leaves its live node unchanged")
	assert(registry.to_save_dict() == before, "Rejected restore preserves the full registry snapshot")

	var valid_update: Dictionary = before.duplicate(true)
	valid_update["veins"][IRON_ID]["remaining_units"] = 3
	valid_update["veins"][GOLD_ID]["remaining_units"] = 2
	assert(registry.validate_save_dict(valid_update, now_unix), "Valid multi-vein payload validates")
	assert(registry.to_save_dict() == before, "Successful validation does not mutate live records")
	assert(registry.restore_save_dict(valid_update, now_unix), "Valid multi-vein payload restores")
	assert(int(iron.remaining_units) == 3 and int(gold.remaining_units) == 2, "Valid payload updates both live nodes")

	assert(registry.unregister_vein(GOLD_ID, gold, now_unix), "Gold record unloads into the stable-ID snapshot")
	gold.queue_free()
	await process_frame
	var with_unloaded: Dictionary = registry.to_save_dict()
	assert(with_unloaded["veins"].has(GOLD_ID), "Unloaded vein remains in the save snapshot")

	var invalid_unloaded: Dictionary = with_unloaded.duplicate(true)
	invalid_unloaded["veins"][GOLD_ID]["mineral_id"] = "unknown_ore"
	assert(not registry.validate_save_dict(invalid_unloaded, now_unix), "Unknown mineral in unloaded record is rejected")
	assert(not registry.restore_save_dict(invalid_unloaded, now_unix), "Invalid unloaded record cannot replace saved registry")
	assert(registry.to_save_dict() == with_unloaded, "Rejected unloaded record preserves all saved IDs and values")
	assert(int(iron.remaining_units) == 3, "Invalid unloaded record does not mutate another live vein")

	var invalid_schema: Dictionary = with_unloaded.duplicate(true)
	invalid_schema["schema_version"] = 1.5
	assert(not registry.restore_save_dict(invalid_schema, now_unix), "Fractional registry schema is rejected")
	assert(registry.to_save_dict() == with_unloaded, "Invalid schema leaves registry unchanged")

	# Deterministic offline-regeneration boundaries: one second before the
	# interval restores nothing, the exact boundary restores one unit, and a
	# backwards wall clock neither creates stock nor rewinds the saved timestamp.
	iron.remaining_units = 2
	iron.last_regen_unix = 1000
	assert(iron.apply_elapsed_regeneration(1059) == 0, "One second before the regeneration boundary restores nothing")
	assert(iron.remaining_units == 2 and iron.last_regen_unix == 1000, "Pre-boundary check preserves stock and timestamp")
	assert(iron.apply_elapsed_regeneration(1060) == 1, "Exact regeneration boundary restores exactly one unit")
	assert(iron.remaining_units == 3 and iron.last_regen_unix == 1060, "Exact boundary advances stock and timestamp by one interval")
	assert(iron.apply_elapsed_regeneration(1059) == 0, "Clock rollback does not regenerate additional stock")
	assert(iron.remaining_units == 3 and iron.last_regen_unix == 1060, "Clock rollback preserves stock and timestamp")


	# Inject a late live-node failure after it mutates itself. The earlier
	# participant has already accepted its prepared record, so both nodes must
	# be restored before the registry can report a clean rejection.
	var failure_registry = Registry.new()
	root.add_child(failure_registry)
	var first_live = _new_vein("iron_ore", 6)
	var rejecting_live = MutateThenRejectMiningNode.new()
	rejecting_live.mineral_id = "gold_ore"
	rejecting_live.max_units = 8
	rejecting_live.remaining_units = 4
	rejecting_live.last_regen_unix = now_unix
	first_live.last_regen_unix = now_unix
	root.add_child(first_live)
	root.add_child(rejecting_live)
	await process_frame
	var first_before: Dictionary = _live_state(first_live)
	var rejecting_before: Dictionary = _live_state(rejecting_live)
	var failed_registration: bool = failure_registry.register_veins_atomic(
		"earth/sector-31/chunk-0",
		{"a-iron": first_live, "z-gold": rejecting_live},
		now_unix
	)
	assert(not failed_registration, "Late live participant rejection aborts atomic registration")
	assert(_live_state(first_live) == first_before, "Earlier accepted participant is restored after late rejection")
	assert(_live_state(rejecting_live) == rejecting_before, "Mutate-then-reject participant is restored to its original state")
	assert(failure_registry.to_save_dict()["veins"].is_empty(), "Rejected atomic registration commits no registry records")
	var failure_report: Dictionary = failure_registry.get_last_atomic_registration_report()
	assert(failure_report.get("phase") == "live_apply", "Failure report identifies the live apply phase")
	assert(failure_report.get("rollback_complete") == true, "Successful compensating rollback is explicitly reported")
	assert(failure_report.get("recovery_required") == false, "Complete rollback does not leave recovery pending")
	assert(not failure_registry.has_pending_atomic_registration_recovery(), "Complete rollback leaves no pending recovery")
	# Force the compensating rollback itself to fail once. The Registry must
	# hold the save barrier until a later retry restores and verifies every node.
	var recovery_registry = FailFirstRollbackRegistry.new()
	root.add_child(recovery_registry)
	var recovery_first = _new_vein("iron_ore", 6)
	var recovery_rejector = MutateThenRejectMiningNode.new()
	recovery_rejector.mineral_id = "gold_ore"
	recovery_rejector.max_units = 8
	recovery_rejector.remaining_units = 4
	recovery_rejector.last_regen_unix = now_unix
	recovery_registry.reject_rollback_for = recovery_rejector
	recovery_first.last_regen_unix = now_unix
	root.add_child(recovery_first)
	root.add_child(recovery_rejector)
	await process_frame
	var recovery_first_before: Dictionary = _live_state(recovery_first)
	var recovery_rejector_before: Dictionary = _live_state(recovery_rejector)
	assert(not recovery_registry.register_veins_atomic(
		"earth/sector-33/chunk-0",
		{"a-iron": recovery_first, "z-gold": recovery_rejector},
		now_unix
	), "Injected incomplete compensation rejects atomic registration")
	assert(recovery_registry.has_pending_atomic_registration_recovery(), "Incomplete compensation activates the recovery barrier")
	var blocked_snapshot: Dictionary = recovery_registry.get_save_snapshot_result()
	assert(not bool(blocked_snapshot.get("ok", true)), "Structured save snapshot refuses while recovery is pending")
	assert(blocked_snapshot.get("reason") == "recovery_required", "Save refusal identifies the recovery barrier")
	assert(recovery_registry.to_save_dict().is_empty(), "Legacy snapshot accessor fails closed while recovery is pending")
	var empty_candidate: Dictionary = {"schema_version": 1, "veins": {}}
	assert(not recovery_registry.validate_save_dict(empty_candidate, now_unix), "Validation is blocked while recovery is pending")
	assert(not recovery_registry.restore_save_dict(empty_candidate, now_unix), "World restore is blocked while recovery is pending")
	assert(not recovery_registry.restore_snapshot_exact(empty_candidate, now_unix), "Exact rollback restore cannot overwrite an unresolved recovery")
	assert(recovery_registry.has_pending_atomic_registration_recovery(), "Rejected restore attempts preserve the recovery barrier")
	assert(recovery_registry.recover_last_atomic_registration(), "A subsequent compensation retry restores every participant")
	assert(not recovery_registry.has_pending_atomic_registration_recovery(), "Recovery barrier clears only after successful readback")
	assert(_live_state(recovery_first) == recovery_first_before, "Retry restores the first participant exactly")
	assert(_live_state(recovery_rejector) == recovery_rejector_before, "Retry restores the rejecting participant exactly")
	var recovered_snapshot: Dictionary = recovery_registry.get_save_snapshot_result()
	assert(bool(recovered_snapshot.get("ok", false)), "Save snapshot becomes available after verified recovery")
	assert(recovered_snapshot["data"]["veins"].is_empty(), "Recovery retry commits no rejected registration records")
	recovery_registry.queue_free()
	recovery_first.queue_free()
	recovery_rejector.queue_free()
	await process_frame

	# Atomic unregistration preflight must reject a late participant mismatch
	# without removing earlier valid participants or changing saved records.
	var unregister_registry = Registry.new()
	root.add_child(unregister_registry)
	var unregister_iron = _new_vein("iron_ore", 5)
	var unregister_gold = _new_vein("gold_ore", 4)
	var wrong_gold = _new_vein("gold_ore", 7)
	root.add_child(unregister_iron)
	root.add_child(unregister_gold)
	root.add_child(wrong_gold)
	await process_frame
	unregister_iron.last_regen_unix = now_unix
	unregister_gold.last_regen_unix = now_unix
	wrong_gold.last_regen_unix = now_unix
	var unregister_chunk: String = "earth/sector-32/chunk-0"
	assert(unregister_registry.register_vein(unregister_chunk + "/vein/a-iron", unregister_iron, now_unix))
	assert(unregister_registry.register_vein(unregister_chunk + "/vein/z-gold", unregister_gold, now_unix))
	var unregister_before: Dictionary = unregister_registry.to_save_dict()
	var rejected_unregistration: bool = unregister_registry.unregister_veins_atomic(
		unregister_chunk,
		{"a-iron": unregister_iron, "z-gold": wrong_gold},
		now_unix
	)
	assert(not rejected_unregistration, "Late expected-node mismatch rejects atomic unregistration")
	assert(unregister_registry.to_save_dict() == unregister_before, "Rejected atomic unregistration preserves every saved record")
	assert(unregister_registry.get_registered_ids().size() == 2, "Rejected atomic unregistration keeps both live registrations")
	# A later participant with invalid live data must fail during preparation,
	# before the earlier valid participant or any saved record is committed.
	var saved_before_invalid_late_record: Dictionary = unregister_registry.get("_saved_records").duplicate(true)
	unregister_gold.max_units = 0
	var live_before_invalid_late_record: Dictionary = {
		"iron": _live_state(unregister_iron),
		"gold": _live_state(unregister_gold)
	}
	var rejected_invalid_late_record: bool = unregister_registry.unregister_veins_atomic(
		unregister_chunk,
		{"a-iron": unregister_iron, "z-gold": unregister_gold},
		now_unix
	)
	assert(not rejected_invalid_late_record, "Late invalid participant record rejects atomic unregistration")
	assert(unregister_registry.get("_saved_records") == saved_before_invalid_late_record, "Late invalid record leaves all saved records unchanged")
	assert(unregister_registry.get_registered_ids().size() == 2, "Late invalid record leaves both live registrations intact")
	assert(_live_state(unregister_iron) == live_before_invalid_late_record["iron"], "Late invalid record leaves earlier valid participant state unchanged")
	assert(_live_state(unregister_gold) == live_before_invalid_late_record["gold"], "Late invalid record leaves rejecting participant state unchanged")
	unregister_gold.max_units = 8
	assert(unregister_registry.unregister_veins_atomic(
		unregister_chunk,
		{"a-iron": unregister_iron, "z-gold": unregister_gold},
		now_unix
	), "Valid atomic unregistration commits after complete preflight")
	assert(unregister_registry.get_registered_ids().is_empty(), "Successful atomic unregistration removes both live registrations")
	var unregistered_snapshot: Dictionary = unregister_registry.to_save_dict()
	assert(unregistered_snapshot["veins"].has(unregister_chunk + "/vein/a-iron"), "Atomic unregistration preserves the iron save record")
	assert(unregistered_snapshot["veins"].has(unregister_chunk + "/vein/z-gold"), "Atomic unregistration preserves the gold save record")
	unregister_registry.queue_free()
	unregister_iron.queue_free()
	unregister_gold.queue_free()
	wrong_gold.queue_free()
	await process_frame
	failure_registry.queue_free()
	first_live.queue_free()
	rejecting_live.queue_free()
	await process_frame
	registry.queue_free()
	iron.queue_free()
	await process_frame
	print("Mineral vein registry transactionality tests passed.")
	quit(0)

func _new_vein(mineral_id: String, stock: int) -> Variant:
	var vein = MiningNode.new()
	vein.mineral_id = mineral_id
	vein.max_units = 8
	vein.remaining_units = stock
	vein.regen_interval_seconds = 60
	return vein


func _live_state(vein: Node) -> Dictionary:
	return {
		"remaining_units": int(vein.get("remaining_units")),
		"max_units": int(vein.get("max_units")),
		"regen_interval_seconds": int(vein.get("regen_interval_seconds")),
		"last_regen_unix": int(vein.get("last_regen_unix")),
		"visible": bool(vein.get("visible")),
		"depleted_signal_sent": bool(vein.get("_depleted_signal_sent"))
	}

class FailFirstRollbackRegistry extends Registry:
	var reject_first_rollback: bool = true
	var reject_rollback_for: Node

	func _restore_live_vein_state(vein: Node, snapshot: Dictionary) -> void:
		if reject_first_rollback and vein == reject_rollback_for:
			reject_first_rollback = false
			return
		super._restore_live_vein_state(vein, snapshot)

class MutateThenRejectMiningNode extends "res://systems/MineralMiningNode.gd":
	var reject_next_apply: bool = true

	func load_save_dict(data: Dictionary, now_unix: int = -1, apply_elapsed: bool = true) -> bool:
		if reject_next_apply:
			reject_next_apply = false
			remaining_units = 1
			last_regen_unix = 1
			visible = false
			return false
		return super.load_save_dict(data, now_unix, apply_elapsed)
