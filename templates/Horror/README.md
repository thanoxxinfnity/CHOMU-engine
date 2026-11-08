# Horror - CHoMU Engine template

Horror starter: flashlight with battery, darkness and fog, patrolling ghost on a navmesh, hide in wardrobes, jump scare, key + exit objective.

Escape a dark abandoned house. Find the key, unlock the front door - and stay out of sight.

- **Player** (`scripts/Player.gd`): first-person, stamina sprint, crouch (quieter), interaction ray,
  hand-held **flashlight** that lags slightly behind the view, with a light cookie, shadows,
  volumetric beam on Forward+, battery drain/recharge and low-battery flicker.
- **Ghost** (`scripts/Ghost.gd`): patrols waypoints on a **runtime-baked navmesh**, sees you with a view cone +
  line of sight (further if your torch is on), hears you running, chases, searches your last known position,
  and catches you. Hiding while it is close behind you does not save you.
- **Hide spots** (`scripts/HideSpot.gd`): wardrobes - USE to get in and out.
- **Jump scare**: scripted scare at the middle north room + a face-to-face scare on capture.
- **Atmosphere**: fear vignette and heartbeat that rise as the ghost gets closer, chase music,
  flickering hall bulb, dense dark fog, desaturated grade.
- **Realistic house (v1.4)**: Poly Haven CC0 2K PBR wallpaper, worn wood floors, ceiling, dark-wood wainscot,
  door casings and rough-pine doors, dirty-carpet rugs, and 15 CC0 Poly Haven furniture/prop models (gothic bed and
  wardrobes, rocking chair, empty wheelchair, grandfather clock, chandeliers, portraits, mirrors...). See CREDITS.md.
- **Ghost material (v1.4)**: procedural woven-muslin cloth with folds, hem grime, stains, torn hem, backlit
  translucency and a cold rim; waxy veined skin; wet strand hair. No extra textures.
- **Film grain** overlay (animated, all renderers; stronger on Forward+, lighter on Mobile/Compatibility, off on Low).
- The floor plan is drawn with `_wall_x()` / `_wall_z()` helpers (door gaps as a list) - redraw it in minutes.
- Ghost model and several ideas come from the Chomu Haveli demo.

## Controls
| Action | Keyboard / mouse | Gamepad | Touch |
|---|---|---|---|
| Move | WASD | left stick | joystick |
| Look | mouse | right stick | drag right side |
| Use / hide / take | E | X | USE |
| Flashlight | Q | RB | LIGHT |
| Sprint / crouch | Shift / Ctrl | L3 / B | RUN / CROUCH |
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
| Torch / lamp shadows | soft (PCSS light size) torch + lamps | hard torch; lamps on High | hard torch only |
| Film grain | 7.5% | 5% | 4.5% |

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
Built for CHoMU Engine 1.3 (Godot 4.7.2 compatible). Code is MIT (see LICENSE).
