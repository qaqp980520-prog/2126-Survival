# M0.3.77 — Corrupt Archive No-Replace Move: Platform ADR

## Status

Proposed design decision; documentation-only child PR of #498. This record does not implement a native backend and does not change the current save behavior.

## Context and verified defect

The current archive flow first selects a candidate in `_unique_corrupt_archive_path()`, then later calls `_rename_path()`. The default implementation delegates to Godot `DirAccess.rename_absolute()`.

Godot 4.3 documents that `DirAccess.rename()` overwrites an existing destination when it exists and is not access-protected. Therefore the preceding existence/symlink inspection is not an exclusive reservation. A concurrent creator can occupy the candidate after inspection and before rename. The six M0.3.76 injected inspection-failure cases do not cover this race.

References:
- Godot 4.3 DirAccess: https://docs.godotengine.org/en/4.3/classes/class_diraccess.html
- Linux renameat2(2): https://man7.org/linux/man-pages/man2/renameat2.2.html
- Apple exclusive-renaming volume capability: https://developer.apple.com/documentation/foundation/urlresourcekey/volumesupportsexclusiverenamingkey
- Windows MoveFileW: https://learn.microsoft.com/en-us/windows/win32/api/winbase/nf-winbase-movefilew
- Windows MoveFileExW flags: https://learn.microsoft.com/en-us/windows/win32/api/winbase/nf-winbase-movefileexw

## Platform capability matrix

| Platform family | Candidate primitive | No-replace property | Required runtime behavior |
|---|---|---|---|
| Linux | `renameat2(..., RENAME_NOREPLACE)` | Fails if destination exists; kernel and filesystem support vary | Probe/use the primitive; treat unsupported filesystem/kernel results as unavailable, never fall back to overwrite-capable rename |
| macOS / iOS | `renamex_np(..., RENAME_EXCL)` | Exclusive rename where the target volume supports it | Check volume capability where available; preserve source and report unsupported if unavailable |
| Windows | `MoveFileW` (or `MoveFileExW` with no replace/copy-across-volume flags) | `MoveFileW` requires the new name not already exist | Restrict archive move to same-volume paths; do not set `MOVEFILE_REPLACE_EXISTING` or `MOVEFILE_COPY_ALLOWED` |
| Android | Linux `renameat2(RENAME_NOREPLACE)` where available | Depends on kernel and backing filesystem support | Runtime capability/error handling; unsupported means fail closed |
| Other / Web exports | No verified backend in this ADR | Not established | Return an explicit unsupported result; never silently use `DirAccess.rename_absolute()` for corrupt-archive moves |

Linux documentation explicitly states that `RENAME_NOREPLACE` fails when the destination exists and that filesystem support varies. Apple's Foundation exposes a volume capability indicating support for `renamex_np(RENAME_EXCL)`. Windows `MoveFileW` documents that the destination name must not already exist. These are distinct platform contracts and must not be collapsed into an assumed universal Godot API.

## Decision

Introduce a narrow archive-move abstraction separate from ordinary replacement/staging renames:

- `_move_archive_no_replace(source, destination, backend)` (proposed name).
- Return a structured result containing `ok`, `status` (moved / destination_exists / unsupported / failed), and platform error detail.
- The injected backend must have the same no-replace contract as the native backend; a generic rename Callable is not sufficient evidence.
- Candidate selection remains useful for readable names, but correctness must come from the atomic move itself. On `destination_exists`, allocate another candidate and retry within a strict bound.
- On `unsupported` or inspection/backend failure, leave the source untouched and stop the archive operation. Do not fall back to `DirAccess.rename_absolute()`.
- Keep ordinary primary/temp promotion and rollback semantics separate; do not silently change all existing rename operations to the archive-specific contract.
- Ship native binaries only for explicitly tested export targets. The repository currently has no demonstrated GDExtension configuration in this record, so extension build/export integration is a prerequisite, not an assumed existing capability.

## Deterministic race regression

Add an injectable archive-move operation and a test backend that creates a competing destination after candidate inspection but immediately before the native no-replace attempt. The backend must then invoke the same no-replace contract and return destination_exists.

