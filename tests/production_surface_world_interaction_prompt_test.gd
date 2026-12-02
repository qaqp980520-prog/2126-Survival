extends SceneTree

const WorldScene = preload("res://world/SurfaceWorld.tscn")
const MineralCatalogScript = preload("res://systems/MineralCatalog.gd")
const PortalVisualScript = preload("res://systems/BackroomsPortalVisual.gd")
var failures: Array[String] = []
var world: Node3D
var portal_entered_count: int = 0
var portal_entered_id: int = -1
var portal_entered_body: Node3D

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	world = WorldScene.instantiate() as Node3D
	_expect(world != null, "production SurfaceWorld instantiates for camera-ray interaction coverage")
	if world == null:
		quit(1)
		return
	var portal := Area3D.new()
	portal.set_script(PortalVisualScript)
	portal.set("portal_id", 77)
	portal.collision_layer = 1 << 1
	portal.collision_mask = 1
	var portal_collision := CollisionShape3D.new()
	var portal_shape := SphereShape3D.new()
	portal_shape.radius = 1.25
	portal_collision.shape = portal_shape
	portal.add_child(portal_collision)
	portal.position = Vector3(1.0, 2.0, -1.5)
	portal.connect("portal_entered", Callable(self, "_on_portal_entered"))
	world.add_child(portal)
	root.add_child(world)
	await process_frame
	await physics_frame
	var prompt: Label = world.get("interaction_prompt") as Label
	_expect(prompt != null, "production HUD creates a dedicated interaction prompt")
	if prompt == null:
		_finish(1)
		return

	_expect(world.is_in_group("production_surface_world"), "production SurfaceWorld registers its interaction-router ownership before child portals enter")
	var disabled_proxy_layers: Array[Dictionary] = _disable_other_interaction_proxies(world, portal)
	await _aim_at(portal, Vector3(0.0, 0.0, 2.0))
	_expect(portal.is_in_group("backrooms_portal"), "portal script registers the shared backrooms_portal target group")
	_expect((portal.collision_layer & (1 << 1)) != 0, "portal Area3D exposes the production interaction collision layer")
	_expect(bool(portal.get("_external_interaction_router_enabled")), "production portal delegates E handling to SurfaceWorld instead of competing with it")
	var portal_target: Dictionary = world.call("get_camera_interaction_target")
	var portal_ray_start: Vector3 = world.camera.global_position
	var portal_ray_direction: Vector3 = (-world.camera.global_basis.z).normalized()
	var portal_ray_query := PhysicsRayQueryParameters3D.create(portal_ray_start, portal_ray_start + portal_ray_direction * 5.0)
	portal_ray_query.collision_mask = 1 << 1
	portal_ray_query.collide_with_areas = true
	portal_ray_query.collide_with_bodies = false
	portal_ray_query.exclude = [world.player.get_rid()]
	var portal_ray_hit: Dictionary = world.get_world_3d().direct_space_state.intersect_ray(portal_ray_query)
	_expect(portal_ray_hit.get("collider") == portal, "layer-2 production physics ray directly hits the portal Area3D")
	_expect(str(portal_target.get("kind", "")) == "portal" and portal_target.get("node") == portal, "production camera ray resolves a world-owned portal outside chunk registries")
	world.call("_refresh_hud")
	_expect(prompt.text == "E  ACTIVATE BACKROOMS PORTAL", "production HUD prompts for the portal under the reticle")
	var touch_buttons: Dictionary = world.get("touch_buttons")
	var portal_button: Button = touch_buttons.get("crop") as Button
	_expect(portal_button != null and portal_button.text == "PORTAL", "mobile interaction button changes from CROP to PORTAL for the aimed target")
	var enter_event := InputEventKey.new()
	enter_event.keycode = KEY_E
	enter_event.pressed = true
	world.call("_unhandled_input", enter_event)
	_expect(portal_entered_count == 1 and portal_entered_id == 77 and portal_entered_body == world.player, "SurfaceWorld E dispatch emits exactly one portal-enter request for the production player")
	portal.call("_unhandled_input", enter_event)
	_expect(portal_entered_count == 1, "portal-local E handler stays disabled under production routing and cannot double-activate")
	# A successful interaction invalidates the one-frame target cache. The next
	# physics tick must reacquire the still-aimed portal before a second input
	# source can dispatch against it, matching real keyboard/touch timing.
	await physics_frame
	world.call("_refresh_hud")
	_expect(world.call("get_camera_interaction_target").get("node") == portal, "physics refresh reacquires the aimed portal after keyboard dispatch invalidates the target cache")
	_expect(portal_button != null and portal_button.text == "PORTAL", "mobile interaction button retains the portal action after target reacquisition")
	if portal_button != null:
		portal_button.emit_signal("pressed")
	_expect(portal_entered_count == 2, "mobile interaction button uses the same portal activation dispatcher")
	var non_player := Node3D.new()
	world.add_child(non_player)
	non_player.global_position = world.player.global_position
	_expect(not bool(portal.call("interact", non_player)), "portal rejects an in-tree body outside the shared player group")
	non_player.queue_free()
	var valid_portal_id: int = int(portal.get("portal_id"))
	portal.set("portal_id", 0)
	_expect(not bool(portal.call("interact", world.player)), "portal rejects activation until a valid director ID is configured")
	portal.set("portal_id", valid_portal_id)
	world.player.global_position = portal.global_position + Vector3(0.0, 0.0, 5.0)
	world.player.velocity = Vector3.ZERO
	_expect(not bool(portal.call("interact", world.player)), "portal rejects activation outside its declared interaction range")
	await _aim_at(portal)
	portal.queue_free()
	_expect(world.call("get_camera_interaction_target").is_empty(), "queued portal immediately invalidates the cached camera target")
	await physics_frame
	world.call("_refresh_hud")
	_expect(prompt.text == "NO INTERACTION IN SIGHT", "HUD clears a portal target after its node is queued for deletion")
	_expect(portal_button == null or portal_button.text == "CROP", "mobile interaction button returns to CROP after portal removal")
	for proxy_entry in disabled_proxy_layers:
		var restored_proxy: Area3D = proxy_entry.get("area") as Area3D
		if restored_proxy != null and is_instance_valid(restored_proxy) and not restored_proxy.is_queued_for_deletion():
			restored_proxy.collision_layer = int(proxy_entry.get("layer", 0))
	_expect(_move_player_to(Vector3(1.0, 2.0, 1.0)), "test restores the production player to the surface origin after portal coverage")
	await physics_frame
	await physics_frame

	var surface_crate: Node3D = _find_world_prop("SalvageCrate", "Chunk_0_0")
	_expect(surface_crate != null, "surface origin chunk exposes its salvage crate")
	if surface_crate != null:
		await _aim_at(surface_crate)
		var target: Dictionary = world.call("get_camera_interaction_target")
		_expect(str(target.get("kind", "")) == "prop" and target.get("node") == surface_crate, "camera ray selects the salvage crate rather than the nearest object by distance")
		world.call("_refresh_hud")
		_expect(prompt.text.begins_with("F  OPEN ") and prompt.text.contains("CACHE"), "surface HUD prompts F for the crate under the reticle")
		world.camera.rotate_y(PI)
		await physics_frame
		await physics_frame
		var facing_away: Dictionary = world.call("get_camera_interaction_target")
		_expect(facing_away.is_empty(), "a nearby crate is not selected when the camera faces away")
		await _aim_at(surface_crate)
		var unrelated_area := Area3D.new()
		unrelated_area.name = "NonInteractionTriggerArea"
		unrelated_area.collision_layer = 1
		unrelated_area.collision_mask = 0
		unrelated_area.monitoring = false
		var unrelated_collision := CollisionShape3D.new()
		var unrelated_shape := BoxShape3D.new()
		unrelated_shape.size = Vector3(1.2, 1.2, 1.2)
		unrelated_collision.shape = unrelated_shape
		unrelated_area.add_child(unrelated_collision)
		world.add_child(unrelated_area)
		unrelated_area.global_position = world.camera.global_position.lerp(surface_crate.global_position + Vector3(0.0, 0.55, 0.0), 0.5)
		await physics_frame
		await physics_frame
		var target_through_trigger: Dictionary = world.call("get_camera_interaction_target")
		_expect(str(target_through_trigger.get("kind", "")) == "prop" and target_through_trigger.get("node") == surface_crate, "unrelated trigger areas do not block a valid interaction target")
		unrelated_area.queue_free()
		await physics_frame
		await physics_frame
		var blocker := StaticBody3D.new()
		blocker.name = "RaycastOcclusionTestBlocker"
		var blocker_collision := CollisionShape3D.new()
		var blocker_shape := BoxShape3D.new()
		blocker_shape.size = Vector3(1.2, 1.2, 1.2)
		blocker_collision.shape = blocker_shape
		blocker.add_child(blocker_collision)
		world.add_child(blocker)
		blocker.global_position = world.camera.global_position.lerp(surface_crate.global_position + Vector3(0.0, 0.55, 0.0), 0.5)
		await physics_frame
		await physics_frame
		var blocked_target: Dictionary = world.call("get_camera_interaction_target")
		_expect(blocked_target.is_empty(), "solid world geometry blocks the interaction ray")
		blocker.queue_free()
		await physics_frame
		await physics_frame
		await _aim_at(surface_crate)
		var crate_before: int = int(surface_crate.get("loot_remaining"))
		var crate_result: Dictionary = world.call("_interact_nearest_world_prop")
		_expect(bool(crate_result.get("ok", false)), "F action interacts with the crate selected by the camera ray")
		_expect(int(surface_crate.get("loot_remaining")) == crate_before - 1, "camera-selected crate consumes exactly one salvage unit")

	var crop_plots: Array = world.chunk_controller.call("get_loaded_crop_plots")
	_expect(not crop_plots.is_empty(), "surface world exposes a crop plot target")
	if not crop_plots.is_empty():
		var crop_plot: Node3D = crop_plots[0] as Node3D
		await _aim_at(crop_plot, Vector3(0.0, 1.0, 2.0), Vector3(0.0, 0.9, 0.0))
		var crop_target: Dictionary = world.call("get_camera_interaction_target")
		_expect(str(crop_target.get("kind", "")) == "crop" and crop_target.get("node") == crop_plot, "camera ray resolves the crop-plot interaction area to its registered plot")
		world.call("_refresh_hud")
		_expect(prompt.text == "E  MANAGE CROP PLOT", "surface HUD prompts E for the crop plot under the reticle")

	var surface_lift: Node3D = world.get_node_or_null("KrollMineShaftEntrance") as Node3D
	_expect(surface_lift != null, "surface mine lift has a raycast target even in headless mode")
	if surface_lift != null:
		await _aim_at(surface_lift, Vector3(0.0, 1.0, 2.0), Vector3(0.0, 0.9, 0.0))
		var lift_target: Dictionary = world.call("get_camera_interaction_target")
		_expect(str(lift_target.get("kind", "")) == "lift", "camera ray resolves the surface mine lift")
		world.call("_refresh_hud")
		_expect(prompt.text.contains("ENTER KROLL MINE LIFT"), "surface HUD prompts for the lift under the reticle")
		_expect(bool(world.call("_toggle_mine_access")), "G enters the mine when the player aims at the lift")

	var gold_cache: Node3D = _find_world_prop("MineCache_Gold", "UndergroundMine_0_0")
	_expect(gold_cache != null, "origin mine room exposes its stateful gold cache")
	if gold_cache != null:
		await _aim_at(gold_cache, Vector3(0.0, 1.0, -2.0), Vector3(0.0, 0.55, 0.0))
		var cache_target: Dictionary = world.call("get_camera_interaction_target")
		var gold_data: Dictionary = MineralCatalogScript.get_mineral("gold_ore")
		var expected_cache_name: String = str(gold_data.get("display_name", "gold_ore")).to_upper()
		var expected_remaining: int = int(gold_cache.get("loot_remaining"))
		_expect(str(cache_target.get("kind", "")) == "prop" and cache_target.get("node") == gold_cache, "camera ray selects the underground gold cache")
		world.call("_refresh_hud")
		var expected_cache_prompt: String = "F  OPEN %s CACHE · %d LEFT" % [expected_cache_name, expected_remaining]
		_expect(prompt.text == expected_cache_prompt, "underground HUD shows catalog display name and remaining cache stock")
		var cache_result: Dictionary = world.call("_interact_nearest_world_prop")
		_expect(bool(cache_result.get("ok", false)) and int(cache_result.get("remaining", -1)) == expected_remaining - 1, "F consumes one unit from the cache under the reticle")

	var origin_vein: Node3D = _find_mineral_node("Vein_0", "UndergroundMine_0_0")
	_expect(origin_vein != null, "origin mine room exposes a mineral vein")
	if origin_vein != null:
		await _aim_at(origin_vein, Vector3(0.0, 1.0, -2.0), Vector3(0.0, 0.55, 0.0))
		var vein_target: Dictionary = world.call("get_camera_interaction_target")
		_expect(str(vein_target.get("kind", "")) == "vein" and vein_target.get("node") == origin_vein, "camera ray selects the mineral vein under the reticle")
		world.call("_refresh_hud")
		_expect(prompt.text.begins_with("F  MINE "), "underground HUD switches to mining for the aimed vein")
		var mine_result: Dictionary = world.call("_interact_nearest_world_prop")
		_expect(bool(mine_result.get("ok", false)) and int(mine_result.get("amount", 0)) == 1, "F mines the vein selected by the camera ray")

	_expect(_move_player_to(Vector3(100.0, -8.25, 100.0)), "test setup moves beyond the mine interaction range with a prepared chunk window")
	await physics_frame
	await physics_frame
	world.call("_refresh_hud")
	_expect(prompt.text == "NO INTERACTION IN SIGHT", "HUD reports when no target is visible within interaction range")
	_finish(0 if failures.is_empty() else 1)

