# Production SurfaceWorld Previous-Restore Verification Failure Regression — M0.3.67

## Purpose

Preserve the last known-good `.previous` artifact until the promoted Primary has passed the production payload validator and an exact raw-text comparison. The prior recovery path renamed `.previous` directly to Primary before post-promotion verification; if that verification failed, the valid source artifact had already been consumed.

## Runtime Change

Target: `systems/SurfaceWorldSaveStore.gd`, `recover_interrupted_write()`.

- Copy the validated Previous artifact to `.restore.tmp`.
- Validate the temporary copy and compare its raw text with the already validated Previous source.
- Archive an invalid Primary only after the restore copy has passed validation.
- Promote `.restore.tmp` to Primary.
- Verify the promoted Primary and require byte-for-byte text equality with the Previous source.
- Keep `.previous` intact on copy, promotion, or post-promotion verification failure.
- Remove `.previous` only after Primary validates; if cleanup fails, return success with a cleanup warning so a later recovery pass can retry cleanup.
- Include archive, Previous, Primary, temporary path, verification, cleanup, and rollback diagnostics in reports.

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

The existing Previous-restore failure tests were adapted to inject failure at the new `.restore.tmp` promotion boundary. The path-security suite also explicitly covers the new `.restore.tmp` sidecar symlink boundary.

## Dependencies

- Godot 4.3 GDScript.
- `SurfaceWorldSaveStore.read_valid_file()`, `recover_interrupted_write()`, and existing path/Symbolic Link guards.
- Existing production SurfaceWorld payload validator.
- Existing injectable `rename_operation: Callable`.
- Parent PR #482 (M0.3.66 missing-Primary recovery regression).

## Import / Integration

No scene import or asset attachment is required. The regression is part of the existing Production SurfaceWorld Save/Load workflow and the full Godot 4.3 headless compatibility gate. The dedicated workflow runs on Linux and native Windows, uses a SHA-pinned checkout, disables persisted checkout credentials, and verifies the official Godot 4.3 Windows archive SHA-256 before execution.

## Validation Status — runtime/test HEAD completed

Runtime and test changes at PR #483 HEAD `c4a39e712683d077a3825637e0a78f5e80998012` completed exact-head validation:

- Dedicated Production SurfaceWorld Save Validation [Run 46567249414](https://github.com/qaqp980520-prog/2126-Survival/actions/runs/46567249414): Linux **10/10** and native Windows **8/8** successful.
- Both platform logs contain 473 PASS markers. All **20 M0.3.67 assertions** passed on both platforms: 15 post-promotion Previous-preservation / verification-failure / retry assertions and five `.restore.tmp` sidecar symlink rejection / target-byte-preservation assertions.
- Linux log: 803 lines / 79,427 characters. Windows log: 743 lines / 77,986 characters.
- Full Godot 4.3 Compatibility Gate [Run 46567249101](https://github.com/qaqp980520-prog/2126-Survival/actions/runs/46567249101): **553/553 steps successful, 0 failed, 0 skipped**.
- Full Gate log: 84,634 lines / 7,744,775 characters / 78,277 PASS markers. All 553 job steps completed successfully, including Production SurfaceWorld steps 205/206/211, world-seed step 261, all-layer cache lifecycle step 305, randomized terrain soaks 431/441, and clean-workspace verification step 550.
- Full log audit: 26 warnings retained (19 filled-width `draw_rect()`, one nested KROLL project, five intentional mineral rollback/recovery diagnostics, and one underground window rollback diagnostic). All 331 raw ERROR/FAIL keyword matches were echoed workflow guard source; no actual Script, Parse, Runtime, ERROR, FAIL, or SKIP diagnostics were found. No ObjectDB leak or Orphan StringName diagnostics.
- The PR merge-ref commit `53cfd6e99b58869248a9225a5d018473e5f9af44` has the same tree as tested HEAD: `66f0d569cf3ee55a3177462b8eb197f3aab126e3`.
- Local Godot 4.3 is unavailable; runtime validation was performed by GitHub Actions.

This closeout changes documentation only. The new documentation commit will trigger the repository's `docs/**` Full Gate path; the prior exact-head runs above validate the runtime/test HEAD `c4a39e7...`, not the new documentation-only commit. Keep the PR Draft until the new commit's required checks complete and parent-first independent review is available.

## Limitations

This validates application-level artifact preservation and recovery retry behavior. It does not establish OS-level `fsync` / namespace durability, hardware cache persistence, or physical power-loss safety. The extra temporary copy adds a bounded file copy during interrupted recovery; performance impact on large saves has not been benchmarked. No macOS, iOS, Android, or physical-device durability validation is claimed.

## Next Step

Complete the Full Gate triggered by this documentation closeout, then keep PR #483 Draft pending independent parent-first review of #452 → #481 → #482 → #483. Do not merge this child independently of its parent chain.
