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

The first-write and compatibility suite adds **38 new `_expect()` regression assertions in PR #486** across these cases:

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

The separate **69-assertion** count belongs to parent PR #485 / M0.3.69, not this M0.3.70 child diff.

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

## Exact-Head Validation

Runtime/test HEAD `ac1ff52e080e048b6d2172347735c93531cd1e6a` completed:

- Dedicated Production SurfaceWorld Save Validation [Run 46588181079](https://github.com/qaqp980520-prog/2126-Survival/actions/runs/46588181079): Linux **10/10** and native Windows **8/8** successful.
- Linux log: 957 lines / 95,290 characters / 627 PASS markers. Windows log: 897 lines / 94,004 characters / 627 PASS markers.
- All 38 new M0.3.70 assertions passed on both platforms.
- No actual Script, Parse, Runtime, ERROR, FAIL, or SKIP diagnostics were found in either platform log. The single raw Windows `SKIP:` match was echoed PowerShell guard source, not a skipped test.
- Full Godot 4.3 Compatibility Gate [Run 46588181041](https://github.com/qaqp980520-prog/2126-Survival/actions/runs/46588181041): **553/553 steps successful, 0 failed, 0 skipped**.
- Full Gate log: 84,776 lines / 7,759,958 characters / 78,431 PASS markers. The 26 warnings remain recorded. All raw ERROR/FAIL token matches were echoed workflow guard source; no actual engine error, ObjectDB leak, or Orphan StringName diagnostics.
- PR merge-ref commit `8827c65031d304f3805a26240327a270a6733f8a` compared against tested runtime/test HEAD with zero changed files.

Documentation-closeout HEAD `befd116b30b1b74f7b0a6dc5c1bcbbe3a320044a` also completed:

- Dedicated Save Validation [Run 46594894812](https://github.com/qaqp980520-prog/2126-Survival/actions/runs/46594894812): Linux **10/10**, native Windows **8/8**, 627 PASS markers per platform; no actual engine or test SKIP diagnostics.
- Full Gate [Run 46594894814](https://github.com/qaqp980520-prog/2126-Survival/actions/runs/46594894814): **553/553 successful, 0 failed, 0 skipped**.
- Full log: 84,776 lines / 7,759,957 characters / 78,431 PASS markers / 26 warnings. All 661 raw ERROR/FAIL token matches were echoed workflow guard source; no actual engine error diagnostics.
- Merge-ref commit `4e716b5f0f24cf2b6b603032cacaf8b758ee5456` compared against `befd116...` with zero changed files.

The count-correction commit that updates this document will trigger a new `docs/**` Full Gate and Dedicated Save workflow. Its new HEAD must complete both checks and have its logs audited before it is described as fully validated. The results above apply to the exact runtime/test HEAD and the prior documentation-closeout HEAD named above.

## Limitations

This is application-level first-write transaction recovery. It does not establish OS-level `fsync`, directory namespace durability, hardware-cache persistence, physical power-loss safety, macOS/iOS/Android behavior, or large-save performance.

## Next Step

Complete the new exact-head CI triggered by this count-correction commit, audit the complete Full Gate/Linux/Windows logs and merge-ref tree, then keep PR #486 Draft pending independent parent-first review of #452 → #481 → #482 → #483 → #484 → #485 → #486. Do not merge this child independently of its parent chain.
