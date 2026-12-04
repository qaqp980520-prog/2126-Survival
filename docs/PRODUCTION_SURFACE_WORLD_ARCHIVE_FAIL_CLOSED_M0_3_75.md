# M0.3.75 — Fail-Closed Corrupt Archive Allocation

## Scope

Child of PR #496 exact HEAD `c74280b6b365064ed4f72c367b001b7c67205ff4`. This revision preserves M0.3.74 dangling-symlink handling and makes archive-path inspection failures explicit.

## Files

- `systems/SurfaceWorldSaveStore.gd`
- `tests/production_surface_world_test.gd`
- `docs/PRODUCTION_SURFACE_WORLD_ARCHIVE_FAIL_CLOSED_M0_3_75.md`

## Implementation

- `_unique_corrupt_archive_path()` now returns a Dictionary result: `{ok: true, path: ...}` or `{ok: false, reason: ...}`.
- Candidate inspection is tri-state in effect: available, occupied (file/directory/symlink), or inspection failure.
- A failed parent-directory open returns an explicit error; it is never interpreted as “not a symlink”.
- Candidate search is bounded at 10,000 entries and returns `archive_candidate_limit_exceeded` rather than looping indefinitely.
- All six archive-allocation call sites in `write_atomic()`, `promote_backup()`, and `recover_interrupted_write()` check the result and return before the associated rename on failure.
- An optional inspection Callable provides deterministic fault injection for the focused regression test.
- Existing dangling-symlink test now asserts the structured result and still verifies that the original link remains present.

## Dependencies / Import

No new plugin, Autoload, ProjectSettings, scene, save schema, third-party dependency, or asset import. No import step. Uses existing Godot 4 APIs: DirAccess, FileAccess, ProjectSettings, Callable, and Dictionary.

## Validation

- Static review completed for all six call sites and the bounded allocator.
- Regression added for injected parent-inspection failure; the existing dangling-link regression was migrated to the structured return contract.
- Godot runtime, Linux/Windows CI, and Full Compatibility Gate have **not yet run for this commit**. Do not treat the parent PR #496 CI as validation of this revision.

## Limitations

- Check-then-rename is still not an atomic no-replace operation; concurrent destination creation remains a separate race.
- Native OS fsync, parent-directory durability, hardware-cache persistence, and physical power-loss behavior remain unproven.
- The fault-injection test exercises allocator failure propagation; caller-level zero-rename behavior still requires exact-head integration tests or additional injected call-path coverage.

## Next

Run focused Save Validation and Godot 4.3 Full Compatibility Gate on the exact PR HEAD. Inspect complete logs, confirm all six failure guards execute before rename, and obtain independent review. Keep this PR Draft and unmerged pending parent-first review.
