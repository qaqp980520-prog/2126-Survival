# M0.3.60 — Valid Committed Backup Takes Precedence Over Uncommitted Temp

Date: 2026-11-29

## Purpose

Close the backup branch of the interrupted-write recovery precedence matrix. M0.3.59 proves that a valid staged `.previous` wins over a newer valid but uncommitted `.tmp`. This regression proves the next committed fallback: when `.previous` is invalid, a valid committed `.bak` must still win over the newer uncommitted Temp.

## Crash-state fixture

The production SurfaceWorld save test creates an interrupted second-write state:

- Primary is absent because it was already staged.
- `.previous` contains corrupt bytes.
- `.bak` contains the exact last committed Primary and passes full envelope plus payload validation.
- `.tmp` contains a newer fully valid payload with a different inventory count, but it has not been promoted and is therefore uncommitted.

The test requires recovery to archive the invalid Previous, promote the committed Backup to Primary, preserve the Backup and newer Temp byte-for-byte, and load the committed inventory through the public `SurfaceWorld.load_game()` entry point.

## Versioned files

- `tests/production_surface_world_test.gd` — adds a uniquely claimed backup-precedence fixture, full envelope/payload validation, exact byte-preservation assertions, archive verification, and public load verification.
- `docs/PRODUCTION_SURFACE_WORLD_VALID_BACKUP_OVER_UNCOMMITTED_TEMP_M0_3_60.md` — this version record.

## Dependencies

- Production durable Save/Load: [PR #452](https://github.com/qaqp980520-prog/2126-Survival/pull/452).
- Verified interrupted-write recovery: [PR #459](https://github.com/qaqp980520-prog/2126-Survival/pull/459).
- Invalid-Previous Temp fallback and recovery barrier: [PR #461](https://github.com/qaqp980520-prog/2126-Survival/pull/461).
- Previous precedence regression: [M0.3.59](https://github.com/qaqp980520-prog/2126-Survival/pull/461).

## Import and execution

No asset import, migration, save-schema change, scene, Autoload, Project Settings, or external dependency is required.

Repository-root commands:

```bash
godot --headless --path . --editor --quit
godot --headless --path . --script res://tests/production_surface_world_test.gd
```

The exact candidate must pass both the Production SurfaceWorld Save Validation workflow and the full Godot 4.3 Compatibility Gate before promotion.

## Validation status

- Candidate starts from PR #461 HEAD `935e9a6f687c50d26bbcd5f3da8cae7907b109c9`.
- Test code is test-only; production runtime behavior is unchanged.
- Exact-head CI is pending.
- Local Godot 4.3 is unavailable in the authoring container; no local engine pass is claimed.

## Limitations

Headless CI does not establish OS-level power-loss durability or filesystem fsync guarantees, nor does it replace Windows filesystem, mobile, GPU/rendering, or target-device QA.

## Next step

Run exact-head Dedicated Save Validation and Full Godot 4.3 Compatibility Gate. Audit complete logs and verify the candidate merge-ref tree equals its HEAD tree. If both gates pass, promote into PR #461 with an expected-SHA non-force fast-forward and verify the product PR's updated CI. Keep main unchanged and require independent review before release merge.
