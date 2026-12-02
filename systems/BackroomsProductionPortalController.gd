extends Node

## Production bridge between SurfaceWorld, the portal director, the transactional
## location session, and the streamed Backrooms maze runtime.
const PortalDirectorScript = preload("res://systems/BackroomsPortalDirector.gd")
const SessionScript = preload("res://systems/BackroomsLocationSession.gd")
const TransitionManagerScript = preload("res://systems/BackroomsTransitionManager.gd")
const PortalScene = preload("res://systems/BackroomsPortalVisual.tscn")
const MazeRuntimeScript = preload("res://systems/BackroomsMazeRuntime.gd")

const STATE_SCHEMA_VERSION: int = 1
const ENTRY_POSITION := Vector3(0.0, 2.0, 0.0)
const PORTAL_BOUNDS_RADIUS: float = 60.0
const PORTAL_SAFE_DISTANCE: float = 24.0
const SAVED_COLLISION_LAYER_META: String = "_backrooms_saved_collision_layer"
const SAVED_COLLISION_MASK_META: String = "_backrooms_saved_collision_mask"

var _surface_world: Node
var _player: CharacterBody3D
var _surface_chunks: Node3D
var _world_seed: int = 0
var _director
var _session: RefCounted
var _manager
var _portal_visual: Area3D
var _runtime: Node3D
var _last_interaction_result: Dictionary = {}
var _recovery_required: bool = false
var _configured: bool = false

## Failure injection is intentionally limited to the production integration test.
var debug_fail_next_runtime_build: bool = false
var debug_fail_next_surface_return: bool = false

func configure(surface_world: Node, player: CharacterBody3D, surface_chunks: Node3D, source_world_seed: int) -> bool:
	if surface_world == null or player == null or surface_chunks == null:
		return false
	if not is_instance_valid(surface_world) or not is_instance_valid(player) or not is_instance_valid(surface_chunks):
		return false
	if source_world_seed < 0 or source_world_seed > 2147483647:
		return false
	_surface_world = surface_world
	_player = player
	_surface_chunks = surface_chunks
	_world_seed = source_world_seed
	_director = PortalDirectorScript.new(_world_seed, _portal_bounds_for_player(), PORTAL_SAFE_DISTANCE)
	_session = SessionScript.new()
	_manager = TransitionManagerScript.new(_session)
	_configured = true
	set_process(true)
	return true

func _process(delta: float) -> void:
	if not _configured or _recovery_required or is_in_backrooms():
		return
	if _player == null or not is_instance_valid(_player):
		return
	if bool(_surface_world.get("_is_underground")):
		if _portal_visual != null and is_instance_valid(_portal_visual):
			_portal_visual.visible = false
		return
	if _portal_visual != null and is_instance_valid(_portal_visual):
		_portal_visual.visible = true
	if bool(_surface_world.get("_surface_stream_pending")):
		return
	var active_portal: Dictionary = _get_active_portal()
	if active_portal.is_empty():
		_director.set("world_bounds", _portal_bounds_for_player())
		var spawn_result: Dictionary = _director.call("tick", delta, Vector2(_player.global_position.x, _player.global_position.z))
		if str(spawn_result.get("event", "none")) == "spawned":
			_spawn_portal_visual(spawn_result.get("portal", {}))
	elif _portal_visual == null or not is_instance_valid(_portal_visual):
		_spawn_portal_visual(active_portal)

func _portal_bounds_for_player() -> Rect2:
	if _player == null or not is_instance_valid(_player):
		return Rect2(-PORTAL_BOUNDS_RADIUS, -PORTAL_BOUNDS_RADIUS, PORTAL_BOUNDS_RADIUS * 2.0, PORTAL_BOUNDS_RADIUS * 2.0)
	var origin := Vector2(_player.global_position.x, _player.global_position.z)
	return Rect2(origin - Vector2.ONE * PORTAL_BOUNDS_RADIUS, Vector2.ONE * PORTAL_BOUNDS_RADIUS * 2.0)

func _get_active_portal() -> Dictionary:
	if _director == null:
		return {}
	var value: Variant = _director.get("active_portal")
	return value.duplicate(true) if value is Dictionary else {}

