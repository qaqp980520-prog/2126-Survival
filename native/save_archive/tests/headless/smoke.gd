extends SceneTree

func _initialize() -> void:
    var extension_path := "res://save_archive_native.gdextension"
    var load_result: int = GDExtensionManager.load_extension(extension_path)
    assert(
        load_result == GDExtensionManager.LOAD_STATUS_OK,
        "GDExtension load failed with status: %s" % load_result
    )
    assert(ClassDB.class_exists("SaveArchiveNative"), "SaveArchiveNative class was not registered")
    var native_instance: Object = ClassDB.instantiate("SaveArchiveNative")
    assert(native_instance != null, "SaveArchiveNative could not be instantiated")
    var reported_backend: Variant = native_instance.call("backend_name")
    assert(
        reported_backend == "linux_gdextension_bootstrap",
        "Unexpected bootstrap identity: %s" % reported_backend
    )

    var test_root := ProjectSettings.globalize_path("user://archive_no_replace_smoke")
    var make_dir_error := DirAccess.make_dir_recursive_absolute(test_root)
    assert(make_dir_error == OK or DirAccess.dir_exists_absolute(test_root))
    var source_path := test_root.path_join("corrupt-source.bin")
    var competitor_path := test_root.path_join("archive-target.bin")
    var moved_path := test_root.path_join("archive-success.bin")
    _write_bytes(source_path, "ORIGINAL-CORRUPT-BYTES")
    _write_bytes(competitor_path, "COMPETITOR-SENTINEL")

    var relative_path_result: Dictionary = native_instance.call(
        "move_archive_no_replace", "relative-source.bin", "relative-target.bin"
    )
    assert(relative_path_result.get("status", "") == "invalid_path", "Relative paths were not rejected")

    var collision: Dictionary = native_instance.call(
        "move_archive_no_replace", source_path, competitor_path
    )
    assert(not bool(collision.get("ok", true)), "Existing destination was unexpectedly replaced")
    assert(collision.get("status", "") == "destination_exists", "Unexpected collision status: %s" % collision)
    assert(_read_bytes(source_path) == "ORIGINAL-CORRUPT-BYTES", "Source bytes changed after collision")
    assert(_read_bytes(competitor_path) == "COMPETITOR-SENTINEL", "Competitor bytes were overwritten")

    var moved: Dictionary = native_instance.call(
        "move_archive_no_replace", source_path, moved_path
    )
    assert(bool(moved.get("ok", false)), "No-replace move failed: %s" % moved)
    assert(moved.get("status", "") == "moved", "Unexpected move status: %s" % moved)
    assert(not FileAccess.file_exists(source_path), "Source still exists after successful move")
    assert(_read_bytes(moved_path) == "ORIGINAL-CORRUPT-BYTES", "Moved bytes do not match source")

    DirAccess.remove_absolute(competitor_path)
    DirAccess.remove_absolute(moved_path)
    DirAccess.remove_absolute(test_root)
    print("GDExtension smoke and RENAME_NOREPLACE collision/byte-preservation tests passed")
    quit(0)

func _write_bytes(path: String, value: String) -> void:
    var file := FileAccess.open(path, FileAccess.WRITE)
    assert(file != null, "Could not create test file: %s" % path)
    file.store_buffer(value.to_utf8_buffer())
    file.flush()
    assert(file.get_error() == OK, "Could not flush test file: %s" % path)
    file.close()

func _read_bytes(path: String) -> String:
    var file := FileAccess.open(path, FileAccess.READ)
    assert(file != null, "Could not read test file: %s" % path)
    var value := file.get_buffer(file.get_length()).get_string_from_utf8()
    file.close()
    return value
