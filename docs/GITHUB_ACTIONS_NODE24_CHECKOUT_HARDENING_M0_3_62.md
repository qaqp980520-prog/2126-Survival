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
2. Uses the Node.js 24 runtime; the action's `action.yml` at that tag declares `runs.using: node24`.
3. Sets top-level `permissions: contents: read`; these validation workflows do not need repository write access.
4. Sets `persist-credentials: false` on checkout. The Full Gate's later `git fetch origin` operations target this public repository and are expected to work without a persisted token; the exact Full Gate will verify that assumption.

No GDScript, scenes, project settings, save schema, runtime systems, imported assets, or external game dependencies are changed.

## Compatibility and security notes

- The updated workflows use `pull_request`, `push`, and/or `workflow_dispatch`; none uses `pull_request_target` or `workflow_run`.
- The checkout v7 security behavior that blocks unsafe fork checkout for privileged `pull_request_target` / `workflow_run` events therefore does not alter these workflow triggers.
- GitHub-hosted `ubuntu-latest` runners provide the supported Actions runner runtime for Node 24.
- The action is pinned to a full commit SHA rather than a mutable major-version tag.

## Validation

Status at asset creation: **pending exact-head CI**.

Required evidence before promotion into product PR #461:

- Godot 4.3 Full Compatibility Gate: 553/553 steps.
- Production SurfaceWorld Save Validation: 10/10 steps.
- Mineral Grid Streaming Lifecycle Validation: successful.
- Run 103–119 focused validations: successful for every triggered workflow.
- Full Gate must complete its public `git fetch origin` fallback steps with `persist-credentials: false`.
- Review workflow logs for the absence of the Node.js 20 deprecation warning.
- Verify the PR merge-ref tree equals the candidate HEAD tree.

## Import / deployment

No manual import is required. These are GitHub Actions YAML workflow files. Changes take effect when the candidate PR workflow runs; no Godot project import or editor action is needed.

## Limitations

- This is CI runtime and permission hardening, not proof of OS-level save durability.
- It does not update older, unrelated validation workflows outside the active Run 103–119 core set.
- Local Godot 4.3 is unavailable in the authoring environment; all engine validation must be performed by GitHub Actions.

## Next step

Run all exact-head workflows on the candidate PR. Only after every required workflow succeeds and the merge-ref tree matches the tested candidate should the candidate be fast-forwarded into product PR #461 using an expected-SHA, non-force update.
