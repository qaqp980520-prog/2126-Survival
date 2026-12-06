extends SceneTree

func _initialize() -> void:
    var extension_path := "res://native/save_archive/save_archive_native.gdextension"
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
    print("GDExtension smoke test passed: ", reported_backend)
    quit(0)
