#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/core/defs.hpp>
#include <godot_cpp/godot.hpp>
#include <godot_cpp/classes/ref_counted.hpp>

using namespace godot;

class SaveArchiveNative : public RefCounted {
    GDCLASS(SaveArchiveNative, RefCounted)

protected:
    static void _bind_methods() {
        ClassDB::bind_static_method("SaveArchiveNative",
            D_METHOD("backend_name"), &SaveArchiveNative::backend_name);
    }

public:
    static String backend_name() {
        return "linux_gdextension_bootstrap";
    }
};

void initialize_save_archive_native(ModuleInitializationLevel level) {
    if (level == MODULE_INITIALIZATION_LEVEL_SCENE) {
        GDREGISTER_CLASS(SaveArchiveNative);
    }
}

void uninitialize_save_archive_native(ModuleInitializationLevel level) {
    (void)level;
}

extern "C" {
GDExtensionBool GDE_EXPORT save_archive_native_library_init(
    GDExtensionInterfaceGetProcAddress get_proc_address,
    GDExtensionClassLibraryPtr library,
    GDExtensionInitialization *initialization) {
    GDExtensionBinding::InitObject init(get_proc_address, library, initialization);
    init.register_initializer(initialize_save_archive_native);
    init.register_terminator(uninitialize_save_archive_native);
    init.set_minimum_library_initialization_level(MODULE_INITIALIZATION_LEVEL_SCENE);
    return init.init();
}
}
