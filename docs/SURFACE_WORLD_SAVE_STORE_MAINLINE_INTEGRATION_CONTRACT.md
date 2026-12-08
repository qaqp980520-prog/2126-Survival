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
