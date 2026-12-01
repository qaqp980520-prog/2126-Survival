# Production SurfaceWorld Previous-Restore Verification Failure Regression — M0.3.67

## Purpose

Preserve the last known-good `.previous` artifact until the promoted Primary has passed the production payload validator and an exact raw-text comparison. The prior recovery path renamed `.previous` directly to Primary before post-promotion verification; if verification failed, the valid source artifact had already been consumed.

## Runtime Change

Target: `systems/SurfaceWorldSaveStore.gd`, `recover_interrupted_write()`.

- Copy the validated Previous artifact to `.restore.tmp`.
- Validate the temporary copy and compare its raw text with the already validated Previous source.
- Archive an invalid Primary only after the restore copy has passed validation.
- Promote `.restore.tmp` to Primary.
- Verify the promoted Primary and require byte-for-byte text equality with the Previous source.
- Keep `.previous` intact on copy, promotion, or post-promotion verification failure.
- Remove `.previous` only after the promoted Primary is verified; if cleanup fails, return success with a cleanup warning so the next recovery pass can retry cleanup.
- Include archive, Previous, Primary, temporary path, and verification diagnostics in failure reports.

## Regression Coverage

Target: `tests/production_surface_world_test.gd`.

The injected rename operation performs the temporary-file rename and then corrupts the promoted Primary before the verification read. Assertions verify:

- post-promotion verification fails closed;
- `recovery_required` remains true;
- the invalid original Primary is preserved in its reported corrupt archive;
- the valid `.previous` source remains present and byte-identical;
- the corrupted Primary is rejected by the production validator;
- no stale `.restore.tmp` remains;
- a `.restore.tmp` sidecar symlink is rejected by read, recovery, and write preflight on both Linux and native Windows, without changing target bytes;
- after removing the injected corruption, retry restores the exact original Primary bytes;
- `.previous` is consumed only after successful verification.

The existing Previous-restore failure tests were adapted to inject failure at the new `.restore.tmp` promotion boundary, preserving their original failure/rollback assertions. The path-security suite also explicitly covers the new `.restore.tmp` sidecar symlink boundary.

## Dependencies

- Godot 4.3 GDScript.
- `SurfaceWorldSaveStore.read_valid_file()`, `recover_interrupted_write()`, and existing path/Symbolic Link guards.
- Existing production SurfaceWorld payload validator.
- Existing injectable `rename_operation: Callable`.
- Parent PR #482 (M0.3.66 missing-Primary recovery regression).

## Import / Integration

No scene import or asset attachment is required. Existing Production SurfaceWorld Save/Load validation executes the regression on Linux and native Windows; the full Godot 4.3 headless compatibility gate also executes the root-project integration suite. The workflow uses a SHA-pinned checkout and verifies the official Godot 4.3 Windows archive before execution.

## Validation Status

Pending exact-head CI for this PR after adding the native Windows job and explicit `.restore.tmp` sidecar symlink regression. The earlier Linux-only run is not sufficient to close cross-platform validation. Local Godot 4.3 is unavailable; no local runtime test is claimed.

## Limitations

This validates application-level preservation and recovery retry behavior. It does not establish OS-level `fsync` / namespace durability, hardware cache persistence, or physical power-loss safety. The new temporary copy adds a bounded extra file copy during interrupted recovery; performance impact on large saves has not been benchmarked.

## Next Step

Run the dedicated Production SurfaceWorld Save/Load workflow and full Godot 4.3 compatibility gate against the exact PR head, audit the complete logs, then keep the child PR Draft pending parent-first independent review.
