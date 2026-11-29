# GitHub Actions Node 24 Checkout Hardening — M0.3.62

## Purpose

Remove the deprecated Node.js 20 runtime from the active core validation stack and reduce the GitHub Actions token exposure surface without changing game runtime behavior.

## Scope

Updated workflow files:

- `.github/workflows/godot-validation.yml`
- `.github/workflows/production-surface-world-save-validation.yml`
- `.github/workflows/mineral-grid-streaming-lifecycle-validation.yml`
- `.github/workflows/run103-validation.yml` through `.github/workflows/run119-validation.yml`

The 17 Run 103–119 focused workflows are the current focused validation set associated with the production world bridge / mineral lifecycle stack. Older Run 101–102 and unrelated legacy workflows are intentionally outside this change.

## Changes

Every updated workflow now:

1. Pins `actions/checkout` to immutable commit `3d3c42e5aac5ba805825da76410c181273ba90b1`, verified from the official `v7.0.1` release tag.
2. Uses the Node.js 24 runtime; the action's `action.yml` at that commit declares `runs.using: node24`.
3. Sets top-level `permissions: contents: read`; these validation workflows do not need repository write access.
4. Sets `persist-credentials: false` on checkout. The Full Gate's later public `git fetch origin` operations must therefore work without a persisted checkout token.

No GDScript, scenes, project settings, save schema, runtime systems, imported assets, or external game dependencies are changed.

## Compatibility and security notes

- The updated workflows use `pull_request`, `push`, and/or `workflow_dispatch`; none uses `pull_request_target` or `workflow_run`.
- The checkout v7 security behavior that blocks unsafe fork checkout for privileged `pull_request_target` / `workflow_run` events therefore does not alter these workflow triggers.
- GitHub-hosted `ubuntu-latest` runners provide the supported Actions runner runtime for Node 24.
- The action is pinned to a full commit SHA rather than a mutable major-version tag.
- GitHub API verification for the pinned action commit reports `verified=true`, reason `valid`; its action metadata declares `runs.using: node24`.
- The official GitHub changelog records that Node.js 20 was no longer available on GitHub Actions runners from 2026-09-23: https://github.blog/changelog/2026-09-23-node-20-is-no-longer-available-in-github-actions/.

## Validation — exact candidate HEAD

Candidate HEAD: `3834cfdc4ec6cdb9f389f452e8368b881a3208e4`.

Candidate PR [#474](https://github.com/qaqp980520-prog/2126-Survival/pull/474) completed all required workflows successfully before promotion into product PR #461:

- Godot 4.3 Full Compatibility Gate [Run 46275926006](https://github.com/qaqp980520-prog/2126-Survival/actions/runs/46275926006): **553/553 steps successful**, 0 failed, 0 skipped.
- Production SurfaceWorld Save Validation [Run 46275925892](https://github.com/qaqp980520-prog/2126-Survival/actions/runs/46275925892): **10/10 successful**.
- Mineral Grid Streaming Lifecycle Validation [Run 46275925813](https://github.com/qaqp980520-prog/2126-Survival/actions/runs/46275925813): **12/12 successful**.
- Run 103–119 focused validations: **17/17 workflows successful**. The exact run IDs are recorded in Notion Run 498.
- Total candidate workflow result: **20/20 successful, 0 failures, 0 cancellations**.

Full Gate log audit:

- 84,862 lines / 7,771,702 characters / 78,481 PASS markers.
- No actual Script, Parse, Runtime, ERROR, or FAIL diagnostics after excluding echoed shell-guard commands.
- 26 Godot warnings were retained: 19 filled `draw_rect()` width warnings, 6 rollback/lifecycle diagnostics, and 1 nested project warning.
- No Node.js 20 deprecation warning appeared.
- Full Gate step 4, “Prepare candidate files when not yet merged,” succeeded with `persist-credentials: false`, confirming the public `git fetch origin` fallback works.
- The log confirms the pinned checkout SHA and credential-persistence setting.

## Promotion into product PR #461

- Candidate PR #474 was closed / merged into product feature PR #461 at commit `3834cfdc4ec6cdb9f389f452e8368b881a3208e4`; this was **not** a merge into `main`.
- Product PR [#461](https://github.com/qaqp980520-prog/2126-Survival/pull/461) remains Open / Ready for Review / Mergeable / Unmerged at the same HEAD.
- The product #461 merge-ref Tree `a9e0f2a8f6132b59898a44dfaae12949b0569267` exactly matches the tested candidate HEAD Tree.
- Live compare from parent PR #459 HEAD `2c97cc740a873945f2a5d8a554d676cc9c074039` to product #461 HEAD: **29 ahead / 0 behind**.
- The previous product #461 HEAD `03cabe3f718959f6846145fb28d8a71641a4b8fe` is preserved on backup branch `backup/pr461-before-node24-checkout-2026-11-29-run498`.

A second, redundant PR-triggered workflow batch was created after promotion onto the product branch. At the latest audit, 19 of its 20 workflows had completed successfully; the duplicate Full Gate [Run 46277355950](https://github.com/qaqp980520-prog/2126-Survival/actions/runs/46277355950) still reported `in_progress` after step 411 (“Import and parse KROLL Sonar Triangulator”) had completed successfully, with later steps still pending and no subsequent log output after 2026-11-29T15:21:59Z. This duplicate run is **not** counted as a pass. The exact same commit was already fully validated by the 20/20 candidate batch above. The GitHub integration available for this run has no workflow-cancel operation, so the stale run could not be cancelled here.

## Import / deployment

No manual import is required. These are GitHub Actions YAML workflow files. Changes take effect when the candidate PR workflow runs; no Godot project import or editor action is needed.

## Limitations

- This is CI runtime and permission hardening, not proof of OS-level save durability.
- It does not update older, unrelated validation workflows outside the active Run 103–119 core set.
- Local Godot 4.3 is unavailable in the authoring environment; engine validation is from GitHub Actions.
- Headless CI does not establish Windows/mobile filesystem behavior, OS-level fsync or power-loss durability, GPU/rendering behavior, or target-device QA.
- Product PR #461 still has no independent review approval. The 11 core product PRs remain unmerged; `main` is unchanged and currently unprotected.

## Next step

Obtain parent-first independent review for product PR #461 and the rest of the core chain. Reconcile the redundant product-triggered Full Gate run if GitHub continues to report it as active. Keep `main` unchanged until independent review and repository-admin branch protection / required checks are in place.
