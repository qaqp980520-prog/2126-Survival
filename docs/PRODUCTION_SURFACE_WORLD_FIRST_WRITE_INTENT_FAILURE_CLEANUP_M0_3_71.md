# Production SurfaceWorld First-Write Intent Commit Failure Cleanup — M0.3.71

## Purpose

Close a cleanup gap in the first-ever-save transaction introduced by M0.3.70.

When no valid Primary or Backup exists, `write_atomic()` copies the verified `.tmp` into `.restore.tmp` before committing the persistent `.promotion` intent. If the intent commit fails before a marker is committed, the candidate is not an authoritative recovery source. The previous implementation returned the intent error but left this uncommitted candidate behind.

## Runtime change

Target: `systems/SurfaceWorldSaveStore.gd`.

- Preserve `.restore.tmp` when the intent writer reports `recovery_required=true` (marker state committed or uncertain).
- Remove the uncommitted candidate when the intent writer reports no recovery transaction.
- Return `first_write_candidate_cleanup_succeeded` separately, without falsely setting `recovery_required`.
- Continue removing the ordinary `.tmp` write candidate.

## Regression coverage

Target: `tests/production_surface_world_test.gd`.

Adds **11 new `_expect()` assertions**:
1. Inject failure specifically at `.promotion.tmp` → `.promotion` for a first-ever save.
2. Confirm the original intent-promotion failure is reported before Primary promotion.
3. Confirm an uncommitted intent does not falsely set `recovery_required`.
4. Confirm candidate cleanup is reported as successful.
5. Confirm no Primary, committed marker, marker temp, or `.restore.tmp` remains.
6. Confirm recovery reports `no_interrupted_write` rather than inventing a transaction.
7. Retry the same first-write save without fault injection.
8. Confirm the exact requested envelope is persisted and all first-write sidecars are cleaned.

The full 11 new assertions were inspected directly in both native platform logs and passed on Linux and Windows.

## Files and dependencies

- `systems/SurfaceWorldSaveStore.gd`
- `tests/production_surface_world_test.gd`
- `docs/PRODUCTION_SURFACE_WORLD_FIRST_WRITE_INTENT_FAILURE_CLEANUP_M0_3_71.md`
- Parent PR #486 / M0.3.70, exact parent HEAD `a014f58cf5cb0ca13b33443b32901d51fddc4b3e`.
- Runtime/test commit `59fd7748895ce8df4d0789e73f4469b2c5b02bd8`.
- No save-envelope or promotion-intent schema change, scene import, autoload, Project Settings, or external dependency.

## Import and integration

No manual import, scene wiring, autoload, or Project Settings change is required. Existing root-project Godot 4.3 Full Compatibility Gate and Production SurfaceWorld Save Validation execute the regression. Dedicated validation runs on Linux and native Windows.

## Exact runtime/test HEAD validation

Runtime/test HEAD `59fd7748895ce8df4d0789e73f4469b2c5b02bd8` completed:

- Dedicated Production SurfaceWorld Save Validation [Run 46598527707](https://github.com/qaqp980520-prog/2126-Survival/actions/runs/46598527707): Linux **10/10**, native Windows **8/8**.
- Linux log: 968 lines / 96,395 characters / 638 PASS markers.
- Windows log: 908 lines / 95,123 characters / 638 PASS markers.
- Both logs contain all 11 new M0.3.71 PASS lines. No actual Script, Parse, Runtime, ERROR, FAIL, or SKIP diagnostics; raw keyword matches are echoed workflow guard source.
- Full Godot 4.3 Compatibility Gate [Run 46598527736](https://github.com/qaqp980520-prog/2126-Survival/actions/runs/46598527736): **553/553 successful, 0 failed, 0 skipped**.
- Full log: 84,787 lines / 7,761,064 characters / 78,442 PASS markers / 26 warnings. All 331 raw ERROR/FAIL/SKIP keyword hits are echoed workflow guard source; no actual engine errors, ObjectDB leaks, or Orphan StringName diagnostics.
- Production SurfaceWorld Integration (step 205), Underground Mining Integration (211), world-seed integration (261), all-layer cache lifecycle (305), randomized 4×4 terrain soaks (431 and 441), world-bridge restore isolation (545), synchronous mineral lifecycle (547), asynchronous mineral contract (548), and clean workspace (550) all passed.
- PR merge-ref commit `e69d0af0c8a5ab008fdae4d660dcc02470405008` has Tree `26e35f370253bff9201ebf83c49883f155a4aa3d`, exactly equal to the tested runtime/test HEAD Tree.

## Documentation-closeout validation

This documentation-only commit will trigger a fresh Dedicated Save and Full Compatibility Gate. The new documentation HEAD must complete both workflows and have its complete logs and merge-ref tree audited before it is described as fully validated.

## Limitations

This is application-level cleanup for a first-write intent commit failure. It does not establish OS-level `fsync`, directory namespace durability, hardware-cache persistence, physical power-loss safety, macOS/iOS/Android behavior, or large-save performance.

Local Godot 4.3 is unavailable in this environment; engine validation is performed by GitHub Actions.

## Next step

Complete exact-head CI for the documentation-closeout commit, audit Full Gate/Linux/Windows logs and merge-ref tree equality, then keep PR #487 Draft pending parent-first independent review of #452 → #481 → #482 → #483 → #484 → #485 → #486 → #487. Do not merge main.
