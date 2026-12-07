#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/core/defs.hpp>
#include <godot_cpp/godot.hpp>
#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/variant/dictionary.hpp>
#include <godot_cpp/variant/string.hpp>

#include <cerrno>
#include <cstring>
#include <sys/stat.h>

#if defined(__linux__)
#include <fcntl.h>
#include <linux/fs.h>
#include <sys/syscall.h>
#include <unistd.h>
#endif

using namespace godot;

class SaveArchiveNative : public RefCounted {
    GDCLASS(SaveArchiveNative, RefCounted)

protected:
    static void _bind_methods() {
        ClassDB::bind_method(D_METHOD("backend_name"), &SaveArchiveNative::backend_name);
        ClassDB::bind_method(
            D_METHOD("move_archive_no_replace", "source_absolute", "destination_absolute"),
            &SaveArchiveNative::move_archive_no_replace
        );
    }

    static Dictionary _move_result(bool ok, const String &status, int error_number = 0) {
        Dictionary result;
        result["ok"] = ok;
        result["status"] = status;
        result["errno"] = error_number;
        result["error_message"] = error_number == 0 ? String() : String(strerror(error_number));
        return result;
    }

public:
    String backend_name() const {
        return "linux_gdextension_bootstrap";
    }

    Dictionary move_archive_no_replace(const String &source_absolute, const String &destination_absolute) const {
#if defined(__linux__) && defined(SYS_renameat2) && defined(RENAME_NOREPLACE)
        if (source_absolute.is_empty() || destination_absolute.is_empty() ||
            !source_absolute.begins_with("/") || !destination_absolute.begins_with("/") ||
            source_absolute == destination_absolute ||
            source_absolute.get_base_dir() != destination_absolute.get_base_dir()) {
            return _move_result(false, "invalid_path", EINVAL);
        }

        CharString source_utf8 = source_absolute.utf8();
        CharString destination_utf8 = destination_absolute.utf8();
        struct stat source_info {};
        if (lstat(source_utf8.get_data(), &source_info) != 0) {
            const int error_number = errno;
            return _move_result(false, "source_unavailable", error_number);
        }
        if (!S_ISREG(source_info.st_mode)) {
            return _move_result(false, "source_not_regular_file", EINVAL);
        }

        if (syscall(
                SYS_renameat2,
                AT_FDCWD,
                source_utf8.get_data(),
                AT_FDCWD,
                destination_utf8.get_data(),
                RENAME_NOREPLACE
            ) == 0) {
            return _move_result(true, "moved");
        }

        const int error_number = errno;
        if (error_number == EEXIST) {
            return _move_result(false, "destination_exists", error_number);
        }
        if (error_number == ENOSYS || error_number == EINVAL ||
            error_number == EOPNOTSUPP || error_number == ENOTSUP) {
            return _move_result(false, "unsupported", error_number);
        }
        if (error_number == EXDEV) {
            return _move_result(false, "cross_device", error_number);
        }
        return _move_result(false, "failed", error_number);
#else
        (void)source_absolute;
        (void)destination_absolute;
        return _move_result(false, "unsupported", ENOSYS);
#endif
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