func _spawn_portal_visual(portal_data: Dictionary) -> bool:
	if portal_data.is_empty() or _portal_visual != null and is_instance_valid(_portal_visual):
		return false
	var portal := PortalScene.instantiate() as Area3D
	if portal == null:
		return false
	_strip_portal_presentation_for_headless(portal)
	add_child(portal)
	if not bool(portal.call("configure_from_director", portal_data, 0.0)):
		portal.queue_free()
		return false
	var callback := Callable(self, "_on_portal_entered")
	if not portal.is_connected("portal_entered", callback):
		portal.connect("portal_entered", callback)
	portal.call("set_external_interaction_router_enabled", true)
	_portal_visual = portal
	return true

func _strip_portal_presentation_for_headless(portal: Area3D) -> void:
	if portal == null or not (OS.has_feature("headless") or DisplayServer.get_name() == "headless"):
		return
	# Both fresh spawns and restored portal snapshots must use the same path.
	# Removing render-only children before tree entry avoids dummy-renderer
	# mesh_get_surface_count errors when the one-use portal is later retired.
	for child in portal.get_children():
		if child is MeshInstance3D or child is Label3D:
			portal.remove_child(child)
			child.free()

func _remove_portal_visual() -> void:
	if _portal_visual != null and is_instance_valid(_portal_visual):
		_portal_visual.queue_free()
	_portal_visual = null

func interact_portal(portal: Node3D) -> Dictionary:
	if portal == null or not is_instance_valid(portal) or portal != _portal_visual:
		return {"ok": false, "reason": "portal_not_owned_by_surface_world"}
	return interact_active_portal()

func interact_active_portal() -> Dictionary:
	_last_interaction_result.clear()
	if _portal_visual == null or not is_instance_valid(_portal_visual) or _player == null:
		return {"ok": false, "reason": "active_portal_visual_unavailable"}
	var activated: bool = bool(_portal_visual.call("interact", _player))
	if not activated:
		return {"ok": false, "reason": "portal_out_of_range"}
	if _last_interaction_result.is_empty():
		return {"ok": false, "reason": "portal_signal_not_handled"}
	return _last_interaction_result.duplicate(true)

func _on_portal_entered(body: Node3D, portal_id: int) -> void:
	if body != _player:
		_last_interaction_result = {"ok": false, "reason": "foreign_body_rejected"}
		return
	_last_interaction_result = _enter_backrooms(portal_id)

func _enter_backrooms(portal_id: int) -> Dictionary:
	if not _configured or _recovery_required:
		return {"ok": false, "reason": "recovery_required"}
	if bool(_surface_world.get("_is_underground")) or bool(_surface_world.get("_surface_stream_pending")):
		return {"ok": false, "reason": "surface_world_not_ready"}
	if is_in_backrooms() or _director == null or _manager == null:
		return {"ok": false, "reason": "transition_unavailable"}
	var active_portal := _get_active_portal()
	if active_portal.is_empty() or int(active_portal.get("id", -1)) != portal_id:
		return {"ok": false, "reason": "portal_is_not_active"}
	var return_position: Vector3 = _player.global_position
	var entry_position: Vector3 = _surface_world.to_global(ENTRY_POSITION)
	var prepared: Dictionary = _manager.call(
		"prepare_portal_entry",
		_director,
		portal_id,
		return_position,
		_world_seed,
		entry_position
	)
	if not bool(prepared.get("ok", false)):
		return prepared
	var destination_level: String = str(prepared.get("destination_level", ""))
	var backrooms_seed: int = _derive_backrooms_seed(_world_seed, portal_id)
	var candidate_runtime := MazeRuntimeScript.new() as Node3D
	if candidate_runtime == null:
		_manager.call("cancel_prepared_entry")
		return {"ok": false, "reason": "backrooms_runtime_factory_failed"}
	candidate_runtime.name = "ProductionBackroomsRuntime"
	candidate_runtime.visible = false
	add_child(candidate_runtime)
	if debug_fail_next_runtime_build:
		debug_fail_next_runtime_build = false
		candidate_runtime.queue_free()
		_manager.call("cancel_prepared_entry")
		return {"ok": false, "reason": "injected_backrooms_runtime_build_failure"}
	if not bool(candidate_runtime.call("configure", destination_level, backrooms_seed, entry_position)):
		candidate_runtime.queue_free()
		_manager.call("cancel_prepared_entry")
		return {"ok": false, "reason": "backrooms_runtime_configuration_failed"}
	var committed: Dictionary = _manager.call(
		"commit_portal_entry",
		_director,
		portal_id,
		return_position,
		_world_seed,
		entry_position
	)
	if not bool(committed.get("ok", false)):
		candidate_runtime.queue_free()
		if committed.has("rollback_complete") and not bool(committed.get("rollback_complete", false)):
			_recovery_required = true
		if committed.has("director_state_restored") and not bool(committed.get("director_state_restored", false)):
			_recovery_required = true
		return committed
	_runtime = candidate_runtime
	_surface_chunks.visible = false
	_set_collision_enabled(_surface_chunks, false)
	_player.global_position = entry_position
	_player.velocity = Vector3.ZERO
	_runtime.call("set_runtime_active", true)
	_remove_portal_visual()
	return {
		"ok": true,
		"event": "entered",
		"portal_id": portal_id,
		"destination_level": destination_level,
		"backrooms_seed": backrooms_seed
	}

