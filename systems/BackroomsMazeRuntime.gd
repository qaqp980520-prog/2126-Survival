extends Node3D

## Production, deterministic Backrooms maze window.
## Geometry is streamed around the shared SurfaceWorld player; entity selection
## comes from BackroomsEntityDirector and remains deterministic per cell.
const EntityDirector = preload("res://systems/BackroomsEntityDirector.gd")
const CarpetTexture = preload("res://assets/textures/backrooms_carpet.svg")
const WallpaperTexture = preload("res://assets/textures/backrooms_wallpaper.svg")

const CELL_SIZE: float = 8.0
const WALL_HEIGHT: float = 3.4
const STREAM_RADIUS: int = 2
const HASH_MODULUS: int = 2147483647

var level_id: String = ""
var layout_seed: int = 0
var _configured: bool = false
var _runtime_active: bool = false
var _loaded_cells: Dictionary = {}
var _floor_material: StandardMaterial3D
var _wall_material: StandardMaterial3D

func configure(candidate_level: String, candidate_seed: int, spawn_position: Vector3) -> bool:
	if not EntityDirector.LEVEL_ENTITY_RULES.has(candidate_level):
		return false
	if candidate_seed < 0 or candidate_seed > 2147483647 or not _is_finite_vector3(spawn_position):
		return false
	level_id = candidate_level
	layout_seed = candidate_seed
	_prepare_materials()
	_configured = true
	_runtime_active = false
	visible = false
	if not update_player_position(spawn_position, true):
		clear_runtime()
		return false
	set_runtime_active(false)
	return true

func update_player_position(world_position: Vector3, force: bool = false) -> bool:
	if not _configured or not _is_finite_vector3(world_position):
		return false
	if force:
		_clear_cell_roots_for_rebuild()
	var center := _maze_cell_for_position(to_local(world_position))
	var needed: Dictionary = {}
	for z in range(center.y - STREAM_RADIUS, center.y + STREAM_RADIUS + 1):
		for x in range(center.x - STREAM_RADIUS, center.x + STREAM_RADIUS + 1):
			var cell := Vector2i(x, z)
			needed[cell] = true
			if force or not _loaded_cells.has(cell):
				_create_cell(cell)
	for key in _loaded_cells.keys():
		if needed.has(key):
			continue
		var old_cell: Node = _loaded_cells[key]
		if is_instance_valid(old_cell):
			_set_collision_enabled(old_cell, false)
			old_cell.queue_free()
		_loaded_cells.erase(key)
	return true

func _clear_cell_roots_for_rebuild() -> void:
	# A forced rebuild must retire every current root before the dictionary is
	# repopulated; otherwise overwritten entries leave orphaned cell nodes.
	for child in get_children():
		if not is_instance_valid(child):
			continue
		_set_collision_enabled(child, false)
		child.name = str(child.name) + "_retiring"
		child.queue_free()
	_loaded_cells.clear()

func set_runtime_active(active: bool) -> void:
	_runtime_active = active
	visible = active
	_set_collision_enabled(self, active)

func is_runtime_active() -> bool:
	return _runtime_active

func get_level_id() -> String:
	return level_id

func get_loaded_cell_count() -> int:
	return _loaded_cells.size()

func get_spawned_entity_ids() -> Array[String]:
	var result: Array[String] = []
	for cell_root_value in _loaded_cells.values():
		var cell_root: Node3D = cell_root_value as Node3D
		if cell_root == null or not is_instance_valid(cell_root):
			continue
		for child in cell_root.get_children():
			if child is Node3D and child.has_meta("backrooms_entity_id"):
				result.append(str(child.get_meta("backrooms_entity_id")))
	return result

func clear_runtime() -> void:
	for child in get_children():
		if is_instance_valid(child):
			child.queue_free()
	_loaded_cells.clear()
	_configured = false
	_runtime_active = false
	visible = false

func _prepare_materials() -> void:
	var floor_color := Color(0.57, 0.51, 0.31)
	match level_id:
		"Level 1":
			floor_color = Color(0.24, 0.27, 0.28)
		"Level 2":
			floor_color = Color(0.28, 0.16, 0.12)
		"Level 3":
			floor_color = Color(0.12, 0.19, 0.27)
		"Level 4":
			floor_color = Color(0.34, 0.36, 0.30)
		"Level 5":
			floor_color = Color(0.31, 0.25, 0.20)
	_floor_material = StandardMaterial3D.new()
	_floor_material.albedo_color = floor_color
	_floor_material.albedo_texture = CarpetTexture
	_floor_material.roughness = 1.0
	_floor_material.uv1_triplanar = false
	_wall_material = StandardMaterial3D.new()
	_wall_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_wall_material.albedo_color = Color.WHITE
	_wall_material.albedo_texture = WallpaperTexture
	_wall_material.roughness = 1.0
	_wall_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	_wall_material.uv1_triplanar = false
	_wall_material.uv1_scale = Vector3.ONE

