# M0.3.53 — Corner-cap preservation on terrain unload preflight rejection

Date: 2026-11-28

## Purpose

Close the Run 473 test-coverage gap by verifying that a `MineralChunkController.unload_chunk()` rejected during `SurfaceTerrainAdjacencyBinder` preflight preserves the production transition-collider manager's already-committed shared corner caps, edge colliders, descriptors, and blocked-corner reports.

## Changed files

- `tests/mineral_chunk_controller_test.gd` — add `_test_failed_unload_preflight_preserves_corner_caps()` and register it in `_run_tests()`.
- `docs/MINERAL_CHUNK_CONTROLLER_CORNER_CAP_PREFLIGHT_PRESERVATION_M0_3_53.md` — this version record.

## Dependencies and import

- Godot 4.3 project.
- Existing `MineralChunkController`, `MineralVeinRegistry`, `WorldObjectStateRegistry`, `SurfaceTerrainPatch`, `SurfaceTerrainAdjacencyBinder`, and `SurfaceTerrainTransitionColliderManager` scripts.
- No new assets, plugins, autoloads, project settings, or save-schema changes.
- The test is included in the existing `tests/mineral_chunk_controller_test.gd` runner; no manual import step is required beyond the normal project import/test workflow.

## Regression scenario

- Load a 2×2 checkerboard of four terrain patches with alternating height levels 0 and 2. The four unequal-height seams meet at one eligible junction.
- Confirm four `shared_corner_cap` reports, four live corner-cap bodies, four edge transition colliders, and the committed descriptor/object-registry snapshots.
- Corrupt one remaining patch profile and attempt to unload the fourth chunk. Binder preflight must reject before live edge mutation and before collider-manager synchronization.
- Verify the departing chunk remains owned, every descriptor and report is unchanged, the corner-cap count and exact cap-body identities are unchanged, every edge-collider identity is unchanged, collision remains active, and the object registry is byte-for-byte equivalent.
- Repair the patch and retry unload. The new three-patch topology must be committed and the no-longer-eligible corner caps retired.

## Validation

- PR #442 exact HEAD `7670726a240e233d9ffa47ed5134b2d366a03b38` passed the Godot 4.3 Full Compatibility Gate: 553/553 steps, 0 failed, 0 skipped ([Run 46139515314](https://github.com/qaqp980520-prog/2126-Survival/actions/runs/46139515314)).
- The descendant PR #443 exact HEAD `9ffe83ae579b28235c7f2297e143ce8445724942` passed the Godot 4.3 Full Compatibility Gate: 553/553 steps, 0 failed, 0 skipped ([Run 46201030231](https://github.com/qaqp980520-prog/2126-Survival/actions/runs/46201030231)). Its controller test retains and extends this M0.3.53 scenario with the M0.3.54 recovery-barrier retry, M0.3.55/56 collision-shape checks, and M0.3.57 PhysicsServer3D registration snapshots.
- Three-way source comparison confirmed the #443 version is an extension of the #442 corner-cap scenario: the child adds barrier refresh and deeper physics-state checks; the parent assertions for exact body identity, collision activation, and successful retry are retained or strengthened.
- Local Godot execution remains unavailable in the authoring container; no local engine pass is claimed.

## Limitations

- This is a regression-coverage addition, not evidence of a confirmed production defect. The preflight code path is expected not to call `sync_transitions()` or `clear_all()`.
- Runtime rendering, GPU physics behavior, mobile devices, and target-hardware performance are not validated by this headless regression.

## Next steps

- Inspect exact-head CI and full logs.
- Keep PR #440 Ready for Review; do not merge until independent review and the parent-first stack reconciliation are complete.
- If the regression fails, fix the test or production logic on this existing PR branch and rerun exact-head validation.
