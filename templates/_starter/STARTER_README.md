# CHoMU starter scene

`main.tscn` is a realistic starting point:

- **Sky**: Poly Haven HDRI "Kloofendal 48d Partly Cloudy (Pure Sky)" 2K (CC0) - https://polyhaven.com/a/kloofendal_48d_partly_cloudy_puresky
- **Sun**: DirectionalLight3D with shadows; its direction and colour match the sun in the HDRI. If you rotate the sky, rotate the Sun with it.
- **Ground**: Poly Haven "Aerial Grass Rock" 1K photoscan (CC0, albedo + normal + AO/roughness) - https://polyhaven.com/a/aerial_grass_rock - imported VRAM-compressed with mipmaps (ETC2/ASTC on phones).
- **Props**: Poly Haven "Boulder 01" (CC0) - https://polyhaven.com/a/boulder_01
- **Look**: AgX tonemapping, light distance fog / aerial perspective, soft glow; SSAO switches on automatically on the Forward+ renderer.
- **CHoMU Ultra** is enabled with the **Auto** preset (Project Settings > chomu_ultra/runtime_preset): it picks Low / Medium / Mobile Ultra / PC Cinematic from the device at game start and lowers resolution if the frame rate drops.
- **Camera**: `scripts/fly_camera.gd` - drag to look, WASD (or two fingers) to move.

Delete anything you don't need. All assets here are CC0; your project's own code is yours.
