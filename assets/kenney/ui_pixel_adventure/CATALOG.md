# UI Pack – Pixel Adventure: cell catalog

Kenney UI Pack – Pixel Adventure 2.0 (CC0). Coordinates are `(col,row)` on the packed sheet (`ui_adventure_{small,large}_thick_sheet.png`); region = `Rect2(col*ts, row*ts, w*ts, h*ts)`.
Checked against the labelled grids `grid_small_thick.png` / `grid_large_thick.png` (4x/3x upscale, red cell lines).

Two sizes, same art drawn twice, two outline weights each:

| Sheet | Cell | Grid | Packed size |
|---|---|---|---|
| `small/thick/ui_adventure_small_thick_sheet.png` | 16 px | 23x7 (161) | 368x112 |
| `large/thick/ui_adventure_large_thick_sheet.png` | 32 px | 13x7 (91) | 416x224 |

Thick = 2 px dark outer outline, thin = 1 px. The cell layout is identical between thick and thin. One difference: small (10..11,5..6) are ovals in thick and hexagons in thin.
Only the thick packed sheets are in this project (renamed from Kenney's `tilemap_packed.png`); the thin variant, spaced sheets and loose tiles stay in the source pack.

## Palette

| Use | Hex |
|---|---|
| Wood outline / dark text | `#6d4b27` |
| Wood mid / light | `#a3703a` / `#c58747` |
| Cream fill | `#fff1d2` |
| Slate outline / mid / light | `#515f6b` / `#778d9f` / `#94afc6` |
| Red outline / mid / light | `#8e3f38` / `#cf5e53` / `#ec6a5f` |
| Accents | green, blue, gold (`!`, `+`, coin) |

## Small sheet (16 px), the one to use for a 320x180 UI

Each panel is a **whole** 16 px cell: 2 px outline + 2 px bevel ring + inset. Use it as a 9-slice `StyleBoxTexture` with `texture_margin = 5`.

| Cells | What | 9-slice |
|---|---|---|
| (0..2,0) slate, (0..2,1) wood, (0..2,2) cream-on-wood | Round buttons: plain, dot, x | fixed 16x16 |
| (3,0) red, (3,1) slate, (3,2) cream | Pill buttons (2 px transparent top/bottom) | L/R 3, T/B 5 |
| (4,0..2) | Same pills with a baked X (close / cancel) | fixed |
| (5..6,0) slate glass, (5..6,1) red stripes, (5..6,2) black/grey hazard | 2-cell patterns (headers, warning bars); tile them | tile |
| (7,0) cream grid, (7,1) blue grid | Inventory/slot backgrounds; tile them | tile |
| (7,2) dot, (8,2) `!`, (9,2) `+` (white) | Small markers | — |
| (8,0) (9,0) (8,1) (9,1) | White map markers / pawns (the shapes in the sample's map) | — |
| (7,3) coin, (8,3) `!`, (9,3) `+` (gold); row 4 the same in red | Status icons (quest, alert, heal/add) | — |
| (0,3) white frame, (1,3) red +outline, (2,3) red; (3/4,3) blue; (5/6,3) green | Square toggles / chips: outlined = selected/hover | T/B/L/R 4 |
| row 4 cols 0..6 | Same as row 3 but tall (portrait chips) | — |
| (0,5..6) wood, (2,5..6) / (4,5..6) slate, (6,5..6) red-filled | Vertical bar tracks, 1x2 (gauges, scrollbars). Thick only, no horizontal bar | T/B 6 |
| (1,5..6) (3,5..6) (5,5..6) (7,5..6) | Short knobs / grabbers, 1x2 | — |
| (8,5) N, (9,5) E, (8,6) S, (9,6) W | Compass letters | — |
| (10,0) wood + cream inset, (11,0) all wood | **Panels** (`Panel`, tooltip) | 5 |
| (12,0) slate + light inset, (13,0) dark slate | **Panels**, slate | 5 |
| (10..13,1) | Same panels with rivets / studs | 5 |
| (10,2) cream grid, (11,2) blue grid | Panels with a grid inset (inventory) | 5 |
| (12..13,2) | Slate panels with corner bolts | 5 |
| (14..17,0..2) | Bracketed frames (slate brackets on wood/cream); (16,2) hollow | 5–6 |
| (18..19,0) | Hollow slate frames (window borders) | 5 |
| (17..19,1) / (17..19,2) | Slate panels with red / green / blue corners or edges (team, rarity, state) | 5 |
| (10..11,3..4) wood circles, (12..13,3) slate circles, (12..13,4) slate gears | Round frames (portraits, minimap) | fixed |
| (10..13,5..6) | Ovals / hexes in wood and slate (thin = hexagons) | fixed |
| (14..16,3) and (14..16,4) | Red **ribbon**, 3x1. Text band is only 4 px, too thin for an 8 px font | L/R 16, T/B 4 |
| (14..16,5) and (14..16,6) | Red frame with slate fill, 3x1 (bar / slot strip) | L/R 16 |
| (17..18,3..4) wood, (19..20,3..4) slate, (21..22,3..4) white | Big rings, 2x2 (round minimap) | fixed |
| (17..22,5..6) | Same rings with bolts | fixed |

## Large sheet (32 px)

The same set at 2x: panels (0..3,0..2), bracketed frames (4..9,0..2), circles/hexes (0..3,3..6), **ribbons** (4..6,3) and (4..6,4) with tails, red frame + slate fill (4..6,5..6), and rings (7..12,3..6). No icons, bars or pills.
At 320x180, use large cells for title-screen banners and big windows only. The large ribbon (4..6,4) is the only ribbon that fits an 8 px label: rows 8..19 and the middle 32 px are uniform.

## Starter theme

`../ui_pixel_adventure_theme.tres` (small/thick + large ribbon + Kenney Mini 8 px):

| Type | Style |
|---|---|
| `Panel`, `PanelContainer`, `TooltipPanel` | (10,0) wood/cream |
| `PanelSlate` (variation of PanelContainer) | (12,0) slate |
| `Button` normal / hover / pressed / disabled / focus | (3,2) cream / (3,0) red / red darkened, text 1 px lower / (3,1) slate / empty |
| `ButtonClose` (variation of Button) | (4,0) red X, 16x16 |
| `ProgressBar` | (3,1) slate pill track + (3,0) red pill fill |
| `Label`, `LabelLight` | `#6d4b27` on cream, `#fff1d2` on slate/red |
| `TitleBanner` (variation of Label) | large ribbon (4..6,4), 32 px tall |

Verified with a 320x180 headless render: `theme_preview.png`.
**A `SubViewport` defaults to linear filtering.** Set `canvas_item_default_texture_filter = NEAREST` on it or the 9-slices blur. Also turn off antialiasing in the font's `.import`.
