# M0.3.58 — UndergroundMineDirector Controller Recovery Barrier Regression

Date: 2026-11-29

## Purpose

Close the remaining Issue #445 data-integrity and test gaps: make MineralVeinRegistry chunk-set snapshot capture side-effect-free on invalid live data, inject a pending MineralChunkController recovery barrier during Director compensation, and prove fail-closed behavior plus safe later reconciliation.

## Regression coverage

0. **Side-effect-free mineral snapshot capture**
   - Build the selected chunk snapshot from local copies of saved records and live-node records; keep validation in the separate `validate_chunk_set_snapshot()` preflight.
   - If a live record is invalid, the caller's preflight rejects the local snapshot while `_saved_records` remains unchanged.
   - A later valid capture and preflight succeed after the invalid live field is corrected.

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

- `systems/MineralVeinRegistry.gd` — side-effect-free selected chunk snapshot capture.
- `tests/mineral_vein_registry_atomicity_test.gd` — invalid live record capture preserves last known-good saved records.
- `tests/underground_mine_director_test.gd` — Controller recovery success, fail-closed, and later-retry scenarios.
- `tests/world_object_state_registry_test.gd` — chunk-set stable-ID collision and global string/property budget regressions.
- `docs/UNDERGROUND_MINE_DIRECTOR_CONTROLLER_RECOVERY_BARRIER_REGRESSION_M0_3_58.md` — version specification and validation record.

## Dependencies and integration

- PR #444 supplies the chunk-scoped WorldObject Registry recovery API.
- PR #447 supplies the scoped Mineral/WorldObject Registry transaction and Director compensation flow.
- Downstream PRs #448, #449, #452, #459, #460, and #461 must be re-synchronized after this test change is promoted into #447.

## Import and execution

No asset import or project-setting change is required. The regression is part of the existing Godot 4.3 headless test suite and is exercised by the existing `Godot Full Compatibility Gate`.

## Production scope

One production fix in `MineralVeinRegistry.gd` plus regression tests and documentation. No save schema, scene, Autoload, Project Settings, or external dependency is modified.

## Validation status — Run 489

- Static review: complete for the M0.3.58 candidate and its parent/child merge. The three-way merge of the Director test file had no overlapping edit ranges; the merged file retains both Controller recovery and Registry-pair compensation scenarios.
- M0.3.58 candidate PR #463 Full Compatibility Gate: **553/553**, 0 failed, 0 skipped — [Run 46241749053](https://github.com/qaqp980520-prog/2126-Survival/actions/runs/46241749053).
- Parent PR #447 merge-candidate Full Compatibility Gate against #444: **553/553**, 0 failed, 0 skipped — [Run 46242631664](https://github.com/qaqp980520-prog/2126-Survival/actions/runs/46242631664).
- Combined PR #448 parent-sync candidate Full Compatibility Gate: **553/553**, 0 failed, 0 skipped — [temporary validation PR #464 / Run 46242853117](https://github.com/qaqp980520-prog/2126-Survival/actions/runs/46242853117). Critical steps 121 (MineralVeinRegistry), 155 (WorldObjectStateRegistry), 212 (UndergroundMineDirector), 431 (historical terrain soak), 441 (extended terrain soak), and 550 (clean workspace) all passed.
- PR #448's branch was promoted to the exact same tested merge commit after the #447 and #464 gates passed. This documentation/source-comment correction is a new commit on #448; its own post-correction Full Gate is pending and must pass before further promotion.
- The runs above used GitHub Actions' Godot 4.3 container. Local Godot 4.3 is not installed; no local engine run is claimed.

## Limitations

The pending Controller barrier is injected through a deterministic proxy. This verifies the Director's orchestration order and fail-closed behavior; it does not replace the separate tests of the real Controller's internal recovery mechanisms. The mineral snapshot test verifies that an invalid live record cannot poison the last known-good saved record during capture and subsequent preflight.

The same candidate also extends `tests/world_object_state_registry_test.gd` to prove that chunk-set validation and restore still enforce the Registry-wide aggregate string-character and property-count budgets. The tests reject over-budget chunk-set payloads without changing existing records. The same suite now also explicitly rejects stable-ID collisions during chunk-set restore, in addition to stable-ID reassignment, foreign-chunk records, duplicate chunk-set IDs, and write-lease violations.

## Next step

Complete the post-correction Godot 4.3 Full Compatibility Gate on PR #448's updated head. If it passes, continue parent-first synchronization to PR #449, then revalidate #452 and the #459/#460/#461 save-recovery chain. Keep main unchanged until independent review and branch protection are in place.