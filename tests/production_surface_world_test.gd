extends SceneTree

const WorldScene = preload("res://world/SurfaceWorld.tscn")
const SaveStoreScript = preload("res://systems/SurfaceWorldSaveStore.gd")
const ORIGIN_CHUNK_ID: String = "surface/chunk_0_0"
var failures: Array[String] = []
var world: Node3D
var _backup_promotion_target: String = ""
var _backup_promotion_fail_rollback: bool = false
var _backup_promotion_failure_seen: bool = false

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	_probe_json_float_round_trip("plain_float", 0.9555555582046509)
	var probe_vector: Vector3 = Vector3(0.0, 0.9555555582046509, 0.0)
	_probe_json_float_round_trip("vector3_component", probe_vector.y)
	var probe_array: Array = [probe_vector.y]
	_probe_json_float_round_trip("copied_array_element", probe_array[0])
	_probe_json_float_round_trip("typed_float_reconstruction", float(probe_array[0]))
	world = WorldScene.instantiate() as Node3D
	_expect(world != null, "surface world scene instantiates")
	if world == null:
		_finish(1)
		return
	root.add_child(world)
	await process_frame
	_expect(bool(world.call("initialize_world_session")), "surface world initializes shared session")
	var diagnostics_panel: Control = world.find_child("StreamingDiagnosticsPanel", true, false) as Control
	_expect(diagnostics_panel != null, "surface world embeds the streaming diagnostics panel")
	if diagnostics_panel != null:
		_expect(not diagnostics_panel.visible, "streaming diagnostics panel starts hidden")
		diagnostics_panel.call("toggle_open")
		_expect(diagnostics_panel.visible, "streaming diagnostics panel opens through its toggle API")
		diagnostics_panel.call("toggle_open")
		_expect(not diagnostics_panel.visible, "streaming diagnostics panel closes through its toggle API")
	var status: Dictionary = world.call("get_world_session_status")
	_expect(bool(status.get("ready", false)), "surface world reports ready")
	var ids: PackedStringArray = status.get("active_chunk_ids", PackedStringArray())
	_expect(ids.size() == 18, "surface world loads nine surface chunks plus a nine-chunk underground mine window")
	_expect(ids.has("underground/mine_0_0"), "active chunk IDs include the persistent underground mine")
	_expect(int(status.get("saved_vein_count", 0)) == 36, "nine surface veins plus twenty-seven underground mine veins are registered")
	_expect(world.chunk_controller.is_chunk_loaded("underground/mine_0_0"), "dedicated underground mine chunk loads with the playable surface world")
	var surface_crate_count: int = 0
	var terrain_patch_count: int = 0
	var underground_cache_count: int = 0
	var underground_lift_count: int = 0
	for prop in world.chunk_controller.get_loaded_world_state_nodes():
		if not is_instance_valid(prop):
			continue
		if prop.name == "MineLiftAnchor":
			underground_lift_count += 1
		elif str(prop.name).begins_with("TerrainPatch"):
			terrain_patch_count += 1
			_expect(prop.has_method("get_world_object_state"), "surface terrain patch participates in the world-object state contract")
		elif prop.global_position.y < -7.0:
			if str(prop.name).begins_with("MineCache_"):
				underground_cache_count += 1
		else:
			if str(prop.name).begins_with("SalvageCrate"):
				surface_crate_count += 1
	_expect(surface_crate_count == 9, "nine surface chunks retain one stable salvage crate each")
	_expect(terrain_patch_count == 63, "nine loaded surface chunks register seven persistent terrain patches each")
	_expect(underground_cache_count == 7, "nine-room underground window contributes two origin caches and five regional caches")
	_expect(underground_lift_count == 1, "origin underground chunk registers one stateful lift anchor")
	_expect(int(status.get("saved_world_object_count", 0)) == 80, "world-object registry counts nine crates, sixty-three terrain patches, seven underground caches and one mine lift")
	var initial_plots: Array[Node3D] = world.chunk_controller.get_loaded_crop_plots()
	_expect(initial_plots.size() == 18, "two crop plot visuals are bound per loaded chunk")
	_expect(int(status.get("saved_crop_count", 0)) == 0, "empty plots are not prematurely written as planted crop records")
	var origin: Node3D = world.chunk_controller.get_chunk_root(ORIGIN_CHUNK_ID)
	var crate: Node = origin.get_node_or_null("SalvageCrate") if origin != null else null
	_expect(crate != null, "origin chunk creates a salvage crate")
	if crate == null:
		_finish(1)
		return
	var json_crate_state: Dictionary = JSON.parse_string(JSON.stringify(crate.call("get_world_object_state")))
	_expect(bool(crate.call("validate_world_object_state", json_crate_state)), "world-object validator accepts integral loot count after JSON round-trip")
	var fractional_crate_state: Dictionary = json_crate_state.duplicate(true)
	fractional_crate_state["loot_remaining"] = 1.5
	_expect(not bool(crate.call("validate_world_object_state", fractional_crate_state)), "world-object validator rejects fractional loot counts")
	var string_crate_state: Dictionary = json_crate_state.duplicate(true)
	string_crate_state["loot_remaining"] = "2"

	_expect(not bool(crate.call("validate_world_object_state", string_crate_state)), "world-object validator rejects string loot counts")
	var terrain_patch: Node = origin.get_node_or_null("TerrainPatch")
	_expect(terrain_patch != null, "origin chunk exposes its persistent TerrainPatch")
	if terrain_patch != null:
		var terrain_json_state: Dictionary = JSON.parse_string(JSON.stringify(terrain_patch.call("get_world_object_state")))
		_expect(bool(terrain_patch.call("validate_world_object_state", terrain_json_state)), "terrain patch accepts its exact integral default state after JSON round-trip")
		var fractional_height_state: Dictionary = terrain_json_state.duplicate(true)
		fractional_height_state["height_level"] = 0.5
		_expect(not bool(terrain_patch.call("validate_world_object_state", fractional_height_state)), "terrain patch rejects fractional height levels")
		var fractional_revision_state: Dictionary = terrain_json_state.duplicate(true)
		fractional_revision_state["revision"] = 0.5
		_expect(not bool(terrain_patch.call("validate_world_object_state", fractional_revision_state)), "terrain patch rejects fractional revisions")
		var string_height_state: Dictionary = terrain_json_state.duplicate(true)
		string_height_state["height_level"] = "0"
		_expect(not bool(terrain_patch.call("validate_world_object_state", string_height_state)), "terrain patch rejects string height levels")
	var underground_origin: Node3D = world.chunk_controller.get_chunk_root("underground/mine_0_0")
	var lift_anchor: Node = underground_origin.get_node_or_null("MineLiftAnchor") if underground_origin != null else null
	_expect(lift_anchor != null, "origin underground chunk exposes its persistent mine lift anchor")
	if lift_anchor != null:
		var lift_json_state: Dictionary = JSON.parse_string(JSON.stringify(lift_anchor.call("get_world_object_state")))
		_expect(lift_json_state.get("layer_index") is float, "mine lift layer becomes a float Variant after JSON round-trip")
		_expect(bool(lift_anchor.call("validate_world_object_state", lift_json_state)), "mine lift validator accepts its authored layer after JSON round-trip")
		_expect(bool(lift_anchor.call("apply_world_object_state", lift_json_state)), "mine lift applies its validated JSON-round-tripped state")
		var fractional_lift_state: Dictionary = lift_json_state.duplicate(true)
		fractional_lift_state["layer_index"] = 0.5
		_expect(not bool(lift_anchor.call("validate_world_object_state", fractional_lift_state)), "mine lift rejects fractional layer indices")
		var string_lift_state: Dictionary = lift_json_state.duplicate(true)
		string_lift_state["layer_index"] = "0"
		_expect(not bool(lift_anchor.call("validate_world_object_state", string_lift_state)), "mine lift rejects string layer indices")
		var mismatched_lift_state: Dictionary = lift_json_state.duplicate(true)
		mismatched_lift_state["layer_index"] = 1.0
		_expect(not bool(lift_anchor.call("validate_world_object_state", mismatched_lift_state)), "mine lift rejects a valid integer for a different authored layer")
	_expect(origin.get_node_or_null("Ground") != null, "shared factory creates a collidable ground body")
	_expect(origin.get_node_or_null("Ore_0_0") != null, "shared factory creates the mineral node")
	_expect(origin.get_node_or_null("CropPlot_0") != null and origin.get_node_or_null("CropPlot_1") != null, "shared factory creates both crop plots")
	var original_id: int = crate.get_instance_id()
	var item_id: String = str(crate.get("loot_item_id"))
	var crate_position: Vector3 = crate.global_position
	var near_crate: Vector3 = crate_position + Vector3(0.0, 1.0, 2.0)
	world.player.global_position = near_crate
	world.camera.look_at(crate_position + Vector3(0.0, 0.55, 0.0), Vector3.UP)
	await physics_frame
	await physics_frame
	var now: int = int(Time.get_unix_time_from_system())
	var first: Dictionary = world.call("_interact_nearest_world_prop", now)
	_expect(bool(first.get("ok", false)), "salvage interaction grants an item through the shared inventory bridge")
	_expect(_inventory_count(item_id) == 1, "first interaction adds exactly one item")
	var structured_save_result: Dictionary = world.call("serialize_stream_state_result")
	_expect(bool(structured_save_result.get("ok", false)), "SurfaceWorld exposes a successful structured save result")
	var structured_save_payload: Dictionary = structured_save_result.get("data", {})
	_expect(structured_save_payload.has("world_objects") and structured_save_payload.has("inventory"), "structured SurfaceWorld payload retains base world state")
	_expect(structured_save_payload.get("location_layer", "") == "surface", "structured SurfaceWorld payload retains the active surface/underground layer")
	_expect(structured_save_payload.has("mine_depth") and structured_save_payload.has("world_seed"), "structured SurfaceWorld payload retains mine depth and world seed")
	_expect(structured_save_payload.has("stamina") and structured_save_payload.has("quick_use") and structured_save_payload.has("surface_return_position"), "structured SurfaceWorld payload retains survival and return-position state")
	var preflight_player_position: Vector3 = world.player.global_position
	var prepared_save_result: Dictionary = world.call("_prepare_structured_save_payload", structured_save_result)
	_expect(bool(prepared_save_result.get("ok", false)) and not bool(prepared_save_result.get("recovery_required", true)), "healthy structured snapshot passes side-effect-free save preflight")
	var prepared_save_payload: Dictionary = prepared_save_result.get("data", {})
	# Trace the actual live player Vector3 through the production payload boundary.
	# Keep this separate from the synthetic Vector3 probe above: this is the value
	# serialize_stream_state_result() actually placed into player_position.
	var live_position_payload: Variant = prepared_save_payload.get("player_position", null)
	if live_position_payload is Array and live_position_payload.size() == 3:
		var live_y: Variant = live_position_payload[1]
		print("SAVE_PLAYER_POSITION_PROVENANCE engine=", Engine.get_version_info().get("string", "unknown"), " vector_bytes=", var_to_bytes(preflight_player_position).hex_encode(), " source_y_bytes=", var_to_bytes(preflight_player_position.y).hex_encode(), " payload_y_bytes=", var_to_bytes(live_y).hex_encode(), " source_y=", preflight_player_position.y, " payload_y=", live_y, " source_matches_payload=", preflight_player_position.y == live_y)
		_probe_json_float_round_trip("live_player_global_position_y", preflight_player_position.y)
		_probe_json_float_round_trip("prepared_payload_player_position_y", live_y)
		_probe_vector3_json_round_trip_matrix()
	else:
		_expect(false, "prepared player_position retains exactly three source components for provenance diagnostics")
	# Immutable capture from the successful Godot 4.3 lane in workflow 50732412994.
	# This is a newly captured baseline, NOT the older historical checksum fixture.
	var captured_fixture_path: String = "res://tests/fixtures/save_v1_surfaceworld_godot43_captured.json"
	var captured_fixture_file := FileAccess.open(captured_fixture_path, FileAccess.READ)
	_expect(captured_fixture_file != null, "captured Godot 4.3 canonical fixture exists")
	if captured_fixture_file != null:
		var captured_fixture_text: String = captured_fixture_file.get_as_text()
		captured_fixture_file.close()
		_expect(captured_fixture_text.length() == 20314, "captured canonical fixture retains exact text length")
		_expect(captured_fixture_text.sha256_text() == "83bec10fcc4970baf23f8193464bd3c9c7ff7e8b1c831dcbedcf1802e64216ae", "captured Godot 4.3 fixture retains its recorded SHA-256")
		var captured_fixture_value: Variant = JSON.parse_string(captured_fixture_text)
		_expect(captured_fixture_value is Dictionary, "captured Godot 4.3 fixture parses as a Dictionary")
		if captured_fixture_value is Dictionary:
			var captured_fixture_canonical: String = SaveStoreScript._canonical_payload_text(captured_fixture_value)
			print("SAVE_CAPTURED_V43_FIXTURE engine=", Engine.get_version_info().get("string", "unknown"), " source_sha=83bec10fcc4970baf23f8193464bd3c9c7ff7e8b1c831dcbedcf1802e64216ae parsed_sha=", captured_fixture_canonical.sha256_text(), " equal=", captured_fixture_canonical == captured_fixture_text)
			_expect(captured_fixture_canonical == captured_fixture_text, "captured Godot 4.3 fixture canonical text remains byte-stable after parse")
	# Cross-version checksum diagnostic: compare the exact canonical payload before
	# envelope serialization with the payload after the same JSON parse boundary
	# used by read_valid_file()/decode_envelope(). This is diagnostic only; it
	# deliberately does not alter checksum or save-format semantics.
	var canonical_before: String = SaveStoreScript._canonical_payload_text(prepared_save_payload)
	var diagnostic_envelope: Dictionary = SaveStoreScript.build_envelope(prepared_save_payload, 1700000000)
	var diagnostic_text: String = SaveStoreScript.encode_envelope(diagnostic_envelope)
	# Inspect the numeric lexeme still present in the encoded envelope before JSON.parse converts it to a Variant.
	var raw_position_key_index: int = diagnostic_text.find("\\"player_position\\"")
	var canonical_position_key_index: int = canonical_before.find("\\"player_position\\"")
	if raw_position_key_index >= 0 and canonical_position_key_index >= 0:
		var raw_position_array_index: int = diagnostic_text.find("[", raw_position_key_index)
		var canonical_position_array_index: int = canonical_before.find("[", canonical_position_key_index)
		if raw_position_array_index >= 0 and canonical_position_array_index >= 0:
			var raw_x_comma: int = diagnostic_text.find(",", raw_position_array_index + 1)
			var raw_y_comma: int = diagnostic_text.find(",", raw_x_comma + 1)
			var canonical_x_comma: int = canonical_before.find(",", canonical_position_array_index + 1)
			var canonical_y_comma: int = canonical_before.find(",", canonical_x_comma + 1)
			if raw_x_comma >= 0 and raw_y_comma > raw_x_comma and canonical_x_comma >= 0 and canonical_y_comma > canonical_x_comma:
				var raw_y_token: String = diagnostic_text.substr(raw_x_comma + 1, raw_y_comma - raw_x_comma - 1).strip_edges()
				var canonical_y_token: String = canonical_before.substr(canonical_x_comma + 1, canonical_y_comma - canonical_x_comma - 1).strip_edges()
				print("SAVE_RAW_PAYLOAD_TOKEN engine=", Engine.get_version_info().get("string", "unknown"), " raw_y=", raw_y_token, " canonical_y=", canonical_y_token)
				_expect(raw_y_token == canonical_y_token, "encoded envelope preserves the exact player-position Y token used to build its checksum")
			else:
				_expect(false, "raw and canonical player-position Y tokens can be isolated")
		else:
			_expect(false, "raw and canonical player-position arrays can be located")
	else:
		_expect(false, "raw and canonical player-position keys can be located")
	var diagnostic_parser := JSON.new()
	var diagnostic_parse_error: int = diagnostic_parser.parse(diagnostic_text)
	_expect(diagnostic_parse_error == OK, "checksum diagnostic envelope parses")
	if diagnostic_parse_error == OK:
		var diagnostic_payload: Dictionary = diagnostic_parser.data.get("payload", {})
		var canonical_after: String = SaveStoreScript._canonical_payload_text(diagnostic_payload)
		_expect(canonical_before == canonical_after, "production canonical checksum text is identical across the encode/parse boundary")
		var canonical_sha: String = canonical_before.sha256_text()
		print("SAVE_CANONICAL_NORMALIZED engine=", Engine.get_version_info().get("string", "unknown"), " sha=", canonical_sha, " before_len=", canonical_before.length(), " after_len=", canonical_after.length())
		if int(Engine.get_version_info().get("minor", 0)) == 3:
			print("SAVE_V1_CANONICAL_FIXTURE_BEGIN")
			print(canonical_before)
			print("SAVE_V1_CANONICAL_FIXTURE_END")
		if int(Engine.get_version_info().get("minor", 0)) >= 8:
			_expect(canonical_sha == "5b836c4266ba0470744ccdbb46d8a66aba88739dc0cf5052af4fcc56dac1fd14", "production canonical payload preserves the exact Godot 4.3 legacy fixture checksum")
		var decoded_diagnostic: Dictionary = SaveStoreScript.decode_envelope(diagnostic_text)
		_expect(bool(decoded_diagnostic.get("ok", false)), "production envelope decoder accepts its own JSON-round-tripped envelope")
		var first_difference: int = -1
		var shared_length: int = mini(canonical_before.length(), canonical_after.length())
		for difference_index in range(shared_length):
			if canonical_before[difference_index] != canonical_after[difference_index]:
				first_difference = difference_index
				break
		if first_difference == -1 and canonical_before.length() != canonical_after.length():
			first_difference = shared_length
		print("SAVE_CANONICAL_DIAG engine=", Engine.get_version_info().get("string", "unknown"),
			" before_len=", canonical_before.length(),
			" after_len=", canonical_after.length(),
			" before_sha=", canonical_before.sha256_text(),
			" after_sha=", canonical_after.sha256_text(),
			" first_difference=", first_difference,
			" decode=", SaveStoreScript.decode_envelope(diagnostic_text).get("reason", "ok"))
		if first_difference >= 0:
			var context_start: int = maxi(0, first_difference - 48)
			print("SAVE_CANONICAL_DIAG before_segment=", canonical_before.substr(context_start, 112))
			print("SAVE_CANONICAL_DIAG after_segment=", canonical_after.substr(context_start, 112))
	var position_fixture_vector: Vector3 = Vector3(5.5, 0.9555555582046509, 8.199999809265137)
	var position_fixture: Dictionary = {
		"player_position": [position_fixture_vector.x, position_fixture_vector.y, position_fixture_vector.z]
	}
	var position_fixture_before: String = SaveStoreScript._canonical_payload_text(position_fixture)
	var position_fixture_json: String = JSON.stringify(position_fixture, "", true, true)
	var position_fixture_parsed: Variant = JSON.parse_string(position_fixture_json)
	_expect(position_fixture_parsed is Dictionary, "player-position-only float fixture parses")
	if position_fixture_parsed is Dictionary:
		var position_fixture_after: String = SaveStoreScript._canonical_payload_text(position_fixture_parsed)
		print("SAVE_FIELD_ISOLATION|player_position_only|before_sha=", position_fixture_before.sha256_text(), "|after_sha=", position_fixture_after.sha256_text(), "|equal=", position_fixture_before == position_fixture_after, "|before=", position_fixture_before, "|after=", position_fixture_after)
	var payload_without_player_position: Dictionary = prepared_save_payload.duplicate(true)
	payload_without_player_position.erase("player_position")
	var without_position_before: String = SaveStoreScript._canonical_payload_text(payload_without_player_position)
	var without_position_json: String = JSON.stringify(payload_without_player_position, "", true, true)
	var without_position_parsed: Variant = JSON.parse_string(without_position_json)
	_expect(without_position_parsed is Dictionary, "payload without player position parses")
	if without_position_parsed is Dictionary:
		var without_position_after: String = SaveStoreScript._canonical_payload_text(without_position_parsed)
		print("SAVE_FIELD_ISOLATION|without_player_position|before_sha=", without_position_before.sha256_text(), "|after_sha=", without_position_after.sha256_text(), "|equal=", without_position_before == without_position_after)
		_expect(without_position_before == without_position_after, "payload without player position preserves canonical checksum")
	var engine_minor: int = int(Engine.get_version_info().get("minor", 0))
	if position_fixture_parsed is Dictionary:
		var player_position_cases: Array[Dictionary] = [
			{"label": "x", "value": position_fixture_vector.x},
			{"label": "y", "value": position_fixture_vector.y},
			{"label": "z", "value": position_fixture_vector.z}
		]
		for component_case in player_position_cases:
			var component_label: String = str(component_case.get("label", ""))
			var component_payload: Dictionary = {"component": component_case.get("value")}
			var component_before: String = SaveStoreScript._canonical_payload_text(component_payload)
			var component_json: String = JSON.stringify(component_payload, "", true, true)
			var component_parsed: Variant = JSON.parse_string(component_json)
			_expect(component_parsed is Dictionary, "player position " + component_label + " component fixture parses")
			if component_parsed is Dictionary:
				var component_after: String = SaveStoreScript._canonical_payload_text(component_parsed)
				var component_stable: bool = component_before == component_after
				print("SAVE_FIELD_COMPONENT|", component_label, "|before_sha=", component_before.sha256_text(), "|after_sha=", component_after.sha256_text(), "|stable=", component_stable, "|before=", component_before, "|after=", component_after)
				if engine_minor >= 8:
					_expect(component_stable == (component_label != "y"), "Godot 4.8 isolates checksum drift to player position Y")
				else:
					_expect(component_stable, "Godot 4.3 preserves each player position component checksum")
	# FORMAT_VERSION 1 dispatch and fail-closed regression fixtures.
	# These fixtures deliberately use a small deterministic payload so they test
	# envelope version policy independently of the live world-position float probe.
	var dispatch_payload: Dictionary = {"schema_version": 1, "dispatch_probe": "legacy-v1"}
	var dispatch_envelope: Dictionary = SaveStoreScript.build_envelope(dispatch_payload, 1700000000)
	var dispatch_text: String = SaveStoreScript.encode_envelope(dispatch_envelope)
	var dispatch_decoded: Dictionary = SaveStoreScript.decode_envelope(dispatch_text)
	_expect(bool(dispatch_decoded.get("ok", false)), "FORMAT_VERSION 1 deterministic envelope remains readable")
	_expect(str(dispatch_decoded.get("payload", {}).get("dispatch_probe", "")) == "legacy-v1", "FORMAT_VERSION 1 decoder preserves deterministic payload")
	var unknown_version_envelope: Dictionary = dispatch_envelope.duplicate(true)
	unknown_version_envelope["format_version"] = 2
	var unknown_version_result: Dictionary = SaveStoreScript.decode_envelope(SaveStoreScript.encode_envelope(unknown_version_envelope))
	_expect(not bool(unknown_version_result.get("ok", false)) and str(unknown_version_result.get("reason", "")) == "unsupported_format_version", "unknown save format version is rejected explicitly")
	var fractional_version_envelope: Dictionary = dispatch_envelope.duplicate(true)
	fractional_version_envelope["format_version"] = 1.5
	var fractional_version_result: Dictionary = SaveStoreScript.decode_envelope(SaveStoreScript.encode_envelope(fractional_version_envelope))
	_expect(not bool(fractional_version_result.get("ok", false)) and str(fractional_version_result.get("reason", "")) == "unsupported_format_version", "fractional save format version is rejected explicitly")
	var tampered_envelope: Dictionary = dispatch_envelope.duplicate(true)
	var tampered_payload: Dictionary = tampered_envelope.get("payload", {}).duplicate(true)
	tampered_payload["dispatch_probe"] = "tampered-v1"
	tampered_envelope["payload"] = tampered_payload
	var tampered_result: Dictionary = SaveStoreScript.decode_envelope(SaveStoreScript.encode_envelope(tampered_envelope))
	_expect(not bool(tampered_result.get("ok", false)) and str(tampered_result.get("reason", "")) == "payload_checksum_mismatch", "tampered FORMAT_VERSION 1 payload fails strict checksum verification")
	var json_roundtrip_payload: Variant = JSON.parse_string(JSON.stringify(structured_save_payload))
	var json_roundtrip_snapshot: Dictionary = structured_save_result.duplicate(true)
	json_roundtrip_snapshot["data"] = json_roundtrip_payload
	var json_roundtrip_preflight: Dictionary = world.call("_prepare_structured_save_payload", json_roundtrip_snapshot)
	_expect(json_roundtrip_payload is Dictionary and json_roundtrip_payload.get("schema_version") is float, "JSON round-trip exposes numeric snapshot schema as a float")
	_expect(bool(json_roundtrip_preflight.get("ok", false)), "save preflight accepts integral schema version after JSON round-trip")
	var stamina_roundtrip: Dictionary = JSON.parse_string(JSON.stringify(world.get("stamina").call("to_save_dict")))
	_expect(bool(world.get("stamina").call("validate_save_dict", stamina_roundtrip)), "stamina validator accepts integral schema after JSON round-trip")
	var fractional_stamina_schema: Dictionary = stamina_roundtrip.duplicate(true)
	fractional_stamina_schema["schema_version"] = 1.5
	_expect(not bool(world.get("stamina").call("validate_save_dict", fractional_stamina_schema)), "stamina validator rejects fractional schema versions")
	var string_stamina_schema: Dictionary = stamina_roundtrip.duplicate(true)
	string_stamina_schema["schema_version"] = "1"
	_expect(not bool(world.get("stamina").call("validate_save_dict", string_stamina_schema)), "stamina validator rejects string schema versions")
	var quick_use_roundtrip: Dictionary = JSON.parse_string(JSON.stringify(world.get("quick_use").call("to_save_dict")))
	_expect(bool(world.get("quick_use").call("validate_save_dict", quick_use_roundtrip)), "quick-use validator accepts integral schema and selected slot after JSON round-trip")
	var fractional_quick_use_schema: Dictionary = quick_use_roundtrip.duplicate(true)
	fractional_quick_use_schema["schema_version"] = 1.5
	_expect(not bool(world.get("quick_use").call("validate_save_dict", fractional_quick_use_schema)), "quick-use validator rejects fractional schema versions")
	var string_quick_use_schema: Dictionary = quick_use_roundtrip.duplicate(true)
	string_quick_use_schema["schema_version"] = "1"
	_expect(not bool(world.get("quick_use").call("validate_save_dict", string_quick_use_schema)), "quick-use validator rejects string schema versions")
	var fractional_quick_use_slot: Dictionary = quick_use_roundtrip.duplicate(true)
	fractional_quick_use_slot["selected_slot"] = 1.5
	_expect(not bool(world.get("quick_use").call("validate_save_dict", fractional_quick_use_slot)), "quick-use validator rejects fractional selected slots")
	var string_quick_use_slot: Dictionary = quick_use_roundtrip.duplicate(true)
	string_quick_use_slot["selected_slot"] = "0"
	_expect(not bool(world.get("quick_use").call("validate_save_dict", string_quick_use_slot)), "quick-use validator rejects string selected slots")
	var fractional_schema_snapshot: Dictionary = structured_save_result.duplicate(true)
	fractional_schema_snapshot["data"]["schema_version"] = 1.5
	var fractional_schema_preflight: Dictionary = world.call("_prepare_structured_save_payload", fractional_schema_snapshot)
	_expect(not bool(fractional_schema_preflight.get("ok", true)), "save preflight rejects fractional schema versions")
	var string_schema_snapshot: Dictionary = structured_save_result.duplicate(true)
	string_schema_snapshot["data"]["schema_version"] = "1"
	var string_schema_preflight: Dictionary = world.call("_prepare_structured_save_payload", string_schema_snapshot)
	_expect(not bool(string_schema_preflight.get("ok", true)), "save preflight rejects string schema versions")
	var fractional_depth_snapshot: Dictionary = json_roundtrip_snapshot.duplicate(true)
	fractional_depth_snapshot["data"]["mine_depth"] = 0.5
	var fractional_depth_preflight: Dictionary = world.call("_prepare_structured_save_payload", fractional_depth_snapshot)
	_expect(not bool(fractional_depth_preflight.get("ok", true)), "save preflight rejects fractional mine depths after JSON round-trip")
	var string_depth_snapshot: Dictionary = json_roundtrip_snapshot.duplicate(true)
	string_depth_snapshot["data"]["mine_depth"] = "0"
	var string_depth_preflight: Dictionary = world.call("_prepare_structured_save_payload", string_depth_snapshot)
	_expect(not bool(string_depth_preflight.get("ok", true)), "save preflight rejects string mine depths")
	_expect(prepared_save_payload is Dictionary and prepared_save_payload.has("minerals") and prepared_save_payload.has("crops") and prepared_save_payload.has("world_objects"), "save preflight requires all three validated Registry payloads")
	var original_preflight_x: float = float(structured_save_payload["player_position"][0])
	if prepared_save_payload.has("player_position"):
		prepared_save_payload["player_position"][0] = original_preflight_x + 1234.0
	_expect(is_equal_approx(float(structured_save_payload["player_position"][0]), original_preflight_x), "save preflight returns a deep copy without mutating the source snapshot")
	var rejected_snapshot: Dictionary = {"ok": false, "reason": "injected_registry_recovery", "recovery_required": true}
	var rejected_preflight: Dictionary = world.call("_prepare_structured_save_payload", rejected_snapshot)
	_expect(not bool(rejected_preflight.get("ok", true)) and bool(rejected_preflight.get("recovery_required", false)), "save preflight rejects a Registry recovery result")
	var incomplete_snapshot: Dictionary = structured_save_result.duplicate(true)
	incomplete_snapshot.erase("recovery_required")
	var incomplete_preflight: Dictionary = world.call("_prepare_structured_save_payload", incomplete_snapshot)
	_expect(not bool(incomplete_preflight.get("ok", true)), "save preflight fails closed when recovery status is missing")
	var malformed_snapshot: Dictionary = structured_save_result.duplicate(true)
	malformed_snapshot["data"]["world_objects"] = []
	var malformed_preflight: Dictionary = world.call("_prepare_structured_save_payload", malformed_snapshot)
	_expect(not bool(malformed_preflight.get("ok", true)), "save preflight rejects malformed world-object payloads")
	var invalid_layer_snapshot: Dictionary = structured_save_result.duplicate(true)
	invalid_layer_snapshot["data"]["location_layer"] = "unknown"
	var invalid_layer_preflight: Dictionary = world.call("_prepare_structured_save_payload", invalid_layer_snapshot)
	_expect(not bool(invalid_layer_preflight.get("ok", true)), "save preflight rejects invalid SurfaceWorld layer metadata")
	_expect(world.player.global_position == preflight_player_position, "save preflight validation does not change the live player position")
	var preflight_world_seed: int = world.world_seed
	var preflight_status_before: Dictionary = world.call("get_world_session_status")
	var preflight_saved_vein_count: int = int(preflight_status_before.get("saved_vein_count", -1))
	var invalid_seed_snapshot: Dictionary = structured_save_result.duplicate(true)
	invalid_seed_snapshot["data"]["world_seed"] = 2147483648
	var invalid_seed_preflight: Dictionary = world.call("_prepare_structured_save_payload", invalid_seed_snapshot)
	_expect(not bool(invalid_seed_preflight.get("ok", true)), "save preflight rejects an out-of-range world seed")
	var invalid_inventory_snapshot: Dictionary = structured_save_result.duplicate(true)
	invalid_inventory_snapshot["data"]["inventory"] = []
	var invalid_inventory_preflight: Dictionary = world.call("_prepare_structured_save_payload", invalid_inventory_snapshot)
	_expect(not bool(invalid_inventory_preflight.get("ok", true)), "save preflight rejects a non-dictionary inventory payload")
	var builder_calls: Array = [0]
	var writer_calls: Array = [0]
	var envelope_builder_spy := func(payload: Dictionary, saved_at_unix: int) -> Dictionary:
		builder_calls[0] += 1
		return {"ok": true, "envelope": {"saved_at_unix": saved_at_unix, "payload": payload.duplicate(true)}}
	var writer_spy := func(envelope: Dictionary) -> Dictionary:
		writer_calls[0] += 1
		return {"ok": true, "phase": "spy_write"}
	var invalid_mineral_snapshot: Dictionary = structured_save_result.duplicate(true)
	invalid_mineral_snapshot["data"]["minerals"] = []
	var invalid_mineral_pipeline: Dictionary = world.call("_run_structured_save_pipeline", invalid_mineral_snapshot, now, envelope_builder_spy, writer_spy)
	_expect(not bool(invalid_mineral_pipeline.get("ok", true)), "save pipeline rejects invalid Mineral Registry data")
	_expect(builder_calls[0] == 0 and writer_calls[0] == 0, "invalid Mineral Registry snapshot calls neither Envelope Builder nor Writer")
	var invalid_crop_snapshot: Dictionary = structured_save_result.duplicate(true)
	invalid_crop_snapshot["data"]["crops"] = []
	var invalid_crop_pipeline: Dictionary = world.call("_run_structured_save_pipeline", invalid_crop_snapshot, now, envelope_builder_spy, writer_spy)
	_expect(not bool(invalid_crop_pipeline.get("ok", true)), "save pipeline rejects invalid Crop Registry data")
	_expect(builder_calls[0] == 0 and writer_calls[0] == 0, "invalid Crop Registry snapshot calls neither Envelope Builder nor Writer")
	var invalid_object_pipeline: Dictionary = world.call("_run_structured_save_pipeline", malformed_snapshot, now, envelope_builder_spy, writer_spy)
	_expect(not bool(invalid_object_pipeline.get("ok", true)), "save pipeline rejects invalid WorldObject Registry data")
	_expect(builder_calls[0] == 0 and writer_calls[0] == 0, "invalid WorldObject Registry snapshot calls neither Envelope Builder nor Writer")
	var recovery_pipeline: Dictionary = world.call("_run_structured_save_pipeline", rejected_snapshot, now, envelope_builder_spy, writer_spy)
	_expect(not bool(recovery_pipeline.get("ok", true)), "save pipeline rejects a recovery-required snapshot")
	_expect(builder_calls[0] == 0 and writer_calls[0] == 0, "recovery-required snapshot calls neither Envelope Builder nor Writer")
	var healthy_pipeline: Dictionary = world.call("_run_structured_save_pipeline", structured_save_result, now, envelope_builder_spy, writer_spy)
	_expect(bool(healthy_pipeline.get("ok", false)) and str(healthy_pipeline.get("phase", "")) == "spy_write", "healthy snapshot reaches the injected Writer")
	_expect(builder_calls[0] == 1 and writer_calls[0] == 1, "healthy snapshot calls Envelope Builder and Writer exactly once")
	var writer_calls_after_healthy: int = writer_calls[0]
	var failed_builder := func(_payload: Dictionary, _saved_at_unix: int) -> Dictionary:
		return {"ok": false, "reason": "injected_builder_failure"}
	var failed_build_pipeline: Dictionary = world.call("_run_structured_save_pipeline", structured_save_result, now, failed_builder, writer_spy)
	_expect(not bool(failed_build_pipeline.get("ok", true)), "save pipeline propagates Envelope Builder failure")
	_expect(writer_calls[0] == writer_calls_after_healthy, "Envelope Builder failure never reaches Writer")
	var invalid_timestamp_pipeline: Dictionary = world.call("_run_structured_save_pipeline", structured_save_result, 0, envelope_builder_spy, writer_spy)
	_expect(not bool(invalid_timestamp_pipeline.get("ok", true)), "save pipeline rejects non-positive save timestamps")
	_expect(builder_calls[0] == 1 and writer_calls[0] == writer_calls_after_healthy, "invalid timestamp calls neither Envelope Builder nor Writer")
	var preflight_status_after: Dictionary = world.call("get_world_session_status")
	_expect(world.world_seed == preflight_world_seed, "save preflight validation does not change the live world seed")
	_expect(int(preflight_status_after.get("saved_vein_count", -1)) == preflight_saved_vein_count, "save preflight validation does not mutate the live Mineral Registry")
	_expect(int(preflight_status_after.get("saved_world_object_count", -1)) == int(preflight_status_before.get("saved_world_object_count", -2)), "save preflight validation does not mutate the live world-object Registry")
	_expect(int(preflight_status_after.get("saved_crop_count", -1)) == int(preflight_status_before.get("saved_crop_count", -2)), "save preflight validation does not mutate the live Crop Registry")
	var disk_save_path: String = "user://tests/production_surface_world_run654.save"
	var disk_save_result: Dictionary = world.call("save_game", disk_save_path)
	_expect(bool(disk_save_result.get("ok", false)), "production save coordinator writes a validated world envelope to user storage; result=" + str(disk_save_result))
	_expect(FileAccess.file_exists(disk_save_path), "production save coordinator creates the primary save file")
	var disk_load_result: Dictionary = world.call("load_game", disk_save_path)
	_expect(bool(disk_load_result.get("ok", false)), "production save coordinator validates and restores a saved world envelope; result=" + str(disk_load_result))
	_expect(int(disk_load_result.get("saved_at_unix", 0)) > 0, "production load reports the validated envelope timestamp")
	var backup_fallback_path: String = "user://tests/production_surface_world_backup_fallback_run668.save"
	var backup_fallback_origin: Vector3 = world.player.global_position
	var backup_first_save: Dictionary = world.call("save_game", backup_fallback_path)
	_expect(bool(backup_first_save.get("ok", false)), "backup fallback fixture writes its initial primary save")
	world.player.global_position = backup_fallback_origin + Vector3(4.0, 0.0, 0.0)
	var backup_second_save: Dictionary = world.call("save_game", backup_fallback_path)
	_expect(bool(backup_second_save.get("ok", false)) and FileAccess.file_exists(backup_fallback_path + ".bak"), "second save preserves the previous validated primary as backup")
	var corrupt_primary: FileAccess = FileAccess.open(backup_fallback_path, FileAccess.WRITE)
	_expect(corrupt_primary != null, "backup fallback fixture opens the primary for corruption injection")
	if corrupt_primary != null:
		corrupt_primary.store_string("{ invalid json")
		corrupt_primary.flush()
		corrupt_primary.close()
	var backup_fallback_load: Dictionary = world.call("load_game", backup_fallback_path)
	_expect(bool(backup_fallback_load.get("ok", false)), "load coordinator restores a validated backup when the primary is corrupt; result=" + str(backup_fallback_load))
	_expect(bool(backup_fallback_load.get("recovered_from_backup", false)), "load result identifies successful backup recovery")
	_expect(world.player.global_position.is_equal_approx(backup_fallback_origin), "backup fallback restores the previous primary's player position")
	var corrupt_archive_path: String = str(backup_fallback_load.get("archive_path", ""))
	_expect(not corrupt_archive_path.is_empty() and FileAccess.file_exists(corrupt_archive_path), "backup fallback preserves the corrupt primary in an archive")
	for suffix in ["", ".bak", ".tmp", ".bak.tmp", ".previous", ".restore.tmp"]:
		var backup_cleanup_path: String = backup_fallback_path + suffix
		if FileAccess.file_exists(backup_cleanup_path):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(backup_cleanup_path))
	if not corrupt_archive_path.is_empty() and FileAccess.file_exists(corrupt_archive_path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(corrupt_archive_path))

	var interrupted_path: String = "user://tests/production_surface_world_interrupted_run669.save"
	var interrupted_origin: Vector3 = world.player.global_position
	var interrupted_first_save: Dictionary = world.call("save_game", interrupted_path)
	_expect(bool(interrupted_first_save.get("ok", false)), "interrupted-write fixture creates a valid primary")
	var interrupted_previous: String = interrupted_path + ".previous"
	var previous_copy_error: int = DirAccess.copy_absolute(ProjectSettings.globalize_path(interrupted_path), ProjectSettings.globalize_path(interrupted_previous))
	_expect(previous_copy_error == OK, "interrupted-write fixture stages the last known-good .previous snapshot")
	world.player.global_position = interrupted_origin + Vector3(6.0, 0.0, 0.0)
	var interrupted_corrupt: FileAccess = FileAccess.open(interrupted_path, FileAccess.WRITE)
	_expect(interrupted_corrupt != null, "interrupted-write fixture opens the incomplete primary")
	if interrupted_corrupt != null:
		interrupted_corrupt.store_string("{ interrupted")
		interrupted_corrupt.flush()
		interrupted_corrupt.close()
	var interrupted_load: Dictionary = world.call("load_game", interrupted_path)
	_expect(bool(interrupted_load.get("ok", false)), "load_game restores a validated .previous snapshot after interrupted primary write; result=" + str(interrupted_load))
	_expect(world.player.global_position.is_equal_approx(interrupted_origin), "interrupted-write recovery restores the last known-good player position")
	_expect(str(interrupted_load.get("interrupted_write_recovery", {}).get("phase", "")) == "previous_primary_restored", "load result reports the interrupted-write recovery phase")
	var interrupted_archive: String = str(interrupted_load.get("archive_path", ""))
	_expect(not interrupted_archive.is_empty() and FileAccess.file_exists(interrupted_archive), "interrupted primary is preserved in a corrupt archive")
	for suffix in ["", ".bak", ".tmp", ".bak.tmp", ".previous", ".restore.tmp"]:
		var interrupted_cleanup: String = interrupted_path + suffix
		if FileAccess.file_exists(interrupted_cleanup):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(interrupted_cleanup))
	if not interrupted_archive.is_empty() and FileAccess.file_exists(interrupted_archive):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(interrupted_archive))

	var missing_backup_path: String = "user://tests/production_surface_world_missing_primary_run669.save"
	var missing_backup_origin: Vector3 = world.player.global_position
	var missing_first: Dictionary = world.call("save_game", missing_backup_path)
	world.player.global_position = missing_backup_origin + Vector3(5.0, 0.0, 0.0)
	var missing_second: Dictionary = world.call("save_game", missing_backup_path)
	_expect(bool(missing_first.get("ok", false)) and bool(missing_second.get("ok", false)) and FileAccess.file_exists(missing_backup_path + ".bak"), "missing-primary fixture creates a validated backup")
	if FileAccess.file_exists(missing_backup_path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(missing_backup_path))
	var missing_load: Dictionary = world.call("load_game", missing_backup_path)
	_expect(bool(missing_load.get("ok", false)) and bool(missing_load.get("recovered_from_backup", false)), "load_game restores a validated backup when the primary is missing; result=" + str(missing_load))
	_expect(world.player.global_position.is_equal_approx(missing_backup_origin), "missing-primary fallback restores the previous player position")
	for suffix in ["", ".bak", ".tmp", ".bak.tmp", ".previous", ".restore.tmp"]:
		var missing_cleanup: String = missing_backup_path + suffix
		if FileAccess.file_exists(missing_cleanup):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(missing_cleanup))

	var no_backup_path: String = "user://tests/production_surface_world_no_backup_run669.save"
	var no_backup_origin: Vector3 = world.player.global_position
	var no_backup_save: Dictionary = world.call("save_game", no_backup_path)
	var no_backup_corrupt: FileAccess = FileAccess.open(no_backup_path, FileAccess.WRITE)
	if no_backup_corrupt != null:
		no_backup_corrupt.store_string("{ invalid without backup")
		no_backup_corrupt.flush()
		no_backup_corrupt.close()
	world.player.global_position = no_backup_origin + Vector3(7.0, 0.0, 0.0)
	var no_backup_load: Dictionary = world.call("load_game", no_backup_path)
	_expect(bool(no_backup_save.get("ok", false)) and not bool(no_backup_load.get("ok", false)), "corrupt primary without a valid backup is rejected")
	_expect(world.player.global_position.is_equal_approx(no_backup_origin + Vector3(7.0, 0.0, 0.0)), "failed recovery leaves the live world unchanged")
	_expect(FileAccess.file_exists(no_backup_path), "failed recovery preserves the unrecoverable primary for diagnosis")
	for suffix in ["", ".bak", ".tmp", ".bak.tmp", ".previous", ".restore.tmp"]:
		var no_backup_cleanup: String = no_backup_path + suffix
		if FileAccess.file_exists(no_backup_cleanup):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(no_backup_cleanup))

	var missing_no_backup_path: String = "user://tests/production_surface_world_missing_primary_no_backup_run693.save"
	var missing_no_backup_origin: Vector3 = world.player.global_position
	var missing_no_backup_save: Dictionary = world.call("save_game", missing_no_backup_path)
	_expect(bool(missing_no_backup_save.get("ok", false)) and not FileAccess.file_exists(missing_no_backup_path + ".bak"), "missing-primary fail-closed fixture creates a first-write primary without a backup")
	if FileAccess.file_exists(missing_no_backup_path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(missing_no_backup_path))
	world.player.global_position = missing_no_backup_origin + Vector3(6.0, 0.0, 0.0)
	var missing_no_backup_load: Dictionary = world.call("load_game", missing_no_backup_path)
	_expect(not bool(missing_no_backup_load.get("ok", true)), "missing primary without a valid backup is rejected")
	_expect(world.player.global_position.is_equal_approx(missing_no_backup_origin + Vector3(6.0, 0.0, 0.0)), "missing-primary recovery without backup leaves the live world unchanged")
	_expect(not FileAccess.file_exists(missing_no_backup_path) and not FileAccess.file_exists(missing_no_backup_path + ".bak"), "missing-primary failure does not fabricate or replace save files")
	for suffix in ["", ".bak", ".tmp", ".bak.tmp", ".previous", ".restore.tmp"]:
		var missing_no_backup_cleanup: String = missing_no_backup_path + suffix
		if FileAccess.file_exists(missing_no_backup_cleanup):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(missing_no_backup_cleanup))

	for suffix in ["", ".bak", ".tmp", ".bak.tmp", ".previous", ".restore.tmp"]:
		var cleanup_path: String = disk_save_path + suffix
		if FileAccess.file_exists(cleanup_path):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(cleanup_path))
	var save_payload: Dictionary = world.call("serialize_stream_state")
	_expect(not save_payload.is_empty() and save_payload.has("world_objects") and save_payload.has("inventory"), "legacy save payload remains backward compatible")
	_expect(save_payload.get("location_layer", "") == "surface" and save_payload.has("world_seed"), "legacy payload preserves SurfaceWorld-specific fields")
	var object_registry: Node = world.get("object_state_registry") as Node
	var save_gate_token: String = "surface-world-save-gate-regression"
	_expect(object_registry != null and bool(object_registry.call("lock_chunk_writes", ORIGIN_CHUNK_ID, save_gate_token)), "test acquires the origin chunk write lock")
	var blocked_surface_result: Dictionary = world.call("serialize_stream_state_result")
	_expect(not bool(blocked_surface_result.get("ok", true)), "SurfaceWorld structured snapshot propagates a parent recovery failure")
	_expect(str(blocked_surface_result.get("reason", "")) == "world_object_recovery_required" and bool(blocked_surface_result.get("recovery_required", false)), "SurfaceWorld preserves the parent recovery failure contract")
	_expect(not blocked_surface_result.has("data"), "failed SurfaceWorld snapshot does not expose a partial payload")
	_expect(bool(object_registry.call("unlock_chunk_writes", ORIGIN_CHUNK_ID, save_gate_token)), "test releases the origin chunk write lock")
	var recovered_surface_result: Dictionary = world.call("serialize_stream_state_result")
	_expect(bool(recovered_surface_result.get("ok", false)), "SurfaceWorld structured snapshot resumes after the write lock is released")
	_expect(bool(world.call("debug_move_player_to", Vector3(21.0, 2.0, 1.0), now + 1)), "moving away advances the chunk window")
	await process_frame
	_expect(not world.chunk_controller.is_chunk_loaded(ORIGIN_CHUNK_ID), "origin chunk unloads outside the radius")
	_expect(bool(world.call("debug_move_player_to", near_crate, now + 2)), "returning to origin reloads the chunk")
	await process_frame
	world.camera.look_at(crate_position + Vector3(0.0, 0.55, 0.0), Vector3.UP)
	await physics_frame
	await physics_frame
	var restored_root: Node3D = world.chunk_controller.get_chunk_root(ORIGIN_CHUNK_ID)
	var restored_crate: Node = restored_root.get_node_or_null("SalvageCrate") if restored_root != null else null
	_expect(restored_crate != null, "factory recreates the crate")
	if restored_crate == null:
		_finish(1)
		return
	_expect(restored_crate.get_instance_id() != original_id, "reloaded crate is a fresh node instance")
	_expect(str(restored_crate.get("loot_item_id")) == item_id and int(restored_crate.get("loot_remaining")) == 1, "reloaded crate restores identity and remaining count")
	_expect(_inventory_count(item_id) == 1, "reload does not duplicate inventory")
	var second: Dictionary = world.call("_interact_nearest_world_prop", now + 3)
	_expect(bool(second.get("ok", false)) and int(second.get("remaining", -1)) == 0, "reloaded crate grants its final unit")
	_expect(_inventory_count(item_id) == 2, "second interaction increments inventory once")
	var diagnostic_saved_objects: Dictionary = save_payload.get("world_objects", {}).get("objects", {})
	var diagnostic_stable_id: String = ""
	var diagnostic_saved_record: Dictionary = {}
	for stable_id_value in diagnostic_saved_objects.keys():
		var candidate_record: Variant = diagnostic_saved_objects[stable_id_value]
		if not (candidate_record is Dictionary) or str(candidate_record.get("chunk_id", "")) != ORIGIN_CHUNK_ID:
			continue
		var candidate_state: Variant = candidate_record.get("state", {})
		if candidate_state is Dictionary and str(candidate_state.get("loot_item_id", "")) == item_id:
			diagnostic_stable_id = str(stable_id_value)
			diagnostic_saved_record = candidate_record.duplicate(true)
			break
	var diagnostic_registry: Node = world.get("object_state_registry") as Node
	var diagnostic_pre_live: Dictionary = restored_crate.call("get_world_object_state") if restored_crate != null else {}
	var diagnostic_pre_registry: Dictionary = diagnostic_registry.call("get_object_state", diagnostic_stable_id) if diagnostic_registry != null and not diagnostic_stable_id.is_empty() else {}
	var diagnostic_pre_instance: int = restored_crate.get_instance_id() if restored_crate != null else 0
	var diagnostic_restore_ok: bool = bool(world.call("restore_stream_state", save_payload, now + 4))
	var diagnostic_post_root: Node3D = world.chunk_controller.get_chunk_root(ORIGIN_CHUNK_ID)
	var diagnostic_post_crate: Node = diagnostic_post_root.get_node_or_null("SalvageCrate") if diagnostic_post_root != null else null
	var diagnostic_post_live: Dictionary = diagnostic_post_crate.call("get_world_object_state") if diagnostic_post_crate != null else {}
	var diagnostic_post_registry: Dictionary = diagnostic_registry.call("get_object_state", diagnostic_stable_id) if diagnostic_registry != null and not diagnostic_stable_id.is_empty() else {}
	var diagnostic_restore_report: Dictionary = world.call("get_last_restore_report") if world.has_method("get_last_restore_report") else {}
	var diagnostic_apply_report: Dictionary = world.chunk_controller.call("get_last_world_object_restore_report") if world.chunk_controller.has_method("get_last_world_object_restore_report") else {}
	var diagnostic_post_instance: int = diagnostic_post_crate.get_instance_id() if diagnostic_post_crate != null else 0
	print("[CRATE_RESTORE_DIAG] stable_id=", diagnostic_stable_id, " chunk_id=", ORIGIN_CHUNK_ID,
		" saved_player_position=", JSON.stringify(save_payload.get("player_position", [])),
		" live_player_position_after_restore=", world.player.global_position,
		" saved_record=", JSON.stringify(diagnostic_saved_record),
		" pre_live=", JSON.stringify(diagnostic_pre_live), " pre_registry=", JSON.stringify(diagnostic_pre_registry),
		" post_live=", JSON.stringify(diagnostic_post_live), " post_registry=", JSON.stringify(diagnostic_post_registry),
		" instance_before=", diagnostic_pre_instance, " instance_after=", diagnostic_post_instance,
		" restore_ok=", diagnostic_restore_ok, " restore_report=", JSON.stringify(diagnostic_restore_report),
		" apply_report=", JSON.stringify(diagnostic_apply_report))
	_expect(diagnostic_restore_ok, "world restores the saved snapshot")
	_expect(diagnostic_post_registry.get("state", {}).get("loot_remaining", -1) == 1, "save restore reapplies crate state to the world-object registry")
	_expect(_inventory_count(item_id) == 1, "save restore rolls inventory back to the matching count")
	_expect(bool(world.call("debug_move_player_to", near_crate, now + 5)), "test returns to the restored crate chunk after snapshot player-position restore")
	await process_frame
	await physics_frame
	await physics_frame
	var save_root: Node3D = world.chunk_controller.get_chunk_root(ORIGIN_CHUNK_ID)
	var final_save_crate: Node = save_root.get_node_or_null("SalvageCrate") if save_root != null else null
	_expect(final_save_crate != null and int(final_save_crate.get("loot_remaining")) == 1, "streamed-in crate reapplies the saved state after world restore")
	var plots: Array[Node3D] = world.chunk_controller.get_loaded_crop_plots()
	_expect(not plots.is_empty(), "surface world exposes loaded crop plots")
	if not plots.is_empty():
		var crop_approach_position: Vector3 = plots[0].global_position + Vector3(0.0, 1.0, 2.0)
		_expect(bool(world.call("debug_move_player_to", crop_approach_position, now + 5)), "test setup synchronously prepares the crop interaction chunk window")
		world.camera.look_at(plots[0].global_position + Vector3(0.0, 0.9, 0.0), Vector3.UP)
		await physics_frame
		await physics_frame
		var crop_result: Dictionary = world.call("_interact_nearest_crop_plot", now + 6)
		_expect(bool(crop_result.get("ok", false)), "E interaction plants or advances a crop")
	var buttons: Dictionary = world.get("touch_buttons")
	_expect(buttons.has("forward") and buttons.has("jump") and buttons.has("crop") and buttons.has("crate") and buttons.has("shaft"), "HUD exposes touch movement, mining and mine-shaft controls")
	var directions: Dictionary = world.get("_touch_directions")
	buttons["forward"].emit_signal("button_down")
	_expect(directions.has("forward"), "touch button activates virtual forward input")
	buttons["forward"].emit_signal("button_up")
	_expect(not directions.has("forward"), "touch release clears virtual input")
	var invalid_sidecars_path: String = "user://tests/production_surface_world_invalid_sidecars_run670.save"
	var invalid_sidecars_save: Dictionary = world.call("save_game", invalid_sidecars_path)
	var invalid_sidecars_previous: String = invalid_sidecars_path + ".previous"
	var invalid_sidecars_backup: String = invalid_sidecars_path + ".bak"
	var invalid_sidecars_copy_previous: int = DirAccess.copy_absolute(ProjectSettings.globalize_path(invalid_sidecars_path), ProjectSettings.globalize_path(invalid_sidecars_previous))
	var invalid_sidecars_copy_backup: int = DirAccess.copy_absolute(ProjectSettings.globalize_path(invalid_sidecars_path), ProjectSettings.globalize_path(invalid_sidecars_backup))
	_expect(bool(invalid_sidecars_save.get("ok", false)) and invalid_sidecars_copy_previous == OK and invalid_sidecars_copy_backup == OK, "invalid-sidecar fixture creates primary, previous and backup copies")
	for invalid_sidecar in [invalid_sidecars_path, invalid_sidecars_previous, invalid_sidecars_backup]:
		var invalid_sidecar_file: FileAccess = FileAccess.open(invalid_sidecar, FileAccess.WRITE)
		_expect(invalid_sidecar_file != null, "invalid-sidecar fixture opens " + invalid_sidecar.get_file())
		if invalid_sidecar_file != null:
			invalid_sidecar_file.store_string("{ invalid sidecar")
			invalid_sidecar_file.flush()
			invalid_sidecar_file.close()
	var invalid_sidecars_live_position: Vector3 = world.player.global_position + Vector3(9.0, 0.0, 0.0)
	world.player.global_position = invalid_sidecars_live_position
	var invalid_sidecars_load: Dictionary = world.call("load_game", invalid_sidecars_path)
	_expect(not bool(invalid_sidecars_load.get("ok", true)), "load rejects when primary, .previous and .bak are all invalid")
	_expect(world.player.global_position.is_equal_approx(invalid_sidecars_live_position), "invalid sidecars leave the live world unchanged")
	_expect(FileAccess.file_exists(invalid_sidecars_path) and FileAccess.file_exists(invalid_sidecars_previous) and FileAccess.file_exists(invalid_sidecars_backup), "invalid primary and both recovery sidecars remain available for diagnosis")
	for invalid_sidecar in [invalid_sidecars_path, invalid_sidecars_previous, invalid_sidecars_backup]:
		if FileAccess.file_exists(invalid_sidecar):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(invalid_sidecar))

	# A corrupt primary and corrupt .previous must still recover from a valid .bak.
	var invalid_previous_backup_path: String = "user://tests/production_surface_world_invalid_previous_valid_backup_run688.save"
	var invalid_previous_backup_origin: Vector3 = world.player.global_position
	var invalid_previous_backup_first_save: Dictionary = world.call("save_game", invalid_previous_backup_path)
	world.player.global_position = invalid_previous_backup_origin + Vector3(4.0, 0.0, 0.0)
	var invalid_previous_backup_second_save: Dictionary = world.call("save_game", invalid_previous_backup_path)
	var invalid_previous_backup_previous: String = invalid_previous_backup_path + ".previous"
	var invalid_previous_backup_copy: int = DirAccess.copy_absolute(ProjectSettings.globalize_path(invalid_previous_backup_path), ProjectSettings.globalize_path(invalid_previous_backup_previous))
	var invalid_previous_backup_setup_ok: bool = bool(invalid_previous_backup_first_save.get("ok", false)) and bool(invalid_previous_backup_second_save.get("ok", false)) and FileAccess.file_exists(invalid_previous_backup_path + ".bak") and invalid_previous_backup_copy == OK
	_expect(invalid_previous_backup_setup_ok, "invalid-primary recovery fixture creates a valid backup and previous sidecar")
	if invalid_previous_backup_setup_ok:
		for invalid_recovery_path in [invalid_previous_backup_path, invalid_previous_backup_previous]:
			var invalid_recovery_file: FileAccess = FileAccess.open(invalid_recovery_path, FileAccess.WRITE)
			_expect(invalid_recovery_file != null, "invalid-primary recovery fixture opens " + invalid_recovery_path.get_file())
			if invalid_recovery_file != null:
				invalid_recovery_file.store_string("{ invalid recovery sidecar")
				invalid_recovery_file.flush()
				invalid_recovery_file.close()
		var invalid_previous_backup_live_position: Vector3 = invalid_previous_backup_origin + Vector3(9.0, 0.0, 0.0)
		world.player.global_position = invalid_previous_backup_live_position
		var invalid_previous_backup_load: Dictionary = world.call("load_game", invalid_previous_backup_path)
		_expect(bool(invalid_previous_backup_load.get("ok", false)), "load recovers a valid backup when both primary and previous are invalid; result=" + str(invalid_previous_backup_load))
		_expect(bool(invalid_previous_backup_load.get("recovered_from_backup", false)), "invalid-previous recovery reports backup provenance")
		var invalid_previous_backup_interrupted: Dictionary = invalid_previous_backup_load.get("interrupted_write_recovery", {})
		_expect(str(invalid_previous_backup_interrupted.get("phase", "")) == "backup_recovered", "invalid previous sidecar enters the backup-recovered interrupted-write branch")
		var invalid_previous_backup_recovery: Dictionary = invalid_previous_backup_load.get("backup_recovery", {})
		_expect(str(invalid_previous_backup_recovery.get("phase", "")) == "backup_promoted", "valid backup is promoted after invalid previous is archived")
		_expect(world.player.global_position.is_equal_approx(invalid_previous_backup_origin), "invalid-primary recovery restores the last known-good backup state")
		var invalid_previous_archive: String = str(invalid_previous_backup_interrupted.get("archive_path", ""))
		var invalid_primary_archive: String = str(invalid_previous_backup_recovery.get("archive_path", ""))
		_expect(not invalid_previous_archive.is_empty() and FileAccess.file_exists(invalid_previous_archive), "invalid previous sidecar is preserved in a diagnostic archive")
		_expect(not invalid_primary_archive.is_empty() and FileAccess.file_exists(invalid_primary_archive), "invalid primary is preserved in a separate diagnostic archive")
		for invalid_previous_cleanup_suffix in ["", ".bak", ".tmp", ".bak.tmp", ".previous", ".restore.tmp"]:
			var invalid_previous_cleanup_path: String = invalid_previous_backup_path + invalid_previous_cleanup_suffix
			if FileAccess.file_exists(invalid_previous_cleanup_path):
				DirAccess.remove_absolute(ProjectSettings.globalize_path(invalid_previous_cleanup_path))
		for invalid_archive in [invalid_previous_archive, invalid_primary_archive]:
			if not invalid_archive.is_empty() and FileAccess.file_exists(invalid_archive):
				DirAccess.remove_absolute(ProjectSettings.globalize_path(invalid_archive))

	# A valid primary must remain authoritative when only .previous is corrupt.
	var valid_primary_invalid_previous_path: String = "user://tests/production_surface_world_valid_primary_invalid_previous_run690.save"
	var valid_primary_invalid_previous_origin: Vector3 = world.player.global_position
	var valid_primary_invalid_previous_save: Dictionary = world.call("save_game", valid_primary_invalid_previous_path)
	var valid_primary_invalid_previous_previous: String = valid_primary_invalid_previous_path + ".previous"
	var valid_primary_invalid_previous_copy: int = DirAccess.copy_absolute(ProjectSettings.globalize_path(valid_primary_invalid_previous_path), ProjectSettings.globalize_path(valid_primary_invalid_previous_previous))
	var valid_primary_invalid_previous_setup: bool = bool(valid_primary_invalid_previous_save.get("ok", false)) and valid_primary_invalid_previous_copy == OK
	_expect(valid_primary_invalid_previous_setup, "valid-primary recovery fixture creates a valid primary and previous copy")
	if valid_primary_invalid_previous_setup:
		_expect(_write_text_fixture(valid_primary_invalid_previous_previous, "{ invalid previous sidecar"), "valid-primary recovery fixture corrupts only the previous sidecar")
		world.player.global_position = valid_primary_invalid_previous_origin + Vector3(9.0, 0.0, 0.0)
		var valid_primary_invalid_previous_load: Dictionary = world.call("load_game", valid_primary_invalid_previous_path)
		_expect(bool(valid_primary_invalid_previous_load.get("ok", false)) and world.player.global_position.is_equal_approx(valid_primary_invalid_previous_origin), "load keeps the valid primary when only previous is corrupt")
		var valid_primary_invalid_previous_recovery: Dictionary = valid_primary_invalid_previous_load.get("interrupted_write_recovery", {})
		_expect(str(valid_primary_invalid_previous_recovery.get("phase", "")) == "invalid_previous_archived", "valid primary recovery reports invalid-previous archival")
		var valid_primary_invalid_previous_archive: String = str(valid_primary_invalid_previous_recovery.get("archive_path", ""))
		_expect(not valid_primary_invalid_previous_archive.is_empty() and FileAccess.file_exists(valid_primary_invalid_previous_archive), "invalid previous is preserved in a diagnostic archive")
		_expect(FileAccess.file_exists(valid_primary_invalid_previous_path) and not FileAccess.file_exists(valid_primary_invalid_previous_previous), "valid primary remains in place and invalid previous is removed")
		for valid_primary_cleanup_suffix in ["", ".bak", ".tmp", ".bak.tmp", ".previous", ".restore.tmp"]:
			var valid_primary_cleanup_path: String = valid_primary_invalid_previous_path + valid_primary_cleanup_suffix
			if FileAccess.file_exists(valid_primary_cleanup_path):
				DirAccess.remove_absolute(ProjectSettings.globalize_path(valid_primary_cleanup_path))
		if not valid_primary_invalid_previous_archive.is_empty() and FileAccess.file_exists(valid_primary_invalid_previous_archive):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(valid_primary_invalid_previous_archive))

	# Deterministic on-disk snapshots of each durable write boundary. These model
	# process interruption states; they do not claim to simulate hardware power loss.
	var boundary_path: String = "user://tests/production_surface_world_write_boundary_run673.save"
	var boundary_origin: Vector3 = world.player.global_position
	var boundary_old_position: Vector3 = boundary_origin + Vector3(1.0, 0.0, 0.0)
	var boundary_new_position: Vector3 = boundary_origin + Vector3(2.0, 0.0, 0.0)
	world.player.global_position = boundary_old_position
	var boundary_old_save: Dictionary = world.call("save_game", boundary_path)
	var boundary_old_text: String = FileAccess.get_file_as_string(boundary_path)
	world.player.global_position = boundary_new_position
	var boundary_new_save: Dictionary = world.call("save_game", boundary_path)
	var boundary_new_text: String = FileAccess.get_file_as_string(boundary_path)
	_expect(bool(boundary_old_save.get("ok", false)) and bool(boundary_new_save.get("ok", false)) and not boundary_old_text.is_empty() and not boundary_new_text.is_empty() and boundary_old_text != boundary_new_text, "write-boundary fixture creates two distinct validated generations")

	# Boundary A: new .tmp exists, while the old primary is still authoritative.
	_expect(_write_text_fixture(boundary_path, boundary_old_text), "write-boundary A restores the old primary snapshot")
	_expect(_write_text_fixture(boundary_path + ".tmp", boundary_new_text), "write-boundary A leaves a complete unpromoted temp snapshot")
	world.player.global_position = boundary_origin + Vector3(3.0, 0.0, 0.0)
	var boundary_a_load: Dictionary = world.call("load_game", boundary_path)
	_expect(bool(boundary_a_load.get("ok", false)) and world.player.global_position.is_equal_approx(boundary_old_position), "boundary A keeps the old primary when only a new temp exists")
	_expect(FileAccess.file_exists(boundary_path + ".tmp"), "boundary A leaves unpromoted temp available for later writer cleanup")

	# Boundary B: old primary has moved to .previous; new temp is not promoted.
	_expect(_write_text_fixture(boundary_path, boundary_old_text), "write-boundary B prepares the last known-good primary")
	_expect(_write_text_fixture(boundary_path + ".previous", boundary_old_text), "write-boundary B stages the last known-good .previous file")
	_expect(_write_text_fixture(boundary_path + ".tmp", "{ \"format_id\": \"2126.surface_world\", \"payload\": "), "write-boundary B leaves a truncated, invalid temp snapshot")
	if FileAccess.file_exists(boundary_path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(boundary_path))
	world.player.global_position = boundary_origin + Vector3(4.0, 0.0, 0.0)
	var boundary_b_load: Dictionary = world.call("load_game", boundary_path)
	_expect(bool(boundary_b_load.get("ok", false)) and world.player.global_position.is_equal_approx(boundary_old_position), "boundary B restores the staged previous primary")
	_expect(str(boundary_b_load.get("interrupted_write_recovery", {}).get("phase", "")) == "previous_primary_restored", "boundary B reports previous-primary recovery")
	_expect(FileAccess.file_exists(boundary_path + ".tmp"), "boundary B preserves the truncated temp for diagnosis while restoring the valid previous primary")
	var boundary_b_resave: Dictionary = world.call("save_game", boundary_path)
	_expect(bool(boundary_b_resave.get("ok", false)), "a subsequent production save succeeds with the diagnostic truncated temp present")
	_expect(FileAccess.file_exists(boundary_path) and not FileAccess.file_exists(boundary_path + ".tmp"), "successful save replaces the stale truncated temp with a verified primary and removes the temp path")
	var boundary_b_reload: Dictionary = world.call("load_game", boundary_path)
	_expect(bool(boundary_b_reload.get("ok", false)) and world.player.global_position.is_equal_approx(boundary_old_position), "the primary written after truncated-temp recovery remains loadable with the restored player state")
	_expect(FileAccess.file_exists(boundary_path + ".bak"), "follow-up save preserves the recovered primary as a backup")
	var boundary_b_corrupt_primary: FileAccess = FileAccess.open(boundary_path, FileAccess.WRITE)
	_expect(boundary_b_corrupt_primary != null, "follow-up backup regression opens the new primary for corruption injection")
	if boundary_b_corrupt_primary != null:
		boundary_b_corrupt_primary.store_string("{ invalid follow-up primary")
		boundary_b_corrupt_primary.flush()
		boundary_b_corrupt_primary.close()
	var boundary_b_backup_live_position: Vector3 = boundary_old_position + Vector3(8.0, 0.0, 0.0)
	world.player.global_position = boundary_b_backup_live_position
	var boundary_b_backup_load: Dictionary = world.call("load_game", boundary_path)
	_expect(bool(boundary_b_backup_load.get("ok", false)) and world.player.global_position.is_equal_approx(boundary_old_position), "backup created by the follow-up save restores the recovered player state after primary corruption")
	_expect(bool(boundary_b_backup_load.get("recovered_from_backup", false)), "follow-up load explicitly reports recovery from the backup sidecar")
	var boundary_b_backup_recovery: Dictionary = boundary_b_backup_load.get("backup_recovery", {})
	_expect(str(boundary_b_backup_recovery.get("phase", "")) == "backup_promoted", "follow-up load reports the verified backup promotion phase")
	var boundary_b_corrupt_archive: String = str(boundary_b_backup_recovery.get("archive_path", ""))
	_expect(not boundary_b_corrupt_archive.is_empty() and FileAccess.file_exists(boundary_b_corrupt_archive), "corrupt follow-up primary is preserved in its diagnostic archive")
	if not boundary_b_corrupt_archive.is_empty() and FileAccess.file_exists(boundary_b_corrupt_archive):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(boundary_b_corrupt_archive))


	# Boundary C: new primary was promoted, but the old primary remains staged.
	_expect(_write_text_fixture(boundary_path, boundary_new_text), "write-boundary C promotes the new primary snapshot")
	_expect(_write_text_fixture(boundary_path + ".previous", boundary_old_text), "write-boundary C leaves the old generation staged")
	world.player.global_position = boundary_origin + Vector3(5.0, 0.0, 0.0)
	var boundary_c_load: Dictionary = world.call("load_game", boundary_path)
	_expect(bool(boundary_c_load.get("ok", false)) and world.player.global_position.is_equal_approx(boundary_new_position), "boundary C keeps the already-promoted new primary")
	_expect(not FileAccess.file_exists(boundary_path + ".previous"), "boundary C removes the redundant valid previous snapshot")
	for suffix in ["", ".bak", ".tmp", ".bak.tmp", ".previous", ".restore.tmp"]:
		var boundary_cleanup_path: String = boundary_path + suffix
		if FileAccess.file_exists(boundary_cleanup_path):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(boundary_cleanup_path))


	# Directly exercise promote_backup() rename failure after the corrupt Primary is archived.
	# The first case must roll the original artifact back; the second must report recovery_required
	# and preserve the archive when that rollback also fails.
	var backup_promotion_path: String = "user://tests/production_surface_world_backup_promotion_rollback_run697.save"
	var backup_promotion_validator: Callable = Callable(world, "_validate_saved_payload_for_store")
	for suffix in ["", ".bak", ".tmp", ".bak.tmp", ".previous", ".restore.tmp"]:
		var stale_backup_promotion_path: String = backup_promotion_path + suffix
		if FileAccess.file_exists(stale_backup_promotion_path):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(stale_backup_promotion_path))
	var backup_promotion_first: Dictionary = world.call("save_game", backup_promotion_path)
	_expect(bool(backup_promotion_first.get("ok", false)), "backup-promotion rollback fixture writes its first valid generation")
	world.player.global_position += Vector3(3.0, 0.0, 0.0)
	var backup_promotion_second: Dictionary = world.call("save_game", backup_promotion_path)
	_expect(bool(backup_promotion_second.get("ok", false)) and FileAccess.file_exists(backup_promotion_path + ".bak"), "backup-promotion rollback fixture creates a verified backup")
	_expect(_write_text_fixture(backup_promotion_path, "{ invalid primary before backup promotion"), "backup-promotion rollback fixture corrupts only the primary")
	_backup_promotion_target = ProjectSettings.globalize_path(backup_promotion_path)
	_backup_promotion_fail_rollback = false
	_backup_promotion_failure_seen = false
	var backup_promotion_rollback_report: Dictionary = SaveStoreScript.promote_backup(backup_promotion_path, backup_promotion_validator, Callable(self, "_rename_fail_backup_promotion"))
	var backup_promotion_archive: String = str(backup_promotion_rollback_report.get("archive_path", ""))
	_expect(not bool(backup_promotion_rollback_report.get("ok", false)) and str(backup_promotion_rollback_report.get("phase", "")) == "backup_promote", "backup promotion failure is reported after corrupt-primary archival")
	_expect(int(backup_promotion_rollback_report.get("error", OK)) != OK and not bool(backup_promotion_rollback_report.get("recovery_required", true)), "successful corrupt-primary rollback reports promotion error without an outstanding recovery barrier")
	_expect(int(backup_promotion_rollback_report.get("rollback_error", ERR_UNAVAILABLE)) == OK, "successful corrupt-primary rollback reports an OK rollback result")
	_expect(FileAccess.file_exists(backup_promotion_path) and FileAccess.get_file_as_string(backup_promotion_path) == "{ invalid primary before backup promotion", "successful rollback restores the exact corrupt primary bytes")
	_expect(not backup_promotion_archive.is_empty() and not FileAccess.file_exists(backup_promotion_archive), "successful rollback consumes the temporary diagnostic archive back into Primary")
	_expect(FileAccess.file_exists(backup_promotion_path + ".bak") and not FileAccess.file_exists(backup_promotion_path + ".restore.tmp"), "failed promotion preserves the valid backup and cleans the restore temp")
	for suffix in ["", ".bak", ".tmp", ".bak.tmp", ".previous", ".restore.tmp"]:
		var rollback_cleanup_path: String = backup_promotion_path + suffix
		if FileAccess.file_exists(rollback_cleanup_path):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(rollback_cleanup_path))

	var backup_double_failure_path: String = "user://tests/production_surface_world_backup_promotion_double_failure_run697.save"
	for suffix in ["", ".bak", ".tmp", ".bak.tmp", ".previous", ".restore.tmp"]:
		var stale_double_failure_path: String = backup_double_failure_path + suffix
		if FileAccess.file_exists(stale_double_failure_path):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(stale_double_failure_path))
	var double_failure_first: Dictionary = world.call("save_game", backup_double_failure_path)
	_expect(bool(double_failure_first.get("ok", false)), "double-failure fixture writes its first valid generation")
	world.player.global_position += Vector3(3.0, 0.0, 0.0)
	var double_failure_second: Dictionary = world.call("save_game", backup_double_failure_path)
	_expect(bool(double_failure_second.get("ok", false)) and FileAccess.file_exists(backup_double_failure_path + ".bak"), "double-failure fixture creates a verified backup")
	_expect(_write_text_fixture(backup_double_failure_path, "{ invalid primary before double failure"), "double-failure fixture corrupts only the primary")
	_backup_promotion_target = ProjectSettings.globalize_path(backup_double_failure_path)
	_backup_promotion_fail_rollback = true
	_backup_promotion_failure_seen = false
	var backup_double_failure_report: Dictionary = SaveStoreScript.promote_backup(backup_double_failure_path, backup_promotion_validator, Callable(self, "_rename_fail_backup_promotion"))
	var backup_double_failure_archive: String = str(backup_double_failure_report.get("archive_path", ""))
	_expect(not bool(backup_double_failure_report.get("ok", false)) and str(backup_double_failure_report.get("phase", "")) == "backup_promote", "double failure reports the backup-promotion failure")
	_expect(bool(backup_double_failure_report.get("recovery_required", false)) and int(backup_double_failure_report.get("rollback_error", OK)) != OK, "double failure exposes the failed rollback and retains recovery_required")
	_expect(not FileAccess.file_exists(backup_double_failure_path) and not backup_double_failure_archive.is_empty() and FileAccess.file_exists(backup_double_failure_archive), "double failure preserves the archived corrupt primary while Primary remains absent")
	_expect(FileAccess.file_exists(backup_double_failure_path + ".bak") and not FileAccess.file_exists(backup_double_failure_path + ".restore.tmp"), "double failure preserves the validated backup and removes the failed restore temp")
	_backup_promotion_fail_rollback = false
	_backup_promotion_failure_seen = false
	var backup_double_failure_retry: Dictionary = SaveStoreScript.promote_backup(backup_double_failure_path, backup_promotion_validator)
	_expect(bool(backup_double_failure_retry.get("ok", false)) and str(backup_double_failure_retry.get("phase", "")) == "backup_promoted", "retry promotes the validated backup after the injected rollback obstruction is removed")
	var backup_double_failure_verified: Dictionary = SaveStoreScript.read_valid_file(backup_double_failure_path, backup_promotion_validator)
	_expect(bool(backup_double_failure_verified.get("ok", false)) and FileAccess.file_exists(backup_double_failure_archive), "retry restores a valid Primary without deleting the preserved corrupt archive")
	for suffix in ["", ".bak", ".tmp", ".bak.tmp", ".previous", ".restore.tmp"]:
		var double_failure_cleanup_path: String = backup_double_failure_path + suffix
		if FileAccess.file_exists(double_failure_cleanup_path):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(double_failure_cleanup_path))
	if not backup_double_failure_archive.is_empty() and FileAccess.file_exists(backup_double_failure_archive):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(backup_double_failure_archive))
	_backup_promotion_target = ""
	_backup_promotion_fail_rollback = false
	_backup_promotion_failure_seen = false

	var restart_path: String = "user://tests/production_surface_world_fresh_process_run670.save"
	var project_root: String = ProjectSettings.globalize_path("res://")
	var executable: String = OS.get_executable_path()
	var writer_output: Array = []
	var writer_exit: int = OS.execute(executable, ["--headless", "--path", project_root, "--script", "res://tests/save_restart_process.gd", "--", "writer", restart_path], writer_output, true)
	_expect(writer_exit == 0 and str(writer_output).contains("SAVE_RESTART_WRITER_OK"), "separate writer process creates a persistent world save; exit=" + str(writer_exit) + " output=" + str(writer_output))
	var reader_output: Array = []
	var reader_exit: int = OS.execute(executable, ["--headless", "--path", project_root, "--script", "res://tests/save_restart_process.gd", "--", "reader", restart_path], reader_output, true)
	_expect(reader_exit == 0 and str(reader_output).contains("SAVE_RESTART_READER_OK"), "separate reader process restores the saved player and 80 world objects; exit=" + str(reader_exit) + " output=" + str(reader_output))

	# Exercise the real SaveStore replacement sequence with a deterministic child-process stop.
	# The child pauses inside the injected rename callback after primary -> .previous,
	# but before .tmp -> primary. The parent kills it only after the closed marker appears.
	var interruption_path: String = "user://tests/production_surface_world_forced_interruption_run681.save"
	var interruption_marker: String = "user://tests/production_surface_world_forced_interruption_run681.marker"
	for suffix in ["", ".bak", ".tmp", ".bak.tmp", ".previous", ".restore.tmp"]:
		var stale_interruption_path: String = interruption_path + suffix
		if FileAccess.file_exists(stale_interruption_path):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(stale_interruption_path))
	if FileAccess.file_exists(interruption_marker):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(interruption_marker))
	var baseline_output: Array = []
	var baseline_exit: int = OS.execute(executable, ["--headless", "--path", project_root, "--script", "res://tests/save_restart_process.gd", "--", "store_baseline", interruption_path], baseline_output, true)
	_expect(baseline_exit == 0 and str(baseline_output).contains("SAVE_STORE_BASELINE_OK"), "SaveStore interruption fixture creates a valid generation-1 primary in a separate process")
	var interruption_pid: int = -1
	if baseline_exit == 0:
		interruption_pid = OS.create_process(executable, ["--headless", "--path", project_root, "--script", "res://tests/save_restart_process.gd", "--", "store_interrupted_writer", interruption_path, interruption_marker])
	_expect(interruption_pid > 0, "SaveStore interrupted writer child process starts")
	var interruption_marker_found: bool = false
	if interruption_pid > 0:
		for attempt in range(500):
			if FileAccess.file_exists(interruption_marker):
				interruption_marker_found = true
				break
			if not OS.is_process_running(interruption_pid):
				break
			await create_timer(0.01).timeout
	_expect(interruption_marker_found, "child reaches the exact primary-staged-before-promotion boundary")
	var interruption_kill_ok: bool = false
	if interruption_pid > 0 and OS.is_process_running(interruption_pid):
		interruption_kill_ok = OS.kill(interruption_pid) == OK
	_expect(interruption_kill_ok, "parent forcibly terminates the paused writer after its stage marker is closed")
	var interruption_writer_stopped: bool = interruption_pid > 0 and not OS.is_process_running(interruption_pid)
	if interruption_pid > 0 and not interruption_writer_stopped:
		# Retry termination before touching shared fixture files; never race a live writer.
		OS.kill(interruption_pid)
		for attempt in range(500):
			if not OS.is_process_running(interruption_pid):
				interruption_writer_stopped = true
				break
			await create_timer(0.01).timeout
	_expect(interruption_writer_stopped, "interrupted writer is confirmed stopped before recovery or fixture cleanup")
	if interruption_marker_found and interruption_writer_stopped:
		_expect(not FileAccess.file_exists(interruption_path) and FileAccess.file_exists(interruption_path + ".previous") and FileAccess.file_exists(interruption_path + ".tmp"), "forced termination leaves the expected staged-primary and complete-temp filesystem state")
		var recovery_output: Array = []
		var recovery_exit: int = OS.execute(executable, ["--headless", "--path", project_root, "--script", "res://tests/save_restart_process.gd", "--", "store_recovery_reader", interruption_path], recovery_output, true)
		_expect(recovery_exit == 0 and str(recovery_output).contains("SAVE_STORE_RECOVERY_READER_OK"), "fresh recovery process restores the last known-good generation after forced writer termination; exit=" + str(recovery_exit) + " output=" + str(recovery_output))
	elif not interruption_marker_found:
		_expect(false, "fresh recovery process is not run because the child never reached the deterministic interruption boundary")
	else:
		_expect(false, "fresh recovery process is not run while the interrupted writer may still be alive")
	# Do not remove files that a still-running child could still own or mutate.
	if interruption_writer_stopped:
		for suffix in ["", ".bak", ".tmp", ".bak.tmp", ".previous", ".restore.tmp"]:
			var interruption_cleanup_path: String = interruption_path + suffix
			if FileAccess.file_exists(interruption_cleanup_path):
				DirAccess.remove_absolute(ProjectSettings.globalize_path(interruption_cleanup_path))
		if FileAccess.file_exists(interruption_marker):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(interruption_marker))

	# Interrupt after .tmp -> primary has completed, but before the writer cleans .previous.
	# A fresh process must keep generation 2 and safely remove the redundant generation-1 previous file.
	var promoted_path: String = "user://tests/production_surface_world_post_promotion_interruption_run683.save"
	var promoted_marker: String = "user://tests/production_surface_world_post_promotion_interruption_run683.marker"
	for suffix in ["", ".bak", ".tmp", ".bak.tmp", ".previous", ".restore.tmp"]:
		var stale_promoted_path: String = promoted_path + suffix
		if FileAccess.file_exists(stale_promoted_path):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(stale_promoted_path))
	if FileAccess.file_exists(promoted_marker):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(promoted_marker))
	var promoted_baseline_output: Array = []
	var promoted_baseline_exit: int = OS.execute(executable, ["--headless", "--path", project_root, "--script", "res://tests/save_restart_process.gd", "--", "store_baseline", promoted_path], promoted_baseline_output, true)
	_expect(promoted_baseline_exit == 0 and str(promoted_baseline_output).contains("SAVE_STORE_BASELINE_OK"), "post-promotion interruption fixture creates a valid generation-1 primary")
	var promoted_writer_pid: int = -1
	if promoted_baseline_exit == 0:
		promoted_writer_pid = OS.create_process(executable, ["--headless", "--path", project_root, "--script", "res://tests/save_restart_process.gd", "--", "store_post_promotion_writer", promoted_path, promoted_marker])
	_expect(promoted_writer_pid > 0, "post-promotion interrupted writer child process starts")
	var promoted_marker_found: bool = false
	if promoted_writer_pid > 0:
		for attempt in range(500):
			if FileAccess.file_exists(promoted_marker):
				promoted_marker_found = true
				break
			if not OS.is_process_running(promoted_writer_pid):
				break
			await create_timer(0.01).timeout
	_expect(promoted_marker_found, "child reaches the promoted-primary-before-previous-cleanup boundary")
	var promoted_kill_ok: bool = false
	if promoted_writer_pid > 0 and OS.is_process_running(promoted_writer_pid):
		promoted_kill_ok = OS.kill(promoted_writer_pid) == OK
	_expect(promoted_kill_ok, "parent terminates writer after the new primary has been promoted")
	var promoted_writer_stopped: bool = promoted_writer_pid > 0 and not OS.is_process_running(promoted_writer_pid)
	if promoted_writer_pid > 0 and not promoted_writer_stopped:
		OS.kill(promoted_writer_pid)
		for attempt in range(500):
			if not OS.is_process_running(promoted_writer_pid):
				promoted_writer_stopped = true
				break
			await create_timer(0.01).timeout
	_expect(promoted_writer_stopped, "post-promotion writer is confirmed stopped before recovery or cleanup")
	if promoted_marker_found and promoted_writer_stopped:
		_expect(FileAccess.file_exists(promoted_path) and FileAccess.file_exists(promoted_path + ".previous") and not FileAccess.file_exists(promoted_path + ".tmp"), "forced termination leaves a valid promoted primary and previous snapshot")
		var promoted_recovery_output: Array = []
		var promoted_recovery_exit: int = OS.execute(executable, ["--headless", "--path", project_root, "--script", "res://tests/save_restart_process.gd", "--", "store_post_promotion_reader", promoted_path], promoted_recovery_output, true)
		_expect(promoted_recovery_exit == 0 and str(promoted_recovery_output).contains("SAVE_STORE_POST_PROMOTION_RECOVERY_OK"), "fresh reader keeps generation 2 and cleans redundant previous snapshot; exit=" + str(promoted_recovery_exit) + " output=" + str(promoted_recovery_output))
	elif not promoted_marker_found:
		_expect(false, "post-promotion recovery is skipped because writer never reached the promotion boundary")
	else:
		_expect(false, "post-promotion recovery is skipped while writer may still be alive")
	if promoted_writer_stopped:
		for suffix in ["", ".bak", ".tmp", ".bak.tmp", ".previous", ".restore.tmp"]:
			var promoted_cleanup_path: String = promoted_path + suffix
			if FileAccess.file_exists(promoted_cleanup_path):
				DirAccess.remove_absolute(ProjectSettings.globalize_path(promoted_cleanup_path))
		if FileAccess.file_exists(promoted_marker):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(promoted_marker))

	for suffix in ["", ".bak", ".tmp", ".bak.tmp", ".previous", ".restore.tmp"]:
		var restart_cleanup_path: String = restart_path + suffix
		if FileAccess.file_exists(restart_cleanup_path):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(restart_cleanup_path))
	_finish(0 if failures.is_empty() else 1)

