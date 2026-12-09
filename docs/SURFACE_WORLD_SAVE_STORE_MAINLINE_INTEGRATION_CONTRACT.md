# SurfaceWorld SaveStore Mainline Integration Contract

Status: design/porting gate; this document does not claim that SaveStore is present on `main` or that native archive movement is integrated.

## Source-of-truth baseline

- Base branch: `main`
- Baseline commit: `ec166b8131c38eda43a0131e91113d484e045b1f`
- The baseline commit message is `revert: remove accidentally added unreviewed SurfaceWorldSaveStore from main`.
- `systems/SurfaceWorldSaveStore.gd` is absent from this baseline (GitHub contents API returned 404).
- The reviewed 439-line feature artifact is available at commit `6b1ac65ed89bcce2d6a1fd0e5f77dc3871b40f39`, blob `ebc58eb63cdd4d3786a33128937e7c833f75e942`.
- The isolated native extension is on the feature stack, not configured by the root `project.godot`. The root project currently has no `[gdextension]` entry.

This is why the port must be reviewed as a dependency chain, not described as a small patch to an existing mainline SaveStore.

## Required port order

1. Review and port the SaveStore implementation and every helper/test dependency from its feature PR stack. Preserve the exact source commit and blob provenance in the integration PR.
2. Re-run the SaveStore's existing focused validation on the main-based integration branch before adding native behavior.
3. Port the native extension bootstrap and descriptor as a separate, explicit dependency. The current isolated descriptor uses `res://bin/linux/...` paths relative to `native/save_archive/project.godot`; those paths must be recalculated for the root project and verified in both editor and exported builds.
4. Keep non-Linux targets fail-closed. Do not add a generic rename fallback.
5. Add an independent archive-only callback to the six corrupt/invalid archive moves in the reviewed SaveStore source (feature blob above; source lines 164, 213, 259, 301, 314, 327). Do not replace the shared ordinary rename callback used by staging, backup promotion, or rollback.
6. Add caller-level tests proving destination collisions preserve both the existing destination and source, and native unavailability never falls back to an overwrite-capable operation.
7. Run exact-head Production SurfaceWorld Save Validation and the full Godot 4.3 compatibility gate. Keep all PRs unmerged until both pass.

## Native security boundary

The current C++ implementation performs path-based `lstat(source)` followed by `renameat2(..., RENAME_NOREPLACE)`. The destination no-replace operation is atomic, but the source directory entry can be replaced between the metadata check and syscall. Do not claim source-inode pinning or full adversarial race resistance.

Before production use, either:
- redesign the primitive around an opened source object and a supported descriptor-based operation with verified semantics; or
- explicitly constrain and enforce the source directory trust/permissions model, document the residual race, and obtain review.

Do not substitute `link/unlink`, copy/delete, inspect-then-rename, or overwrite-capable rename fallbacks.

## Evidence already available (isolated native project only)

- PR #504 exact head `1797a7a88ba466d3370cce0b636b40d564330472`: workflow 47663862017 succeeded.
- PR #505 exact head `311f34120fa07e83989f4bec9e4f03f9627c1ead`: workflow 47753632167 succeeded, including collision and concurrent contender smoke assertions.
- PR #506 exact head `5dcfa05e785c469512685e5026734822645d269a`: workflow 47848071514 succeeded; its smoke script includes missing-source, non-regular-source, and cross-parent negative-path assertions.

These are CI results for the isolated native test project. They are not evidence of root-project GDExtension packaging, exported-game loading, SaveStore wiring, or full production regression.

## Acceptance checklist

- [ ] SaveStore dependency chain is present on this main-based branch with provenance recorded.
- [ ] Existing SaveStore tests pass before native integration.
- [ ] Root-project GDExtension descriptor and library paths load in Godot 4.3.
- [ ] Export preset includes the correct Linux library; unsupported platforms fail closed.
- [ ] Six archive-only call sites use the new callback.
- [ ] Ordinary staging/promotion/rollback semantics remain unchanged.
- [ ] Collision and native-unavailable caller tests preserve all source/destination bytes.
- [ ] Source-entry race threat boundary is resolved or explicitly constrained and reviewed.
- [ ] Production Save Validation and full Godot 4.3 compatibility gate pass on exact PR head.

