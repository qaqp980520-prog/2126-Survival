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

Two deterministic injected rename callbacks cover distinct post-promotion failure modes:

1. **Invalid destination:** rename the validated `.tmp` to Primary, report rename success, then replace the destination with invalid JSON.
2. **Valid-but-different destination:** rename the validated `.tmp` to Primary, report rename success, then increment only the envelope's valid `saved_at_unix` metadata and re-encode it. The payload checksum and production payload validator still pass, but the destination text differs from the verified temp.

The combined regression suite contains **29 assertions** across the two modes. It verifies:

- the writer rejects the promoted Primary even though rename returned `OK`;
- the invalid destination fails the production validator and the valid-but-different destination passes it but fails exact raw-text equality;
- the report identifies the `primary_verify` phase, `promoted_primary_verification_failed`, and `recovery_required=true`;
- `.previous` and `.bak` retain the last known-good Primary text exactly in both modes;
- recovery retry restores the exact original Primary after invalid-JSON corruption;
- `.previous` is consumed only after the restored Primary validates;
- no stale write temp remains.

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

The initial 14-assertion version passed exact-head Linux 10/10, native Windows 8/8, and Full Gate 553/553. The suite was then expanded to 29 assertions to cover a valid-but-different envelope as well; rerun exact-head Linux, native Windows, and full Godot 4.3 CI on the updated PR HEAD before claiming final validation. Local Godot is not available in this environment; no local engine pass is claimed. Keep this PR Draft until exact-head checks and complete-log review finish.

## Limitations

This closes an application-level post-rename verification gap. It does not establish OS-level `fsync` or directory namespace durability, hardware-cache persistence, physical power-loss safety, macOS/iOS/Android behavior, or large-save performance.

## Next Step

Run the dedicated Linux/Windows save gate and full Godot 4.3 compatibility gate on the updated exact PR head; inspect the complete logs and merge-ref tree. Keep the child stacked on #483 and do not merge independently of the parent chain.
