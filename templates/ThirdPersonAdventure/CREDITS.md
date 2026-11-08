# Third-Person Adventure - Credits & licences

Template code: MIT (c) 2026 Tejas Singh / CHoMU Engine - see LICENSE.
Shared `chomu/` kit: MIT, own work. CHoMU logo / splash / icon: provided by the project owner (Tejas Singh).

### Textures (CC0 - Poly Haven, all 2K, re-encoded JPEG)
- Leafy Grass - https://polyhaven.com/a/leafy_grass
- Castle Brick 07 - https://polyhaven.com/a/castle_brick_07
- Forest Ground 04 - https://polyhaven.com/a/forest_ground_04
- Rocky Terrain 02 - https://polyhaven.com/a/rocky_terrain_02
### HDRI (CC0 - Poly Haven)
- Kloofendal 48d Partly Cloudy (Pure Sky) 2K - https://polyhaven.com/a/kloofendal_48d_partly_cloudy_puresky
### Models
- Rock Moss Set 01, Fern 02 (CC0 - Poly Haven) - https://polyhaven.com/a/rock_moss_set_01 , https://polyhaven.com/a/fern_02
  (fern diffuse merged with its alpha map into a PNG so the leaves cut out correctly)
- Island Tree 01 / 02 (CC0 - Poly Haven) - https://polyhaven.com/a/island_tree_01 , https://polyhaven.com/a/island_tree_02
  (1K glTF; leaf alpha merged into the leaf diffuse (alpha-scissor); 14% of the leaf islands kept and scaled 2.5x, then
  gltfpack -si 0.1 (meshoptimizer, MIT tool): ~1.6M/1.07M -> 63k/42k triangles)
- Boulder 01 (CC0 - Poly Haven) - https://polyhaven.com/a/boulder_01 (1K, decimated to 16.5k tris)
- Grass Medium 01 (CC0 - Poly Haven) - https://polyhaven.com/a/grass_medium_01 (1K, alpha merged)
### Characters (CC0 - Quaternius) - see assets/characters/CREDITS.md
- Universal Base Characters [Standard] - https://quaternius.itch.io/universal-base-characters (heads, eyes, brows, hair)
- Modular Character Outfits - Fantasy [Standard] - https://quaternius.itch.io/modular-character-outfits-fantasy (Peasant outfits / clothed bodies)
- Universal Animation Library [Standard] - https://quaternius.itch.io/universal-animation-library (idle/walk/jog/sprint/jump/etc.)
- Merged into `chomu_human_male.glb` / `chomu_human_female.glb` by the CHoMU character-pack build script. No Mixamo content.
### Own work (CC0)
- Gems, ruins, terrain generator; synthesised sounds (step, jump, pickup, click).
