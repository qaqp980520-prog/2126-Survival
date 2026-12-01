# Production SurfaceWorld Missing-Primary Previous-Restore Failure Regression — M0.3.66

## Purpose

Add explicit regression coverage for the distinct interrupted-recovery state where the Primary file is absent, a valid `.previous` file exists, and the Previous-to-Primary rename fails.

The existing M0.3.65 coverage exercised restore failure after an invalid Primary had first been archived. This case has no Primary to archive, so no archive rollback should be attempted. The recovery report must still fail closed and preserve the valid Previous artifact for a later retry.

## Scope

- Test-only change; no production GDScript, save schema, serialized payload, or scene changes.
- Target: `tests/production_surface_world_test.gd`.
- Add assertions for:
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

## Validation Status

Pending exact-head CI for this branch. Local Godot 4.3 is unavailable in this environment; no local engine test is claimed.

## Limitations

This regression validates application-level recovery behavior and byte preservation. It does not prove OS-level `fsync` / namespace durability, hardware cache persistence, or physical power-loss safety.

## Next Step

Run the dedicated Production SurfaceWorld Save/Load workflow and the full Godot 4.3 compatibility gate against the exact PR head, then audit the complete logs before considering integration into #481.
