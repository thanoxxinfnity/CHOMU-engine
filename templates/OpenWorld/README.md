# Open World - CHoMU Engine template

Realistic open-world starter: a 512 m Terrain3D valley with photoreal Poly Haven materials, forests of real
scanned trees, shrubs and rocks, an HDRI sky with a matching sun and a realistic human explorer.

- **Terrain3D** (MIT, TokisanGames) v1.1.0 is bundled in `addons/terrain_3d` (enabled as an editor plugin).
  `scripts/Main.gd` generates the heightmap *and* a control map and imports both with `Terrain3DData.import_images()`.
  Four Poly Haven 2K materials (packed albedo+height / normal+roughness WebP in `assets/tex/`):
  slot 0 grass (Leafy Grass), 1 rocky ground (Rocky Trail), 2 dirt (Forest Ground 04), 3 cliff (Rock Face 03).
  Each texel gets the two strongest of: cliff by slope, rocky ground by slope/altitude/patches, dirt on winding trails
  and forest floors, grass elsewhere, height-blended by Terrain3D. Repaint, sculpt and add holes with Terrain3D's editor tools.
  Bundled binaries: Android arm64 (debug+release), Linux x86_64, Windows x86_64, plus a Linux arm64 debug build.
- **Fallback**: if the Terrain3D extension cannot load (other platform, or `-- --chomu-no-terrain3d`), the same world is
  built with `ChomuTerrain` (GDScript heightmap + blend shader, grass/dirt/cliff) and the **TOOL** button cycles in-game brushes.
- **Vegetation + rocks (MultiMesh + LOD)**: Poly Haven Fir Sapling (3 variants, scaled into 7-12 m firs) and Island Tree 01,
  Shrub 02/03/04, Rock 07/09 and Boulder 01. Everything is scattered into 32 m cells, one MultiMesh per cell and mesh, so
  the camera culls whole cells. Trees have a full-detail LOD0 and a low-poly LOD1 (gltfpack) that cross-fade with
  visibility ranges (80 m / 420 m on High, 48 m / 280 m on Medium); Godot's automatic mesh LODs work inside each range.
  Trunk and boulder colliders near the spawn; wind-animated grass blades follow the player on grassy ground.
- **Sky**: Poly Haven HDRI (Kloofendal 48d Partly Cloudy, pure sky) as panorama sky + image-based ambient, with the sun
  DirectionalLight aimed at the HDRI's sun. The **SUN** button (key 1) turns sky and sun 45 deg.
- **Player**: realistic CC0 human (Quaternius base character + animation library, `assets/characters/`), idle / walk / run /
  sprint / jump clips, spring-arm third-person camera.

## Controls
| Action | Keyboard / mouse | Gamepad | Touch |
|---|---|---|---|
| Move | WASD | left stick | joystick |
| Camera | mouse | right stick | drag right side |
| Run / jump | Shift / Space | L3 / A | RUN / JUMP |
| Turn sun 45 deg | 1 | X | SUN |
| Terrain tool (fallback terrain only) | Tab, hold E | - | TOOL, hold USE |
| Pause | Esc | Start | II |

The touch UI (floating joystick on the left half, drag-to-look on the right half, round action
buttons) appears automatically on touch screens. Force it on desktop with `-- --chomu-touch`.

## Graphics: realistic on Forward+, smooth on phones
`chomu/Chomu.gd` (autoload **Chomu**) plus `Main._apply_quality()` pick settings from the active renderer:

| | Forward+ (High/Ultra) | Mobile renderer | Compatibility |
|---|---|---|---|
| GI | SDFGI (+ volumetric fog GI inject) | HDRI sky ambient (raised) | HDRI sky ambient (raised) |
| Fog | volumetric fog, sun-lit | depth fog + aerial perspective | depth fog + aerial perspective |
| Shadows | 4-split PCSS soft shadows (sun angular size 0.5, soft filter High) | 2-split, wide PCF blur (soft filter Low) | 2-split, wide PCF blur |
| AO / SSIL | SSAO + SSIL | - | - |
| AA | TAA + FXAA | FXAA (FSR2 0.77x on phones at High) | FXAA |
| Tonemap | AgX + glow | ACES + glow | ACES + glow |
| Trees / shrubs / rocks | 1500-1900 trees, LOD0 to 80-110 m | 1000 trees, LOD0 to 48 m | same as Mobile |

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