Required assertions:
1. The competing destination's sentinel bytes are unchanged.
2. The original corrupt source bytes are unchanged when the move reports destination_exists.
3. The allocator retries a different candidate only after the collision result.
4. A successful retry moves the original bytes exactly once.
5. Unsupported backend leaves both source and any competing destination untouched.
6. No test substitutes `DirAccess.rename_absolute()` as the implementation under test.

Run the focused Save Validation and full Godot 4.3 gate on the exact resulting commit, then execute native Linux, Windows, macOS and mobile export tests for each backend actually shipped. A platform not built and run remains unsupported, not implicitly covered.

## Non-goals and durability limits

No-replace prevents destination clobbering; it does not by itself guarantee crash durability. This ADR does not claim file-data fsync, parent-directory fsync, storage-controller cache flush, or physical power-loss consistency. Those require a separate durability design and platform-specific tests.

## Dependencies and import

Documentation-only. No new runtime dependency, plugin, GDExtension, Autoload, ProjectSettings, scene, save schema, or asset import step is introduced by this ADR.

## Current validation

- Source-reviewed against PR #498 exact HEAD `6b1ac65ed89bcce2d6a1fd0e5f77dc3871b40f39`.
- Documentation claims checked against the linked Godot 4.3, Linux man-pages, Apple Developer and Microsoft Learn references.
- No code or Godot runtime test is part of this ADR.
- PR #499 exact-head Godot Full Compatibility Gate [47458101076](https://github.com/qaqp980520-prog/2126-Survival/actions/runs/47458101076) completed successfully: 553 steps successful, 0 failed, 0 skipped. This validates the documentation PR's repository workflow only, not a native backend or race behavior.
- Parent PR #498 exact-head CI remains evidence for M0.3.76 only; it does not validate this proposed backend.

## Repository integration readiness audit — Run 562

- Audited the complete recursive Git tree at PR #498 base HEAD `6b1ac65ed89bcce2d6a1fd0e5f77dc3871b40f39`: 1,511 entries; GitHub reported `truncated=false`.
- No `.gdextension`, C/C++/Objective-C/Objective-C++/Rust source, `CMakeLists.txt`, `SConstruct`, `SCsub`, `Cargo.toml`, `meson.build`, or `.gitmodules` entry exists anywhere in that tree.
- Root `project.godot` blob `bcbe4cfddefa70571cb74d8649a25a4ae229908b` is a 430-byte Godot 4 project config naming `world/SurfaceWorld.tscn` as the main scene and setting display/rendering options; it contains no native-extension configuration.
- Core tree counts: `systems/` 38 entries, `tests/` 129, `scripts/` 1, `world/` 2, `docs/` 104. The repository is currently GDScript/Godot-project oriented; a native extension toolchain is not present in the audited tree.
- Consequence: do not start by adding a guessed GDExtension binary or assuming an existing C++ build pipeline. Native implementation requires a separately reviewed toolchain decision (godot-cpp/GDExtension version, compiler/build system, platform ABI/export packaging, CI build matrix, and distribution of binaries). Until that exists, the production archive path must not claim no-replace support and must not fall back to overwrite-capable Godot rename.
- Audit limitation: the tree was taken from PR #498's exact base commit, not from a later native-integration branch. It is complete for that commit; future branches may add build infrastructure.

## Next

1. Decide and document the minimal supported native build matrix before writing backend code; do not claim mobile support merely because an OS API exists.
2. Establish a reproducible GDExtension/toolchain build and export pipeline for one target first, with exact dependency/version pins.
3. Implement the archive-only no-replace primitive behind a narrow injectable interface; preserve ordinary staging/replacement rename behavior.
4. Add deterministic collision injection after inspection and before move; assert source bytes and competitor sentinel bytes remain unchanged on collision.
5. Map destination-exists, unsupported primitive/filesystem, cross-device, permission, and generic I/O errors distinctly.
6. Run exact-head focused Save Validation and full Godot 4.3 gate, then native tests for each shipped target. Unsupported targets fail closed.
7. Keep PR #499 Draft until implementation, platform tests and independent review pass.