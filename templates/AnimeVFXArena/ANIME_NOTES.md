# CHoMU v14 - AnimeVFXArena (v1.3 -> v1.4)

Project: /workspace/work/chomu-v14/content/projects/AnimeVFXArena
Godot: /workspace/tools/godot/Godot_v4.7.2-stable_linux.arm64
Rule: anything that loops twice gets skipped and noted here. No uploads / keys.

## Progress
- [x] Started 2026-11-06. Found v1.3 content: Kenney character-male-b ("blob" player), 10 pillars, dusk pink sky.
- [x] Recompressed the female character: glb_recompress.py q80 max 1024 -> assets/characters/chomu_human_female.glb (4.30 MB -> 3.15 MB).
- [x] toon.gdshader: blue-grey shadow colour (was purple) + optional gradient-map ramp (ramp_mix/ramp_dark/ramp_light) for flat anime colours.
- [x] Player.gd rewritten from ThirdPersonAdventure/scripts/Player.gd: female pack character only, ANIMS map (Idle/Walk/Run/Sprint/Jump*), `attack()` plays "Interact" at 1.8x and holds locomotion states for 0.55 s. Main._cast_anim() calls it for every skill.
- [x] Main._toonify(): per-surface toon + outline materials keeping each surface's albedo; outfit gradient-mapped navy->white, hair deep teal->bright teal, skin/eyes keep texture; orange rim colour; no outline on eyes.
- [x] Arena: flagstone floor with orange + teal rings, raised 2-step stone ring (torus, trimesh collision), 6 stone pillars (base/shaft/capital, teal/orange runes), teal rim DirectionalLight (no shadows) opposite the warm orange key light, blue ambient + fog.
- [x] sky_anime.gdshader: blue -> teal -> warm-white gradient, orange sun glow, white clouds (pink/magenta removed).
- [x] Removed Kenney assets/models/chars (character-male-b + colormap); shots now 2 (Azure Orb, Sanctum Field).
- [x] Headless check (check_anime.sh equivalent: --import then --quit-after 300): 0 errors, 0 warnings. Started shot run 1.
- [x] Shot run 1 (only run; Compatibility opengl3, 1280x720, ~2.5 min): content/shots/AnimeVFXArena_1.png (hero + Azure Orb charging, pillars, sky) and AnimeVFXArena_2.png (Sanctum Field over the stone floor). Viewed both: toon heroine in navy/white outfit with teal hair, outlines visible, stone ring + pillars + gradient sky render.
- [x] Zipped -> content/templates/AnimeVFXArena.zip = 2.14 MB, 57 files (no .godot, no glb-extracted textures, no ANIME_NOTES.md). Clean unzip -> headless --import + 120-frame run: 0 errors.
- [x] CREDITS.md + README.md updated (version 1.4, Quaternius CC0 credits, changelog); project.godot config/version="1.4".

## Known / not re-looped
- Shot 1 is bright/washed out (Compatibility glow + white orb flash); the floor's mortar lines show stair-step aliasing in the 512 px procedural texture. Not re-rendered (task asked for one shot run).
- Sanctum Field rings (v1.3 domain shader, ring_color 1.0/0.25/0.1 red-orange) read salmon under bloom; left unchanged since the skill was to be kept as is.
- Hero faces away from the camera in both shots (shot poses keep the v1.3 camera).
- Forward+/Mobile not screenshotted (software GL only).

## Helper scripts (in /workspace/work/chomu-v14/)
check_anime.sh (headless import+run), shot_anime.sh (Compatibility shots, Xvfb :95), zip_anime.py.