func _aim_at(target: Node3D, player_offset: Vector3 = Vector3(0.0, 1.0, 2.0), target_offset: Vector3 = Vector3(0.0, 0.55, 0.0)) -> void:
	var target_position: Vector3 = target.global_position + player_offset
	_expect(_move_player_to(target_position), "test setup synchronously prepares the interaction target chunk window")
	world.camera.look_at(target.global_position + target_offset, Vector3.UP)
	await physics_frame
	await physics_frame

func _move_player_to(position: Vector3) -> bool:
	var now: int = int(Time.get_unix_time_from_system())
	if bool(world.get("_is_underground")):
		var mine_director: Node = world.get("mine_director") as Node
		if mine_director == null or not bool(mine_director.call("sync_to_world_position", position, now)):
			return false
		world.player.global_position = position
		world.player.velocity = Vector3.ZERO
		var layer_index: int = int(mine_director.call("get_layer_index", position))
		world.set("_last_mine_grid", mine_director.call("get_grid_coordinate", position))
		world.set("_last_mine_layer_index", layer_index)
		world.set("_mine_layer_index", layer_index)
		return true
	var moved: bool = bool(world.call("debug_move_player_to", position, now))
	if moved:
		world.player.velocity = Vector3.ZERO
	return moved

func _disable_other_interaction_proxies(root: Node, keep: Area3D) -> Array[Dictionary]:
	var changed: Array[Dictionary] = []
	for candidate in root.find_children("*", "Area3D", true, false):
		var area: Area3D = candidate as Area3D
		if area == null or area == keep:
			continue
		var previous_layer: int = area.collision_layer
		if (previous_layer & (1 << 1)) != 0:
			changed.append({"area": area, "layer": previous_layer})
			area.collision_layer = previous_layer & ~(1 << 1)
	return changed

