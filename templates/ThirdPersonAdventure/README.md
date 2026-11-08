# Third-Person Adventure - CHoMU Engine template

Third-person adventure starter: spring-arm camera, realistic animated human (male/female) with walk/run/sprint/jump, 12 collectible gems in a ruins meadow with real trees, boulders and grass.

Explore a meadow of ancient brick ruins and collect all 12 glowing gems.

- **Player** (`scripts/Player.gd`): `SpringArm3D` camera (never clips through walls), camera-relative movement,
  smooth turning, walk/run, jump with coyote time, jump buffering and variable height, mouse-wheel zoom.
- **Character**: realistic CC0 humans from the shared CHoMU character pack (`assets/characters/`,
  Quaternius Universal Base Characters + Modular Character Outfits + Universal Animation Library: clothed
  peasant-adventurer man and woman with PBR skin, hair and eyes). Press **C** to swap male / female,
  or set `character` on the player. Clips: Idle, Walk, Run, Sprint, Jump_Start, Jump (in air), Jump_Land,
  Interact, Roll, Dance on a 65-bone UE-style humanoid skeleton (retarget-ready). The state → clip map is
  the `ANIMS` dictionary at the top of `Player.gd`, so dropping in any other UAL/humanoid glb is one edit.
- **Level**: hilly `ChomuTerrain` with a 3-layer blend shader (grass / dirt / rock by slope + noise),
  temple with columns and a jumping path to a high ledge, crumbled walls, arch gate,
  mossy rocks + Poly Haven boulders (convex collision), Poly Haven island trees (per-tree auto-LOD + trunk colliders),
  MultiMesh grass clumps (distance-faded) and ferns.
- **Collectibles**: floating gems with glow, light and particle burst; win screen when all are found.
- **Look**: Poly Haven 2K PBR ground (leafy grass / forest ground / rocky terrain) and castle brick, 2K partly-cloudy HDRI sky;
  Forward+ runs AgX + SDFGI + SSAO/SSIL + SSR + volumetric fog + TAA, with a Mobile/Compatibility fallback.

## Controls
| Action | Keyboard / mouse | Gamepad | Touch |
|---|---|---|---|
| Move | WASD / arrows | left stick | joystick |
| Camera | mouse (wheel = zoom) | right stick | drag right side |
| Run | Shift | L3 | RUN or push stick fully |
| Jump | Space | A | JUMP |
| Swap character | C | - | - |
| Pause | Esc | Start | II |

The touch UI (floating joystick on the left half, drag-to-look on the right half, round action
buttons) appears automatically on touch screens. Force it on desktop with `-- --chomu-touch`.

## Graphics: special-grade on high, smooth on phones
`chomu/Chomu.gd` (autoload **Chomu**) picks settings from the active renderer:

| | Forward+ (High/Ultra) | Mobile renderer | Compatibility |
|---|---|---|---|
| GI | SDFGI | sky ambient | sky ambient |
| Reflections | SSR + sky radiance | sky radiance | sky radiance |
| Fog | volumetric fog | depth fog | depth fog |
| AO / SSIL | SSAO + SSIL | - | - |
| AA | TAA + FXAA | FXAA (FSR2 0.77x on phones at High) | FXAA |
| Bloom / tonemap | glow + AgX | glow + ACES | glow + ACES |
| Foliage | 44 trees, grass to 50 m | 24 trees, sparser grass to 34 m | 24 trees, sparser grass to 34 m |

Change quality in-game from the pause menu (II button / Esc), or from code with
`Chomu.set_quality(Chomu.Quality.ULTRA)`. Each template's `_apply_quality()` re-applies on change.

## Project layout
- `scenes/Main.tscn` - entry scene (the level is assembled in `scripts/Main.gd` so every piece is easy to read and replace)
- `scripts/` - gameplay scripts for this template
- `chomu/` - shared CHoMU kit: `Chomu.gd` (inputs, quality, theme, screenshots), `TouchControls.gd`,
  `ChomuHUD.gd` (brand chip + pause menu), `Fx.gd` (particles, flashes, camera shake),
  `ChomuTerrain.gd` + `TerrainBlend.gdshader` (GDScript heightmap terrain)
- `assets/` - textures, HDRI, models, audio (see CREDITS.md)

Renderer: Forward+ on desktop, Mobile renderer on Android/iOS (`rendering_method.mobile`).
Built for CHoMU Engine 1.4 (Godot 4.7.2 compatible). Code is MIT (see LICENSE).
