# M0.3.59 — Valid Previous Takes Precedence Over Uncommitted Temp

Date: 2026-11-29

## Purpose

Lock the save transaction commit boundary at the crash point after the old Primary has been renamed to `.previous` but before the verified `.tmp` is promoted.

A valid `.tmp` may contain a newer, fully parseable payload, but it is not committed until promotion succeeds. When a valid staged `.previous` exists, recovery must restore that last committed snapshot rather than install the newer uncommitted Temp.

## Regression scenario

The production SurfaceWorld save test now reuses its uniquely claimed first-write fixture to construct this exact interrupted state:

- Primary is absent.
- `.previous` contains the exact bytes of the last committed Primary and passes full envelope plus payload validation.
- `.tmp` contains a newer, fully valid envelope whose inventory payload differs by one berry.
- `.bak` contains a byte-identical copy of the committed Primary, matching the normal second-save sequence where Backup is committed before Primary is staged.

The test then verifies:

1. `recover_interrupted_write()` succeeds with phase `previous_primary_restored`.
2. Primary is restored byte-for-byte from the committed Previous, not from the newer Temp.
3. The uncommitted Temp remains byte-for-byte intact for diagnosis.
4. The consumed `.previous` sidecar is removed.
5. Public `load_game()` loads the restored committed Primary and does not apply the uncommitted inventory mutation.
6. Public load leaves the Temp sidecar untouched.

## Versioned files

- `tests/production_surface_world_test.gd` — adds the staged-Previous/valid-Temp crash-point regression with 19 explicit assertions.
- `docs/PRODUCTION_SURFACE_WORLD_VALID_PREVIOUS_OVER_UNCOMMITTED_TEMP_M0_3_59.md` — this version record.

No production runtime GDScript, save schema, scene, Autoload, Project Settings, or external dependency changes.

## Dependencies

- Parent production persistence implementation: [PR #452](https://github.com/qaqp980520-prog/2126-Survival/pull/452).
- Verified first-write and invalid-Previous Temp recovery: [PR #459](https://github.com/qaqp980520-prog/2126-Survival/pull/459).
- Existing invalid-Previous Temp recovery and retry coverage: [PR #461](https://github.com/qaqp980520-prog/2126-Survival/pull/461).
- Candidate branch starts from PR #461 HEAD `9f01c1d36895f484d065b3eed6e9101686e0be44`.

## Import and execution

No asset import, project setting, or migration is required. The new regression is part of the existing production SurfaceWorld save/load test and is exercised by the existing Godot 4.3 Full Compatibility Gate and Production SurfaceWorld Save/Load Validation workflows.

## Validation status

Pending candidate PR CI. No local Godot run is claimed; the authoring container does not have Godot 4.3 installed.

Promotion into PR #461 requires:
- Candidate Full Compatibility Gate success (553/553).
- Candidate Production SurfaceWorld Save/Load Validation success (10/10).
- Review of the complete logs and exact candidate merge-ref tree.
- Fast-forward promotion using an expected-SHA guard with `force=false`.
- Fresh workflows on the promoted PR #461 HEAD.

## Limitations

- This is test-only coverage; it does not change production save behavior.
- Headless CI does not prove OS-level fsync/power-loss durability, GPU/rendering, mobile, or target-device behavior.
- The test proves transaction precedence for a valid staged Previous and a valid uncommitted Temp; it does not claim to simulate physical power loss.

## Next step

Run the candidate through both existing Godot 4.3 workflows. If both pass and the complete logs are clean, fast-forward the exact tested candidate into PR #461, rerun the workflows on the promoted HEAD, close the temporary validation PR unmerged, and update the Run record and asset index. Keep main unchanged and do not merge without independent review.