func _find_world_prop(node_name: String, chunk_name: String) -> Node3D:
	var candidates: Array = world.chunk_controller.call("get_loaded_world_state_nodes")
	for candidate in candidates:
		if not is_instance_valid(candidate) or candidate.name != node_name:
			continue
		var parent_node: Node = candidate.get_parent()
		if is_instance_valid(parent_node) and parent_node.name == chunk_name:
			return candidate as Node3D
	return null

func _find_mineral_node(node_name: String, chunk_name: String) -> Node3D:
	var candidates: Array = world.chunk_controller.call("get_loaded_mineral_nodes")
	for candidate in candidates:
		if not is_instance_valid(candidate) or candidate.name != node_name:
			continue
		var parent_node: Node = candidate.get_parent()
		if is_instance_valid(parent_node) and parent_node.name == chunk_name:
			return candidate as Node3D
	return null

func _on_portal_entered(body: Node3D, entered_portal_id: int) -> void:
	portal_entered_count += 1
	portal_entered_id = entered_portal_id
	portal_entered_body = body

func _expect(condition: bool, description: String) -> void:
	if condition:
		print("PASS: " + description)
	else:
		failures.append(description)
		push_error("FAIL: " + description)

func _finish(exit_code: int) -> void:
	if is_instance_valid(world):
		world.queue_free()
	await process_frame
	if exit_code == 0 and failures.is_empty():
		print("Production SurfaceWorld interaction prompt tests passed.")
		print("Production SurfaceWorld camera-ray interaction tests passed.")
		quit(0)
	else:
		for failure in failures:
			push_error("FAILED: " + failure)
		quit(1)