func _probe_vector3_json_round_trip_matrix() -> void:
	# Diagnostic matrix only: preserve source Vector3 float32 components and
	# compare canonical JSON before/after the same parse boundary used by SaveStore.
	var vectors: Array[Vector3] = [
		Vector3(0.1, -0.1, 0.3),
		Vector3(5.5, 0.9555555582046509, 8.199999809265137),
		Vector3(-123.4567, 16777216.0, 0.0000001),
		Vector3(1.0 / 3.0, -1.0 / 3.0, 1000000.25)
	]
	for index in range(vectors.size()):
		var vector_value: Vector3 = vectors[index]
		var source_payload: Dictionary = {
			"player_position": [vector_value.x, vector_value.y, vector_value.z]
		}
		var before_text: String = JSON.stringify(source_payload, "", true, true)
		var parsed_payload: Variant = JSON.parse_string(before_text)
		var after_text: String = JSON.stringify(parsed_payload, "", true, true)
		var parsed_position: Variant = parsed_payload.get("player_position", null) if parsed_payload is Dictionary else null
		var component_bytes: String = var_to_bytes(vector_value).hex_encode()
		var axis_names: Array[String] = ["x", "y", "z"]
		if parsed_position is Array and parsed_position.size() == 3:
			for axis in range(3):
				var source_component: float = vector_value[axis]
				var parsed_component: Variant = parsed_position[axis]
				var source_token: String = JSON.stringify({"v": source_component}, "", true, true)
				var parsed_token: String = JSON.stringify({"v": parsed_component}, "", true, true)
				var reconstructed_component: float = float(parsed_component)
				var reconstructed_vector_component: float = Vector3(reconstructed_component, 0.0, 0.0).x
				var source_bytes: PackedByteArray = var_to_bytes(source_component)
				var parsed_bytes: PackedByteArray = var_to_bytes(parsed_component)
				var reconstructed_bytes: PackedByteArray = var_to_bytes(reconstructed_vector_component)
				print("SAVE_FLOAT32_COMPONENT|case=", index,
					"|axis=", axis_names[axis],
					"|engine=", Engine.get_version_info().get("string", "unknown"),
					"|source_token=", source_token,
					"|parsed_token=", parsed_token,
					"|source_value=", source_component,
					"|parsed_value=", parsed_component,
					"|value_equal=", source_component == parsed_component,
					"|source_bytes=", source_bytes.hex_encode(),
					"|parsed_bytes=", parsed_bytes.hex_encode(),
					"|reconstructed_value=", reconstructed_vector_component,
					"|reconstructed_bytes=", reconstructed_bytes.hex_encode(),
					"|reconstructed_equal=", source_component == reconstructed_vector_component)
				_expect(reconstructed_bytes == source_bytes, "float32 reconstruction restores source bits for case " + str(index) + " axis " + axis_names[axis])
		print("SAVE_FLOAT32_MATRIX|case=", index, "|engine=", Engine.get_version_info().get("string", "unknown"), "|vector_bytes=", component_bytes, "|before_sha=", before_text.sha256_text(), "|after_sha=", after_text.sha256_text(), "|equal=", before_text == after_text, "|parsed_array=", parsed_position)
	var plain_control: Dictionary = {"value": 0.9555555582046508}
	var plain_before: String = JSON.stringify(plain_control, "", true, true)
	var plain_parsed: Variant = JSON.parse_string(plain_before)
	var plain_after: String = JSON.stringify(plain_parsed, "", true, true)
	print("SAVE_FLOAT32_MATRIX_CONTROL|plain_fraction|before_sha=", plain_before.sha256_text(), "|after_sha=", plain_after.sha256_text(), "|equal=", plain_before == plain_after)

