extends SceneTree

const PlaygroundScene = preload("res://prototypes/SurfaceChunkStreamingPlayground.tscn")

class FailingChunkFactory extends RefCounted:
    var world: Node
    var fail_coord: Vector2i = Vector2i(3, -1)

    func make_chunk(coord: Vector2i) -> Node3D:
        if coord == fail_coord:
            return null
        return world.call("_make_chunk", coord) as Node3D

var _failed: bool = false

func _initialize() -> void:
    call_deferred("_run")

func _run() -> void:
    var world: Node3D = PlaygroundScene.instantiate() as Node3D
    assert(world != null, "Surface streaming scene must instantiate")
    root.add_child(world)
    await process_frame

    _check(world.has_method("initialize_world_session"), "Active world must inherit the formal world-session controller")
    _check(world.has_method("get_world_session_status"), "World-session diagnostics API must be available")
    _check(bool(world.call("initialize_world_session")), "World-session initialization must be idempotent")
    var status: Dictionary = world.call("get_world_session_status")
    _check(bool(status.get("ready", false)), "World-session components must report ready")
    var active_ids: PackedStringArray = status.get("active_chunk_ids", PackedStringArray())
    _check(active_ids.size() == 9, "World-session controller must own the initial 3x3 streamed window")
    _check(int(status.get("saved_vein_count", 0)) == 9, "World-session controller must own mineral registry state")
    var loaded_stateful_nodes: Array = world.get("chunk_controller").call("get_loaded_world_state_nodes")
    var loaded_crate_count: int = 0
    var loaded_terrain_patch_count: int = 0
    for stateful_node in loaded_stateful_nodes:
        if str(stateful_node.name) == "SalvageCrate":
            loaded_crate_count += 1
        elif str(stateful_node.name).begins_with("TerrainPatch"):
            loaded_terrain_patch_count += 1
    _check(loaded_crate_count == 9, "Each active surface chunk retains one stable salvage crate")
    _check(loaded_terrain_patch_count == 63, "The active 3x3 window registers seven terrain patches per surface chunk")
    _check(int(status.get("saved_world_object_count", -1)) == 72, "World-session registry counts nine salvage crates and sixty-three terrain patches")
    _check(status.has("inventory") and status.has("player_position"), "Status snapshot must expose inventory and player position")

    var world_player: CharacterBody3D = world.get("player") as CharacterBody3D
    var world_chunk_controller: Node3D = world.get("chunk_controller") as Node3D
    var inventory_bridge: Node = world.get("inventory_bridge") as Node
    var object_registry: Node = world.get("object_state_registry") as Node
    _check(world_player != null and world_chunk_controller != null and inventory_bridge != null and object_registry != null, "World player, chunk controller, inventory bridge and object registry must be bound")
    var child_count: int = world.get_child_count()
    _check(bool(world.call("initialize_world_session")), "Repeated initialization must succeed")
    _check(world.get_child_count() == child_count, "Repeated initialization must not duplicate registries or controllers")

    _check(bool(inventory_bridge.call("collect_world_item", "iron_ore", 2)), "World-session inventory bridge should accept registered ore")
    _check(is_equal_approx(float(inventory_bridge.call("get_weight_kg")), 6.0), "Two iron ore must add six kilograms")
    var origin_root: Node3D = world_chunk_controller.get_chunk_root("surface/chunk_0_0")
    var live_crate: Node = origin_root.get_node_or_null("SalvageCrate") if origin_root != null else null
    _check(live_crate != null, "Active chunk factory creates a stateful salvage crate")
    _check(live_crate != null and bool(live_crate.call("interact")), "Salvage crate interaction changes live state")
    _check(live_crate != null and bool(live_crate.get("opened")) and int(live_crate.get("loot_remaining")) == 1, "Live crate opens and consumes one salvage unit")
    _check(bool(object_registry.call("set_object_state", "surface/chunk_0_0/crate_1", "surface/chunk_0_0", {"opened": false, "loot_seed": 42})), "World-object registry accepts stable object state")
    var object_lock_chunk: String = "surface/chunk_0_0"
    _check(bool(object_registry.call("lock_chunk_writes", object_lock_chunk, "save-gate-test")), "World-object registry can lock a chunk for a transaction")
    var locked_save_result: Dictionary = world.call("serialize_stream_state_result")
    _check(not bool(locked_save_result.get("ok", true)), "World serialization rejects a pending world-object chunk transaction")
    _check(str(locked_save_result.get("reason", "")) == "world_object_recovery_required", "World-object transaction lock is reported as a save recovery barrier")
    _check(bool(object_registry.call("unlock_chunk_writes", object_lock_chunk, "save-gate-test")), "World-object transaction lock can be released")
    var structured_save_result: Dictionary = world.call("serialize_stream_state_result")
    _check(bool(structured_save_result.get("ok", false)), "Structured world serialization reports healthy mineral and world-object snapshots")
    _check(not bool(structured_save_result.get("recovery_required", true)), "Healthy world serialization does not report a recovery barrier")
    var structured_payload: Dictionary = structured_save_result.get("data", {})
    var crop_registry: Node = world.get("crop_registry") as Node
    _check(crop_registry != null and crop_registry.has_method("get_save_snapshot_result"), "Crop registry exposes a structured save snapshot contract")
    _check(bool(crop_registry.call("register_crop", "surface/chunk_0_0/crop/save_probe", "wheat", 1, 0.25, 50.0, int(Time.get_unix_time_from_system()))), "Crop registry accepts a valid deterministic save probe")
    var crop_snapshot_result: Dictionary = crop_registry.call("get_save_snapshot_result")
    _check(bool(crop_snapshot_result.get("ok", false)), "Crop registry validates and returns a structured healthy snapshot")
    var crop_snapshot_data: Dictionary = crop_snapshot_result.get("data", {})
    var crop_snapshot_records: Dictionary = crop_snapshot_data.get("crops", {})
    if crop_snapshot_records.has("surface/chunk_0_0/crop/save_probe"):
        crop_snapshot_records["surface/chunk_0_0/crop/save_probe"]["moisture"] = 0.0
    var crop_snapshot_again: Dictionary = crop_registry.call("get_save_snapshot_result")
    var crop_snapshot_again_records: Dictionary = crop_snapshot_again.get("data", {}).get("crops", {})
    _check(is_equal_approx(float(crop_snapshot_again_records.get("surface/chunk_0_0/crop/save_probe", {}).get("moisture", -1.0)), 50.0), "Mutating a crop snapshot cannot mutate live registry records")
    var valid_crop_records: Dictionary = crop_registry.get("_records").duplicate(true)
    crop_registry.set("_records", {"surface/chunk_0_0/crop/invalid_probe": {"crop_id": "unknown_crop"}})
    var invalid_crop_snapshot: Dictionary = crop_registry.call("get_save_snapshot_result")
    _check(not bool(invalid_crop_snapshot.get("ok", true)), "Crop registry rejects malformed live records during snapshot validation")
    var invalid_crop_world_result: Dictionary = world.call("serialize_stream_state_result")
    _check(not bool(invalid_crop_world_result.get("ok", true)) and str(invalid_crop_world_result.get("reason", "")) == "invalid_crop_registry_state", "World serialization fails closed when crop registry state is invalid")
    _check(not invalid_crop_world_result.has("data"), "Invalid crop registry state cannot produce a partial world payload")
    crop_registry.set("_records", valid_crop_records)
    _check(bool(crop_registry.call("get_save_snapshot_result").get("ok", false)), "Restoring valid crop records re-enables structured snapshots")
    _check(structured_payload.has("minerals") and structured_payload["minerals"].has("veins"), "Structured world serialization exposes the validated mineral payload")
    var save_payload: Dictionary = world.call("serialize_stream_state")
    _check(not save_payload.is_empty(), "Legacy world serialization remains compatible after structured validation")
    _check(int(save_payload.get("schema_version", 0)) == 1, "World-session save envelope must remain schema 1")
    _check(save_payload.has("minerals") and save_payload.has("crops") and save_payload.has("inventory") and save_payload.has("world_objects") and save_payload.has("player_position"), "Save envelope must include minerals, crops, inventory, world objects and player position")
    var original_position: Vector3 = world_player.global_position
    var now: int = int(Time.get_unix_time_from_system())
    _check(live_crate != null and bool(live_crate.call("apply_world_object_state", {"opened": false, "loot_remaining": 2})), "Live crate can be mutated after a save snapshot")
    _check(bool(world.call("restore_stream_state", save_payload, now)), "Restore applies saved state to an object that remains loaded")
    _check(live_crate != null and bool(live_crate.get("opened")) and int(live_crate.get("loot_remaining")) == 1, "Same-window restore resets the live prop from the saved record")
    _check(live_crate != null and bool(live_crate.call("apply_world_object_state", {"opened": false, "loot_remaining": 2})), "Crate can be changed again before chunk unload")
    _check(bool(world.call("debug_move_player_to", Vector3(21.0, 2.0, 1.0), now)), "World-session should stream when the player crosses chunk boundaries")
    _check(bool(inventory_bridge.call("drop_item", "iron_ore", 1)), "Dropping ore should recalculate inventory weight")
    _check(is_equal_approx(float(inventory_bridge.call("get_weight_kg")), 3.0), "Dropping one ore must remove three kilograms")
    _check(bool(object_registry.call("set_property", "surface/chunk_0_0/crate_1", "surface/chunk_0_0", "opened", true)), "Object state can change after saving")
    _check(bool(world.call("restore_stream_state", save_payload, now)), "Valid schema-1 world snapshot should restore")
    _check(world_player.global_position.is_equal_approx(original_position), "Valid restore must recover the saved player position")
    _check(is_equal_approx(float(inventory_bridge.call("get_weight_kg")), 6.0), "Valid restore must recover inventory counts and weight")
    _check(not bool(object_registry.call("get_object_state", "surface/chunk_0_0/crate_1")["state"]["opened"]), "Valid restore must recover the saved registry record")
    var restored_root: Node3D = world_chunk_controller.get_chunk_root("surface/chunk_0_0")
    var restored_crate: Node = restored_root.get_node_or_null("SalvageCrate") if restored_root != null else null
    _check(restored_crate != null and bool(restored_crate.get("opened")) and int(restored_crate.get("loot_remaining")) == 1, "Reloaded chunk reapplies the saved live crate state")

    var before_position: Vector3 = world_player.global_position
    var before_ids: PackedStringArray = world_chunk_controller.get_loaded_chunk_ids()
    var semantic_invalid_save: Dictionary = save_payload.duplicate(true)
    var semantic_objects: Dictionary = semantic_invalid_save["world_objects"].duplicate(true)
    var semantic_records: Dictionary = semantic_objects["objects"].duplicate(true)
    var actual_crate_id := "surface/chunk_0_0/object/Chunk_0_0/SalvageCrate"
    var semantic_record: Dictionary = semantic_records[actual_crate_id].duplicate(true)
    var semantic_state: Dictionary = semantic_record["state"].duplicate(true)
    semantic_state["opened"] = true
    semantic_state["loot_remaining"] = 2
    semantic_record["state"] = semantic_state
    semantic_records[actual_crate_id] = semantic_record
    semantic_objects["objects"] = semantic_records
    semantic_invalid_save["world_objects"] = semantic_objects
    _check(not bool(world.call("restore_stream_state", semantic_invalid_save, now)), "A prop-level semantic rejection must fail the restore transaction")
    _check(restored_crate != null and bool(restored_crate.get("opened")) and int(restored_crate.get("loot_remaining")) == 1, "Semantic rejection rolls the live prop back")
    _check(world_player.global_position.is_equal_approx(before_position), "Semantic rejection preserves player position")
    _check(is_equal_approx(float(inventory_bridge.call("get_weight_kg")), 6.0), "Semantic rejection preserves inventory weight")
    _check(world_chunk_controller.get_loaded_chunk_ids() == before_ids, "Semantic rejection preserves active chunks")
    var invalid_payload: Dictionary = save_payload.duplicate(true)
    invalid_payload["schema_version"] = 99
    _check(not bool(world.call("restore_stream_state", invalid_payload, now)), "Unsupported schema must be rejected")
    _check(world_player.global_position.is_equal_approx(before_position), "Rejected restore must preserve player position")
    _check(world_chunk_controller.get_loaded_chunk_ids() == before_ids, "Rejected restore must preserve the active chunk window")
    _check(is_equal_approx(float(inventory_bridge.call("get_weight_kg")), 6.0), "Rejected schema must preserve inventory weight")

    var invalid_inventory_save: Dictionary = save_payload.duplicate(true)
    var invalid_inventory: Dictionary = invalid_inventory_save["inventory"].duplicate(true)
    invalid_inventory["schema_version"] = 99
    invalid_inventory_save["inventory"] = invalid_inventory
    _check(not bool(world.call("restore_stream_state", invalid_inventory_save, now)), "Invalid inventory payload must be rejected before world mutation")
    _check(world_player.global_position.is_equal_approx(before_position), "Rejected inventory payload must preserve player position")
    _check(world_chunk_controller.get_loaded_chunk_ids() == before_ids, "Rejected inventory payload must preserve active chunks")
    _check(is_equal_approx(float(inventory_bridge.call("get_weight_kg")), 6.0), "Rejected inventory payload must preserve current weight")

    var invalid_objects_save: Dictionary = save_payload.duplicate(true)
    var invalid_objects: Dictionary = invalid_objects_save["world_objects"].duplicate(true)
    invalid_objects["objects"]["surface/chunk_0_0/crate_1"]["state"]["opened"] = ["invalid"]
    invalid_objects_save["world_objects"] = invalid_objects
    _check(not bool(world.call("restore_stream_state", invalid_objects_save, now)), "Invalid world-object payload must be rejected before world mutation")
    _check(not bool(object_registry.call("get_object_state", "surface/chunk_0_0/crate_1")["state"]["opened"]), "Rejected object payload preserves the registry state")
    _check(restored_crate != null and bool(restored_crate.get("opened")) and int(restored_crate.get("loot_remaining")) == 1, "Rejected object payload preserves the live prop state")
    _check(is_equal_approx(float(inventory_bridge.call("get_weight_kg")), 6.0), "Rejected object payload preserves inventory weight")

    var legacy_save: Dictionary = save_payload.duplicate(true)
    legacy_save.erase("inventory")
    legacy_save.erase("world_objects")
    _check(bool(inventory_bridge.call("drop_item", "iron_ore", 1)), "Legacy compatibility setup should change the current inventory")
    var legacy_weight: float = float(inventory_bridge.call("get_weight_kg"))
    _check(bool(object_registry.call("set_property", "surface/chunk_0_0/crate_1", "surface/chunk_0_0", "opened", true)), "Legacy compatibility setup changes current object state")
    _check(bool(world.call("restore_stream_state", legacy_save, now)), "Schema-1 legacy save without optional inventory/object fields must remain loadable")
    _check(is_equal_approx(float(inventory_bridge.call("get_weight_kg")), legacy_weight), "Legacy save without inventory must preserve the current inventory")
    _check(bool(object_registry.call("get_object_state", "surface/chunk_0_0/crate_1")["state"]["opened"]), "Legacy save without world_objects preserves current object state")

    var previous_object_payload: Dictionary = object_registry.call("to_save_dict")
    var previous_object_ids: PackedStringArray = object_registry.call("get_saved_ids")
    var previous_chunk_ids: PackedStringArray = world_chunk_controller.get_loaded_chunk_ids()
    var previous_player_position: Vector3 = world_player.global_position
    var failed_legacy_save: Dictionary = legacy_save.duplicate(true)
    failed_legacy_save["player_position"] = [31.0, 2.0, 1.0]
    var director: Node = world.get("director") as Node
    var original_factory: Callable = director.get("chunk_factory")
    var failing_factory := FailingChunkFactory.new()
    failing_factory.world = world
    failing_factory.fail_coord = Vector2i(3, -1)
    _check(bool(director.call("bind_chunk_factory", Callable(failing_factory, "make_chunk"))), "install a deterministic factory failure after one target chunk can load")
    var failed_restore: bool = bool(world.call("restore_stream_state", failed_legacy_save, now + 1))
    _check(not failed_restore, "target stream failure rejects the legacy restore attempt")
    var failure_report: Dictionary = world.call("get_last_restore_report")
    _check(str(failure_report.get("phase", "")) == "stream_sync", "failed target stream is reported by the world-session transaction")
    _check(bool(failure_report.get("rollback_complete", false)), "failed target stream reports complete recovery")
    var target_sync_report: Dictionary = failure_report.get("details", {}).get("target_sync_report", {})
    var target_sync_details: Dictionary = target_sync_report.get("details", {})
    _check(str(target_sync_report.get("phase", "")) == "load_factory" and target_sync_details.get("newly_loaded_ids", []).size() == 1, "failure injection occurs after one temporary chunk was loaded")
    _check(object_registry.call("to_save_dict") == previous_object_payload, "failed legacy restore removes temporary world-object records and restores the exact registry snapshot")
    _check(object_registry.call("get_saved_ids") == previous_object_ids, "failed legacy restore restores the exact stable-ID set")
    _check(world_chunk_controller.get_loaded_chunk_ids() == previous_chunk_ids, "failed legacy restore preserves the active chunk window")
    _check(world_player.global_position.is_equal_approx(previous_player_position), "failed legacy restore returns the player to the pre-attempt position")
    _check(bool(director.call("bind_chunk_factory", original_factory)), "restore the original world chunk factory after failure injection")

    world.queue_free()
    await process_frame
    if _failed:
        print("World session controller integration tests failed.")
        quit(1)
    else:
        print("World session controller integration tests passed.")
        quit(0)

func _check(condition: bool, message: String) -> void:
    if not condition:
        _failed = true
        push_error(message)
