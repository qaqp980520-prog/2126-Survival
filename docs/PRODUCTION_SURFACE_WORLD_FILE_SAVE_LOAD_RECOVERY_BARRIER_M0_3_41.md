# M0.3.41 — File-level Save/Load Recovery Barrier Regression

## Purpose

Prove that the production SurfaceWorld file-level save and load entry points fail closed while an underground Registry-pair recovery barrier is pending, without changing the current primary save or live world state.

## Files

- `tests/production_surface_world_test.gd`: extend `_test_world_save_recovery_gate()` with a valid primary save before barrier injection, blocked `save_game()` and `load_game()` calls while the barrier is pending, exact primary-byte preservation, world-state preservation, and successful save/load after the barrier clears.
- `docs/PRODUCTION_SURFACE_WORLD_FILE_SAVE_LOAD_RECOVERY_BARRIER_M0_3_41.md`: this version record.

## Dependencies

- `world/SurfaceWorld.gd` — `save_game()`, `load_game()`, `get_last_save_report()`, and `_get_world_save_recovery_barrier_report()`.
- `systems/SurfaceWorldSaveStore.gd` — atomic primary write and cleanup of save-family sidecars.
- `PendingRegistryPairDirector` test fixture in `tests/production_surface_world_test.gd`.
- Existing #449 Registry-pair recovery barrier and #452 Durable SaveStore integration.

## Import and test

No runtime import step beyond the existing Godot project import is added. The regression runs as part of `tests/production_surface_world_test.gd` under Godot 4.3 headless and the dedicated Production SurfaceWorld Save Validation workflow.

The fixture writes a valid primary file before injecting the barrier, records its exact bytes, then asserts both file-level entry points return false with phase `recovery_barrier` and reason `injected_pair_recovery`. It verifies the primary bytes, mineral/crop/world-object registries, inventory, player position, world seed, and loaded chunk window remain unchanged. After restoring the original Director, normal save and load must succeed again.

## Test status

Source change staged for the #452 parent-synchronized candidate. Static anchor checks passed during authoring. Godot 4.3 Full Gate and dedicated Save Validation are required before promoting the existing PR #452 branch.

## Limitations

This is deterministic failure-injection coverage. It does not simulate physical disk removal, power loss, or platform-specific filesystem semantics.

## Next

Run exact-candidate Full Gate, then expected-SHA promote the existing PR #452 branch to trigger PR merge-candidate and dedicated Save Validation workflows. Keep main untouched until independent review and all required checks pass.
