# Anime VFX Arena - CHoMU Engine template

**Version 1.4** - Anime-style VFX arena: toon-shaded heroine, blue energy orb, red slash barrage and a sphere-field ultimate with screen shake and bloom; mobile fallback.

A stylised stone-ring arena (six pillars, painted gradient sky, warm key + teal rim light) to show off "special grade" anime effects. All effects are original designs,
made from GPU particles and shaders in this project (no external VFX assets).

- **Hero** (`scripts/Player.gd`): the CC0 female character from the shared CHoMU character pack
  (`assets/characters/chomu_human_female.glb`, textures re-encoded with `glb_recompress.py`), animated with the pack's
  clips: Idle / Walk / Run / Sprint / Jump, and `Interact` (sped up) as the attack swing on every skill cast.
- **Toon look** (`shaders/toon.gdshader` + `outline.gdshader`): 3-band cel shading with blue-grey shadows,
  rim light, hard specular dot, an inverted-hull outline and an optional gradient map. `_toonify()` keeps each
  surface's texture and maps the outfit to navy/white and the hair to teal, with an orange rim (palette: blue, teal, orange, white).
- **Arena** (`_build_arena()`): flagstone floor with orange and teal rings, a raised two-step stone ring, six stone
  pillars with glowing runes, anime gradient sky (`sky_anime.gdshader`) and a teal rim light opposite the orange key light.
- **[1] Azure Orb** (`ArenaSkills.azure_orb`): motes spiral inward while a fresnel energy shell with swirling
  bands charges, then it flies forward with a particle trail and implodes into a bloom flash.
- **[2] Crimson Cleave** (`crimson_cleave`): a barrage of six crescent slashes (procedural ribbon mesh,
  hot-edge shader that sweeps and dissolves) with red spark bursts.
- **[3] Sanctum Field** (`sanctum_field`): an expanding sphere swallows the arena - void interior with
  rotating light rings and stars, ground shockwave ring, rising embers, heavy screen shake, bloom spike and
  colour-grade shift, repeated hits on everything inside, then a collapse flash.
- **Training dummies** react with knockback, hit flash and sparks.
- **Mobile fallback**: on the Mobile/Compatibility renderers or below High quality, particle counts drop to
  a third and sphere tessellation halves; glow stays on (it works everywhere).

## Controls
| Action | Keyboard / mouse | Gamepad | Touch |
|---|---|---|---|
| Move | WASD | left stick | joystick |
| Camera | mouse | right stick | drag right side |
| Azure Orb / Crimson Cleave / Sanctum Field | 1 / 2 / 3 | X / Y / RB | ORB / SLASH / FIELD |
| Jump | Space | A | JUMP |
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

## Changelog
- **1.4** - Kenney mini character replaced by the CC0 CHoMU female character (Idle/Run/Interact-as-attack animations),
  anime palette toon/outline materials, new stone ring arena with 6 pillars, blue/teal gradient sky and rim light.
- 1.3 - Azure Orb, Crimson Cleave, Sanctum Field, training dummies, mobile fallback.
