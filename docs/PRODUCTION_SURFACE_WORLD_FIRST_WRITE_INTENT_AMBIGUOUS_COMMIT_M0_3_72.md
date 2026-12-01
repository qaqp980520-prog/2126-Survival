# Production SurfaceWorld First-Write Promotion Intent Ambiguous Commit Recovery — M0.3.72

## Purpose

Close an ambiguous marker-commit outcome in the first-write transaction introduced by M0.3.70 and hardened by M0.3.71.

The intent writer previously treated every non-OK return from the .promotion.tmp to .promotion rename callback as proof that the marker was not committed. If a rename adapter or injected operation performs the rename but then reports an error, write_atomic() can interpret the absent recovery_required field as false and delete the verified .restore.tmp candidate even though a persistent promotion marker is present. That removes the recovery source needed by the marker.

## Runtime change

Target: systems/SurfaceWorldSaveStore.gd, _write_promotion_intent() and the existing write_atomic() failure branch.

- After a non-OK marker rename result, inspect the destination marker path before treating the operation as uncommitted.
- If the marker file or directory exists, return recovery_required=true, retain the marker path, parse the file marker, and compare the expected format ID, version, and SHA-256 fields. Propagate marker_matches_expected and per-field marker_validation diagnostics through write_atomic() to the caller.
- Do not delete the marker or the first-write recovery candidate when a destination marker is present; let the existing recovery barrier validate or reject the marker.
- If no destination marker exists, clean the uncommitted marker temp and retain the existing M0.3.71 candidate-cleanup behavior.

## Regression coverage

Target: tests/production_surface_world_test.gd.

Adds 13 deterministic assertions for an ambiguous marker commit:

1. A fault-injection callback performs the marker rename successfully and then returns an error.
2. The write reports promotion_intent_promotion_failed_with_marker_present and recovery_required=true.
3. The committed marker and verified .restore.tmp candidate remain present; the Primary is not prematurely promoted.
4. The candidate bytes match the requested first-write envelope exactly.
5. The marker parses and contains the expected SHA-256 plus the explicit empty previous digest.
6. Recovery consumes the persistent marker, restores the exact Primary bytes, and removes all first-write sidecars.

This is a deterministic fault-injection test of an ambiguous operation result. It does not claim that the native rename API normally returns an error after a successful rename.

## Additional marker-destination directory obstruction regression

The same first-write transaction now has a separate regression for a destination obstruction race: the injected rename adapter creates a directory at the `.promotion` destination and returns an error instead of committing the marker file.

The test executes 16 unconditional regression assertions plus one conditional stale-fixture cleanup guard. It verifies that:

- The writer reports an ambiguous marker-present outcome and keeps `recovery_required=true`.
- The directory is not misreported as a valid marker file.
- The verified `.restore.tmp` candidate and `.promotion.tmp` marker temp remain available; Primary is not promoted.
- Recovery fails closed with `promotion_intent_path_is_directory` while the obstruction exists.
- After the obstruction is removed, recovery does not invent a committed transaction; the next write performs stale-sidecar cleanup and succeeds with exact Primary bytes.
- All first-write sidecars are removed only after the retried Primary verifies.

This is a deterministic test of a path-obstruction race. It does not claim that a normal native rename creates a directory or that this test proves power-loss durability.

## Files and dependencies

- systems/SurfaceWorldSaveStore.gd
- tests/production_surface_world_test.gd
- docs/PRODUCTION_SURFACE_WORLD_FIRST_WRITE_INTENT_AMBIGUOUS_COMMIT_M0_3_72.md
- Parent PR #487 / M0.3.71, exact HEAD da001cc23f3c441098306e9846b05219b959253c.
- Godot 4.3 GDScript; existing _write_promotion_intent(), write_atomic(), recover_interrupted_write(), payload validator, and injectable rename_operation: Callable.

No save-envelope schema change, promotion-intent format change, scene import, autoload, Project Settings, or external dependency is required.

## Import and integration

No manual import or scene wiring is required. The existing root-project Godot 4.3 Full Compatibility Gate and Production SurfaceWorld Save Validation execute the regression. The dedicated workflow runs on Linux and native Windows.

## Runtime/test HEAD validation — completed

Runtime/test HEAD: 1dacc6d1da9a0493145344dbd2952145c0c0ffe5.