func _create_cell(cell: Vector2i) -> void:
	var root := Node3D.new()
	root.name = "BackroomsCell_%d_%d" % [cell.x, cell.y]
	root.position = Vector3(cell.x * CELL_SIZE, 0.0, cell.y * CELL_SIZE)
	add_child(root)
	_loaded_cells[cell] = root
	_add_static_box(root, "Floor", Vector3(0.0, -0.12, 0.0), Vector3(CELL_SIZE, 0.24, CELL_SIZE), _floor_material, true)
	var ceiling_material := StandardMaterial3D.new()
	ceiling_material.albedo_color = Color(0.92, 0.88, 0.68)
	ceiling_material.emission_enabled = true
	ceiling_material.emission = Color(0.18, 0.15, 0.08)
	ceiling_material.emission_energy_multiplier = 0.45
	if not _is_headless():
		_add_static_box(root, "Ceiling", Vector3(0.0, WALL_HEIGHT + 0.18, 0.0), Vector3(CELL_SIZE, 0.28, CELL_SIZE), ceiling_material, false)
	var north_open := _edge_is_open(cell, Vector2i(0, -1))
	var west_open := _edge_is_open(cell, Vector2i(-1, 0))
	if not north_open:
		_add_static_box(root, "NorthWall", Vector3(0.0, WALL_HEIGHT * 0.5, -CELL_SIZE * 0.5), Vector3(CELL_SIZE, WALL_HEIGHT, 0.22), _wall_material, true)
	if not west_open:
		_add_static_box(root, "WestWall", Vector3(-CELL_SIZE * 0.5, WALL_HEIGHT * 0.5, 0.0), Vector3(0.22, WALL_HEIGHT, CELL_SIZE), _wall_material, true)
	var partition_style := _hash_value(cell.x, cell.y, 29) % 3
	if partition_style == 0:
		var offset_z := -0.7 if _hash_value(cell.x, cell.y, 30) % 2 == 0 else 0.7
		_add_static_box(root, "InteriorBaffle", Vector3(0.0, WALL_HEIGHT * 0.5, offset_z), Vector3(CELL_SIZE - 2.2, WALL_HEIGHT, 0.18), _wall_material, true)
	elif partition_style == 1:
		var offset_x := -0.7 if _hash_value(cell.x, cell.y, 31) % 2 == 0 else 0.7
		_add_static_box(root, "InteriorBaffle", Vector3(offset_x, WALL_HEIGHT * 0.5, 0.0), Vector3(0.18, WALL_HEIGHT, CELL_SIZE - 2.2), _wall_material, true)
	if _hash_value(cell.x, cell.y, 71) % 3 == 0 and not _is_headless():
		var panel_material := StandardMaterial3D.new()
		panel_material.albedo_color = Color(1.0, 0.96, 0.78)
		panel_material.emission_enabled = true
		panel_material.emission = Color(1.0, 0.82, 0.48)
		panel_material.emission_energy_multiplier = 1.35
		_add_static_box(root, "CeilingLightPanel", Vector3(0.0, WALL_HEIGHT + 0.025, 0.0), Vector3(1.8, 0.045, 0.7), panel_material, false)
		var light := OmniLight3D.new()
		light.name = "BackroomsCeilingLight"
		light.position = Vector3(0.0, WALL_HEIGHT - 0.2, 0.0)
		light.light_color = Color(1.0, 0.88, 0.65)
		light.light_energy = 1.35
		light.omni_range = 9.5
		light.shadow_enabled = false
		root.add_child(light)
	_spawn_entity_visuals(root, cell, north_open)
	_set_collision_enabled(root, _runtime_active)

