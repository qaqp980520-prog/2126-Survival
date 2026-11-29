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
- `.github/workflows/godot-validation.yml` — raises only the production SurfaceWorld integration step timeout from 40 seconds to 90 seconds, with a 5-second forced-kill grace period.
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
