extends SceneTree

const WorldScene = preload("res://world/SurfaceWorld.tscn")
const EXPECTED_PLAYER_POSITION: Vector3 = Vector3(137.25, 4.5, -82.75)
const ORIGIN_CHUNK_ID: String = "surface/chunk_0_0"
const ORIGIN_CRATE_ID: String = "surface/chunk_0_0/object/Chunk_0_0/SalvageCrate"
const EXPECTED_CRATE_STATE: Dictionary = {
	"opened": true,
	"loot_remaining": 1,
	"loot_item_id": "iron_ore"
}

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	var args: PackedStringArray = OS.get_cmdline_user_args()
	if args.size() != 2:
		push_error("Expected mode and save path arguments.")
		quit(2)
		return
	var mode: String = args[0]
	var save_path: String = args[1]
	if mode != "writer" and mode != "reader":
		push_error("Unknown restart test mode: " + mode)
		quit(2)
		return
	var world: Node3D = WorldScene.instantiate() as Node3D
	if world == null:
		push_error("Could not instantiate SurfaceWorld.")
		quit(3)
		return
	root.add_child(world)
	await process_frame
	if not bool(world.call("initialize_world_session")):
		push_error("SurfaceWorld initialization failed in " + mode + " process.")
		world.queue_free()
		await process_frame
		quit(4)
		return
	if mode == "writer":
		var origin: Node3D = world.chunk_controller.get_chunk_root(ORIGIN_CHUNK_ID)
		var crate: Node = origin.get_node_or_null("SalvageCrate") if origin != null else null
		if crate == null or not crate.has_method("interact"):
			push_error("Writer could not resolve the origin stateful SalvageCrate.")
			world.queue_free()
			await process_frame
			quit(10)
			return
		# Use the prop's validated gameplay transition, not a hand-edited save payload.
		if not bool(crate.call("interact")):
			push_error("Writer could not perform the crate interaction.")
			world.queue_free()
			await process_frame
			quit(11)
			return
		var live_state: Dictionary = crate.call("get_world_object_state")
		if live_state != EXPECTED_CRATE_STATE:
			push_error("Writer interaction produced an unexpected crate state: " + str(live_state))
			world.queue_free()
			await process_frame
			quit(12)
			return
		world.player.global_position = EXPECTED_PLAYER_POSITION
		var save_result: Dictionary = world.call("save_game", save_path)
		if not bool(save_result.get("ok", false)) or not FileAccess.file_exists(save_path):
			push_error("Writer process failed to create the primary save: " + str(save_result))
			world.queue_free()
			await process_frame
			quit(5)
			return
		print("SAVE_RESTART_WRITER_OK: " + save_path + " crate_state=" + str(live_state))
	else:
		var load_result: Dictionary = world.call("load_game", save_path)
		if not bool(load_result.get("ok", false)):
			push_error("Reader process failed to load the writer save: " + str(load_result))
			world.queue_free()
			await process_frame
			quit(6)
			return
		var status: Dictionary = world.call("get_world_session_status")
		if not world.player.global_position.is_equal_approx(EXPECTED_PLAYER_POSITION):
			push_error("Reader process restored an unexpected player position: " + str(world.player.global_position))
			world.queue_free()
			await process_frame
			quit(7)
			return
		var origin_crate_record: Dictionary = world.object_state_registry.call("get_object_state", ORIGIN_CRATE_ID)
		var restored_crate_state: Variant = origin_crate_record.get("state", null)
		if origin_crate_record.is_empty() or str(origin_crate_record.get("chunk_id", "")) != ORIGIN_CHUNK_ID or not (restored_crate_state is Dictionary):
			push_error("Reader process did not restore the persisted origin salvage-crate record: " + str(origin_crate_record))
			world.queue_free()
			await process_frame
			quit(9)
			return
		for state_key in EXPECTED_CRATE_STATE:
			if restored_crate_state.get(state_key) != EXPECTED_CRATE_STATE[state_key]:
				push_error("Reader process restored an unexpected crate field " + str(state_key) + ": " + str(restored_crate_state))
				world.queue_free()
				await process_frame
				quit(13)
				return
		var restored_object_count: int = int(status.get("saved_world_object_count", -1))
		# Restoring the distant saved position streams a new 3x3 surface window.
		# The live registry therefore includes newly generated objects as well as
		# the persisted records; it must not be constrained to the writer's 80
		# objects from its original window.
		if restored_object_count < 80:
			push_error("Reader process restored fewer than the 80 persisted world objects: " + str(status))
			world.queue_free()
			await process_frame
			quit(8)
			return
		print("SAVE_RESTART_READER_OK: player position and semantic crate state restored; live count=" + str(restored_object_count))
	world.queue_free()
	await process_frame
	quit(0)
