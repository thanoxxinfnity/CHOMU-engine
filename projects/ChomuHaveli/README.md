# Chomu Haveli v0.1 — first-person horror demo (Godot 4.7.2, Mobile renderer)

Raghuveer Singh Haveli, Rajasthan. You (Tejas) came to sell the haveli you inherited; the gate locks
behind you. In 1947 Thakur Raghuveer poisoned his nephew "Lalla" for the inheritance, starved the
mother Rukmini in the zenana and told the village she was a chudail. Her spirit waits for his bloodline.

## Chapters
1. Aagman - find the stair-room key in the rasoi (wakes the ghost)
2. Lalla ka Palna - puzzle: open the puja-ghar tijori; the 4-digit code is split across notes
   (Lalla's birth date "27" in the rasoi + "19" days he lived, nursery note; the hall ledger explains the rule) = 2719.
   Wrong codes are loud (ghost hears, sanity hit; 3 wrong = she teleports close)
3. Band Kamra - unlock Thakur Raghuveer's room upstairs
4. Thakur ka Sach - find his diary: the twist (you are Raghuveer's great-grandson)
5. Mukti ya Bhaagna - collect sindoor-dibbi (zenana), mangalsutra (bhandar), kangan (naukar room)
   and perform the 8-second ritual at the tulsi chaura (GOOD ending), or take the deorhi key and
   flee through the gate (BAD ending). Being caught = death ending.

## Difficulty
- Torch starts at 55%, drains ~0.55%/s, only 4 batteries (+35%); flickers when low / ghost near
- Sanity: drains in darkness, when seeing the ghost, while hidden; restores next to lit diyas.
  Below 70% screen distortion, below 55% hallucinations (phantom figure, breathing, footsteps, voices),
  below 15% controls drift, at 0% she always knows where you are
- Only 3 saves in total, at 3 akhand-diya shrines (deorhi, upper landing, puja altar); not during a chase
- Ghost aggression rises per chapter (speed, sight, hearing, search time, teleport frequency,
  chance of finding you in an almirah)

## Controls
| Action | Touch | Keyboard |
|---|---|---|
| Move | left-side floating joystick | WASD |
| Look | swipe right side | mouse |
| Torch on/off | TORCH | F |
| Interact (doors, keys, notes) | USE | E |
| Crouch (quiet) | CROUCH | C / Ctrl |
| Sprint (stamina, loud) | RUN (hold) | Shift |
| Hide in almirah / leave | HIDE | Q |
| Pause | II | Esc / P |

## Structure
- `scripts/Haveli.gd` – procedural level, props, lights, doors, pickups, scripted scares, audio mix
- `scripts/LevelKit.gd` – box/arch geometry builder (merged meshes per chunk + BoxShape3D colliders + occluders)
- `scripts/Player.gd` – CharacterBody3D controller (stamina, crouch, head bob, footsteps per surface, torch, hiding, jump-scare cam)
- `scripts/Ghost.gd`, `GhostVisual.gd` – NavigationAgent3D AI (patrol / investigate / chase / search) + procedural chudail
- `scripts/HUD.gd`, `UI.gd`, `MainMenu.gd`, `Loading.gd` – UI, touch controls, theme, settings
- `tests/CollisionTest.tscn` – headless collision / nav / AI test:
  `godot --headless --path . res://tests/CollisionTest.tscn --fixed-fps 60`
- `tests/Shots.tscn` – screenshot driver (xvfb, opengl3): `-- --shots=game` or `-- --shots=ui`
