# M0.3.61 — Valid Primary Takes Precedence Over Recovery Sidecars

Date: 2026-11-29

## Purpose

Complete the highest-priority branch of the interrupted-write recovery precedence matrix. M0.3.59 proves that a valid staged `.previous` wins over an uncommitted Temp when Primary is absent. M0.3.60 proves that a valid committed Backup wins over an uncommitted Temp when Previous is corrupt. This regression verifies that an already-valid committed Primary remains authoritative when all lower-priority sidecars are present.

## Recovery fixtures

The production SurfaceWorld regression adds two independently claimed fixtures.

### Valid Previous cleanup

- Primary contains a fully valid committed snapshot.
- `.previous` contains a different, fully valid older committed snapshot.
- `.bak` contains a valid committed Backup.
- `.tmp` contains a newer fully valid but uncommitted payload with a different world seed and inventory count.

Expected behavior:
- Recovery reports `primary_already_valid`.
- Primary remains byte-for-byte unchanged.
- The stale valid Previous is removed only after Primary validation.
- Backup and Temp remain byte-for-byte unchanged.
- Public `SurfaceWorld.load_game()` loads the Primary payload and reports `loaded_from_primary`.

### Corrupt Previous archival

- Primary contains the same fully valid committed snapshot.
- `.previous` contains corrupt bytes.
- `.bak` contains a valid committed Backup.
- `.tmp` contains a newer fully valid but uncommitted payload.

Expected behavior:
- Recovery reports `invalid_previous_archived`.
- The corrupt Previous is preserved byte-for-byte in a diagnostic archive.
- Primary remains byte-for-byte unchanged.
- Backup and Temp remain byte-for-byte unchanged.
- Public `SurfaceWorld.load_game()` loads the Primary payload and leaves the archive and sidecars unchanged.

The test adds 38 explicit assertions across the two fixtures.

## Versioned files

- `tests/production_surface_world_test.gd` — adds two uniquely claimed production save fixtures, full envelope/payload validation, byte-preservation checks, archive verification, and public load verification.
- `.github/workflows/godot-validation.yml` — raises the production SurfaceWorld integration step timeout from 40 seconds to 90 seconds (5-second forced-kill grace period) and the Full Gate job timeout from 15 minutes to 30 minutes after the post-promotion job exhausted its 15-minute budget.
- `docs/PRODUCTION_SURFACE_WORLD_VALID_PRIMARY_PRECEDENCE_M0_3_61.md` — this version record.

Test commits: `4bdbbde59cab365d0950f4ae68825105a7b54375` (two new precedence fixtures) and `4c001f446e4877a76d63641a3e6f8ad6f72dc82d` (retains the preceding M0.3.60 Backup-preservation assertion).

## Dependencies

