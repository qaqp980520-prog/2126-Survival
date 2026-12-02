extends SceneTree

const WorldScene = preload("res://world/SurfaceWorld.tscn")
const EntityDirector = preload("res://systems/BackroomsEntityDirector.gd")

var failures: Array[String] = []

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	var world := WorldScene.instantiate() as Node3D
	_expect(world != null, "production SurfaceWorld scene instantiates")
	if world == null:
		_finish(1)
		return
	root.add_child(world)
	await process_frame
	var player := world.get("player") as CharacterBody3D
	var surface_chunks := world.get("chunk_controller") as Node3D
	var controller := world.get("_backrooms_portal_controller") as Node
	_expect(player != null, "production SurfaceWorld creates its shared player")
	_expect(surface_chunks != null, "production SurfaceWorld exposes the surface chunk runtime")
	_expect(controller != null, "production SurfaceWorld initializes the portal handoff controller")
	var touch_buttons: Dictionary = world.get("touch_buttons")
	_expect(touch_buttons.has("return"), "production touch HUD contains a dedicated Backrooms return control")
	if touch_buttons.has("return"):
		_expect((touch_buttons["return"] as Button).disabled, "Backrooms return control is disabled while on the surface")
	if player == null or surface_chunks == null or controller == null:
		_finish(1)
		return
	var crop_plots_before: Array = (world.get("chunk_controller") as Node).call("get_loaded_crop_plots")
	var crop_proxy_before: Area3D = crop_plots_before[0].get_node_or_null("InteractionArea") as Area3D if not crop_plots_before.is_empty() else null
	var original_crop_layer: int = crop_proxy_before.collision_layer if crop_proxy_before != null else -1
	var original_crop_mask: int = crop_proxy_before.collision_mask if crop_proxy_before != null else -1
	_expect(crop_proxy_before != null and original_crop_layer == 2 and original_crop_mask == 0, "surface crop proxy starts on its dedicated interaction layer")
	var surface_return_position: Vector3 = player.global_position
	var null_meshes_before: Array[String] = _collect_null_mesh_paths(world, "SurfaceWorld")
	print("Null MeshInstance3D paths before portal entry: " + str(null_meshes_before))
	var legacy_surface_save: Dictionary = world.call("serialize_stream_state")
	legacy_surface_save.erase("backrooms_portal_runtime")
	_expect(bool(world.call("restore_stream_state", legacy_surface_save, int(Time.get_unix_time_from_system()))), "legacy SurfaceWorld saves without Backrooms state restore to an inactive portal session")
	world.set_physics_process(false)
	_expect(bool(controller.call("debug_spawn_portal")), "debug portal spawns through the production PortalDirector")
	_expect(bool(controller.call("has_active_portal")), "production portal director retains the active portal")
	var original_portal_id: int = int(controller.call("get_active_portal_id"))
	var portal_snapshot: Dictionary = controller.call("serialize_state")
	_expect(not portal_snapshot.is_empty(), "portal director and inactive location session serialize together")
	_expect(bool(controller.call("restore_state", portal_snapshot)), "active surface portal state restores atomically")
	_expect(int(controller.call("get_active_portal_id")) == original_portal_id, "restored portal preserves its one-use identity")

	var portal_visual := controller.get("_portal_visual") as Area3D
	_expect(portal_visual != null, "production portal visual is available for the SurfaceWorld interaction route")
	if portal_visual != null:
		var router_target: Dictionary = {
			"kind": "portal",
			"node": portal_visual,
			"proxy": portal_visual,
			"distance": player.global_position.distance_to(portal_visual.global_position),
			"hit_position": portal_visual.global_position
		}
		world.set("_camera_interaction_target_cache", router_target)
		_expect(str(world.call("get_camera_interaction_target").get("kind", "")) == "portal", "SurfaceWorld validates the owned portal proxy before interaction")
	world.call("_refresh_hud")
	var touch_portal_button: Button = touch_buttons.get("crop") as Button
	_expect(touch_portal_button != null and not touch_portal_button.disabled, "SurfaceWorld touch interaction button is enabled for the active portal")
	_expect(touch_portal_button != null and touch_portal_button.text == "PORTAL", "SurfaceWorld touch interaction button labels the active portal")
	controller.call("debug_fail_next_build")
	if touch_portal_button != null:
		touch_portal_button.emit_signal("pressed")
	var rejected_build: Dictionary = _last_portal_result(controller)
	_expect(not bool(rejected_build.get("ok", false)), "failed destination construction is reported as a failed SurfaceWorld interaction")
	_expect(str(rejected_build.get("reason", "")) == "injected_backrooms_runtime_build_failure", "runtime-build failure reason is preserved")
	_expect(bool(controller.call("has_active_portal")), "failed destination construction does not consume the portal")
	_expect(not bool(controller.call("is_in_backrooms")), "failed destination construction leaves the location session inactive")
	_expect(surface_chunks.visible, "failed destination construction keeps SurfaceWorld visible")
	_expect(str(controller.call("get_state_name")) == "IDLE", "failed destination construction cancels the prepared transaction")

	var entered: Dictionary = _send_surface_key(world, KEY_E)
	_expect(bool(entered.get("ok", false)), "production portal enters the prepared Backrooms destination")
	_expect(player.global_position.is_equal_approx(Vector3(0.0, 2.0, 0.0)), "entry commits the player at the validated Backrooms spawn position")
	var runtime := controller.get("_runtime") as Node3D
	var null_meshes_after: Array[String] = _collect_null_mesh_paths(world, "SurfaceWorld")
	var runtime_null_meshes: Array[String] = _collect_null_mesh_paths(runtime, "BackroomsRuntime") if runtime != null else []
	print("Null MeshInstance3D paths after portal entry: " + str(null_meshes_after))
	print("Null MeshInstance3D paths in Backrooms runtime: " + str(runtime_null_meshes))
	_expect(null_meshes_after == null_meshes_before, "production portal entry introduces no new null-mesh MeshInstance3D nodes")
	_expect(runtime_null_meshes.is_empty(), "Backrooms runtime contains no null-mesh MeshInstance3D nodes")
	await process_frame
	_expect(bool(controller.call("is_in_backrooms")), "successful entry activates the Backrooms location session")
	_expect(str(controller.call("get_state_name")) == "IN_BACKROOMS", "transition manager records the committed Backrooms state")
	_expect(not surface_chunks.visible, "successful entry hides the surface chunk window")
	_expect(crop_proxy_before != null and crop_proxy_before.collision_layer == 0 and crop_proxy_before.collision_mask == 0, "Backrooms visit disables surface crop interaction collision")
	world.call("_refresh_hud")
	_expect(not (touch_buttons["return"] as Button).disabled, "Backrooms return control becomes available during a visit")
	_expect(runtime != null and runtime.visible, "successful entry activates the production Backrooms maze runtime")
	if runtime != null:
		_expect(int(runtime.call("get_loaded_cell_count")) == 25, "production Backrooms runtime creates the initial 5-by-5 streamed cell window")
		var active_level: String = str(runtime.call("get_level_id"))
		_expect(active_level == str(entered.get("destination_level")), "maze runtime uses the committed destination level")
		var allowed_entities: Array[String] = EntityDirector.get_allowed_entities(active_level)
		var spawned_entities: Array = runtime.call("get_spawned_entity_ids")
		for entity_id in spawned_entities:
			_expect(allowed_entities.has(str(entity_id)), "production maze only spawns level-whitelisted entity IDs")
		_expect(int(session_save_seed(controller)) >= 0, "location session exposes a valid derived Backrooms seed")
	var backrooms_save: Dictionary = world.call("serialize_stream_state")
	_expect(not backrooms_save.is_empty() and backrooms_save.has("backrooms_portal_runtime"), "SurfaceWorld save includes portal director and location session state")
	var saved_surface_position: Array = backrooms_save.get("player_position", [])
	_expect(saved_surface_position.size() == 3, "Backrooms save keeps the surface return position in the surface streaming snapshot")
	if saved_surface_position.size() == 3:
		_expect(Vector3(float(saved_surface_position[0]), float(saved_surface_position[1]), float(saved_surface_position[2])).is_equal_approx(surface_return_position), "surface chunk snapshot remains anchored at the original return position")
	var runtime_save: Dictionary = backrooms_save.get("backrooms_portal_runtime", {})
	var session_save: Dictionary = runtime_save.get("location_session", {})
	_expect(bool(session_save.get("active", false)), "Backrooms save records an active location session")
	var backrooms_position_value: Array = session_save.get("backrooms_position", [])
	_expect(backrooms_position_value.size() == 3, "Backrooms save stores the independent Backrooms player position")
	var saved_backrooms_position := Vector3.ZERO
	if backrooms_position_value.size() == 3:
		saved_backrooms_position = Vector3(float(backrooms_position_value[0]), float(backrooms_position_value[1]), float(backrooms_position_value[2]))
	var invalid_auxiliary_save: Dictionary = backrooms_save.duplicate(true)
	var invalid_stamina: Dictionary = invalid_auxiliary_save.get("stamina", {})
	invalid_stamina["current"] = 999.0
	invalid_auxiliary_save["stamina"] = invalid_stamina
	var rejected_auxiliary_restore: bool = bool(world.call("restore_stream_state", invalid_auxiliary_save, int(Time.get_unix_time_from_system()) + 1))
	_expect(not rejected_auxiliary_restore, "invalid stamina rejects a Backrooms save without partial restore")
	_expect(bool(controller.call("is_in_backrooms")) and not surface_chunks.visible, "auxiliary restore rollback reactivates the previous Backrooms session")
	_expect(player.global_position.is_equal_approx(saved_backrooms_position), "auxiliary restore rollback restores the previous Backrooms player position")
	var shifted_positions: Array[Vector3] = [
		Vector3(24.0, 2.0, -16.0),
		Vector3(-24.0, 2.0, 16.0)
	]
	for shifted_position in shifted_positions:
		player.global_position = shifted_position
		_expect(bool(controller.call("update_player_position")), "Backrooms cell streaming accepts a multi-cell player shift")
		await process_frame
		var shifted_runtime := controller.get("_runtime") as Node3D
		_expect(shifted_runtime != null and int(shifted_runtime.call("get_loaded_cell_count")) == 25, "Backrooms streaming keeps a bounded 5-by-5 window after a multi-cell shift")
		_expect(shifted_runtime != null and shifted_runtime.get_child_count() == 25, "Backrooms streaming releases stale cell roots after a multi-cell shift")
		var shifted_session: Dictionary = controller.call("get_session_snapshot")
		var shifted_position_value: Array = shifted_session.get("backrooms_position", [])
		_expect(shifted_position_value.size() == 3, "Backrooms session serializes the shifted player position")
		if shifted_position_value.size() == 3:
			var recorded_position := Vector3(
				float(shifted_position_value[0]),
				float(shifted_position_value[1]),
				float(shifted_position_value[2])
			)
			_expect(recorded_position.is_equal_approx(shifted_position), "Backrooms session position matches the shifted streaming center")
		_expect(bool(controller.call("update_player_position")), "repeated same-position Backrooms stream refresh remains valid")
		await process_frame
		_expect(shifted_runtime != null and shifted_runtime.get_child_count() == 25, "repeated stream refresh does not duplicate cell roots")
	var forced_refresh_runtime := controller.get("_runtime") as Node3D
	_expect(forced_refresh_runtime != null and forced_refresh_runtime.get_child_count() == 25, "Backrooms runtime has exactly one root per loaded cell before forced refresh")
	if forced_refresh_runtime != null:
		var previous_cell_roots: Array[Node] = forced_refresh_runtime.get_children()
		_expect(bool(forced_refresh_runtime.call("update_player_position", player.global_position, true)), "forced Backrooms stream refresh rebuilds the current cell window")
		_expect(int(forced_refresh_runtime.call("get_loaded_cell_count")) == 25, "forced Backrooms refresh retains the bounded 5-by-5 cell map")
		var previous_roots_retired: bool = true
		for previous_root in previous_cell_roots:
			if is_instance_valid(previous_root) and not previous_root.is_queued_for_deletion():
				previous_roots_retired = false
		_expect(previous_roots_retired, "forced Backrooms refresh retires every previous cell root")
		var previous_roots_collision_disabled: bool = true
		for previous_root in previous_cell_roots:
			if is_instance_valid(previous_root) and not _collision_state_matches(previous_root, false):
				previous_roots_collision_disabled = false
		_expect(previous_roots_collision_disabled, "forced Backrooms refresh disables collision on every retired cell root before deferred cleanup")
		var rebuilt_cell_roots: Dictionary = forced_refresh_runtime.get("_loaded_cells")
		var rebuilt_roots_collision_enabled: bool = rebuilt_cell_roots.size() == 25
		for rebuilt_root_value in rebuilt_cell_roots.values():
			var rebuilt_root := rebuilt_root_value as Node
			if rebuilt_root == null or not _collision_state_matches(rebuilt_root, true):
				rebuilt_roots_collision_enabled = false
		_expect(rebuilt_roots_collision_enabled, "forced Backrooms refresh enables collision on all 25 replacement cell roots")
		await process_frame
		_expect(forced_refresh_runtime.get_child_count() == 25, "forced Backrooms refresh leaves no orphaned cell roots after deferred cleanup")
		_expect(bool(forced_refresh_runtime.call("is_runtime_active")) and forced_refresh_runtime.visible, "forced Backrooms refresh preserves the active runtime state")
	var restored_save: bool = bool(world.call("restore_stream_state", backrooms_save, int(Time.get_unix_time_from_system()) + 1))
	_expect(restored_save, "SurfaceWorld restores an active Backrooms visit from its combined save")
	await process_frame
	_expect(bool(controller.call("is_in_backrooms")), "restoring an active visit keeps the player in Backrooms")
	_expect(not surface_chunks.visible, "restoring an active visit keeps surface collisions and visuals disabled")
	_expect(player.global_position.is_equal_approx(saved_backrooms_position), "active visit restore returns the player to the saved Backrooms position")
	var restored_runtime := controller.get("_runtime") as Node3D
	_expect(restored_runtime != null and restored_runtime.visible, "active visit restore rebuilds the streamed maze runtime")

	controller.call("debug_fail_next_return")
	var touch_return_button: Button = touch_buttons.get("return") as Button
	_expect(touch_return_button != null and not touch_return_button.disabled, "Touch RETURN button is enabled during the active Backrooms visit")
	if touch_return_button != null:
		touch_return_button.emit_signal("pressed")
	var failed_return: Dictionary = _last_portal_result(controller)
	_expect(not bool(failed_return.get("ok", false)), "failed surface restore is reported without completing the session")
	_expect(bool(controller.call("is_in_backrooms")), "failed surface restore retains the active location session")
	_expect(not surface_chunks.visible, "failed surface restore re-hides the surface chunk window")
	_expect(player.global_position.is_equal_approx(saved_backrooms_position), "failed surface restore preserves the Backrooms player position")

	var returned: Dictionary = _send_surface_key(world, KEY_B)
	_expect(bool(returned.get("ok", false)), "retry successfully restores the SurfaceWorld")
	await process_frame
	_expect(not bool(controller.call("is_in_backrooms")), "successful return completes and clears the location session")
	_expect(str(controller.call("get_state_name")) == "IDLE", "successful return resets the transition manager")
	_expect(surface_chunks.visible, "successful return re-enables the surface chunk window")
	var crop_plots_after: Array = (world.get("chunk_controller") as Node).call("get_loaded_crop_plots")
	var crop_proxy_after: Area3D = crop_plots_after[0].get_node_or_null("InteractionArea") as Area3D if not crop_plots_after.is_empty() else null
	_expect(crop_proxy_after != null and crop_proxy_after.collision_layer == original_crop_layer and crop_proxy_after.collision_mask == original_crop_mask, "return restores the exact surface crop interaction collision layer and mask")
	world.call("_refresh_hud")
	_expect((touch_buttons["return"] as Button).disabled, "Backrooms return control disables after returning to the surface")
	_expect(player.global_position.is_equal_approx(surface_return_position), "successful return restores the exact original surface position")
	_expect(controller.get("_runtime") == null, "successful return releases the Backrooms runtime")
	_expect(not bool(controller.call("has_active_portal")), "consumed portal is not recreated after return")

	_expect(bool(controller.call("debug_spawn_portal")), "production director can spawn a fresh one-use portal for touch success coverage")
	var touch_success_portal := controller.get("_portal_visual") as Area3D
	_expect(touch_success_portal != null, "fresh production portal visual is available for the touch path")
	if touch_success_portal != null:
		var touch_success_target: Dictionary = {
			"kind": "portal",
			"node": touch_success_portal,
			"proxy": touch_success_portal,
			"distance": player.global_position.distance_to(touch_success_portal.global_position),
			"hit_position": touch_success_portal.global_position
		}
		world.set("_camera_interaction_target_cache", touch_success_target)
		_expect(str(world.call("get_camera_interaction_target").get("kind", "")) == "portal", "SurfaceWorld accepts the fresh portal as the touch interaction target")
	world.call("_refresh_hud")
	var touch_success_portal_button: Button = touch_buttons.get("crop") as Button
	_expect(touch_success_portal_button != null and not touch_success_portal_button.disabled and touch_success_portal_button.text == "PORTAL", "touch HUD exposes the active portal action")
	if touch_success_portal_button != null:
		touch_success_portal_button.emit_signal("pressed")
	var touch_entry_result: Dictionary = _last_portal_result(controller)
	_expect(bool(touch_entry_result.get("ok", false)), "touch PORTAL callback completes production Backrooms entry")
	await process_frame
	_expect(bool(controller.call("is_in_backrooms")), "touch PORTAL callback commits the Backrooms session")
	world.call("_refresh_hud")
	var touch_success_return_button: Button = touch_buttons.get("return") as Button
	_expect(touch_success_return_button != null and not touch_success_return_button.disabled, "touch RETURN callback is enabled after touch entry")
	if touch_success_return_button != null:
		touch_success_return_button.emit_signal("pressed")
	var touch_return_result: Dictionary = _last_portal_result(controller)
	_expect(bool(touch_return_result.get("ok", false)), "touch RETURN callback restores the production SurfaceWorld")
	await process_frame
	_expect(not bool(controller.call("is_in_backrooms")), "touch RETURN callback clears the Backrooms session")
	_expect(surface_chunks.visible, "touch RETURN callback reactivates the surface chunk window")
	_expect(controller.get("_runtime") == null, "touch RETURN callback releases the Backrooms runtime")
	_finish(0 if failures.is_empty() else 1)