func _spawn_entity_visuals(cell_root: Node3D, cell: Vector2i, north_open: bool) -> void:
	if cell == Vector2i.ZERO:
		return
	for entity_id in EntityDirector.get_cell_spawns(level_id, cell):
		if entity_id == "window" and north_open:
			continue
		var entity_root := Node3D.new()
		entity_root.name = "Entity_" + entity_id
		entity_root.set_meta("backrooms_entity_id", entity_id)
		entity_root.set_meta("spawn_cell", cell)
		if _is_headless():
			cell_root.add_child(entity_root)
			continue
		var mesh_instance := MeshInstance3D.new()
		var mesh: PrimitiveMesh = SphereMesh.new()
		var material := StandardMaterial3D.new()
		material.roughness = 0.9
		var offset_x := float(_hash_value(cell.x, cell.y, 910 + entity_id.length()) % 5 - 2) * 0.48
		var offset_z := float(_hash_value(cell.x, cell.y, 920 + entity_id.length()) % 5 - 2) * 0.48
		match entity_id:
			"window":
				var window_mesh := BoxMesh.new()
				window_mesh.size = Vector3(1.35, 1.45, 0.08)
				mesh = window_mesh
				material.albedo_color = Color(0.008, 0.012, 0.014)
				entity_root.position = Vector3(0.0, 1.85, -CELL_SIZE * 0.5 + 0.3)
			"smiler":
				var smiler_mesh := SphereMesh.new()
				smiler_mesh.radius = 0.42
				smiler_mesh.height = 0.84
				mesh = smiler_mesh
				material.albedo_color = Color(0.002, 0.002, 0.004)
				material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
				entity_root.position = Vector3(offset_x, 1.55, offset_z)
			"hound":
				var hound_mesh := CapsuleMesh.new()
				hound_mesh.radius = 0.28
				hound_mesh.height = 1.05
				mesh = hound_mesh
				material.albedo_color = Color(0.055, 0.035, 0.03)
				entity_root.position = Vector3(offset_x, 0.52, offset_z)
			"skin_stealer", "faceling", "duller":
				var humanoid_mesh := CapsuleMesh.new()
				humanoid_mesh.radius = 0.24
				humanoid_mesh.height = 1.7
				mesh = humanoid_mesh
				material.albedo_color = Color(0.28, 0.19, 0.16) if entity_id == "skin_stealer" else Color(0.35, 0.36, 0.34)
				entity_root.position = Vector3(offset_x, 0.85, offset_z)
			"clump":
				var clump_mesh := SphereMesh.new()
				clump_mesh.radius = 0.62
				clump_mesh.height = 0.9
				mesh = clump_mesh
				material.albedo_color = Color(0.12, 0.10, 0.09)
				entity_root.position = Vector3(offset_x, 0.42, offset_z)
			"deathmoth":
				var moth_mesh := SphereMesh.new()
				moth_mesh.radius = 0.32
				moth_mesh.height = 0.64
				mesh = moth_mesh
				material.albedo_color = Color(0.24, 0.17, 0.10)
				entity_root.position = Vector3(offset_x, 1.15, offset_z)
			_:
				continue
		mesh_instance.mesh = mesh
		mesh_instance.material_override = material
		entity_root.add_child(mesh_instance)
		cell_root.add_child(entity_root)

func _add_static_box(parent: Node3D, object_name: String, box_position: Vector3, box_size: Vector3, material: Material, with_collision: bool) -> void:
	if not _is_headless():
		var mesh_instance := MeshInstance3D.new()
		mesh_instance.name = object_name + "Mesh"
		var mesh := BoxMesh.new()
		mesh.size = box_size
		mesh_instance.mesh = mesh
		mesh_instance.material_override = material
		mesh_instance.position = box_position
		parent.add_child(mesh_instance)
	if with_collision:
		var body := StaticBody3D.new()
		body.name = object_name + "Collision"
		body.position = box_position
		var collision := CollisionShape3D.new()
		var shape := BoxShape3D.new()
		shape.size = box_size
		collision.shape = shape
		body.add_child(collision)
		parent.add_child(body)

func _maze_cell_for_position(world_position: Vector3) -> Vector2i:
	return Vector2i(
		floori((world_position.x + CELL_SIZE * 0.5) / CELL_SIZE),
		floori((world_position.z + CELL_SIZE * 0.5) / CELL_SIZE)
	)

func _edge_is_open(cell: Vector2i, direction: Vector2i) -> bool:
	var neighbor := cell + direction
	var ax := mini(cell.x, neighbor.x)
	var az := mini(cell.y, neighbor.y)
	var bx := maxi(cell.x, neighbor.x)
	var bz := maxi(cell.y, neighbor.y)
	if _parent_toward_origin(cell) == direction:
		return true
	if _parent_toward_origin(neighbor) == -direction:
		return true
	return _hash_value(ax * 31 + bx, az * 31 + bz, 13) % 100 < 34

func _parent_toward_origin(cell: Vector2i) -> Vector2i:
	if cell == Vector2i.ZERO:
		return Vector2i.ZERO
	if absi(cell.x) >= absi(cell.y) and cell.x != 0:
		return Vector2i(-1 if cell.x > 0 else 1, 0)
	return Vector2i(0, -1 if cell.y > 0 else 1)

func _hash_value(x: int, z: int, salt: int) -> int:
	var value: int = (x * 73856093) ^ (z * 19349663) ^ (salt * 83492791) ^ layout_seed
	return posmod(value, HASH_MODULUS)

func _set_collision_enabled(root_node: Node, enabled: bool) -> void:
	for child in root_node.get_children():
		if child is CollisionObject3D:
			var collision_object := child as CollisionObject3D
			collision_object.collision_layer = 1 if enabled else 0
			collision_object.collision_mask = 1 if enabled else 0
		_set_collision_enabled(child, enabled)

func _is_headless() -> bool:
	return OS.has_feature("headless") or DisplayServer.get_name() == "headless"

func _is_finite_vector3(value: Vector3) -> bool:
	return is_finite(value.x) and is_finite(value.y) and is_finite(value.z)
