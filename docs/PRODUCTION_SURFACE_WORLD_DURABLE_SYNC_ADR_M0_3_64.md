# M0.3.64 — Production SurfaceWorld Durable-Sync Architecture Decision

**Status:** Proposed — design only; no runtime implementation approved  
**Date:** 2026-11-30  
**Parent:** PR #452 at `151f0622f5128443d51c7cb7cf082c59f2639733`  
**Related validation:** PR #479 (Linux + Windows production SurfaceWorld save gate)

## 1. Decision summary

The current production save path has strong application-level validation and recovery behavior, but it does not yet prove power-loss durability. Godot 4.3 `FileAccess.flush()` drains the C stdio stream through `fflush()`; it is not a portable contract for synchronizing file data, directory entries, and device caches to persistent media.

**Proposed direction:** keep the existing GDScript save/recovery state machine as the owner of payload validation, sidecar ordering, rollback, and recovery barriers. Add a narrowly scoped native durability provider only after a platform proof-of-concept demonstrates the required APIs and build/export coverage. The native provider must perform synchronization operations only; it must not own save selection, rename policy, schema, or recovery decisions.

Do not advertise a cross-platform “power-loss safe” guarantee until each target has an explicit capability result and target-device evidence. Do not silently downgrade a requested durability level.

## 2. Verified repository baseline

At the exact PR #452 HEAD:

- `systems/SurfaceWorldSaveStore.gd` writes the temporary envelope, calls `FileAccess.flush()`, checks `get_error()`, closes the file, then reads the temporary file back before promotion.
- The existing store already validates the envelope and payload, preserves valid Primary/Backup state, stages Previous, verifies copied sidecars, rejects symlink paths, and uses a recovery barrier when promotion/rollback cannot be completed.
- PR #479 adds native Windows CI for the production `world/SurfaceWorld.tscn` save path. Its exact HEAD passed Linux 10/10, Windows 8/8, and the 553/553 Godot 4.3 Full Gate (20/20 PR-triggered workflows).
- The repository tree at this baseline contains no C/C++ source, `.gdextension`, SCons build files, or `godot-cpp` dependency. A native extension would therefore introduce a new build and export surface, not merely a small helper file.

The PR #479 Windows runner is a hosted Windows CI environment, not physical-device QA. Its success proves the tested file-level behavior and symlink regressions under that runner; it does not prove sudden-power-loss behavior.

## 3. Platform contract and evidence

### POSIX family (Linux, BSD-family targets, Android, and Apple platforms)

The intended sequence is:

1. Finish writing the temporary file and close the Godot stream.
2. Open the exact temporary file without following a final symlink, then call `fsync()` (or a stronger platform-specific operation where required).
3. After each namespace-changing operation (rename, replacement, unlink/archive, or creation of a new directory component), open the containing directory and synchronize that directory entry with `fsync(directory_fd)`. When a save path requires creating multiple parent directories, synchronize each newly created directory's parent as part of the creation sequence; syncing only the final save directory is insufficient to persist its own name in its parent.
4. Treat any synchronization error as a failed durability stage; do not promote the save as durable and do not clear a recovery barrier.

The Linux man-pages contract explicitly distinguishes file synchronization from directory-entry persistence: synchronizing the file alone does not necessarily persist the containing directory entry; the directory descriptor must also be synchronized.

For macOS/iOS, Apple’s archived manual page explains that `fsync()` may not force a drive’s own volatile cache to permanent storage and documents `F_FULLFSYNC` as the stronger operation for applications requiring tighter write ordering. The implementation must verify availability and behavior on the actual supported Apple OS versions; it must not assume Linux semantics are identical.

Android uses POSIX-style file APIs, but the app-private path, filesystem implementation, and device storage behavior still require Android-target testing. Do not infer Android device durability from Linux CI alone.

### Windows

The documented baseline is narrower:

