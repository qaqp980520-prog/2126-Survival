# M0.3.57 — PhysicsServer3D Collider Registration Preservation

## Purpose

Extend the M0.3.56 shared terrain-collider preflight regression beyond scene-tree nodes and Shape3D resources. The test now snapshots the physics server's registered shape count, shape RID, local shape transform, and collision layer for every shared corner-cap and edge body, then compares the same server-side state after a rejected unload preflight and one physics frame.

This is regression coverage only. No production terrain geometry, lifecycle, or collision-manager behavior is changed.

## Files

- `tests/mineral_chunk_controller_test.gd`
  - Adds `_physics_server_shape_snapshot()`.
  - Waits for a physics frame after the four checkerboard chunks are loaded.
  - Captures PhysicsServer3D state for all four corner caps and four shared edge bodies.
  - Waits one physics frame after the intentionally rejected unload.
  - Asserts the exact PhysicsServer3D snapshot is unchanged for all eight bodies.

## Dependencies and API

- Existing production `MineralChunkController` and `SurfaceTerrainTransitionColliderManager`.
- Godot 4.3 `CollisionObject3D.get_rid()`.
- Godot 4.3 `PhysicsServer3D.body_get_shape_count()`, `body_get_shape()`, `body_get_shape_transform()`, and `body_get_collision_layer()`.
- Existing 2×2 checkerboard terrain fixture and Binder preflight fault injection.

## Import and execution

No asset import is required. Run through the existing root project test:

```sh
godot --headless --path . --script res://tests/mineral_chunk_controller_test.gd
```

The repository Full Compatibility Gate also runs the mineral chunk controller integration test.

## Validation status

- Static source review: completed.
- Exact Godot 4.3 execution: not yet completed for this candidate commit.
- Local Godot executable/project checkout: unavailable in the current work container.
- Do not treat the parent M0.3.56 Full Gate as validation of this new candidate.

## Limitations

- The test verifies PhysicsServer3D's registered body-shape count, shape RID, local transform, and collision layer. It does not perform a player-versus-terrain contact simulation.
- GPU, renderer, and target-device physics behavior remain outside this headless regression.

## Next step

Run the focused mineral chunk controller test and the full Godot 4.3 Compatibility Gate on the exact M0.3.57 candidate HEAD. Only after both succeed should this work branch be fast-forwarded into PR #443.