func update_player_position() -> bool:
	if not is_in_backrooms() or _runtime == null or not is_instance_valid(_runtime):
		return false
	var position: Vector3 = _player.global_position
	var streamed: bool = bool(_runtime.call("update_player_position", position))
	if not streamed:
		return false
	return bool(_session.call("set_backrooms_position", position))

func return_to_surface() -> Dictionary:
	if not is_in_backrooms() or _manager == null:
		return {"ok": false, "reason": "backrooms_session_not_active"}
	var backrooms_position: Vector3 = _player.global_position
	_session.call("set_backrooms_position", backrooms_position)
	var result: Dictionary = _manager.call("return_to_surface", Callable(self, "_restore_surface"))
	if bool(result.get("ok", false)):
		if _runtime != null and is_instance_valid(_runtime):
			_runtime.call("set_runtime_active", false)
			_runtime.queue_free()
		_runtime = null
		_last_interaction_result = result.duplicate(true)
		return result
	_surface_chunks.visible = false
	_set_collision_enabled(_surface_chunks, false)
	_player.global_position = backrooms_position
	_player.velocity = Vector3.ZERO
	if _runtime != null and is_instance_valid(_runtime):
		_runtime.call("set_runtime_active", true)
	_last_interaction_result = result.duplicate(true)
	return result

func _restore_surface(context: Dictionary) -> bool:
	if debug_fail_next_surface_return:
		debug_fail_next_surface_return = false
		return false
	var position_value: Variant = context.get("surface_return_position", null)
	var seed_value: Variant = context.get("surface_world_seed", null)
	if not (position_value is Vector3) or not (seed_value is int) or int(seed_value) != _world_seed:
		return false
	var backrooms_position: Vector3 = _player.global_position
	_player.global_position = position_value
	_player.velocity = Vector3.ZERO
	var now: int = int(Time.get_unix_time_from_system())
	var restored: bool = bool(_surface_world.call("_sync_streaming", now))
	if not restored:
		_player.global_position = backrooms_position
		_player.velocity = Vector3.ZERO
		return false
	_surface_chunks.visible = true
	_set_collision_enabled(_surface_chunks, true)
	return true

func is_in_backrooms() -> bool:
	if _manager == null or _session == null:
		return false
	return str(_manager.call("get_state_name")) == "IN_BACKROOMS" or bool(_session.call("is_active"))

func get_current_level() -> String:
	return str(_session.call("get_current_level")) if _session != null else "Surface"

func set_world_seed(seed: int) -> bool:
	if seed < 0 or seed > 2147483647:
		return false
	_world_seed = seed
	return true


func get_state_name() -> String:
	return str(_manager.call("get_state_name")) if _manager != null else "UNINITIALIZED"

func get_session_snapshot() -> Dictionary:
	return _session.call("to_save_dict") if _session != null else {}

func get_surface_save_position() -> Vector3:
	if is_in_backrooms():
		var context: Dictionary = _session.call("get_return_context")
		var position_value: Variant = context.get("surface_return_position", null)
		if position_value is Vector3:
			return position_value
	return _player.global_position if _player != null else Vector3.ZERO

