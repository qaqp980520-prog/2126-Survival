# Production SurfaceWorld First-Write Promotion Recovery — M0.3.70

## Purpose

Close the first-save gap in the persistent promotion-intent protocol.

M0.3.69 records the exact expected Primary hash and the last known-good Primary/Backup hash. When a save path has never had a valid Primary or Backup, there is no previous hash to record. Previously, that meant no promotion intent was written. A post-rename Primary that remained payload-valid but differed from the verified temporary candidate could therefore be accepted on the next recovery attempt.

## Runtime Change

Target: `systems/SurfaceWorldSaveStore.gd`.

- Write a promotion intent format version 2 for every write transaction, including first-ever saves.
- Continue accepting legacy version 1 markers only when they contain a valid non-empty previous digest; version 1 cannot represent a first-write transaction.
- Reject non-numeric marker versions before integer conversion.
- Encode `previous_sha256` as an empty string only when no known-good Primary or Backup exists; the expected candidate SHA-256 remains mandatory.
- For transactions without a known-good previous save, copy the verified candidate to the existing `.restore.tmp` sidecar before committing the intent and before promoting `.tmp`.
- Verify the retained candidate with the production payload validator and exact raw-text equality.
- During recovery, fail closed if the intent has no previous hash and the retained candidate is missing, invalid, or does not match the expected digest.
- When the candidate is valid, archive any untrusted Primary/Previous, stage a fresh `.tmp` from the retained candidate, promote it, and verify the resulting Primary against both the exact candidate text and recorded digest.
- Keep the marker and candidate across rename or post-promotion verification failures so recovery can be retried.
- Remove the retained candidate and marker only after the Primary is verified.

The existing `.restore.tmp` sidecar is reused; no new path family, save envelope schema, gameplay payload field, scene, autoload, Project Settings, or external asset is introduced.

## Regression Coverage

Target: `tests/production_surface_world_test.gd`.

New first-ever-save and compatibility cases verify:

1. A save path starts with no Primary, Backup, or Previous.
2. A valid-but-different post-promotion Primary is rejected.
3. The persistent intent records the expected digest and an explicitly empty previous digest.
4. A missing `previous_sha256` field is rejected as malformed rather than interpreted as a first-write marker.
5. A version 1 marker with an empty previous digest is rejected.
6. A legacy version 1 marker with a valid non-empty previous digest remains recoverable.
7. A non-numeric marker version fails closed before integer conversion.
8. A parseable but hash-mismatched candidate fails closed and is preserved for diagnosis.
9. A missing candidate fails closed while the promotion intent remains.
10. The exact verified candidate remains in `.restore.tmp`.
11. A one-shot recovery rename failure retains the marker and candidate.
12. A subsequent retry restores the exact original candidate bytes.
13. Successful recovery removes the candidate and marker only after Primary verification.
14. A normal first-ever save cleans up both temporary sidecars after successful verification.

## Files and Dependencies

- `systems/SurfaceWorldSaveStore.gd`
- `tests/production_surface_world_test.gd`
- `docs/PRODUCTION_SURFACE_WORLD_FIRST_WRITE_PROMOTION_RECOVERY_M0_3_70.md`

Dependencies:
- Parent PR #485 / M0.3.69.
- Godot 4.3 GDScript, FileAccess, and DirAccess.
- Existing `read_valid_file()`, `write_atomic()`, `recover_interrupted_write()`, `_write_promotion_intent()`, and injectable rename callback.

## Import / Integration

No scene import, external asset, autoload, Project Settings, or save-envelope migration is required. Existing Production SurfaceWorld Save/Load validation and the root Godot 4.3 Full Compatibility Gate execute the new regression. The dedicated save workflow runs on Linux and native Windows.

## Validation Status

Pending exact-head CI. Do not claim a pass until Linux, Windows, Full Gate, complete logs, and PR Merge Ref tree equality are verified. Local Godot 4.3 is unavailable in this environment; engine validation must come from GitHub Actions.

## Limitations

This is application-level first-write transaction recovery. It does not establish OS-level `fsync`, directory namespace durability, hardware-cache persistence, physical power-loss safety, macOS/iOS/Android behavior, or large-save performance.

## Next Step

Run exact-head Linux/Windows Dedicated Save Validation and the full Godot 4.3 gate. Audit the full logs and verify the PR Merge Ref tree. Keep this child Draft and stacked on #485 pending parent-first independent review.
