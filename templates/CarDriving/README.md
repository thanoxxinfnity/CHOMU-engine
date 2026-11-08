# Car Driving - CHoMU Engine template

Realistic car driving starter (v1.4): VehicleBody3D concept car, chase/bonnet cameras, wet asphalt circuit in an open area, speedometer, lap timer.

Drive a rear-wheel-drive concept car around the CHoMU Circuit.

- **Car** (`scripts/Car.gd`): `VehicleBody3D` + 4 `VehicleWheel3D` (front steer, rear drive), tuned suspension,
  speed-sensitive steering, brakes, reverse, handbrake drift (rear grip drops), engine braking,
  fake 6-speed gearbox driving the engine-sound pitch, skid sound from lateral slip, brake lights, headlights,
  Reset button puts the car back on its wheels.
  Body: Khronos *Car Concept* glTF (CC-BY 4.0) with real wheel pivots; materials rebuilt in code as
  clear-coated metallic paint (`paint_color` export), tinted glass, chrome rims/mirrors, rubber tyres,
  emissive head/brake/signal lights. Two shadow-casting `SpotLight3D` headlights on Forward+.
- **Cameras**: smooth chase cam with motion-style FOV (opens with speed, kicks under acceleration,
  slight high-speed shake), far chase, bonnet view (CAM / V).
- **Track** (`scripts/Main.gd`): closed loop built from `TRACK_POINTS` (edit them to reshape it) with trimesh
  collision. `scripts/RoadAsphalt.gdshader` paints Poly Haven asphalt with worn edge lines, a dashed centre
  line, a rubbered racing line and wet patches (`road_wetness` export, 0 dry .. 1 soaked); red/white kerbs,
  start gantry, Poly Haven concrete barriers on corner outsides, concrete grandstand, Poly Haven trees,
  boulders and grass clumps in a 900 m open grass area you can also drive on. HDRI sky.
- **HUD**: analogue speedometer + RPM arc + gear, lap / time / best lap with a half-way checkpoint.

## Controls
| Action | Keyboard / mouse | Gamepad | Touch |
|---|---|---|---|
| Throttle / brake-reverse | W / S | stick up / down | GAS / BRAKE (or joystick) |
| Steer | A / D | left stick | joystick left/right |
| Handbrake (drift) | Space | A | DRIFT |
| Camera | V | Back | CAM |
| Reset car | E | X | RESET |
| Pause | Esc | Start | II |

The touch UI (floating joystick on the left half, drag-to-look on the right half, round action
buttons) appears automatically on touch screens. Force it on desktop with `-- --chomu-touch`.

## Graphics: special-grade on high, smooth on phones
`chomu/Chomu.gd` (autoload **Chomu**) picks settings from the active renderer:

| | Forward+ (High/Ultra) | Mobile renderer | Compatibility |
|---|---|---|---|
| GI | SDFGI | sky ambient | sky ambient |
| Reflections | SSR wet-road reflections + sky radiance | sky radiance | sky radiance |
| Headlights | 2 spots with soft shadows | 1 spot, no shadows | 2 spots, no shadows |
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