- `FlushFileBuffers()` flushes buffered information for an open file handle; the handle must have `GENERIC_WRITE`.
- `MoveFileExW(..., MOVEFILE_WRITE_THROUGH)` documents a write-through behavior for moves, with an explicit guarantee for copy/delete moves. Its documentation does not establish a general equivalent of POSIX parent-directory `fsync()` for every same-volume replacement sequence.
- Microsoft’s directory-handle guidance shows how to obtain a directory handle with `FILE_FLAG_BACKUP_SEMANTICS`, but does not list `FlushFileBuffers` as a supported directory-handle operation.

Therefore Windows must expose separate file-data and namespace-durability capabilities. Do not claim that `FlushFileBuffers` plus readback is equivalent to file-plus-directory synchronization. Do not use undocumented NT APIs or administrator-only volume flushing as a silent workaround. A strict namespace-durability capability remains **unproven** until a supported, documented, non-administrator contract is established and tested on supported Windows filesystems.

## 4. Proposed native-provider boundary

Candidate GDExtension class name: `SurfaceWorldDurableSync`.

The provider should expose only small, synchronous operations, returning structured results rather than booleans:

- `get_capabilities()` — platform, file-data sync method, namespace sync method, stronger device-cache sync availability, and explicit unsupported capabilities.
- `sync_file(user_relative_path, requested_level)` — synchronize an already-created save-family file.
- `sync_parent_directory(user_relative_path, requested_level)` — synchronize the directory containing a save-family path after a namespace mutation.

Each result should include at least:

- `ok`
- `stage` (for example `file_sync` or `directory_sync`)
- `platform`
- `method`
- `native_error` / OS error code
- `capability` and `requested_level`

The GDScript layer remains responsible for converting the result into the existing save-store phase/reason and recovery-barrier state. A failed or unsupported requested operation must fail closed; it must not be converted to success because `FileAccess.flush()` or readback succeeded.

### Path-safety requirement

The native provider must not weaken the existing `user://` restriction or symbolic-link/reparse-point protection. Avoid a check-then-open design that introduces a time-of-check/time-of-use gap. The implementation review must cover component-by-component path traversal, final-component no-follow behavior, Windows reparse points, path normalization, and the guarantee that the requested relative path remains under the resolved user-data root. If the platform implementation cannot safely establish this, return a path/capability error and do not sync a different target.

The provider must not create directories, rename files, delete sidecars, or decide which save candidate is authoritative.

## 5. Required ordering in the existing save state machine

The eventual integration must preserve the current Primary/Backup/Previous/Temp recovery rules and add synchronization at the corresponding durability boundaries:

1. Write the new `.tmp` envelope; flush and close the Godot stream.
2. Synchronize `.tmp` file data at the requested level.
3. Read back and validate `.tmp` using the existing envelope and payload validators.
4. If the current Primary is valid, copy it to `.bak.tmp`; synchronize `.bak.tmp`; verify its bytes and payload; promote it to `.bak`; synchronize the parent directory.
5. Rename Primary to `.previous` when applicable; synchronize the parent directory.
6. Promote `.tmp` to Primary; synchronize the parent directory before reporting durable success.
7. Only then perform cleanup/archive operations; synchronize the parent directory after each namespace mutation that is part of the committed result.

The exact set of required sync points must be reviewed against every branch in `write_atomic()`, `promote_backup()`, and `recover_interrupted_write()`. Do not add a single sync call only to the happy path and assume rollback/recovery is covered.

If a sync fails after a rename, return a failure with `recovery_required=true` and preserve every remaining recovery artifact. Never delete the only valid prior copy to make a failed durability operation appear successful.

## 6. Durability levels — explicit, not implicit

The API should report capabilities independently:

- **Buffered:** Godot stream flush/readback only; current behavior, not a power-loss guarantee.
- **File-synchronized:** the platform’s documented file-data synchronization call succeeded.
- **Namespace-synchronized:** the required containing-directory/name-binding synchronization succeeded.
- **Device-cache strengthened:** a platform-specific stronger cache flush (for example Apple `F_FULLFSYNC`) succeeded where available.

The product policy for Windows must remain a decision point until namespace durability is proven. If a platform cannot satisfy the requested level, return an explicit unsupported result and surface the limitation to the caller; do not silently relabel a lower level as “durable.” Any user-facing save-success wording must reflect the actual achieved level.

## 7. Build and export impact