- Dedicated Production SurfaceWorld Save Validation [Run 46603948547](https://github.com/qaqp980520-prog/2126-Survival/actions/runs/46603948547): Linux 10/10 and native Windows 8/8; 651 PASS markers per platform. All 13 M0.3.72 assertions passed on both platforms.
- Linux dedicated log: 981 lines / 98,034 characters / 651 PASS markers.
- Windows dedicated log: 921 lines / 96,774 characters / 651 PASS markers.
- The marker_validation report on both platforms shows file_exists=true, parse_error=0, is_dictionary=true, format_id_matches=true, version_is_integer=true, version_matches=true, expected_sha256_matches=true, previous_sha256_matches=true.
- Full Godot 4.3 Compatibility Gate [Run 46603948775](https://github.com/qaqp980520-prog/2126-Survival/actions/runs/46603948775): 553/553 successful, 0 failed, 0 skipped.
- Full log: 84,800 lines / 7,762,702 characters / 78,455 PASS markers / 26 Godot warnings plus one inherited Node.js 20 deprecation warning from parent #452 actions/checkout@v4.
- All 331 raw ERROR/FAIL/SKIP keyword matches are echoed workflow guard source; no actual Script, Parse, Runtime, ERROR, FAIL, or SKIP diagnostics, ObjectDB leak, or Orphan StringName diagnostic.
- Key integration and regression steps 205 (Production SurfaceWorld), 211 (Underground Mining), 237 (quick-use), 261 (world seed), 305 (all-layer cache), 310 (terrain patch persistence), 315 (all-chunk terrain reload), 431 and 441 (randomized 4×4 terrain soaks), 545 (world-bridge restore isolation), 547 (synchronous mineral lifecycle), 548 (asynchronous mineral contract), 550 (clean workspace), and 552 (container shutdown) all succeeded.
- PR merge-ref commit 21a3085579b2febea9c005f1dd3ec82917adc54d has zero changed files relative to tested HEAD 1dacc6d..., confirming the merge-ref tree equals the runtime/test HEAD tree.

Local Godot 4.3 is unavailable in this environment; all runtime validation above was executed by GitHub Actions.

## Exact-head validation history

Runtime/test HEAD `1dacc6d1da9a0493145344dbd2952145c0c0ffe5` completed:

- Dedicated Production SurfaceWorld Save Validation [Run 46603948547](https://github.com/qaqp980520-prog/2126-Survival/actions/runs/46603948547): Linux 10/10 and native Windows 8/8, 651 PASS markers per platform; all 13 M0.3.72 assertions passed on both.
- Full Godot 4.3 Compatibility Gate [Run 46603948775](https://github.com/qaqp980520-prog/2126-Survival/actions/runs/46603948775): 553/553 successful, 0 failed, 0 skipped.
- Full log: 84,800 lines / 7,762,702 characters / 78,455 PASS markers / 26 Godot warnings plus one inherited Node.js 20 deprecation warning. No actual Script, Parse, Runtime, ERROR, FAIL, or SKIP diagnostics, ObjectDB leak, or Orphan StringName diagnostic.
- Dedicated Linux log: 981 lines / 98,040 characters / 651 PASS markers. Windows log: 921 lines / 96,773 characters / 651 PASS markers. No actual engine/test diagnostics on either platform.
- Core SurfaceWorld, underground mining, quick-use, world-seed, all-layer cache, terrain persistence/reload, randomized 4×4 terrain soaks, restore isolation, mineral lifecycle, clean-workspace, and container-shutdown steps all succeeded.

Documentation-closeout HEAD `1696a52443f2fbc595824fef66393e6b3eea433a` also completed its own exact-head workflows:

- Dedicated Production SurfaceWorld Save Validation [Run 46605718823](https://github.com/qaqp980520-prog/2126-Survival/actions/runs/46605718823): Linux 10/10 and native Windows 8/8, 651 PASS markers per platform.
- Full Godot 4.3 Compatibility Gate [Run 46605718838](https://github.com/qaqp980520-prog/2126-Survival/actions/runs/46605718838): 553/553 successful, 0 failed, 0 skipped.
- Full log: 84,800 lines / 7,762,704 characters / 78,455 PASS markers / 26 Godot warnings. Anchored actual Script, Parse, Runtime, ERROR, FAIL, and SKIP diagnostics: 0. ObjectDB leak and Orphan StringName diagnostics: 0.
- Dedicated Linux log: 981 lines / 98,040 characters / 651 PASS markers. Native Windows log: 921 lines / 96,773 characters / 651 PASS markers. Anchored actual engine/test diagnostics: 0.
- Merge-ref commit `4e455200ea896bc693bd9b4069c596155270dabd` compares to the tested HEAD with zero changed files; the merge-ref tree matches the tested HEAD tree.
- Exact-head Full Gate job completed 553/553 steps successfully. Critical steps 205, 211, 237, 261, 305, 310, 315, 431, 441, 545, 547, 548, and 550 all passed.

This evidence update is documentation-only and does not alter runtime or test files. Its follow-up commit will trigger fresh exact-head CI; that follow-up result will be recorded in the PR discussion and Notion closeout without another documentation-only commit, preserving a stable tested HEAD.

Local Godot 4.3 is unavailable in this environment; runtime validation was performed by GitHub Actions.

## Limitations

This hardens application-level recovery from an ambiguous marker-commit result. It does not establish OS-level fsync, directory namespace durability, hardware-cache persistence, physical power-loss safety, macOS/iOS/Android behavior, or large-save performance.

## Next step

Run exact-head Linux/Windows and full Godot 4.3 CI, audit complete logs and merge-ref tree, then keep the PR Draft pending parent-first independent review of #452 → #481 → #482 → #483 → #484 → #485 → #486 → #487 → this child. Do not merge main.
