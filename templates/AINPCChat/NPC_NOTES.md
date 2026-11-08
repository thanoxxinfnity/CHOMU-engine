# CHoMU v14 - AINPCChat realism pass

Source: /workspace/work/chomu-v13/content/AINPCChat (v1.3) -> /workspace/work/chomu-v14/content/projects/AINPCChat
Godot: /workspace/tools/godot/Godot_v4.7.2-stable_linux.arm64

## Progress
- [x] 1. NobodyWhoChat class check: ClassDB.class_exists("NobodyWhoChat") = true with the stripped .so (arm64 linux) -> no restore needed
- [x] 2. Player.gd = ThirdPersonAdventure controller (CHARACTERS/ANIMS/LOOPS map), character=1 (female), C-swap key removed. Mehra = chomu_human_male.glb, fit 1.78 m, loops Idle+Interact; Idle by default, Interact from _send until _on_finished / _close_chat.
- [x] 3. Shop: 12x14 room, walls 3.6 m (clay_plaster 2K), floor+ceiling+beams wood_floor_worn 2K; 9 PH props (2x Shelf_01 + drawer_cabinet back wall, 2x wooden_display_shelves_01 left, counter = 2x wooden_table_02 scaled y1.15, crates 01/02, 2x wine_barrel_01, vintage_oil_lamp + 2x Lantern_01), 6 glowing potions on counter, 4 warm shadowed omnis. Chat/brain/HUD logic unchanged.
- [x] 4. 0-error headless check + Compatibility shots (see below)
- [x] 5. Zipped + CREDITS/README/project.godot at 1.4 (see below)
- Downloaded (Poly Haven, CC0, 1k glTF): wooden_display_shelves_01, Shelf_01, drawer_cabinet, wooden_crate_01, wooden_crate_02, Lantern_01, vintage_oil_lamp, wine_barrel_01 (11.2 MB). 2K textures: wood_floor_worn (floor), clay_plaster (walls). Removed v1.3 wood/brick textures + Kenney chars.
- Copied chomu_human_{male,female}.glb into assets/characters/.
- Headless import+run (300 frames): 0 errors / 0 warnings.
- Shot run 1 started (Compatibility, xvfb :95); box shared with a compile job so it is slow. CREDITS/README/project.godot set to 1.4.
- [x] Shot run 1 DONE rc=0: shots/AINPCChat_1.png (setup card, whole shop) + AINPCChat_2.png (chat open, Mehra streaming a scripted reply). Viewed both. Compatibility look is very warm/orange-saturated and the player partly hides Mehra in shot 2; not re-shot (one run only, per brief).
- [x] Zipped -> content/templates/AINPCChat.zip = 108.0 MB, 200 files (no .godot). 45 MB target NOT reachable: the two stripped NobodyWho .so alone compress to 40.9 MB (linux arm64) + 37.3 MB (android arm64); everything else is 35 MB. Dropping the Linux .so would give ~67 MB; kept both (needed for the CHoMU editor + phone exports). Not looped further.

## Known / skipped
- Compatibility render is over-warm/orange (4 warm omnis + ACES); Forward+ not screenshotted (no GPU). Easy tweak if wanted: lower light_energy to ~1.0 and use a less saturated light_color.
- Shot 2 camera puts the player in front of Mehra; shot_pose(1) could move the player ~0.6 m to the side.
- Godot extracts the glb textures into assets/characters/*.jpg on import (~8 MB duplicate in the zip, as in ThirdPersonAdventure).

## Helper scripts (in /workspace/work/chomu-v14/)
check_npc.sh (headless import+run), shot_npc.sh (Compatibility shots, xvfb :95), zip_npc.py.