A GDExtension is a candidate, not an automatic decision. Godot 4.3 documentation requires a Godot executable, C++ compiler, SCons, and version-matched `godot-cpp` bindings. The extension must be built and packaged per target:

- Windows x86_64 DLL
- Linux x86_64 and any shipped ARM64 target
- macOS Intel x86_64 and Apple Silicon ARM64
- iOS device and simulator XCFramework slices
- Android ABIs actually included in the release

The official Godot 4.3 example documents static XCFramework packaging for iOS and platform-specific library entries in the `.gdextension` file. This repository currently has no native-extension build pipeline or checked-in native toolchain. Before adding binaries or a submodule, pin a reviewed Godot-4.3-compatible `godot-cpp` commit, establish reproducible builds, verify license/provenance, and add per-platform load/import smoke tests.

Because GDExtension compatibility is version-sensitive and the Godot 4.3 documentation describes the system as experimental, the build cost and export risk must be weighed against the actual durability guarantee achievable on each platform.

## 8. Validation plan and acceptance criteria

### Native unit tests

- File sync succeeds for a valid file and returns the exact selected method/capability.
- Missing file, invalid path, symlink/reparse point, permission error, and unsupported capability return structured failures.
- Injected file-sync and directory-sync failures are propagated without success.
- Close/open/re-read after sync matches the original bytes.
- No operation escapes the user-data root.

### Save-state integration tests

Inject a failure at every new sync boundary in the sequence above. For each failure, assert:

- the prior valid Primary or Backup remains byte-for-byte recoverable;
- no invalid candidate is reported as committed;
- recovery artifacts are not prematurely deleted;
- the save recovery barrier remains active whenever the namespace state is uncertain;
- retry/restart recovery reaches a validated state before the barrier clears.

Run the full existing Production SurfaceWorld suite on Linux and Windows after every integration change. Add macOS, iOS, and Android native build/load and save-path jobs before claiming those platforms are covered.

### Device durability tests

Process termination and CI are not substitutes for physical power-loss tests. Use controlled, instrumented test environments and disposable test data/devices; do not perform ad-hoc power interruption on personal hardware. Record OS version, filesystem, device/storage model, operation stage, achieved capability level, and recovery result. A finite successful test campaign is evidence, not a universal guarantee across every storage device.

### Acceptance gates

- [ ] Native provider builds reproducibly for every platform advertised as supported.
- [ ] Native provider loads under the pinned Godot 4.3 runtime/export templates.
- [ ] File and namespace sync capabilities are explicitly reported per platform.
- [ ] All injected sync failures preserve the existing recovery invariants.
- [ ] Linux and Windows exact-head dedicated save gates pass.
- [ ] macOS and mobile target gates pass before those targets claim the feature.
- [ ] Device-level evidence is recorded separately from CI evidence.
- [ ] No main merge before independent review and all required checks.

## 9. Scope explicitly excluded from this decision

- No change to save-envelope format or version.
- No automatic/background save behavior.
- No changes to Primary/Backup selection or restore authority.
- No native rename/replace implementation in the first provider prototype.
- No claim of universal power-loss safety.
- No runtime GDScript or C++ implementation in this design-only change.

## 10. Sources