func _probe_json_float_round_trip(label: String, value: Variant) -> void:
	var source: Dictionary = {"value": value}
	var before_text: String = JSON.stringify(source, "", true, true)
	var parsed: Variant = JSON.parse_string(before_text)
	var after_text: String = JSON.stringify(parsed, "", true, true)
	var parsed_value: Variant = parsed.get("value") if parsed is Dictionary else null
	var value_equal: bool = value == parsed_value
	var encoded_source: PackedByteArray = var_to_bytes(value)
	var encoded_parsed: PackedByteArray = var_to_bytes(parsed_value)
	print("SAVE_FLOAT_PROBE|", label, "|source_type=", type_string(typeof(value)), "|parsed_type=", type_string(typeof(parsed_value)), "|value_equal=", value_equal, "|variant_bytes_equal=", encoded_source == encoded_parsed, "|source_bytes=", encoded_source.hex_encode(), "|parsed_bytes=", encoded_parsed.hex_encode(), "|before=", before_text, "|after=", after_text, "|text_equal=", before_text == after_text)

func _inventory_count(item_id: String) -> int:
	var payload: Dictionary = world.inventory_bridge.call("serialize_inventory")
	var counts: Dictionary = payload.get("inventory", {})
	return int(counts.get(item_id, 0))

func _write_text_fixture(path: String, value: String) -> bool:
	var file: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return false
	file.store_string(value)
	file.flush()
	var write_error: int = file.get_error()
	file.close()
	return write_error == OK


func _rename_fail_backup_promotion(source_path: String, destination_path: String) -> int:
	if destination_path == _backup_promotion_target and source_path == _backup_promotion_target + ".restore.tmp" and not _backup_promotion_failure_seen:
		_backup_promotion_failure_seen = true
		return ERR_CANT_CREATE
	if _backup_promotion_fail_rollback and destination_path == _backup_promotion_target and source_path.contains(".corrupt."):
		return ERR_CANT_CREATE
	return DirAccess.rename_absolute(source_path, destination_path)

func _expect(condition: bool, message: String) -> void:
	if condition:
		print("PASS: " + message)
	else:
		failures.append(message)
		push_error("FAIL: " + message)

func _finish(exit_code: int) -> void:
	if is_instance_valid(world):
		world.queue_free()
	await process_frame
	if exit_code == 0 and failures.is_empty():
		print("Production surface world integration tests passed.")
		quit(0)
	else:
		for failure in failures:
			push_error("FAILED: " + failure)
		quit(1)
