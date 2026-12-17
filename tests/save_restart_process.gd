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
		# Keep the original origin node identity so the test proves that the
		# post-load object is newly instantiated, not the old instance.
		var initial_origin_root: Node3D = world.chunk_controller.get_chunk_root(ORIGIN_CHUNK_ID)
		var initial_origin_crate: Node = initial_origin_root.get_node_or_null("SalvageCrate") if initial_origin_root != null else null
		if initial_origin_crate == null:
			push_error("Reader could not capture the initial origin crate instance.")
			world.queue_free()
			await process_frame
			quit(14)
			return
		var initial_crate_instance_id: int = initial_origin_crate.get_instance_id()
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
		# Loading the distant saved player position must unload the original chunk.
		if world.chunk_controller.is_chunk_loaded(ORIGIN_CHUNK_ID):
			push_error("Reader did not unload the origin chunk after restoring the distant player position.")
			world.queue_free()
			await process_frame
			quit(15)
			return
		# The controller detaches and queues the old chunk root for deletion.
		# Wait one frame and prove the original crate instance is actually gone,
		# rather than relying only on the controller registry reporting unloaded.
		await process_frame
		if is_instance_valid(initial_origin_crate):
			push_error("Reader origin SalvageCrate instance survived chunk unload.")
			world.queue_free()
			await process_frame
			quit(20)
			return
		# Stream back to origin; the controller must instantiate a new root and
		# apply the saved registry record to the new SalvageCrate node.
		if not bool(world.call("debug_move_player_to", Vector3(5.0, 0.0, 5.0))):
			push_error("Reader could not stream back to the origin chunk.")
			world.queue_free()
			await process_frame
			quit(16)
			return
		await process_frame
		await process_frame
		var rebuilt_origin_root: Node3D = world.chunk_controller.get_chunk_root(ORIGIN_CHUNK_ID)
		var rebuilt_crate: Node = rebuilt_origin_root.get_node_or_null("SalvageCrate") if rebuilt_origin_root != null else null
		if rebuilt_crate == null or not is_instance_valid(rebuilt_crate) or not rebuilt_crate.is_inside_tree():
			push_error("Reader did not instantiate a live SalvageCrate node after origin chunk reload.")
			world.queue_free()
			await process_frame
			quit(17)
			return
		if rebuilt_crate.get_instance_id() == initial_crate_instance_id:
			push_error("Reader reused the original SalvageCrate instance instead of rebuilding the chunk node.")
			world.queue_free()
			await process_frame
			quit(18)
			return
		var rebuilt_crate_state: Dictionary = rebuilt_crate.call("get_world_object_state")
		if rebuilt_crate_state != EXPECTED_CRATE_STATE:
			push_error("Re-instantiated SalvageCrate did not receive the persisted semantic state: " + str(rebuilt_crate_state))
			world.queue_free()
			await process_frame
			quit(19)
			return
		print("SAVE_RESTART_READER_OK: independent process restored player, registry record, and re-instantiated crate node; live count=" + str(restored_object_count))
	world.queue_free()
	await process_frame
	quit(0)
