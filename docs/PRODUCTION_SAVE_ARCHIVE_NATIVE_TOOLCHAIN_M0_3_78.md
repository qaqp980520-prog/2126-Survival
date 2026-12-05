# M0.3.78 — Native Archive Backend Toolchain Decision

Status: proposed implementation gate; documentation only. Parent: PR #499 exact HEAD `c8cccb37afcf4638be839978bf20c6463368ce0e`.

## Decision

Build the first native vertical slice for **Linux x86_64 + Godot 4.3** using the official C++ GDExtension bindings (`godot-cpp`) and SCons. Do not attempt desktop/mobile multi-platform packaging in the first slice. Keep every other target disabled for corrupt-archive movement until it has its own native implementation and collision tests.

This is a deliberately narrow first target: the repository's existing validation is Godot 4.3, the Linux primitive has an explicit no-replace contract, and one target makes the native build reproducible before multiplying ABI/toolchain combinations.

## Version and build policy

- Engine/API target: Godot 4.3.
- Bindings: official `godot-cpp` Godot 4.3-compatible source. Pin the exact upstream commit as a Git submodule gitlink before any implementation PR; do not track a moving branch in CI.
- Build system: SCons, as required by the official Godot 4.3 GDExtension C++ example.
- Compiler: Ubuntu Linux x86_64 GCC toolchain, with the runner image/compiler version pinned in CI.
- Build artifact: Linux x86_64 shared library only for the first slice.
- CI must build the extension from a clean checkout, verify the generated library exists, then run Godot 4.3 headless integration tests that load the extension. A workflow that only parses GDScript is not native-backend evidence.

Official references:
- Godot 4.3 C++ GDExtension example: https://docs.godotengine.org/en/4.3/tutorials/scripting/gdextension/gdextension_cpp_example.html
- Godot 4.3 build system prerequisites: https://docs.godotengine.org/en/4.3/contributing/development/compiling/introduction_to_the_buildsystem.html
- godot-cpp versioning and API compatibility: https://github.com/godotengine/godot-cpp

## Native API boundary

Expose one archive-specific operation, not a general-purpose rename replacement:

`move_archive_no_replace(source_path, destination_path) -> Dictionary`

Required result categories:
- `moved`
- `destination_exists`
- `unsupported`
- `cross_device`
- `permission_denied`
- `failed`

Linux implementation must use the no-replace rename primitive (RENAME_NOREPLACE) and must not emulate it with inspect-then-rename, link/unlink, copy/delete, or overwrite-capable Godot rename. Preserve the source on all non-success results. Do not silently fall back when the kernel/filesystem reports the primitive unsupported.

The GDScript save layer must call this operation only for corrupt-archive movement. Ordinary staging, verified-temp promotion, and intentional replacement retain their existing semantics and must not be routed through this API.

## Deterministic race acceptance tests

The native test harness must create a competing destination after candidate inspection and immediately before the native move call. Assert:

1. Result is `destination_exists`.
2. Original source still exists and its bytes are unchanged.
3. Competing destination still exists and its sentinel bytes are unchanged.
4. No alternate path or fallback rename silently overwrites either file.
5. Unsupported filesystem/kernel behavior returns `unsupported` and leaves source and destination unchanged.

Also test same-directory success, missing source, permission failure where reproducible, and repeated collisions. Test the compiled library on the same Linux x86_64 environment used by CI.

## Scope exclusions and gates

- No Windows, macOS, iOS, Android, or Web binary is implied by this first slice.
- No OS-level fsync, parent-directory durability, storage-cache flush, or physical power-loss guarantee is claimed.
- Do not change save schema or ordinary atomic-write behavior in the native bootstrap PR.
- Do not merge the bootstrap or backend until clean-build, extension-load, deterministic collision, byte-preservation, and existing Godot 4.3 Save Validation/Full Gate all pass.

## Implementation sequence

1. Add the pinned `godot-cpp` submodule commit and minimal SCons project; record compiler and runner versions.
2. Add the Linux-only GDExtension descriptor and one archive-move class.
3. Add headless load smoke test and native build CI.
4. Add deterministic collision injection at the inspection/move boundary and byte-preservation assertions.
5. Integrate the operation behind the archive-specific GDScript seam; unsupported targets fail closed.
6. Only after Linux is proven, evaluate Windows and Apple backends as separate platform deliverables.

## Validation status for this decision

Documentation-only. No native compiler, SCons build, GDExtension load, Godot runtime test, or OS-level race test was executed in this change. The parent PR #499 documentation workflow is not evidence for a native implementation.
