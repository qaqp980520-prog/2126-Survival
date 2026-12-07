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

    var missing_source_path := test_root.path_join("missing-source.bin")
    var missing_source_result: Dictionary = native_instance.call(
        "move_archive_no_replace", missing_source_path, test_root.path_join("missing-target.bin")
    )
    assert(
        not bool(missing_source_result.get("ok", true))
        and missing_source_result.get("status", "") == "source_unavailable",
        "Missing source was not rejected with source_unavailable: %s" % missing_source_result
    )

    var directory_source_path := test_root.path_join("directory-source")
    var directory_error := DirAccess.make_dir_absolute(directory_source_path)
    assert(
        directory_error == OK or DirAccess.dir_exists_absolute(directory_source_path),
        "Could not create non-regular source fixture"
    )
    var directory_source_result: Dictionary = native_instance.call(
        "move_archive_no_replace", directory_source_path, test_root.path_join("directory-target")
    )
    assert(
        not bool(directory_source_result.get("ok", true))
        and directory_source_result.get("status", "") == "source_not_regular_file",
        "Directory source was not rejected: %s" % directory_source_result
    )
    assert(
        DirAccess.dir_exists_absolute(directory_source_path),
        "Directory source fixture disappeared after rejection"
    )
    DirAccess.remove_absolute(directory_source_path)

    var cross_parent_result: Dictionary = native_instance.call(
        "move_archive_no_replace",
        source_path,
        test_root.get_base_dir().path_join("archive-outside-parent.bin")
    )
    assert(
        not bool(cross_parent_result.get("ok", true))
        and cross_parent_result.get("status", "") == "invalid_path",
        "Cross-parent move was not rejected: %s" % cross_parent_result
    )
    assert(
        FileAccess.file_exists(source_path),
        "Source disappeared after cross-parent path rejection"
    )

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

    _test_concurrent_destination_race(native_instance, test_root)

    DirAccess.remove_absolute(competitor_path)
    DirAccess.remove_absolute(moved_path)
    DirAccess.remove_absolute(test_root)
    print("GDExtension smoke, RENAME_NOREPLACE collision, concurrent contender and byte-preservation tests passed")
    quit(0)

func _test_concurrent_destination_race(native_instance: Object, test_root: String) -> void:
    var source_a := test_root.path_join("race-source-a.bin")
    var source_b := test_root.path_join("race-source-b.bin")
    var destination := test_root.path_join("race-destination.bin")
    var bytes_a := "RACE-CONTENDER-A"
    var bytes_b := "RACE-CONTENDER-B"
    _write_bytes(source_a, bytes_a)
    _write_bytes(source_b, bytes_b)

    var gate := Semaphore.new()
    var thread_a := Thread.new()
    var thread_b := Thread.new()
    var instance_a: Object = ClassDB.instantiate("SaveArchiveNative")
    var instance_b: Object = ClassDB.instantiate("SaveArchiveNative")
    assert(instance_a != null and instance_b != null, "Could not create race-test native instances")
    assert(
        thread_a.start(Callable(self, "_race_move").bind(instance_a, source_a, destination, gate)) == OK,
        "Could not start contender A"
    )
    assert(
        thread_b.start(Callable(self, "_race_move").bind(instance_b, source_b, destination, gate)) == OK,
        "Could not start contender B"
    )

    gate.post()
    gate.post()
    var result_a: Dictionary = thread_a.wait_to_finish()
    var result_b: Dictionary = thread_b.wait_to_finish()
    assert(
        bool(result_a.get("ok", false)) != bool(result_b.get("ok", false)),
        "Exactly one concurrent destination contender must succeed: A=%s B=%s" % [result_a, result_b]
    )
    var winner_bytes := _read_bytes(destination)
    assert(
        winner_bytes == bytes_a or winner_bytes == bytes_b,
        "Destination does not contain either complete contender payload"
    )
    if winner_bytes == bytes_a:
        assert(result_a.get("status", "") == "moved", "Winner A did not report moved")
        assert(result_b.get("status", "") == "destination_exists", "Loser B did not report collision")
        assert(not FileAccess.file_exists(source_a), "Winner A source still exists")
        assert(_read_bytes(source_b) == bytes_b, "Loser B source bytes changed")
    else:
        assert(result_b.get("status", "") == "moved", "Winner B did not report moved")
        assert(result_a.get("status", "") == "destination_exists", "Loser A did not report collision")
        assert(not FileAccess.file_exists(source_b), "Winner B source still exists")
        assert(_read_bytes(source_a) == bytes_a, "Loser A source bytes changed")

    DirAccess.remove_absolute(source_a)
    DirAccess.remove_absolute(source_b)
    DirAccess.remove_absolute(destination)

func _race_move(
    native_instance: Object,
    source_path: String,
    destination_path: String,
    gate: Semaphore
) -> Dictionary:
    gate.wait()
    return native_instance.call(
        "move_archive_no_replace", source_path, destination_path
    )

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