func _send_surface_key(world: Node, keycode: int) -> Dictionary:
	var key_event := InputEventKey.new()
	key_event.keycode = keycode
	key_event.pressed = true
	world.call("_unhandled_input", key_event)
	var controller := world.get("_backrooms_portal_controller") as Node
	if controller == null:
		return {}
	var result: Variant = controller.get("_last_interaction_result")
	return result.duplicate(true) if result is Dictionary else {}


func _last_portal_result(controller: Node) -> Dictionary:
	if controller == null or not is_instance_valid(controller):
		return {}
	var result: Variant = controller.get("_last_interaction_result")
	return result.duplicate(true) if result is Dictionary else {}


func _collect_null_mesh_paths(node: Node, path: String) -> Array[String]:
	var result: Array[String] = []
	if node is MeshInstance3D:
		var mesh_instance := node as MeshInstance3D
		if mesh_instance.mesh == null:
			result.append(path + "/" + str(node.name))
	for child in node.get_children():
		result.append_array(_collect_null_mesh_paths(child, path + "/" + str(child.name)))
	return result

func _collision_state_matches(node: Node, enabled: bool) -> bool:
	var expected_bits: int = 1 if enabled else 0
	for child in node.get_children():
		if child is CollisionObject3D:
			var collision_object := child as CollisionObject3D
			if collision_object.collision_layer != expected_bits or collision_object.collision_mask != expected_bits:
				return false
		if not _collision_state_matches(child, enabled):
			return false
	return true

func session_save_seed(controller: Node) -> int:
	var snapshot: Dictionary = controller.call("get_session_snapshot")
	return int(snapshot.get("backrooms_seed", -1))

func _expect(condition: bool, description: String) -> void:
	if condition:
		print("PASS: " + description)
	else:
		failures.append(description)
		push_error("FAIL: " + description)

func _finish(exit_code: int) -> void:
	if not failures.is_empty():
		push_error("Production Backrooms portal integration failures: " + "; ".join(failures))
	else:
		print("Production SurfaceWorld Backrooms portal integration tests passed.")
	quit(exit_code)
