# Production SurfaceWorld Promotion-Intent Temp-Path Directory Obstruction Regression — M0.3.73

## Purpose

Add an exact regression for a directory obstruction at the `.promotion.tmp` sidecar while a previously verified Primary already exists.

M0.3.72 covers a directory obstruction at the committed `.promotion` destination. This case is distinct: `_recover_promotion_intent()` must detect a directory at the marker-temp path before a new write begins, fail closed, and leave the existing Primary and Backup state untouched.

## Regression coverage

Target: `tests/production_surface_world_test.gd`, inside `_test_durable_save_load()`.

Adds 17 unconditional assertions plus one conditional stale-fixture cleanup assertion.

The test:

1. Writes a valid baseline Primary and verifies its exact bytes.
2. Creates a directory at the save family's `.promotion.tmp` path.
3. Attempts to write a different valid envelope.
4. Requires the write to stop in `interrupted_write_recovery` with `promotion_intent_temp_path_is_directory` and `recovery_required=true`.
5. Verifies the obstruction remains and the old Primary bytes are unchanged; no marker, ordinary temp, or Previous is created.
6. Calls `recover_interrupted_write()` directly and verifies the same fail-closed result.
7. Removes the empty obstruction directory and verifies recovery returns `no_interrupted_write` without changing Primary.
8. Retries the new write, verifies exact new Primary bytes, and confirms the previous Primary survives as a valid byte-identical Backup.
9. Confirms promotion and transaction sidecars are cleaned only after the new Primary verifies.

This is deterministic application-level path-obstruction coverage. It does not simulate a process crash, native filesystem race, OS cache loss, or physical power loss.

## Files and dependencies

- `tests/production_surface_world_test.gd`: adds the 17-assertion obstruction/retry scenario.
- `docs/PRODUCTION_SURFACE_WORLD_PROMOTION_INTENT_TEMP_DIRECTORY_OBSTRUCTION_M0_3_73.md`: this version record.
- Parent PR #488 / M0.3.72, exact base HEAD `e7de28835b11ac489cb0f4a15dbc11894192f2e1`.
- Existing Godot 4.3 GDScript APIs: `DirAccess.make_dir_absolute()`, `DirAccess.remove_absolute()`, `FileAccess.get_file_as_string()`, and existing `SurfaceWorldSaveStore.write_atomic()` / `recover_interrupted_write()` / `read_valid_file()`.
- No runtime source, save-envelope schema, promotion-intent schema, scenes, autoloads, Project Settings, import metadata, or third-party dependencies change.

## Import and integration

No manual import, scene wiring, autoload, or Project Settings change is required. The existing root-project Godot 4.3 Full Compatibility Gate and Production SurfaceWorld Save Validation execute the new regression. The dedicated save workflow runs on Linux and native Windows.

## Validation status at branch creation

- Test commit: `3680327b6f0838a48e0f739b5bdabaca9425c300`.
- Branch: `test/save-promotion-intent-temp-directory-obstruction-2026-12-01-run523`.
- Test file blob after commit: `8d6a7880528c81ff2d859043670addd728e28951`.
- 17 unconditional `_expect()` assertions were added.
- Godot runtime validation: **pending**. No local Godot 4.3 executable is available in this environment. Do not claim this revision passes until fresh Linux, native Windows, and full Godot 4.3 GitHub Actions runs complete and their logs are audited.
- No main changes or merges.

## Limitations

This validates application-level behavior when the promotion marker's temporary path is obstructed by a directory. It does not establish OS-level `fsync`, directory namespace durability, hardware-cache persistence, physical power-loss safety, macOS/iOS/Android behavior, or large-save performance.

## Next step

Open a Draft child PR against #488, run exact-head Dedicated Linux and native Windows Save Validation plus the full Godot 4.3 Compatibility Gate, audit all logs and merge-ref tree equality, then keep the child stacked pending parent-first independent review. Do not merge main.
