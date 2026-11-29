# M0.3.42 — Registry-pair Barrier Test Fixture Ownership Compatibility

## Problem

The M0.3.41 production file-level save/load recovery-barrier test used a fixed user:// save path and called _cleanup_save_test_files() before it had claimed ownership. The parent #459 test-fixture isolation layer intentionally refuses to clean paths outside its per-run ownership registry. When #452 M0.3.41 and #459 were combined, the Production SurfaceWorld integration step emitted two real ERROR diagnostics for the unclaimed path and exited with code 1.

## Fix

- Replace the fixed path with _test_user_path("registry_pair_barrier"), which includes the unique per-run prefix.
- Claim the save family with _claim_test_save_path() before the first save.
- Fail the test immediately if the claim cannot be obtained.
- Remove the pre-clean call; a unique path must be unused before it is claimed.
- Keep the existing final _cleanup_save_test_files() call, which now cleans only the claimed path.

## Files

- tests/production_surface_world_test.gd — update _test_world_save_recovery_gate().
- docs/PRODUCTION_SURFACE_WORLD_REGISTRY_PAIR_BARRIER_TEST_FIXTURE_OWNERSHIP_M0_3_42.md — this version record.

## Dependencies

- #452 M0.3.41 file-level save/load recovery-barrier regression.
- #459 per-run save fixture ownership and guarded cleanup helpers.
- _test_run_prefix, _test_user_path(), _claim_test_save_path(), and _cleanup_save_test_files().

## Import

No new runtime import. The regression remains in the root Godot project and runs through tests/production_surface_world_test.gd.

## Test status

- Failure evidence: exact #459 merge candidate b5204da... failed only Production SurfaceWorld integration step #205 with two real errors: Refusing to clean an unclaimed test save path. The production test marker printed, but the shell guard correctly exited 1.
- Static fix: replace fixed path with unique per-run path, claim before use, remove unsafe pre-clean.
- Godot 4.3 exact Full Gate: pending on the corrected candidate. Do not promote #459 until it passes.

## Limitations

This is test-fixture ownership compatibility; it does not change runtime save semantics. The test still uses deterministic failure injection and does not simulate physical disk removal or power loss.

## Next

Run the exact corrected #459 merge candidate through the full Godot 4.3 gate. If successful, preserve the backup and advance the existing #459 branch with expected-SHA and force=false. Then run the PR merge-candidate gate and dedicated save validation. Keep main untouched until independent review.
