# Production SurfaceWorld Promotion Intent Recovery — M0.3.69

## Purpose

Close a recovery-state gap after M0.3.68 detects a promoted Primary that differs from the verified temporary save.

M0.3.68 correctly returned `recovery_required=true` and retained `.previous` and `.bak` when the promoted Primary was valid but did not exactly match the verified temp. However, a subsequent call to `recover_interrupted_write()` treated any validator-valid Primary as committed and could delete `.previous`. The in-memory SurfaceWorld recovery barrier therefore did not have a persistent transaction record explaining why the Primary had failed promotion verification.

## Runtime Change

Target: `systems/SurfaceWorldSaveStore.gd`.

- Add a promotion-intent sidecar at `<save>.promotion`, staged through `<save>.promotion.tmp`.
- Store the expected promoted-text SHA-256 and the last known-good Primary SHA-256.
- Write and read back the intent before moving the existing Primary to `.previous`.
- Keep the intent while promotion is unresolved or cleanup is incomplete.
- During recovery, accept the new Primary only when it validates and its SHA-256 matches the recorded expected text.
- If the Primary instead matches the previous hash, retain the old Primary and resolve the unstarted/rolled-back transaction.
- If the Primary is missing, invalid, or valid-but-different while `.previous` still matches the recorded previous hash, archive the unverified Primary, remove the intent, and delegate to the existing verified Previous restore path.
- If `.previous` is missing, invalid, or does not match the recorded hash, use `.bak` only when it validates and matches the same recorded hash; otherwise fail closed.
- Remove an abandoned `.tmp` candidate only after the intent state is resolved, and keep the intent if temp cleanup fails.
- Fail closed and retain the intent if neither the expected Primary nor the known-good Previous can be proven.
- Remove the intent only after the transaction is resolved.
- Include both promotion-intent paths in save-family symlink checks and reserved base-path rejection; clean an orphaned intent temp only when no committed intent exists.

No save envelope schema or gameplay payload changes are introduced.

## Regression Coverage

Target: `tests/production_surface_world_test.gd`.

New cases verify:

1. A valid-but-different post-rename Primary leaves a persistent intent.
2. Recovery does not accept that Primary merely because the payload validator passes.
3. Recovery restores the exact previous Primary and preserves the Backup.
4. A failed Primary-to-Previous staging operation leaves the original Primary intact and the intent recoverable.
5. Retry resolves that pre-promotion intent without changing the original Primary.
6. `.promotion` and `.promotion.tmp` symlink sidecars are rejected by readers and writers without modifying their targets.
7. Both new sidecars are rejected as save-family base paths and removed by test cleanup.
8. A valid but hash-mismatched Backup is rejected without deleting Primary, Previous, or the intent.
8. A committed Primary is recognized after interruption and its stale temp is cleaned.
9. A malformed intent fails closed, preserves the Primary and marker, and can be retried after the marker is repaired.

The change adds 63 recovery/staging/intent-integrity assertions, 9 sidecar-symlink assertions, and 14 reserved-base-path assertions (86 new assertions total).

## Files and Dependencies

- `systems/SurfaceWorldSaveStore.gd`
- `tests/production_surface_world_test.gd`
- `docs/PRODUCTION_SURFACE_WORLD_PROMOTION_INTENT_RECOVERY_M0_3_69.md`

Dependencies:
- Godot 4.3 GDScript and FileAccess/DirAccess.
- `SurfaceWorldSaveStore.read_valid_file()`, `write_atomic()`, `recover_interrupted_write()`, and `promote_backup()`.
- Existing injectable `rename_operation: Callable`.
- Parent PR #484 / M0.3.68.

## Import

No scene import, external asset, autoload, Project Settings, or save-schema migration is required. The existing Production SurfaceWorld Save/Load workflow and root Godot 4.3 Full Compatibility Gate execute the regression. The dedicated save workflow covers Linux and native Windows.

## Validation Status

Exact-head Linux, native Windows, and full Godot 4.3 CI are pending for this PR. No pass is claimed until all workflows finish and their complete logs and merge-ref tree are audited. Local Godot is unavailable in this environment.

## Limitations

This is an application-level transaction-intent/recovery fix. It does not establish OS-level `fsync`, directory namespace durability, hardware-cache persistence, physical power-loss safety, macOS/iOS/Android behavior, or large-save performance.

## Next Step

Run exact-head Linux/Windows save validation and the full Godot 4.3 gate; audit the logs and PR merge-ref tree. Keep this child Draft and stacked on #484 pending parent-first independent review.
