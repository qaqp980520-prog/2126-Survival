# Production SurfaceWorld Missing-Primary Previous-Restore Failure Regression — M0.3.66

## Purpose

Add explicit regression coverage for the distinct interrupted-recovery state where the Primary file is absent, a valid `.previous` file exists, and the Previous-to-Primary rename fails.

The existing M0.3.65 coverage exercised restore failure after an invalid Primary had first been archived. This case has no Primary to archive, so no archive rollback should be attempted. The recovery report must still fail closed and preserve the valid Previous artifact for a later retry.

## Scope

- Test-only change; no production GDScript, save schema, serialized payload, or scene changes.
- Target: `tests/production_surface_world_test.gd`.
- Added 13 assertions for:
  - restore failure is reported;
  - `recovery_required` remains true;
  - `rollback_attempted` is false;
  - `rollback_error` remains `OK` because no rollback was attempted;
  - `archive_path` is empty;
  - Primary remains absent;
  - Previous remains present and byte-identical;
  - retry succeeds after the injected rename obstruction is removed;
  - restored Primary bytes equal the original valid bytes.

## Dependencies

- Godot 4.3 GDScript.
- `SurfaceWorldSaveStore.recover_interrupted_write()`.
- Existing injectable `rename_operation: Callable`.
- Existing production SurfaceWorld payload validator and test cleanup helper.
- Parent PR #481, M0.3.65 Previous restore rollback diagnostics.

## Import / Integration

No asset import or scene attachment is required. The test is executed by the existing Production SurfaceWorld Save/Load validation workflow and the full Godot 4.3 headless compatibility gate.

## Validation Status — Exact HEAD Completed

PR #482 exact HEAD: `a2e687d392cd560a27d624120d9fcc4c48e9ba27`.

- Dedicated Production SurfaceWorld Save/Load [Run 46549496548](https://github.com/qaqp980520-prog/2126-Survival/actions/runs/46549496548): **10/10 steps successful**; all **13/13 new assertions PASS**.
- Full Godot 4.3 Compatibility Gate [Run 46549496482](https://github.com/qaqp980520-prog/2126-Survival/actions/runs/46549496482): **553/553 steps successful, 0 failed, 0 skipped**.
- Full Gate log audit: 84,601 lines / 7,742,016 characters / 78,256 PASS markers; 26 Godot warnings retained; no actual Script, Parse, Runtime, ERROR, or FAIL diagnostics after excluding echoed workflow shell-guard source; no ObjectDB leak or Orphan StringName diagnostics.
- Exact merge-ref tree matched the tested PR head tree.
- Local Godot 4.3 is unavailable; runtime validation was performed by the exact-head GitHub Actions jobs above.

## Limitations

This regression validates application-level recovery behavior and byte preservation. It does not prove OS-level `fsync` / namespace durability, hardware cache persistence, or physical power-loss safety.

## Next Step

Keep PR #482 Draft until parent-first independent review of #481/#452 is available. The follow-up M0.3.67 audit investigates preservation of the valid Previous artifact through post-promotion verification; it is tracked separately and must pass its own exact-head CI before integration.
