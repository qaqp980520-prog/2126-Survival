# M0.1.145 — Production SurfaceWorld Backrooms Portal Handoff

## Purpose

Connect the existing portal director, location-session contract, and two-phase transition manager to the actual `world/SurfaceWorld.tscn` production entry point. This closes the previously documented gap where the production interaction router recognized a portal and emitted an activation signal but had no owner that consumed the signal or switched the world.

## Runtime assets

- `systems/BackroomsProductionPortalController.gd`
  - Owns the production portal director, location session, transition manager, portal visual, and return retry.
  - Connects `BackroomsPortalVisual.portal_entered` to the two-phase prepare/build/commit path.
  - Keeps a failed destination build from consuming the one-use portal.
  - Retains the Backrooms session when SurfaceWorld streaming rejects a return.
  - Serializes and restores portal/session state alongside the SurfaceWorld stream snapshot.
- `systems/BackroomsMazeRuntime.gd`
  - Builds a deterministic, streamed 5×5 cell window around the shared player.
  - Uses the existing level-specific `BackroomsEntityDirector` whitelist for static visual placeholders.
  - Uses the existing carpet and wallpaper SVG assets.
  - Disables collision while the runtime is prepared/hidden and enables it only after commit.
- `world/SurfaceWorld.gd`
  - Initializes the production controller, routes portal interaction through its result, pauses surface streaming while in Backrooms, adds keyboard/touch return, and wraps the existing stream-save contract.
- `tests/production_surface_world_backrooms_portal_test.gd`
  - Exercises legacy-save compatibility, the real SurfaceWorld interaction router, portal state restore, build-failure preservation, successful entry, level-whitelist markers, active-visit save/restore, auxiliary-load rollback while already in Backrooms, failed return retention, successful return retry, and null-mesh diagnostics before/after entry.
  - Emits the production touch HUD `PORTAL` and `RETURN` buttons' `pressed` signals to verify failed-entry rollback, failed-return retention, and a complete successful touch-callback entry/return cycle. This is headless callback coverage, not physical touchscreen hardware validation.
  - Exercises positive- and negative-direction multi-cell streaming recentering, a bounded 5×5 cell-root count after deferred cleanup, idempotent same-position refresh, forced-window rebuild retirement (including queued old-root cleanup), and serialized Backrooms player-position agreement.

## Dependencies and import

- Godot 4.3.
- Existing `BackroomsPortalDirector.gd`, `BackroomsLocationSession.gd`, `BackroomsTransitionManager.gd`, `BackroomsPortalVisual.tscn`, and `BackroomsEntityDirector.gd`.
- Existing `assets/textures/backrooms_carpet.svg` and `assets/textures/backrooms_wallpaper.svg`.
- Existing `scripts/world.gd` SurfaceWorld streaming, chunk controller, player, and inventory/stamina systems.
- No third-party packages, autoloads, or ProjectSettings changes.
- Repository root import: `godot --headless --path . --editor --quit`.

## Validation

Focused command:

```sh
godot --headless --path . --script res://tests/production_surface_world_backrooms_portal_test.gd
```

The exact-head PR must also pass the existing Godot 4.3 Full Compatibility Gate. The new test is added as a dedicated step in `.github/workflows/godot-validation.yml`.

## Forced stream rebuild contract

- `update_player_position(position, true)` retires every existing direct cell root, disables its collision, clears the old root map, and then rebuilds the current 5×5 window.
- Old roots are collision-disabled and queued for deletion before new roots are added; the regression checks every retired CollisionObject3D has layer/mask 0 and every replacement root has layer/mask 1 while active. Old roots are renamed as retiring nodes; after deferred cleanup, the runtime contains exactly 25 cell roots with no orphaned nodes.
- The runtime's active/visible state is preserved by a forced window rebuild.

## Transaction and save guarantees

- Prepare is non-mutating; the portal remains active while the destination runtime is built.
- Commit consumes the portal only after the destination runtime is successfully configured.
- Failed runtime construction cancels the prepared transition and preserves the active portal.
- Surface return uses the manager's retryable callback; a failed SurfaceWorld stream leaves the Backrooms session/runtime active.
- Surface stream snapshots remain anchored at the saved SurfaceWorld return position while the player is in Backrooms; the Backrooms player position is stored separately in the location session.
- The existing SurfaceWorld restore transaction validates the Backrooms payload before mutation and includes the previous portal/session state in its auxiliary rollback path.
- Legacy stream saves without the new `backrooms_portal_runtime` key restore to a canonical inactive Backrooms state.
- World-seed changes are propagated to the controller before applying the candidate Backrooms save and are restored on rollback.

## Limitations

- Backrooms entities are deterministic static visual placeholders selected by the existing level whitelist; they do not yet have patrol, perception, chase, damage, or combat AI.
- The maze uses the existing deterministic spanning-tree/extra-passage topology and streams a 5×5 cell window. It is not yet connected to the separate live entity ownership-transfer stack.
- Return is available through the B key and a touch RETURN control; a diegetic return portal is not yet implemented. The touch-button callback is exercised through Godot's `Button.pressed` signal in headless CI; physical touchscreen delivery still requires a target-device test.
- Runtime integration is validated in Godot headless CI; graphical lighting/material acceptance still requires a graphical run.
- OS-level durable sync and physical power-loss safety are unrelated and remain unproven.

## Next steps

1. Run the exact-head focused integration test and full Godot 4.3 gate.
2. Review the new runtime/save integration and the parent PR #334 ancestry before merging.
3. Integrate the live entity ownership/transfer stack only after its parent PRs are reviewed.