No code runtime test is claimed by this design document.


## Run 593 — exact dependency-closure audit (2026-12-08)

### Live ancestry and diff evidence

- Current main baseline remains `ec166b8131c38eda43a0131e91113d484e045b1f`; root `project.godot` blob `bcbe4cfddefa70571cb74d8649a25a4ae229908b` has only the application, display and rendering sections and no root `[gdextension]` entry.
- PR #452 is Open / Ready for Review / Unmerged (latest searchable update 2026-12-01); its recorded promoted feature HEAD is `151f0622f5128443d51c7cb7cf082c59f2639733`.
- Compare #449 base `c8ea73916be1eff208594301cc614fe58804d5de` → #452 candidate `151f0622f5128443d51c7cb7cf082c59f2639733`: 146 ahead / 0 behind; 29 changed paths. This is the bounded PR #452 increment, not a standalone one-file SaveStore patch.
- Compare main → #452 candidate: diverged, 245 ahead / 2 behind, merge base `7e0eedd2d8ef126ee38f30350fe115814da7c313`, 46 changed paths. Do not merge or cherry-pick the whole stack.
- Compare main → native #505 branch `feat/linux-archive-no-replace-run578`: diverged, 289 ahead / 2 behind, same merge base `7e0eedd...`. The native PR's isolated implementation must be ported as a narrow dependency, not by merging the branch.

### Confirmed production dependency closure from live PR #452 diff

The #452 → #449 diff contains these runtime integration paths (plus the listed tests/docs/workflow):

- `world/SurfaceWorld.gd` — production save/load entry points and orchestration.
- `systems/SurfaceWorldSaveStore.gd` — versioned envelope, validation, file replacement and recovery.
- `systems/MineralChunkController.gd`, `systems/MineralVeinRegistry.gd`, `systems/UndergroundMineDirector.gd`, `systems/WorldObjectStateRegistry.gd` — registry/streaming recovery participants.
- `systems/SurfaceTerrainPatch.gd`, `systems/WorldObjectStatefulProp.gd`, `systems/UndergroundMineLift.gd` — serialized participant compatibility changes.
- `systems/SurvivalQuickUse.gd`, `systems/SurvivalStamina.gd` — participant payload compatibility.
- `scripts/world.gd` — legacy/world entry integration.

The same diff also modifies `systems/MineralChunkLifecycleAdapter.gd`, `systems/MineralGridStreamingDirector.gd`, `systems/MineralMiningNode.gd`, and `systems/SurfaceTerrainAdjacencyBinder.gd`; these are not safe to omit without reviewing the caller graph and the PR #452 regression suite. Test changes include `tests/production_surface_world_test.gd`, `tests/mineral_chunk_controller_test.gd`, `tests/mineral_chunk_lifecycle_adapter_test.gd`, `tests/mineral_grid_streaming_director_test.gd`, `tests/mineral_vein_registry_atomicity_test.gd`, `tests/underground_mine_director_test.gd`, and `tests/world_object_state_registry_test.gd`, plus `tests/production_surface_world_stamina_test.gd` and `tests/surface_terrain_adjacency_binder_test.gd`.

### Corrected native descriptor path

