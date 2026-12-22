# tiny-sim

Town-management sim (working title **Tiny Hamlet**). Godot 4.5.1, GL Compatibility, 320×180 pixel viewport. Kenney Tiny Farm + Tiny Town (CC0) under `assets/kenney/`. Godot MCP Pro 1.14.1 in `addons/godot_mcp/`.

Living spec: `~/Documents/hermes_artifacts/tiny-sim-spec.md` (milestones, systems, asset map). Research: `tiny-sim-research.md` next to it.

## Layout

```
sim/core/      LocalHost, SimClock, EventBus, CommandGateway, WorldState, SimRng
sim/commands/  command handlers (validate → events)
sim/defs/      ItemDef, BuildingDef (+ components/), NodeDef, CropDef, Defs registry
sim/model/     Town, Building, ResourceNode, Worker, Job, FieldTile, Pile
sim/systems/   Construction, Gather, Farm, Haul, Housing, AutoFill, Job, Movement, Growth,
               Population (static, stateless)
sim/map/       MapData, MapGen (seeded), NavGrid (AStarGrid2D)
data/          .tres defs + world_tileset.tres (source 0 = Tiny Town, 1 = Tiny Farm)
view/          WorldView, FieldsView (TileMapLayers), WorkersView/WorkerView (read-only)
ui/            TopBar, BuildMenu, BuildingPanel, JobsPanel, theme
input/         ToolController (select/place/field/demolish + previews), GameHotkeys
scenes/        main.tscn (game), dev/ (sandbox, defs gallery, debug overlay)
tests/         headless tests
tools/         gen_data.gd (regenerates data/*.tres)
```

Rule: only `WorldState.apply()` mutates the sim. UI/input call `LocalHost.submit(cmd)`; views listen to `LocalHost.event_emitted` and read `LocalHost.world`.

## Run

| What | How |
|---|---|
| Game | F5, or `cli.js scene play --mode main` |
| Tests | `godot --headless --path . -s tests/test_m0.gd` (also `test_m1.gd`, `test_m2.gd`) → `M0 tests: PASS` |
| Workers dev | `scenes/dev/workers_dev.tscn`: main + DevSpawner placing a woodcutter, forager and quarry with workers assigned |
| Defs gallery | `scenes/dev/defs_gallery_dev.tscn`: every building stamp (red outline = door), node stage, item icon |

Game controls:

| Input | Action |
|---|---|
| LMB | select a building / place / paint fields (drag) / demolish, depending on the tool |
| RMB, Esc | cancel the tool, then deselect |
| Build bar buttons | place House, Woodcutter, Forager, Quarry, Farmhouse, Storehouse (Shift+click keeps placing) |
| F / X / B | field tool (Ctrl+drag erases) / demolish tool / hide the build bar |
| J | jobs panel: [^] priority, [-] n/slots [+], Auto fill |
| WASD/arrows, wheel, MMB drag | pan, zoom 1×–4×, pan |
| Space, 1/2/3 | pause, speed 1×/2×/4× |
| F3 | debug overlay |

New content (a building, node, item) is a `.tres` under `data/`. Check it in the defs gallery before using it in the game.

## Dev sandbox: `scenes/dev/sandbox.tscn`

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
| WASD / arrows | Pan camera |
| Mouse wheel | Zoom (0.5×–6×) |
| Middle-drag | Pan camera |
| F3 | Toggle debug overlay (FPS, mouse world pos, hovered tile + atlas coords) |

Workflow: build a component as its own small scene → instance it under `Entities` or `Systems` → iterate → move it to the real scene once it works. Keep test-only nodes in the sandbox; don't commit them into `main.tscn`.

`DevCamera` and `DebugOverlay` are reusable: drop them into any scene (set `DebugOverlay.ground` to read tile coords). `DevCamera` respects `Camera2D` limits.
