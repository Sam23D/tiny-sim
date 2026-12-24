# tiny-sim

[![ci](https://github.com/Sam23D/tiny-sim/actions/workflows/ci.yml/badge.svg)](https://github.com/Sam23D/tiny-sim/actions/workflows/ci.yml)
[![release-web](https://github.com/Sam23D/tiny-sim/actions/workflows/release-web.yml/badge.svg)](https://github.com/Sam23D/tiny-sim/actions/workflows/release-web.yml)

**Play in the browser: https://sam23d.github.io/tiny-sim/** · downloads: [Releases](https://github.com/Sam23D/tiny-sim/releases/latest)

| Summer | Autumn | Winter |
|---|---|---|
| ![A hamlet of 20 villagers in summer, with the goals panel open](docs/screenshots/summer.png) | ![The same kind of hamlet in autumn, orange trees around the houses](docs/screenshots/autumn.png) | ![The hamlet in winter: snow, snowy pines, the stash and survive goals](docs/screenshots/winter.png) |

Town-management sim (working title **Tiny Hamlet**). Godot 4.5.1, GL Compatibility, 640×360 pixel viewport (integer scaling on desktop, fractional in the browser). Kenney Tiny Farm, Tiny Town, Tiny Ski (winter), UI Pack – Pixel Adventure 2.0 (the UI skin), Emotes (villager bubbles) and the Kenney Mini font (all CC0) under `assets/kenney/`.

Godot MCP Pro (editor automation) is used locally but is proprietary, so it is not in the repo: `addons/godot_mcp/` and `.mcp.json` are gitignored. Copy them in from the purchased package; the game and tests run without them.

Living spec: `~/Documents/hermes_artifacts/tiny-sim-spec.md` (milestones, systems, asset map). Research: `tiny-sim-research.md` next to it.

## Layout

```
sim/core/      LocalHost, SimClock, EventBus, CommandGateway, WorldState, SimRng, SaveGame (JSON snapshot)
sim/commands/  command handlers (validate → events)
sim/defs/      ItemDef, BuildingDef (+ components/), NodeDef, CropDef, Defs registry
sim/model/     Town, Building, ResourceNode, Worker, Job, FieldTile, Pile
sim/systems/   Sleep, Construction, Gather, Farm, Haul, Housing, AutoFill, Job, Day, Movement,
               Goal, Growth, Population (static, stateless)
sim/map/       MapData, MapGen (seeded), NavGrid (AStarGrid2D)
data/          .tres defs + world_tileset.tres (source 0 = Tiny Town, 1 = Tiny Farm, 2 = Tiny Ski,
               3 = assets/seasons/winter_tiles.png)
view/          WorldView, FieldsView (TileMapLayers), WorkersView/WorkerView, DayNight, SeasonSkin, Snowfall (read-only)
ui/            TopBar, BuildMenu, BuildingPanel, WorkerPanel, JobsPanel, GoalsPanel, Toasts, Banner,
               GameMenu, SettingsPanel, theme
scripts/       main.gd, SaveService (slots, autosave, F5/F9), GameSettings (settings.cfg), dev/
audio/         Sfx (event -> cue hooks; drop sounds in audio/sfx/)
input/         ToolController (select/place/field/demolish/move + previews), GameHotkeys
scenes/        main.tscn (game), dev/ (sandbox, defs gallery, workers, construction, farming, day loop, perf)
tests/         headless tests, bench_m4.gd (perf), mcp_playtest.sh
tools/         gen_data.gd (regenerates data/*.tres), gen_winter_tiles.gd (snowy road and soil tiles), ci/ (install_godot.sh, prepare_build.sh, HOW-TO-PLAY.txt)
.github/       workflows ci.yml + release-web.yml, actions/godot-web-build (shared build steps)
```

Rule: only `WorldState.apply()` mutates the sim. UI/input call `LocalHost.submit(cmd)`; views listen to `LocalHost.event_emitted` and read `LocalHost.world`.

## Title screen

The game opens on a little hamlet going about its day behind the menu: **Continue** (your newest save), **New game** (one of the maps the test player can win), **Load game** (quick save or autosave), Settings, and Quit (desktop). The version is in the bottom-left corner. In a game, the pause menu's **Main menu** goes back (it asks first if you haven't saved today).

## Goal of the game

Found the hamlet by following the 16 goal steps (G panel), one at a time: Woodcutter, Well, House, Forager, 3 Houses, Quarry, grow storage to 22 stacks, Farmhouse, keep a house happy (mood 70), harvest 6 fields, Chicken Coop, **3 kinds of food in one house**, 6 Houses, reach 20 villagers, **stash food and wood for winter** (food for every villager and a log for every house for each winter day, counting the yard and the pantries; the same numbers as the Pop tooltip), then **survive the winter**: the hamlet is founded at the first spring dawn (day 29) if at least 15 villagers made it. Too few, and the step waits for the next spring (day 57). Each step shows a picture of what to build, where to find it (B, then its tab), and a checklist: built, and for workplaces a worker in one of its slots (idle villagers take open slots on their own; click a circle to open or close one). A building put up early counts when its step comes up. Villagers drink 1 water and eat 1 food at every dawn (from their house's pantry first). Build a Well early and staff it: the starting yard holds 20 water (about 4 days), and water takes storage room, so paint more yard squares (or build a Storage Shed) as goods pile up.

**Houses and mood:** each house keeps its own pantry: up to 10 food (at most 4 of a kind), 4 water and 4 wood. At nightfall each resident fetches one load from the yard (wood first, then water, then a food the house lacks). Residents eat and drink from their pantry first, then from the yard. A house burns 1 wood every 2 nights for heat. At dawn every villager gets a **mood**: base 40, fed +10 (hungry −40), thirsty −50, own bed +10 (homeless −20), warm +10 (cold −10), and +10 for each extra kind of food at home (up to +30). So a fed, warm house with one food is 70, with four kinds 100. Mood decides who stays: below 30 for 3 dawns and a villager leaves, naming the worst cause. The town's average mood decides how many newcomers come each dawn: 1, 2 at mood 75, 3 at mood 90 (each still needs a free bed and 2 food and 2 water per head). Mood 80+ works 10 % faster. Click a house to see its mood, its needs (Water, Food, Heat, Variety: green when met, red when missing; hover one for details) and pantry; click a villager for its mood parts; hover Pop for the newcomers line. At night, heated houses smoke.

**Rule tips:** when something happens (nobody moved in, someone went hungry or left, storage filled up, a building has no worker or nothing left to gather), a message says which rule caused it. The first time, it comes with a short explanation (hover to keep it, click to close). Settings → "Rule tips" turns them off; "Show tips again" brings them back. Hover Pop to see what the next newcomer needs.

Villagers walk at the speed of the ground (grass 1×, fields 0.7–0.9×, saplings and young trees 0.5–0.67×, mature trees 0.4×, bushes 0.5×, rocks 0.3×; forest and buildings block) and always take the fastest route. Draw **walkways** from the Paths tab of the blueprint menu (drag between two points and the path routes around trees, rocks and buildings, reusing roads already there; Shift bends the other way, Ctrl erases): a **Dirt path** is free and 1.3× faster, a **Stone road** costs 1 stone a tile and is 1.7× faster. Idle villagers without a job lay them. A road from the camp to busy workplaces cuts each delivery trip by about a quarter.

**Storage yards:** goods are kept on painted yard squares, each holding up to **10 of one good** (logs, rock piles, crop crates, barrels, baskets and buckets show what's there, with dots for how full). A new game starts with a 4×4 yard beside the camp. Press **Y** (or B → Storage tab → Storage yard) and drag to paint more squares for free; Ctrl+drag erases, or click a square with the demolish tool (X) (goods on erased squares drop as a pile). Villagers top up a matching stack first, then the nearest empty square, and drop goods on the ground only when no square has room for that good. Click a square to see it ("This square: Carrot 7/10") and the whole yard: a capacity bar, then each good with its icon and amount (hover a row for the town's total). The same icons show the town's stock in the top bar and the costs in the blueprint menu, where the goods you're short of turn red.

**Storage buildings** (Storage tab): a **Storage Shed** (2×2, 8 wood) holds 6 stacks and a stone **Storehouse** (3×3, 20 wood + 10 stone) holds 20, each stack 10 of one good like a yard square. They pack more goods into less ground than the yard. Villagers store and fetch at the door; click one to see its goods. Demolishing one drops its goods as a pile at the door. The demolish tool (X) also removes single yard squares with a click.

**Villager emotes:** villagers say what's bothering them with short bubbles over their heads: a broken heart when leaving, a drop when thirsty, a carrot when hungry, zz when sleeping in the cold camp (no bed), a log when their house was cold, a sad or angry face when unhappy (angry: they leave at the next dawn), a cross when they had to drop goods (storage full), ? when their hut has nothing left in reach, … when there's nothing to do anywhere. Good news too: hearts for a new home, a smile at mood 80+, stars for a finished goal. Settings → "Villager emotes" switches between All, Problems and Off.

**Work effects:** villagers swing their tools in chops and face what they're working. Each strike throws wood chips (and now and then a leaf), stone chips and dust, or leaves and a berry; a felled tree drops a shower of leaves and a rock crumbles when the last stones go. Effects pause with the game.

**Seasons:** a year has four months of 7 days: spring, summer, autumn and winter. The top bar shows the day and season (`Day 23, Winter 2/7`); hover it for how long until winter or spring. In autumn (days 15–21) the trees and the forest turn orange; on day 20 a message warns that winter comes in 2 days; in winter (days 22–28) snow covers the land, the trees are snowy pines and light snow falls. Spring brings the grass back on day 29. **Winter is hard:** nothing grows. Frost on the first winter morning kills corn and cabbage in the fields; carrots and turnips are root crops and wait in the ground (they stop growing and don't rot, ripe ones can still be dug up, and they grow on in spring). Nobody sows in winter, stumps and picked bushes don't come back until spring, houses burn 1 wood every night instead of every 2, a cold house or the camp costs −20 mood instead of −10, and no newcomers arrive. Stock up in autumn: from autumn on, hovering Pop shows what the rest of winter takes (food for every villager each day, a log for every house each night) against what the town holds.

**Workers:** every workplace shows one circle per worker slot in its panel and in Jobs (J): a circle with a villager's face has them working there, an empty ring is open and the next idle villager takes it, a slashed ring is closed. Click a circle to open or close that slot; closing a filled one sends its villager off to the next open slot (Jobs order decides which building fills first). One villager always stays free to build while blueprints wait. A villager whose workplace has nothing to do right now (bushes all picked, the well's water stored, fields growing) pitches in: they build, lay paths and haul, keep their slot, and go back as soon as there's work there again; the Jobs panel marks such a workplace (!) and the villager panel says "helping out".

**Gathering huts:** the Woodcutter's Lodge, Forager's Hut and Quarry Camp are small 2×2 huts whose workers gather inside the circle around them. When the trees, bushes or rocks run out, click the hut and press **Move** (or **M**): its ghost and circle follow the mouse, green where it fits, and a click moves it there for free. Its workers stay with it. A built hut needs clear ground; a blueprint can go on trees (builders clear them) and keeps what was already delivered.

**Crops:** a Farmhouse sows one crop, picked with the icon buttons in its panel: **Carrot** (ripe in 2 days, 3 a field, survives winter), **Turnip** (2 days, 2 a field, keeps 4 days before withering, survives winter), **Corn** (4 days, 5 a field, dies at the first frost) or **Cabbage** (2 days, 4 a field, withers after a day, dies at the first frost). Fields already growing keep their crop; the next sowing uses the new one. Paint fields with F near the Farmhouse.

**Ranches** (Ranching tab): a **Chicken Coop** (10 wood) and a **Cow Pasture** (16 wood, 4 stone) each come with two animals. Its slot circle takes an idle villager as rancher: they fill the trough with water from storage and carry the nest to storage. Every watered dawn each chicken lays an egg and each cow gives 2 milk (both food), and the herd grows (a chick every 2 days, up to 6; a calf every 4, up to 4). A dry trough means no eggs, and from the second dry dawn an animal dies each day. Animals drink a lot, so keep a well running; the rancher leaves eggs in the nest rather than filling the last storage room the well needs. If everyone leaves, the hamlet is lost (Restart).

## Run

| What | How |
|---|---|
| Game | F5, or `cli.js scene play --mode main` |
| Tests | `godot --headless --path . -s tests/test_m0.gd` (also `test_m1.gd` … `test_m4.gd`, `test_m6.gd`, `test_m7.gd`, `test_m8.gd`, `test_m9.gd`, `test_m10.gd`, `test_m11.gd` … `test_m18.gd`) → `M0 tests: PASS`; `TRACE=1` prints the scripted-win day log (with water and who left why) in test_m3 |
| Water probe | `godot --headless --path . -s tools/probe_water.gd` (`SEEDS=1,2 DAYS=12`): per-day water drawn/drunk, thirst, storage use and how busy the well's carrier is |
| Ranch probe | `godot --headless --path . -s tools/probe_ranch.gd` (`SEEDS=1,2 DAYS=20 WELLS=2 NO_STORE=1`): animals, eggs/milk laid and stored, troughs, dry dawns, rancher busy % and water per day |
| Winter probe | `godot --headless --path . -s tools/probe_winter.gd` (`SEEDS=1,2 DAYS=35`): the scripted player wins, then plays through the first winter; per season leavers by reason, cold house-nights, hungry dawns, population |
| Walkway probe | `godot --headless --path . -s tools/probe_walkways.gd` (`SEEDS=1,2 DAYS=2`): delivery-leg ticks and goods stored with no road, a dirt path or a stone road from each workplace to the camp |
| Perf bench | `godot --headless --path . -s tests/bench_m4.gd` → tick avg/p95/max with 60 workers (fails above 8 ms) |
| Saves / settings | `user://saves/{quick,autosave}.json`, `user://settings.cfg` (Linux: `~/.local/share/godot/app_userdata/tiny-sim/`) |
| MCP smoke playtest | open the editor, then `tests/mcp_playtest.sh` (set `MCP_CLI` if cli.js lives elsewhere) |
| Workers dev | `scenes/dev/workers_dev.tscn`: main + DevSpawner placing a woodcutter, forager and quarry with workers assigned |
| Day loop dev | `scenes/dev/day_loop_dev.tscn`: main with 120-tick days, a house, a forager (2) and a woodcutter (1): night, sleeping, eating, arrivals |
| Construction dev | `scenes/dev/construction_dev.tscn`: woodcutter + granted goods + 4 blueprints for idle workers to build |
| Farming dev | `scenes/dev/farming_dev.tscn`: farmhouse with 2 farmers, 12 fields, 120-tick days |
| Perf dev | `scenes/dev/perf_dev.tscn`: 60 workers, every workplace, fields, 4×, F3 overlay on (FPS + sim ms/tick) |
| Defs gallery | `scenes/dev/defs_gallery_dev.tscn`: every building stamp (red outline = door), node stage, item icon |
| UI gallery | `scenes/dev/ui_gallery_dev.tscn`: every theme type and button state (hover/pressed as swatches), clock bar fills, scroll list, toasts, title ribbon |
| UI snapshots | `OUT=/tmp/shots godot --path . --resolution 1280x720 -s tools/ui_snapshot.gd` (needs a window, not CI): main, blueprint menu (fresh town and stocked), panels, worker, menu, settings, banner and the UI gallery at 1× and 2× |

Game controls:

| Input | Action |
|---|---|
| LMB | select a building / place / paint fields (drag) / demolish, depending on the tool |
| RMB, Esc | cancel the tool, then deselect |
| Build (bottom bar) or B | open the blueprint menu: pick a category tab (Tab / Shift+Tab cycle), hover a building to preview it, click to place it (Shift+click on the map keeps placing). Esc, right-click, its × or a click outside closes it |
| F / Y / X | field tool / storage yard tool (Ctrl+drag erases either) / demolish tool (click a building, walkway or yard square) |
| M | move the selected hut (same as its Move button): LMB places it, Esc / RMB cancel |
| J | collapse / expand the jobs panel: [^] priority and each workplace's slot circles (click one to open or close it). Collapsed it keeps "Jobs (J)" and the idle count; click it or J to open |
| G | collapse / expand the goals panel (collapsed: "Goals (G) 3/16"; click it or G to open) |
| LMB on a worker | worker panel (job, carrying, home, hunger) |
| F5 / F9 | quick save / quick load (autosave every dawn) |
| F10, `=` button | pause menu: save, load, settings (window scale 1×–4×, default 2× = 1280×720; fullscreen, volume, key remap), restart, quit |
| WASD/arrows, wheel, MMB drag | pan, zoom 1×–4×, pan |
| Space, 1/2/3 | pause, speed 1×/2×/4× |
| F3 | debug overlay |
| F4 | speed overlay: walkways green, slow ground orange to red |

## Web build and releases

| What | How |
|---|---|
| CI | every push to `main` and every PR: headless tests, perf bench (warning only), Web export, build artifact kept 14 days |
| Release | `git tag v0.6.1 && git push origin v0.6.1` → tests + Web export → deploys https://sam23d.github.io/tiny-sim/ and creates a GitHub Release with `tiny-sim-web-v0.6.1.zip`. Only version tags update the live link. |
| Local web build | in a throwaway copy (the script edits `project.godot`): `GODOT=path/to/godot tools/ci/prepare_build.sh 0.6.0-local && mkdir -p build/web && godot --headless --path . --export-release Web build/web/index.html`, then `python3 -m http.server 8060 -d build/web` |
| Web specifics | single-threaded export (no special headers needed), saves in browser storage (IndexedDB), Quit and window scale hidden, debug commands disabled in release builds |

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