- [PR #452 — Production SurfaceWorld Durable Save/Load](https://github.com/qaqp980520-prog/2126-Survival/pull/452).
- [PR #459 — Verified First-write Temp Recovery](https://github.com/qaqp980520-prog/2126-Survival/pull/459).
- [PR #461 — Invalid-Previous Temp Recovery and File-Recovery Barrier](https://github.com/qaqp980520-prog/2126-Survival/pull/461).
- [M0.3.59 — Valid Previous Precedence](https://github.com/qaqp980520-prog/2126-Survival/pull/461).
- [M0.3.60 — Valid Backup Precedence](https://github.com/qaqp980520-prog/2126-Survival/pull/461).

## Import and execution

No asset import, migration, save-schema change, scene, Autoload, Project Settings, or external dependency is required.

Repository-root commands:

```bash
godot --headless --path . --editor --quit
godot --headless --path . --script res://tests/production_surface_world_test.gd
```

## Validation status

- Work branch: `work/pr461-valid-primary-over-recovery-sidecars-2026-11-29-run495`.
- Base: exact product PR #461 HEAD `bc1abdbd831a5184a87bcaca81ec89890460c090`.
- Test commits: `4bdbbde59cab365d0950f4ae68825105a7b54375` (two new precedence fixtures) and `4c001f446e4877a76d63641a3e6f8ad6f72dc82d` (retains the preceding M0.3.60 Backup-preservation assertion).
- Static source checks: 38 new assertions, unique local declarations, tab indentation preserved, both fixtures included in unique-path claiming and cleanup; the existing M0.3.60 Backup-preservation assertion remains intact.
- Dedicated exact-head Production SurfaceWorld Save Validation [Run 46259781211](https://github.com/qaqp980520-prog/2126-Survival/actions/runs/46259781211): 10/10 success; all 38 M0.3.61 assertions passed, and the complete log contains no actual Script, Parse, Runtime, ERROR, or FAIL diagnostics.
- First Full Gate [Run 46259781179](https://github.com/qaqp980520-prog/2126-Survival/actions/runs/46259781179) failed only because step 205 reached the existing 40-second command timeout. The step ran from 12:02:47Z to 12:03:27Z; all 38 M0.3.61 assertions and the existing M0.3.60 Backup-preservation assertion emitted PASS, with no actual Script/Parse/Runtime/ERROR/FAIL diagnostic. The test did not reach its final success marker before timeout.
- The Full Gate timeout has therefore been increased to 90 seconds in workflow commit `0a2e78257846428c9ac2be30ffd6441dcbe971ab`; a new exact-head Full Gate is required and is pending.
- Local Godot 4.3 is unavailable in the authoring container; no local engine pass is claimed.

## Limitations

Headless CI does not establish OS-level power-loss durability or filesystem fsync guarantees, nor does it replace Windows filesystem, mobile filesystem, GPU/rendering, or target-device QA.

## Next step

Run the updated Full Gate with the 90-second production SurfaceWorld timeout, audit its complete log, and verify the candidate merge-ref tree equals the candidate HEAD tree. The Dedicated Save Validation is already successful on the unchanged test content. If the rerun succeeds, promote into product PR #461 with an expected-SHA non-force fast-forward, verify the product PR's updated CI, and keep main unchanged pending independent review.


## Final validation and promotion addendum — Run 496

The pending language above records the state when the candidate document was first written. The updated exact candidate validation and feature-branch promotion are now complete.

### Exact candidate validation

Candidate HEAD: `aa74e668a17e262d7de179a394a2dfc9c2d0f663`.

- Full Godot 4.3 Compatibility Gate [Run 46260438533](https://github.com/qaqp980520-prog/2126-Survival/actions/runs/46260438533): **553/553 job steps succeeded**; all 553 steps were read back as success.
- Dedicated Production SurfaceWorld Save Validation [Run 46260438475](https://github.com/qaqp980520-prog/2126-Survival/actions/runs/46260438475): **10/10 succeeded**; all 38 M0.3.61 assertions passed.
- Full log: 84,826 lines / 7,767,132 characters / 78,481 PASS markers / 26 existing Godot warnings. No actual Script, Parse, Runtime, ERROR, FAIL, ObjectDB leak, or Orphan StringName diagnostics.
- Dedicated log: 971 lines / 97,739 characters / 677 PASS markers / 2 existing warnings; no actual Script, Parse, Runtime, ERROR, or FAIL diagnostics.
- The production SurfaceWorld integration step passed under the updated 90-second timeout.
- Candidate PR #472 merge-ref commit `d89f4e2ac5d6bcc90e229d76861bcbcf511075fe` tree `f776f01e399b0717885280960b43cdf875030175` exactly matches candidate HEAD tree.

### Promotion into product PR #461

- The pre-promotion product HEAD `bc1abdbd831a5184a87bcaca81ec89890460c090` is preserved on `backup/pr461-before-m061-primary-precedence-2026-11-29-run495`.
- Product branch advanced to `aa74e668a17e262d7de179a394a2dfc9c2d0f663` using expected old SHA and `force=false`.
- Product PR #461 remains Open / Ready / Unmerged.
- Product merge-ref commit `3acb83c7dac851ee3be969a4056f604e7ef13d9b` has parents #459 HEAD `2c97cc740a873945f2a5d8a554d676cc9c074039` and promoted #461 HEAD `aa74e668...`; its tree is `f776f01e...`, identical to the tested candidate.
- Live compare #459 → #461: 26 ahead / 0 behind.
- Temporary validation PR #472 is Closed / Merged because its tested head was fast-forwarded into feature branch #461. This is not a merge into main.

### Post-promotion product validation

- Fresh product PR #461 Dedicated Save Validation [Run 46261779724](https://github.com/qaqp980520-prog/2126-Survival/actions/runs/46261779724): **10/10 succeeded**. Complete log: 971 lines / 97,739 characters / 677 PASS markers / 2 existing warnings; no actual engine error diagnostics.
- Product PR #461 Full Gate [Run 46261779732](https://github.com/qaqp980520-prog/2126-Survival/actions/runs/46261779732) was still in progress at the time of this addendum. Do not treat post-promotion Full Gate as complete until its final run result and full log are audited.

### Limits and next step

No production runtime GDScript, save schema, scene, Autoload, Project Settings, import configuration, or external dependency changed. No asset import or migration is required. Local Godot 4.3 is unavailable in the authoring container; all engine evidence above comes from GitHub Actions. Headless CI does not establish OS-level fsync/power-loss durability, Windows/mobile filesystem behavior, GPU/rendering, or target-device QA.

Next: finish and audit the fresh product #461 Full Gate, then continue parent-first independent review. Keep main unchanged pending independent approval and enforceable branch protection.


### Post-promotion Full Gate job-timeout finding and correction — Run 496

The fresh product #461 Full Gate [Run 46261779732](https://github.com/qaqp980520-prog/2126-Survival/actions/runs/46261779732) on exact HEAD `aa74e668a17e262d7de179a394a2dfc9c2d0f663` ended with conclusion `cancelled` after the workflow job's configured 15-minute budget was exhausted. This was not a test assertion failure:

- 514 job steps succeeded.
- 38 conditional steps were skipped.
- One active step was cancelled: step #510, `Import and parse KROLL Orbital Surveyor`.
- Failed steps: 0.
- Full log: 83,294 lines / 7,643,421 characters / 77,357 PASS markers / 24 warnings.
- No actual Script, Parse, Runtime, ERROR, FAIL, ObjectDB leak, or Orphan StringName diagnostics.
- The updated 90-second production SurfaceWorld integration step #205 and underground mining integration step #211 both completed successfully before the job-level cancellation.

The workflow's `timeout-minutes: 15` was therefore too tight for the complete 552-step matrix under the current runner load. This candidate raises the Full Gate job timeout to **30 minutes** while retaining the 90-second production SurfaceWorld step timeout. This is a CI reliability change only; no game runtime code, save schema, test logic, scenes, settings, or imports change.

The prior PR #473 Full Gate [Run 46262155970](https://github.com/qaqp980520-prog/2126-Survival/actions/runs/46262155970) was running with the old 15-minute job budget and is superseded by the new exact-head run after this workflow update. The new candidate must complete and its full log must be audited before promotion into #461.