func serialize_state() -> Dictionary:
	if not _configured or _director == null or _session == null:
		return {}
	if is_in_backrooms():
		_session.call("set_backrooms_position", _player.global_position)
	return {
		"schema_version": STATE_SCHEMA_VERSION,
		"portal_director": _director.call("to_save_dict"),
		"location_session": _session.call("to_save_dict"),
		"recovery_required": _recovery_required
	}

func create_empty_save_state(expected_seed: int = -1) -> Dictionary:
	if not _configured:
		return {}
	var seed_to_use: int = expected_seed if expected_seed >= 0 else _world_seed
	if seed_to_use < 0 or seed_to_use > 2147483647:
		return {}
	var empty_director = PortalDirectorScript.new(seed_to_use, _portal_bounds_for_player(), PORTAL_SAFE_DISTANCE)
	var empty_session := SessionScript.new()
	return {
		"schema_version": STATE_SCHEMA_VERSION,
		"portal_director": empty_director.call("to_save_dict"),
		"location_session": empty_session.call("to_save_dict"),
		"recovery_required": false
	}

func validate_state(payload: Dictionary, expected_seed: int = -1) -> bool:
	if not _configured:
		return false
	var schema_value: Variant = payload.get("schema_version", null)
	var director_value: Variant = payload.get("portal_director", null)
	var session_value: Variant = payload.get("location_session", null)
	var recovery_value: Variant = payload.get("recovery_required", null)
	if not (schema_value is int) or int(schema_value) != STATE_SCHEMA_VERSION:
		return false
	if not (director_value is Dictionary) or not (session_value is Dictionary) or not (recovery_value is bool):
		return false
	var seed_to_use: int = expected_seed if expected_seed >= 0 else _world_seed
	if seed_to_use < 0 or seed_to_use > 2147483647:
		return false
	var candidate_director = PortalDirectorScript.new(seed_to_use, _portal_bounds_for_player(), PORTAL_SAFE_DISTANCE)
	if not bool(candidate_director.call("load_save_dict", director_value)):
		return false
	var candidate_session := SessionScript.new()
	if not bool(candidate_session.call("load_save_dict", session_value)):
		return false
	var candidate_active: bool = bool(candidate_session.call("is_active"))
	var candidate_portal: Dictionary = candidate_director.get("active_portal")
	if candidate_active and not candidate_portal.is_empty():
		return false
	if candidate_active and int(candidate_session.get("surface_world_seed")) != seed_to_use:
		return false
	return true

func restore_state(payload: Dictionary) -> bool:
	if not _configured:
		return false
	var schema_value: Variant = payload.get("schema_version", null)
	var director_value: Variant = payload.get("portal_director", null)
	var session_value: Variant = payload.get("location_session", null)
	var recovery_value: Variant = payload.get("recovery_required", null)
	if not (schema_value is int) or int(schema_value) != STATE_SCHEMA_VERSION:
		return false
	if not (director_value is Dictionary) or not (session_value is Dictionary) or not (recovery_value is bool):
		return false
	var candidate_director = PortalDirectorScript.new(_world_seed, _portal_bounds_for_player(), PORTAL_SAFE_DISTANCE)
	if not bool(candidate_director.call("load_save_dict", director_value)):
		return false
	var candidate_session := SessionScript.new()
	if not bool(candidate_session.call("load_save_dict", session_value)):
		return false
	var candidate_active: bool = bool(candidate_session.call("is_active"))
	var candidate_portal: Dictionary = candidate_director.get("active_portal")
	if candidate_active and not candidate_portal.is_empty():
		return false
	if candidate_active and int(candidate_session.get("surface_world_seed")) != _world_seed:
		return false
	var candidate_runtime: Node3D = null
	if candidate_active:
		candidate_runtime = MazeRuntimeScript.new() as Node3D
		if candidate_runtime == null:
			return false
		candidate_runtime.name = "ProductionBackroomsRuntime"
		candidate_runtime.visible = false
		add_child(candidate_runtime)
		if not bool(candidate_runtime.call(
			"configure",
			str(candidate_session.get("level_id")),
			int(candidate_session.get("backrooms_seed")),
			candidate_session.get("backrooms_position")
		)):
			candidate_runtime.queue_free()
			return false
	var candidate_visual: Area3D = null
	if not candidate_active and not candidate_portal.is_empty():
		candidate_visual = PortalScene.instantiate() as Area3D
		if candidate_visual == null:
			if candidate_runtime != null:
				candidate_runtime.queue_free()
			return false
		candidate_visual.visible = false
		_strip_portal_presentation_for_headless(candidate_visual)
		add_child(candidate_visual)
		if not bool(candidate_visual.call("configure_from_director", candidate_portal, 0.0)):
			candidate_visual.queue_free()
			if candidate_runtime != null:
				candidate_runtime.queue_free()
			return false
		candidate_visual.connect("portal_entered", Callable(self, "_on_portal_entered"))
		candidate_visual.call("set_external_interaction_router_enabled", true)
	if _runtime != null and is_instance_valid(_runtime):
		_runtime.call("set_runtime_active", false)
		_runtime.queue_free()
	_runtime = null
	_remove_portal_visual()
	_director = candidate_director
	_session = candidate_session
	_manager = TransitionManagerScript.new(_session)
	_recovery_required = bool(recovery_value)
	if candidate_active:
		_runtime = candidate_runtime
		_surface_chunks.visible = false
		_set_collision_enabled(_surface_chunks, false)
		_player.global_position = candidate_session.get("backrooms_position")
		_player.velocity = Vector3.ZERO
		_runtime.call("set_runtime_active", true)
	else:
		_surface_chunks.visible = true
		_set_collision_enabled(_surface_chunks, true)
		if candidate_visual != null:
			candidate_visual.visible = not bool(_surface_world.get("_is_underground"))
			_portal_visual = candidate_visual
	return true

