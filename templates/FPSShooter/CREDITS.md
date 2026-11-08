# FPS Shooter - Credits & licences

Template code: MIT (c) 2026 Tejas Singh / CHoMU Engine - see LICENSE.
Shared `chomu/` kit: MIT, own work. CHoMU logo / splash / icon: provided by the project owner (Tejas Singh).

All third-party art below is **CC0 1.0 (public domain)**: the rifle is by VerzatileDev (itch.io), everything else is from Poly Haven - https://polyhaven.com/license.
Textures were downloaded through the Poly Haven API and re-encoded as JPEG (quality 82-85) to keep the template small.

### Weapon
- Assault Rifle Mark1 (CC0) - "Verzatile-AK" by VerzatileDev - https://verzatiledev.itch.io/assault-rifle - licence CC0 1.0 (public domain), credit not required but given with thanks.
  First-person view model with a detachable magazine (animated on reload). Converted from the original FBX to
  `assets/models/verzatile_ak/verzatile_ak.glb` for this template: re-oriented (barrel -Z), scaled to 0.88 m, origin at the pistol grip,
  and given PBR materials (albedo / metallic-roughness / normal maps derived from the pack's own photo textures, 1024 px).

### Environment models (Poly Haven, 1K glTF PBR)
- Concrete Road Barrier - https://polyhaven.com/a/concrete_road_barrier
- Barrel 01 - https://polyhaven.com/a/Barrel_01
- Barrel 02 - https://polyhaven.com/a/Barrel_02
- Barrel 03 - https://polyhaven.com/a/barrel_03
- Wooden Crate 01 - https://polyhaven.com/a/wooden_crate_01
- Old Military Crate - https://polyhaven.com/a/old_military_crate
- Old Tyre - https://polyhaven.com/a/old_tyre
- Propane Tank - https://polyhaven.com/a/propane_tank
- Portable Generator - https://polyhaven.com/a/portable_generator
- Utility Box 01 - https://polyhaven.com/a/utility_box_01
- Street Lamp 01 - https://polyhaven.com/a/street_lamp_01
- Rollershutter Door - https://polyhaven.com/a/rollershutter_door

### Textures (Poly Haven)
- Concrete Floor Worn 001 (2K diff/nor/arm) - https://polyhaven.com/a/concrete_floor_worn_001 - yard slab + lane paint
- Concrete Wall 007 (2K) - https://polyhaven.com/a/concrete_wall_007 - perimeter walls, loading dock
- Container Side (2K) - https://polyhaven.com/a/container_side - green shipping containers
- Rusty Painted Metal (2K) - https://polyhaven.com/a/rusty_painted_metal - red / faded shipping containers
- Metal Plate (1K, from v1.3) - https://polyhaven.com/a/metal_plate - dock plate + ramp
- Metal Plate 02 (1K) - https://polyhaven.com/a/metal_plate_02 - drone armour, container frames, wall coping

- Asphalt 02 (1K, patched areas of the yard floor; CHoMU 1.5.1) - https://polyhaven.com/a/asphalt_02
### HDRI (Poly Haven)
- Industrial Sunset 02 (Pure Sky) 2K - https://polyhaven.com/a/industrial_sunset_02_puresky

### Own work (CC0)
- Shipping-container geometry (frames, rails, locking bars), lane markings, drone body shapes: built in code.
- Muzzle flash sprite, bullet-hole decal: generated in code.
- Sound effects (shot, enemy shot, reload, hit, hurt, impact, step, click): synthesised with numpy for this template.