- [Godot 4.3 FileAccess.flush() API](https://docs.godotengine.org/en/4.3/classes/class_fileaccess.html#class-fileaccess-method-flush)
- [Godot 4.3 GDExtension C++ example and prerequisites](https://docs.godotengine.org/en/4.3/tutorials/scripting/gdextension/gdextension_cpp_example.html)
- [Linux/POSIX fsync(2): file data versus directory entry synchronization](https://www.man7.org/linux/man-pages/man2/fdatasync.2.html)
- [Apple fsync(2) and F_FULLFSYNC discussion](https://developer.apple.com/library/archive/documentation/System/Conceptual/ManPages_iPhoneOS/man2/fsync.2.html)
- [Microsoft FlushFileBuffers](https://learn.microsoft.com/en-us/windows/win32/api/fileapi/nf-fileapi-flushfilebuffers)
- [Microsoft MoveFileExW / MOVEFILE_WRITE_THROUGH](https://learn.microsoft.com/en-us/windows/win32/api/winbase/nf-winbase-movefileexw)
- [Microsoft directory handles](https://learn.microsoft.com/en-us/windows/win32/fileio/obtaining-a-handle-to-a-directory)

## 11. Run 510 implementation status

- This is a documentation-only architecture proposal on a child branch of PR #452.
- No native code, GDExtension binary, save-store behavior, or save schema changed.
- Godot runtime tests are not applicable to this document-only commit; the PR’s Full Gate remains the required repository regression check.
- The proposal is not accepted as a production durability guarantee. Implementation must wait for platform API review and build-matrix proof.


## 12. Run 511 — exact mutation inventory against the production implementation

This audit is based on `systems/SurfaceWorldSaveStore.gd` at PR #452 HEAD `151f0622f5128443d51c7cb7cf082c59f2639733`, blob `e937953a31e8b07ee8ea3ae833e4f485b70715ff` (397 lines). The line references below are source locations at that exact parent commit; they are not claims that durability hooks already exist.

### 12.1 Mutation inventory

| Method / source lines | Existing mutation | Required durability boundary before the operation can be treated as committed |
|---|---|---|
| `write_atomic()` 102, 112, 122, 126, 138–139, 147–148, 153–155, 161–162, 165–166, 170–171, 174–175, 179, 186, 201 | Removes stale or failed `.restore.tmp`, `.bak.tmp`, `.tmp`, `.bak`, and `.previous` files | After a successful unlink that is part of a completed recovery/commit, synchronize the containing directory. Failure-path cleanup must not erase the only validated recovery copy; a cleanup-sync failure is reported as pending/uncertain rather than silently ignored. |
| `write_atomic()` 106 | `DirAccess.make_dir_recursive_absolute(parent_path)` | For every directory component actually created, synchronize the directory that contains that new component. The recursive helper does not expose which components were newly created, so an implementation must enumerate/create components deliberately or otherwise prove the required parent syncs. |
| `write_atomic()` 114–124 | Creates and writes `.tmp`, calls `FileAccess.flush()`, closes, then reads back | After close, sync the exact temporary file at the requested file-data level; then read back and validate. A successful readback alone is not a durability operation. |
| `write_atomic()` 141–143 | Copies Primary to `.bak.tmp` using `DirAccess.copy_absolute()` | Sync the copied `.bak.tmp` file before it is accepted as a durable backup candidate; verify bytes/payload; only then promote it. |
| `write_atomic()` 153–159 | Removes an old valid Backup or renames an invalid Backup to a unique corrupt archive | Sync the containing directory after the namespace change. Preserve the valid Primary and the verified `.bak.tmp` until the replacement is safely promoted. |
| `write_atomic()` 168–181 | Renames `.bak.tmp` to `.bak`, removes stale Previous, renames Primary to Previous, then promotes `.tmp` to Primary | Sync the containing directory after each state transition that the recovery algorithm relies on. The Primary-promotion directory sync is a hard gate before reporting the new Primary as durable. |
| `write_atomic()` 181–205 | Rolls Previous back to Primary on promotion failure; later removes Previous or archives it | Sync the directory after rollback and after final cleanup/archive. If rollback or its sync fails, keep the recovery barrier active and preserve all remaining artifacts. |
| `promote_backup()` 218–258 | Removes `.restore.tmp`, copies Backup to it, optionally archives corrupt Primary, promotes restore temp, and may roll the archive back | Sync the copied restore-temp file before promotion; sync the containing directory after archive, promotion, rollback, and successful cleanup. Do not report backup recovery complete until the restored Primary and its namespace transition have passed the requested sync level. |
| `recover_interrupted_write()` 268–313 | Removes a redundant Previous, archives invalid Previous/Primary, calls backup promotion, or restores Previous to Primary | Every unlink/archive/restore/rollback transition must use the same directory-sync contract. The recovery barrier must not clear merely because readback validates if a required namespace sync failed. |
| `_rename_path()` 374–379 and `_remove_file_if_present()` 381–386 | Central wrappers for rename and unlink | Keep the wrappers as observable mutation points for deterministic fault injection, but do not hide sync failures in these helpers. The caller must receive the operation stage, affected path(s), and native error. |

Current save-family sidecars share one parent directory, so the common case needs one parent-directory sync after a same-directory rename/unlink. The provider contract must nevertheless define both source and destination parent syncs for any future cross-directory rename. A rename across directories is not covered by syncing only one side.

### 12.2 File-data and namespace ordering

The minimum ordering for a newly written candidate is:

1. Write and close the file through the existing GDScript writer.
2. Sync that exact file at the requested file-data level.
3. Read back and validate the same expected bytes/envelope.
4. Perform the existing GDScript rename/promotion.
5. Sync every affected parent directory before the state machine reports the transition committed.

For copied Backup and Restore Temp candidates, the copy operation is also a file-data producer: sync the destination file before validating/promoting it. A directory sync cannot substitute for syncing the copied file's contents.

For newly created parent directories, record which components did not exist before creation and sync each containing parent after creating its child entry. Merely syncing the final save directory does not persist the name of that directory in its own parent.

### 12.3 API contract refinements

The initial path-based interface needs these additional requirements before implementation:

- `sync_file(path, expected_sha256, requested_level)` must securely resolve the path without following a final symlink/reparse point, verify the bytes through the same opened handle/descriptor, and sync that same handle. This prevents a path swap from causing the provider to sync a different file than the candidate whose digest was validated.
- `sync_parent_directory(entry_path, requested_level)` must resolve and sync the containing directory even when the final entry has just been unlinked or renamed. It must also accept a newly created directory path when the caller needs to sync that directory's parent entry.
- The provider must report the exact achieved level and method; it must never convert a weaker operation into the requested stronger level.
- The GDScript `rename_operation` and `_remove_file_if_present()` path operations currently remain path-based. The native sync provider alone does not eliminate a hostile concurrent path-replacement race around those existing operations. If concurrent same-user tampering is in the threat model, namespace mutations eventually need descriptor/handle-relative operations or an explicitly documented threat-model boundary.

### 12.4 Required fault-injection matrix

Add an injectable durability-operation seam, analogous to the existing `rename_operation` seam, so tests can fail each operation deterministically without requiring real power interruption.

| Injected failure | Required assertion |
|---|---|
| Parent-directory sync after directory creation | No save write proceeds under a falsely claimed namespace-durable level. |
| Temp file sync | Existing valid Primary/Backup bytes remain recoverable; new Primary is not promoted as durable. |
| Backup-temp file sync | Existing Backup is not discarded and Primary is not staged until the new backup candidate is safe. |
| Backup archive/replacement directory sync | Preserve Primary and remaining candidate/archive files; report the exact uncertain stage. |
| Primary-to-Previous directory sync | Do not proceed to Primary promotion as if the staged state were durable. |
| Temp-to-Primary directory sync | Return failure with recovery required; preserve Previous/Backup/Temp artifacts and keep the barrier active. |
| Rollback directory sync | Do not clear the recovery barrier; report rollback namespace uncertainty. |
| Restore-temp file sync | Do not promote the copied Backup. |
| Corrupt archive / Previous restore directory sync | Do not report interrupted-write recovery complete until the namespace state is synchronized. |
| Post-commit cleanup directory sync | Preserve the already-synchronized Primary; report cleanup pending separately from primary-commit durability and retain any artifact that cannot safely be removed. |

Each test must assert the original Primary/Backup byte snapshots, the exact recovery report phase/reason, the `recovery_required` state, and whether retry/restart recovery can reach a validated state. Process termination tests remain separate from physical power-loss tests.

### 12.5 Run 511 audit conclusion

The exact source review confirms that the ADR's happy-path sequence is necessary but not sufficient by itself: `promote_backup()` and `recover_interrupted_write()` contain additional copy, unlink, archive, restore, and rollback mutations that need the same durability contract. This appendix closes that design-inventory gap; it does not add runtime hooks or claim any new durability capability.

Source: `systems/SurfaceWorldSaveStore.gd` at #452 HEAD `151f0622f5128443d51c7cb7cf082c59f2639733`, blob `e937953a31e8b07ee8ea3ae833e4f485b70715ff`.