func has_active_portal() -> bool:
	return not _get_active_portal().is_empty()

func get_active_portal_id() -> int:
	return int(_get_active_portal().get("id", 0))

func get_recovery_required() -> bool:
	return _recovery_required

func debug_spawn_portal() -> bool:
	if not _configured or _recovery_required or is_in_backrooms() or has_active_portal():
		return false
	if bool(_surface_world.get("_is_underground")) or bool(_surface_world.get("_surface_stream_pending")):
		return false
	_director.set("world_bounds", _portal_bounds_for_player())
	_director.set("next_spawn_in", 0.0)
	var spawn_result: Dictionary = _director.call("tick", 0.01, Vector2(_player.global_position.x, _player.global_position.z))
	if str(spawn_result.get("event", "none")) != "spawned":
		return false
	var active_portal := _get_active_portal()
	active_portal["position"] = Vector2(_player.global_position.x, _player.global_position.z - 2.0)
	active_portal["spawn_bounds"] = _director.get("world_bounds")
	_director.set("active_portal", active_portal)
	return _spawn_portal_visual(active_portal)

func debug_enter_active_portal() -> Dictionary:
	return interact_active_portal()

func debug_fail_next_build() -> void:
	debug_fail_next_runtime_build = true

func debug_fail_next_return() -> void:
	debug_fail_next_surface_return = true

func _derive_backrooms_seed(source_seed: int, portal_id: int) -> int:
	var mixed: int = source_seed * 1103515245 + portal_id * 12345 + 1013904223
	return posmod(mixed, 2147483648)

func _set_collision_enabled(root_node: Node, enabled: bool) -> void:
	for child in root_node.get_children():
		if child is CollisionObject3D:
			var collision_object := child as CollisionObject3D
			if enabled:
				# Restore the exact pre-Backrooms configuration. Surface interaction
				# Areas use layer 2/mask 0; normalizing everything to 1 breaks crop,
				# prop and terrain ray queries after a visit or save restore.
				if collision_object.has_meta(SAVED_COLLISION_LAYER_META):
					collision_object.collision_layer = int(collision_object.get_meta(SAVED_COLLISION_LAYER_META))
					collision_object.collision_mask = int(collision_object.get_meta(SAVED_COLLISION_MASK_META))
					collision_object.remove_meta(SAVED_COLLISION_LAYER_META)
					collision_object.remove_meta(SAVED_COLLISION_MASK_META)
			else:
				if not collision_object.has_meta(SAVED_COLLISION_LAYER_META):
					collision_object.set_meta(SAVED_COLLISION_LAYER_META, collision_object.collision_layer)
					collision_object.set_meta(SAVED_COLLISION_MASK_META, collision_object.collision_mask)
				collision_object.collision_layer = 0
				collision_object.collision_mask = 0
		_set_collision_enabled(child, enabled)
