# M0.3.58 — UndergroundMineDirector Controller Recovery Barrier Regression

Date: 2026-11-29

## Purpose

Close the remaining Issue #445 regression gap: prove that `UndergroundMineDirector` resolves a pending `MineralChunkController` recovery barrier before it mutates chunk or Registry state during transaction compensation.

## Regression coverage

The existing `FailOnceUnloadController` test proxy now supports deterministic Controller-recovery injection at the exact point where the chunk factory rejects a later planned load.

1. **Recovery succeeds before compensation**
   - The factory first registers a partial new chunk, then injects a pending Controller recovery barrier and rejects the next chunk.
   - The proxy records that the partial chunk is still loaded when `recover_failed_chunk_load()` is called.
   - The Director clears the barrier before it removes the partial chunk and restores the scoped Registry pair.
   - The failed window transaction reports a complete rollback.

2. **Recovery cannot complete**
   - The test first writes newer values to an unrelated loaded mineral vein, an unrelated unloaded mineral record, and an unrelated world-object record.
   - The factory then injects a Controller recovery that refuses to complete.
   - The Director reports an incomplete rollback, leaves the partial chunk registered for recovery, and does not replay the stale Registry snapshot.
   - The newer unrelated records remain unchanged.

3. **Later recovery and reconciliation**
   - A subsequent Director sync retries the pending Controller recovery first.
   - After recovery succeeds, the Director reconciles the actual loaded chunk IDs and removes the partial chunk from the failed transaction.
   - The managed window returns to its bounded nine-chunk state.

## Files

- `tests/underground_mine_director_test.gd`
- `docs/UNDERGROUND_MINE_DIRECTOR_CONTROLLER_RECOVERY_BARRIER_REGRESSION_M0_3_58.md`

## Dependencies and integration

- PR #444 supplies the chunk-scoped WorldObject Registry recovery API.
- PR #447 supplies the scoped Mineral/WorldObject Registry transaction and Director compensation flow.
- Downstream PRs #448, #449, #452, #459, #460, and #461 must be re-synchronized after this test change is promoted into #447.

## Import and execution

No asset import or project-setting change is required. The regression is part of the existing Godot 4.3 headless test suite and is exercised by the existing `Godot Full Compatibility Gate`.

## Production scope

Test-only change. No production runtime GDScript, save schema, scene, Autoload, Project Settings, or external dependency is modified.

## Validation status

- Static review: pending final branch diff review.
- Godot 4.3 focused and full CI: pending.
- Do not treat the existing #447 553/553 result as validation of this new test.

## Limitations

The pending Controller barrier is injected through a deterministic proxy. This verifies the Director's orchestration order and fail-closed behavior; it does not replace the separate tests of the real Controller's internal recovery mechanisms.

The same candidate also extends `tests/world_object_state_registry_test.gd` to prove that chunk-set validation and restore still enforce the Registry-wide aggregate string-character and property-count budgets. The tests reject over-budget chunk-set payloads without changing existing records. The same suite now also explicitly rejects stable-ID collisions during chunk-set restore, in addition to stable-ID reassignment, foreign-chunk records, duplicate chunk-set IDs, and write-lease violations.

## Next step

Run the focused UndergroundMineDirector/Controller integration test and the complete Godot 4.3 Full Compatibility Gate on the final candidate. Promote to PR #447 only after both pass, then re-synchronize and revalidate the downstream PR chain.