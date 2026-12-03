# M0.3.74 — Dangling Symlink Collision Guard for Corrupt-Save Archives

## Scope
Hardens _unique_corrupt_archive_path() so a candidate occupied by a dangling symbolic link is unavailable. The allocator checks the directory entry through DirAccess.is_link(), in addition to regular file and directory existence.

## Files
- systems/SurfaceWorldSaveStore.gd: deterministic timestamp seam and directory-entry symlink check.
- tests/production_surface_world_test.gd: dangling-link fixture; verifies allocator advances to suffix .1 and preserves the original link.
- docs/PRODUCTION_SURFACE_WORLD_DANGLING_ARCHIVE_SYMLINK_M0_3_74.md: this record.

## Dependencies and import
Parent PR #452 exact HEAD: 151f0622f5128443d51c7cb7cf082c59f2639733. No new plugin, Autoload, Project Settings, scene, save schema, or external dependency. No import step required.

## Validation
Patch prepared on branch fix/save-corrupt-archive-dangling-symlink-run545. Runtime tests have NOT been run locally. Linux and native Windows exact-head CI have NOT yet run; no pass is claimed. Windows may skip symlink fixture creation if permissions prohibit it.

## Limitations
This addresses archive-name ownership only. Native OS fsync, parent-directory durability, hardware-cache persistence, and physical power-loss safety remain unproven.

## Next
Run dedicated Linux and native Windows save validation plus the full Godot 4.3 compatibility gate on the exact resulting HEAD. Inspect full logs and merge-ref tree. Keep Draft and unmerged pending parent-first review.
