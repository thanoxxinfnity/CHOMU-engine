# Anime VFX Arena - Credits & licences (version 1.4)

Template code: MIT (c) 2026 Tejas Singh / CHoMU Engine - see LICENSE.
Shared `chomu/` kit: MIT, own work. CHoMU logo / splash / icon: provided by the project owner (Tejas Singh).

### Character (CC0 1.0)
- `assets/characters/chomu_human_female.glb` - CHoMU character pack, built from Quaternius packs (all CC0 1.0,
  https://creativecommons.org/publicdomain/zero/1.0/):
  - Universal Base Characters [Standard] - https://quaternius.com/packs/universalbasecharacters.html (head, eyes, eyebrows, hair)
  - Modular Character Outfits - Fantasy [Standard] - https://quaternius.com/packs/modularcharacteroutfitsfantasy.html (Female_Peasant outfit)
  - Universal Animation Library [Standard] - https://quaternius.com/packs/universalanimationlibrary.html (Idle, Walk, Run, Sprint, Jump, Interact, ... clips)
  Merged with the pack's `build_chars.py`; textures re-encoded (JPEG q80, max 1024 px) with `glb_recompress.py`.
  Quaternius does not require credit; it is given anyway.
### Own work (CC0 / MIT)
- All shaders (toon + gradient map, outline, energy orb, slash, sphere field, anime sky), particle setups, stone ring arena and pillars,
  dummies and synthesised sounds (charge, whoosh, boom, slash, field hum, hit, step, jump).
- Original effect designs and names; no third-party characters, names or assets are used.

### Texture (CC0 - Poly Haven)
- Rock Surface (1K, converted to a greyscale grain map for the toon stone; CHoMU 1.5.1) - https://polyhaven.com/a/rock_surface
