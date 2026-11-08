# AI NPC Chat - CHoMU Engine template

Offline AI NPC: chat with a shopkeeper through a speech-bubble UI, powered by NobodyWho + a 398 MB Qwen2.5-0.5B GGUF downloaded on first run; scripted fallback.

**v1.4**: realistic CC0 humans (you play the female; Mehra is the male shopkeeper, Idle behind the counter and
Interact while he talks) in a realistic shop built from 9 Poly Haven props (shelves, drawer cabinet, table counter,
crates, barrels, oil lamp, lanterns) with 2K wood-floor and clay-plaster textures. Chat logic unchanged.

Walk up to Mehra the shopkeeper, press TALK and chat. Replies stream token-by-token into a speech bubble
above his head, with a chat log, quick-reply chips and a text box (virtual keyboard on phones).

- **Local LLM**: [NobodyWho](https://github.com/nobodywho-ooo/nobodywho) Godot addon v13.0.0 (llama.cpp inside a
  GDExtension) runs **Qwen2.5-0.5B-Instruct Q4_K_M** (397.8 MB, Apache-2.0) fully offline.
  Persona / system prompt: `PERSONA` in `scripts/Main.gd`.
- **First run**: a setup card offers the one-time model download (HTTPRequest with progress bar) into
  `user://models/`. Nothing large is bundled.
- **Fallback**: if the addon is missing for the platform, or the player skips the download,
  `NpcBrainScripted.gd` answers with keyword replies through the same streaming UI.
- **Bundled addon binaries**: Android arm64 and Linux arm64, symbol-stripped in v1.4 (~117 MB + ~125 MB instead of
  ~142 + ~143 MB; `ClassDB.class_exists("NobodyWhoChat")` verified true). For other desktops, copy the matching library from the NobodyWho Godot release into `addons/nobodywho/`
  (Linux/Windows/macOS files are listed in `nobodywho.gdextension`).
- Verified with Godot 4.7.2 (Linux arm64): model load ~5 s, first reply ~2.4 s on 2 CPU cores.
- Smoke test: `godot --headless --path . -s res://tests/llm_test.gd -- /path/to/model.gguf`

## Controls
| Action | Keyboard / mouse | Gamepad | Touch |
|---|---|---|---|
| Move | WASD (Shift = run) | left stick | joystick |
| Talk | E | X | TALK |
| Send message | Enter | - | SEND |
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
