# tiny-sim

Godot 4.5.1, GL Compatibility, 320×180 pixel viewport. Kenney Tiny Farm + Tiny Town (CC0) under `assets/kenney/`. Godot MCP Pro 1.14.1 in `addons/godot_mcp/`.

## Dev sandbox — `scenes/dev/sandbox.tscn`

Playground for every new node/system before it goes into a real scene. Run with **F6** (Run Current Scene) or MCP: `cli.js scene play --mode res://scenes/dev/sandbox.tscn`.

```
Sandbox (Node2D)
├─ World
│  ├─ Ground     TileMapLayer  tiny_town — 30×20 grass, dirt cross marks tile (0,0)
│  ├─ Farm       TileMapLayer  tiny_farm — empty
│  ├─ Props      TileMapLayer  tiny_town, y-sorted — empty
│  └─ Entities   Node2D, y-sorted — drop actors/components under test here
├─ Systems       Node — drop non-visual systems (clock, spawners, managers) here
├─ DevCamera     scripts/dev/dev_camera.gd
└─ DebugOverlay  scenes/dev/debug_overlay.tscn (instance)
```

| Control | Action |
|---|---|
| Arrows | Pan camera |
| Mouse wheel | Zoom (0.5×–6×) |
| Middle-drag | Pan camera |
| F3 | Toggle debug overlay (FPS, mouse world pos, hovered tile + atlas coords) |

Workflow: build a component as its own small scene → instance it under `Entities` or `Systems` → iterate → move it to the real scene once it works. Keep test-only nodes in the sandbox; don't commit them into `main.tscn`.

`DevCamera` and `DebugOverlay` are reusable: drop them into any scene (set `DebugOverlay.ground` to read tile coords).
