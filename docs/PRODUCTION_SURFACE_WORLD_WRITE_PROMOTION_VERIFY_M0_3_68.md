# Production SurfaceWorld Write-Promotion Verification Regression — M0.3.68

## Purpose

Verify the newly promoted Primary after the `.tmp` rename succeeds and before the last known-good `.previous` artifact is retired. The prior `write_atomic()` path validated the temporary file before promotion, but trusted a successful rename result and could remove `.previous` without reopening the promoted Primary. A successful rename return alone does not prove that the destination still contains the validated bytes.

## Runtime Change

Target: `systems/SurfaceWorldSaveStore.gd`, `write_atomic()`.

- Reopen the promoted Primary through the production `read_valid_file()` validator.
- Require the promoted Primary's raw text to match the already validated temporary file byte-for-byte at the decoded text boundary.
- Perform this verification before any cleanup or archival of `.previous`.
- On validation or raw-text mismatch, return `phase=primary_verify`, `reason=promoted_primary_verification_failed`, and `recovery_required=true`.
- Include Primary, Previous, Backup, validator reason/error, and raw-text comparison status in the failure report.
- Leave the failed Primary and all recovery sidecars intact for the existing interrupted-write recovery path. Do not claim the save succeeded.

## Regression Coverage

Target: `tests/production_surface_world_test.gd`.

The deterministic injected rename callback:

1. Renames the validated `.tmp` file to Primary and reports rename success.
2. Corrupts the destination after the rename.
3. Lets the production post-promotion readback run.

The test verifies:

- the writer rejects the promoted Primary even though rename returned `OK`;
- the report identifies the `primary_verify` phase and requires recovery;
- `.previous` and `.bak` retain the last known-good Primary bytes exactly;
- the corrupted Primary is rejected by the production validator;
- recovery retry restores the exact original Primary;
- `.previous` is consumed only after the restored Primary validates.

## Dependencies

- Godot 4.3 GDScript.
- `SurfaceWorldSaveStore.read_valid_file()`, `write_atomic()`, and `recover_interrupted_write()`.
- Production SurfaceWorld payload validator.
- Existing injectable `rename_operation: Callable`.
- Parent PR #483 (M0.3.67 Previous-preservation through verification).

## Files and Import

- `systems/SurfaceWorldSaveStore.gd`
- `tests/production_surface_world_test.gd`
- `docs/PRODUCTION_SURFACE_WORLD_WRITE_PROMOTION_VERIFY_M0_3_68.md`

No scene import, external asset, or save-schema migration is required. The existing production SurfaceWorld Save/Load workflow and the root Godot 4.3 Full Compatibility Gate execute the regression. The dedicated workflow covers Linux and native Windows.

## Validation Status

Pending exact-head Linux, native Windows, and full Godot 4.3 CI for this PR. Local Godot is not available in this environment; no local engine pass is claimed. Keep this PR Draft until exact-head checks and complete-log review finish.

## Limitations

This closes an application-level post-rename verification gap. It does not establish OS-level `fsync` or directory namespace durability, hardware-cache persistence, physical power-loss safety, macOS/iOS/Android behavior, or large-save performance.

## Next Step

Run the dedicated Linux/Windows save gate and full Godot 4.3 compatibility gate on the exact PR head; inspect the complete logs and merge-ref tree. Keep the child stacked on #483 and do not merge independently of the parent chain.
