extends SceneTree

func _initialize() -> void:
    var extension_path := "res://native/save_archive/save_archive_native.gdextension"
    var load_result: int = GDExtensionManager.load_extension(extension_path)
    assert(load_result == OK, "GDExtension load failed: %s" % error_string(load_result))
    assert(ClassDB.class_exists("SaveArchiveNative"), "SaveArchiveNative class was not registered")
    var reported_backend: String = SaveArchiveNative.backend_name()
    assert(
        reported_backend == "linux_gdextension_bootstrap",
        "Unexpected bootstrap identity: %s" % reported_backend
    )
    print("GDExtension smoke test passed: ", reported_backend)
    quit(0)
