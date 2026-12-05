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
- Parent PR #498 exact-head CI remains the evidence for M0.3.76 only; it does not validate this proposed backend.

## Next

Implement the narrow archive-move abstraction on a child branch, add deterministic collision injection, then build and test native backends per export platform. Keep this ADR and PR Draft until those tests and independent review pass.