- The descriptor path is `native/save_archive/save_archive_native.gdextension` (not the previously guessed `native_save_archive.gdextension`).
- It is paired with the isolated `native/save_archive/project.godot` and `native/save_archive/SConstruct`. The root project must not point at isolated-project-relative `res://bin/linux/...\` locations until the build output and exported artifact layout are explicitly reproduced at the repository root.
- The C++ source blob `6a4ddb90464dd9e93d48e44a6982ba7f624acef1` still performs path-based `lstat` followed by `renameat2(RENAME_NOREPLACE)`; destination no-replace is atomic, but the source entry can change between check and syscall. No source-inode pinning claim is permitted.

### Port decision

Do not port only the 439-line Store and assume the feature works. First build a minimal mainline integration candidate that includes the full runtime dependency closure above, then execute the existing dedicated Production SurfaceWorld Save Validation before native wiring. Keep the native primitive as a second, isolated change after the root GDExtension descriptor/export layout is proven. No code runtime test is claimed by this audit document.


## Run 594 — callback propagation and compatibility contract (2026-12-08)

### Confirmed call graph in the reviewed SaveStore source

The archive-only callback cannot be added only at the six leaf call sites. The existing public operations delegate to one another:

- `write_atomic(path, envelope_text, payload_validator, rename_operation)` invokes `recover_interrupted_write(path, payload_validator, rename_operation)` before writing.
- `recover_interrupted_write(path, payload_validator, rename_operation)` may invoke `promote_backup(path, payload_validator, rename_operation)` while recovering from an invalid Previous file.
- `promote_backup(path, payload_validator, rename_operation)` can archive an invalid Primary before promoting the validated backup.

Therefore an archive-only dependency must be threaded through this delegation chain explicitly: `write_atomic → recover_interrupted_write → promote_backup`. If the new callback is omitted from either delegation edge, nested recovery can silently continue using the ordinary rename callback and violate the no-replace invariant.

### Required API and behavior for the port

- Add an optional `archive_operation: Callable = Callable()` parameter to all three public operations, after the existing `rename_operation` parameter to preserve positional compatibility for current callers.
- Forward the same callback at every nested call: `write_atomic` to `recover_interrupted_write`, and `recover_interrupted_write` to `promote_backup`.
- Route only the six corrupt/invalid archive moves through a dedicated helper. Keep temp promotion, backup replacement, staging, restore promotion, and rollback on `rename_operation`.
- When an archive is required and `archive_operation` is invalid/unavailable, return a structured failure before moving or deleting the source. Never fall back to `rename_operation`.
- Add caller-level tests for each public entry point, including nested recovery paths, and assert both source and pre-existing destination bytes remain unchanged on collision or unavailable backend.
- Verify existing call sites remain source-compatible with the optional trailing parameter; update any injected test callbacks explicitly where archive behavior is under test.

This is a static call-graph finding and proposed integration contract, not an implementation or runtime-test result. The feature source remains at the recorded feature commit; no code has been ported to main by this document revision.


## Run 596 — archive-stack and governance reconciliation (2026-12-08)

### Critical correction: do not duplicate existing archive-inspection work

The live PR stack already contains several required correctness fixes that were not sufficiently represented in the earlier integration sequence:

- Issue #495 identifies a dangling-symlink collision in `_unique_corrupt_archive_path()`.
- PR #496 (parent #452, exact parent HEAD `151f0622f5128443d51c7cb7cf082c59f2639733`) implements dangling-symlink occupancy detection and a deterministic timestamp seam. Its exact tested HEAD `c74280b6b365064ed4f72c367b001b7c67205ff4` passed Production SurfaceWorld Save Validation run 47081321865 and Full Compatibility Gate run 47081322050 (553 steps). Windows symlink-capable execution is not evidenced.
- PR #497 (child of #496; exact tested HEAD `299d592d35a3969571c6e9ecd58803d287c21093`) makes archive candidate inspection fail closed when the parent directory cannot be inspected, returns a structured allocation result, and bounds candidate search. Exact-head Save Validation run 47285189253 and Full Gate run 47285189341 succeeded. Remaining gaps include caller-level zero-rename assertions and concurrent destination creation.
- PR #498 (child of #497; exact HEAD `6b1ac65ed89bcce2d6a1fd0e5f77dc3871b40f39`) already adds optional trailing `entry_inspector` parameters to `write_atomic`, `promote_backup`, and `recover_interrupted_write`, propagates the inspector through nested recovery, and covers all six archive allocator call sites with deterministic inspection-failure injection. Its exact-head Production Save Validation run 47359562504 and Full Gate run 47359562452 succeeded.

Therefore the mainline port must preserve the complete #496 → #497 → #498 behavior and tests. Do not recreate the dangling-symlink guard, structured fail-closed allocator, or entry-inspector propagation as a parallel implementation. The new native `archive_operation` is a separate concern: it must be added alongside the existing `entry_inspector`, then threaded through the same public/nested API chain. Re-run the six caller-level tests with a counting archive/rename seam to prove that archive failure causes zero unsafe archive moves while ordinary staging/promote/rollback renames remain unchanged.

### Current PR sequencing evidence

- #496: Open / Draft / Unmerged; 4 commits, 3 files; exact tested HEAD above.
- #497: Open / Draft / Unmerged; child of #496; exact tested HEAD above.
- #498: Open / Draft / Unmerged; child of #497; exact tested HEAD above; 7 commits ahead / 0 behind its parent at last recorded compare.
- #505 native implementation descends from #498 exact HEAD `6b1ac65...` (per its current PR body); it is not an unrelated stack. Preserve parent-first sequencing and compare exact refs before porting.
- #507 remains a documentation-only branch, 3 commits ahead / 0 behind main; it must not be treated as the runtime integration branch.

### Repository governance blocker

Issue #494 remains open. Its latest recorded branch-protection read says main is explicitly unprotected, required status-check enforcement is off, and there are no required contexts. The available integration does not expose a branch-protection write operation (the prior endpoint returned 403). A repository administrator must configure a ruleset requiring PRs, independent approval, resolved conversations, and the exact `Godot Full Compatibility Gate` context, while blocking force-push and deletion. Do not claim that this is enabled or merge runtime work until the live setting is rechecked.

### Revised implementation order

1. Preserve parent-first ancestry #452 → #496 → #497 → #498; do not bulk-merge the divergent stack into main.
2. Port the exact runtime dependency closure and the #496/#497/#498 allocator/inspector behavior as one reviewed GDScript integration candidate; retain provenance for every source file and test.
3. Run exact-head Production SurfaceWorld Save Validation and Full Gate before native wiring.
4. Add the independent native archive-only operation beside (not instead of) `entry_inspector`; propagate both callbacks through `write_atomic → recover_interrupted_write → promote_backup`.
5. Add deterministic caller-level archive collision/unavailable-backend tests, counting archive calls and preserving source plus destination bytes at all six paths.
6. Prove root-project GDExtension load/export paths and Linux-only fail-closed behavior; resolve or explicitly constrain the C++ source-entry race.
7. Recheck main branch protection and all exact PR heads/CI before any merge decision.

No code was ported and no runtime test was run in this documentation revision.
## Run 601 — exact runtime API delta against current main (2026-12-09)

This pass fetched the current main blobs and PR #452 candidate 151f0622f5128443d51c7cb7cf082c59f2639733 again. This is a source-level comparison, not a runtime test.

### Exact blob comparison

| Path | main blob | PR #452 candidate blob |
|---|---|---|
| `world/SurfaceWorld.gd` | `bf665aa4500fab46ade416a29b438c765d82faaa` | `4d64469f76ae5ff0216880aea988f6e881af617d` |
| `scripts/world.gd` | `bc6f46e695b377ad9a37f19784db3075df8c7bd3` | `4d4263bd5dca2ab931e139cc0a74613b524fe07e` |
| `systems/WorldObjectStateRegistry.gd` | `36162e1813c6ff8b7061a06fb8418d0906ab2696` | `79dd6c9990b2ab316caf8673ff2048c8c8872e92` |
| `systems/UndergroundMineDirector.gd` | `8d45f004a7411ddcd1641387e476c9a0e26f422c` | `a20cb04d28ec01fb0aa323296c582826bd8a67d0` |
| `systems/SurfaceWorldSaveStore.gd` | absent | `ebc58eb63cdd4d3786a33128937e7c833f75e942` |

### Missing API surface that must be ported coherently

- `WorldObjectStateRegistry.gd` on main lacks the chunk-scoped snapshot API (`to_chunk_save_dict`, `validate_chunk_save_dict`, `restore_chunk_save_dict`, and the corresponding chunk-set methods), the chunk-write lock API, `_prepare_chunk_restore`, and `_is_valid_chunk_id`. The #452 candidate adds `_chunk_write_locks` and extends `set_object_state` with an optional transaction token; do not append helper methods without also porting state and write-gating semantics.
- `UndergroundMineDirector.gd` on main lacks the durable registry-pair recovery barrier and methods: `has_pending_registry_pair_recovery`, `get_pending_registry_pair_recovery_report`, `recover_pending_registry_pair`, `_restore_registry_snapshot_pair`, `_controller_has_pending_recovery`, and `_recover_controller_before_compensation`. These depend on the chunk-set APIs above and controller/mineral-registry recovery contracts.
- `scripts/world.gd` has the shared session composition root on both sides, but #452 adds `_get_world_save_recovery_barrier_report` and expected-loaded-chunk validation. Its `restore_stream_state` signature also adds `exact_mineral_restore`; callers and offline-regeneration semantics must be checked before transplant.
- `world/SurfaceWorld.gd` on main has no `save_game`, `load_game`, `retry_save_recovery`, `_validate_world_save_payload`, or snapshot-aware restore/recovery helpers. The #452 candidate adds 542 lines net and changes restore behavior; this is not a safe blind file replacement.

### Revised minimal port sequence

1. Keep PR #508's reviewed SaveStore file as the first isolated slice; its exact-head broad gate is workflow `48182866814`, Completed / Success. This workflow does not exercise SaveStore integration because main still lacks production save callers.
2. Port and test the WorldObject chunk-set + write-lock contract together with the UndergroundMineDirector registry-pair recovery barrier. Their APIs are mutually dependent; do not cherry-pick isolated helper methods.
3. Port the `scripts/world.gd` recovery-barrier/expected-chunk behavior and adapt `world/SurfaceWorld.gd` save/load orchestration against exact current main interfaces, preserving main-only changes.
4. Port the exact focused workflow and `tests/production_surface_world_test.gd` only after all required runtime entry points and participants exist. The workflow path is `.github/workflows/production-surface-world-save-validation.yml`; it requires `save_game`, `load_game`, and `_validate_world_save_payload` in `world/SurfaceWorld.gd`.
5. Run focused Production Save Validation, then exact-head Full Compatibility Gate. Do not claim either from the broad gate on the isolated SaveStore-only slice.

No runtime code was changed in this audit; no local Godot execution was available. Native GDExtension and `archive_operation` remain later phases after the GDScript dependency closure passes.

## Run 603 — exact-head PR #509 CI closeout and mineral-registry dependency correction (2026-12-09)

### Live GitHub evidence

- PR #509 remains Open / Draft / Unmerged. Head: `278adc34e0d3a814132988f85447f2f70a06ca0a`, based on PR #508's SaveStore staging branch.
- Exact-head pull_request workflow `48249023871` is Completed / Success. This supersedes Run 602's queued checkpoint. It is a broad Godot headless gate, not focused proof of the new chunk transaction APIs.
- PR #508 remains Open / Draft / Unmerged at `d265a0cca5d968649a9abc035d1dd2b202e4ca53`. PR #507 remains documentation-only and Open / Draft / Unmerged. main remains `ec166b8131c38eda43a0131e91113d484e045b1f`.
- PR #509 initially reported `mergeable=false`; do not infer merge readiness from CI success. Recheck mergeability and focused tests before any transition.

### New blocking dependency: MineralVeinRegistry chunk-set API

- Current main `systems/MineralVeinRegistry.gd` blob: `2b8d5b37ea37106c80287ee67228a4a05143d1d2`.
- A symbol scan of this exact main file found no `to_chunk_set_snapshot`, `validate_chunk_set_snapshot`, or `restore_chunk_set_snapshot` methods.
- The reviewed #452 `UndergroundMineDirector.gd` candidate calls all three methods for scoped mineral snapshot/validation/restore, alongside the WorldObjectStateRegistry chunk-set APIs staged by PR #509.
- Current main `UndergroundMineDirector.gd` remains blob `8d45f004a7411ddcd1641387e476c9a0e26f422c`; it uses whole-registry snapshots and lacks the registry-pair recovery barrier. Candidate blob: `a20cb04d28ec01fb0aa323296c582826bd8a67d0`.
- Therefore do NOT blindly copy the candidate UndergroundMineDirector yet. First port and test MineralVeinRegistry's chunk-set contract, including timestamp/offline-regeneration semantics, then adapt the director against both registry APIs and current MineralChunkController behavior.

### Caller compatibility audit boundary

- Current main WorldObjectStateRegistry blob: `36162e1813c6ff8b7061a06fb8418d0906ab2696`; signatures are `set_object_state(stable_id, chunk_id, state)`, `set_property(stable_id, chunk_id, property_name, value)`, and `forget_object_state(stable_id)`.
- PR #509 source/target blob: `79dd6c9990b2ab316caf8673ff2048c8c8872e92`; it adds optional trailing transaction-token parameters and lock gating. Positional compatibility is plausible from signatures, but runtime callers and token ownership still require focused tests. GitHub code search returned no caller matches in this pass; this is not proof that no callers exist.
- No production caller, UndergroundMineDirector, MineralVeinRegistry, SurfaceWorld, or native archive code was changed in this run.

### Validation and next sequence

1. PR #509 broad exact-head workflow `48249023871`: Completed / Success. Focused WorldObjectStateRegistry tests and Production SurfaceWorld Save Validation remain unproven; no local Godot execution is claimed.
2. Add MineralVeinRegistry chunk-set snapshot/validation/restore as a separate main-based slice, with focused tests for scope, rejection, exact restore and regeneration timestamps.
3. Then port/adapt UndergroundMineDirector's registry-pair recovery barrier and controller recovery gates; add failure injection proving streaming remains blocked while either participant is pending.
4. Audit actual callers and transaction-token ownership, then adapt scripts/world.gd and SurfaceWorld orchestration.
5. Only after the GDScript dependency closure passes focused tests, add native archive_operation and root GDExtension packaging.

No main merge is authorized by this checkpoint.


## Run 604 — MineralVeinRegistry chunk-set port staged (2026-12-09)

- New child PR [#510](https://github.com/qaqp980520-prog/2126-Survival/pull/510), branch `feat/mainline-mineral-chunk-set-registry-run604`, based on PR #509 exact HEAD `278adc34e0d3a814132988f85447f2f70a06ca0a`.
- PR #510 HEAD: `f6f953b061cf436fcbe3bf8a68effd3b89117a1e`, 3 commits ahead / 0 behind its PR #509 base; 3 files, +496 / -22.
- Ported exact reviewed PR #452 source blobs: MineralVeinRegistry `0374269e756b23e7d6256270f7ef9f68e75441a1`, MineralChunkLifecycleAdapter `bb72f5e970420ccd6f3fc1767f1ce4fe5cab5e9c`, and mineral registry atomicity test `26f2299c4546a2d94b7f5d7a0a48a49d7c41f3d2`.
- The Registry now supplies atomic batch registration/unregistration and chunk-set snapshot/validate/restore APIs; adapter capability checks require the batch APIs. Existing atomicity test gains 13 assertions.
- Exact source/target blob equality and GitHub compare stats verified. Exact-head PR workflow lookup has not returned a run yet; no local Godot test is claimed. PR #510 reports mergeable=false and remains Open / Draft / Unmerged.
- Next: verify exact-head CI and ensure focused atomicity scripts are invoked; test detached preflight, no partial live mutation on late rejection, exact rollback, unloaded-record scope and regeneration timestamps. Then adapt UndergroundMineDirector.
