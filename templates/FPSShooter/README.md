# FPS Shooter - CHoMU Engine template

First-person shooter starter: FPS controller, hitscan rifle with hit effects, combat-drone enemy waves, health/ammo HUD.

A complete first-person shooter loop in a realistic sunset industrial yard: shipping containers, Jersey barriers,
barrels, crates, a loading dock and roller-shutter warehouse doors, all CC0 Poly Haven PBR assets.

- **Player** (`scripts/Player.gd`): mouse / touch look, walk, sprint, crouch, jump, head-bob, footsteps.
- **Rifle**: 30-round magazine, reload, recoil, spread (tighter while aiming), muzzle-flash light (shadowed on Forward+) + sprite,
  hit sparks, bullet-hole decals, hit marker. The view model is VerzatileDev's CC0 *Assault Rifle Mark1* (AK, glb with PBR); its separate `Magazine` node drops out and back in on reload (`_animate_mag()`). Swap `GUN_MODEL` / `_build_gun()` for your own.
- **Enemies** (`scripts/Enemy.gd`): metallic-PBR hovering combat drones that chase, strafe, keep distance, shoot with
  line of sight, wobble when hit, then spiral down and explode. Waves grow each round.
- **Pickups**: destroyed drones sometimes drop ammo (orange) or health (green).
- **HUD**: health bar, ammo counter, wave / enemies / score, damage flash, game-over screen.
- **Look**: Poly Haven 2K PBR (worn concrete slab, board-formed concrete walls, corrugated container steel),
  1K PBR props, 2K HDRI sunset sky, sodium street lamps, volumetric fog + SDFGI + SSR + SSAO on Forward+.

## Controls
| Action | Keyboard / mouse | Gamepad | Touch |
|---|---|---|---|
| Move | WASD / arrows | left stick | joystick |
| Look | mouse | right stick | drag right side |
| Fire | left mouse | RT | FIRE |
| Aim (tighter spread) | right mouse | - | AIM |
| Reload | R | Y | R |
| Jump / crouch / sprint | Space / Ctrl / Shift | A / B / L3 | JUMP / C / push stick fully |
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
