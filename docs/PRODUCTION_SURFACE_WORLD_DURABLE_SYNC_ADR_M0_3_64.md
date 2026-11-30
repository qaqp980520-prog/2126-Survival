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
