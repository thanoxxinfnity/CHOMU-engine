# CHoMU Loading Screen (CHoMU Engine 1.1)

Every game made with CHoMU Engine opens like this:

1. **"Made with CHoMU Engine" splash**: shown **once** at startup (about 1.5 s), then it fades out.
2. **Your own loading screen**: your background, logo, title, tips and colours, with a real progress bar while your first scene loads on background threads.
3. **Your game**: fades in when it's ready.

## Quick start (about 1 minute)

New projects made in CHoMU Engine 1.1 already have this addon in `addons/chomu_loading_screen/` and it is turned on.
For an older project, copy the `addons/chomu_loading_screen` folder into it and enable it in
**Project > Project Settings > Plugins**.

1. **Project > Tools > "CHoMU: Use Loading Screen as Main Scene"**
   This makes the loading screen your Main Scene and makes your old main scene its target.
2. Open **Project > Project Settings > Chomu > Loading Screen** and pick your images, text and colours.
3. Press Play.

To undo it: **Project > Tools > "CHoMU: Restore Original Main Scene"**.

## Project Settings (`chomu/loading_screen/*`)

| Setting | What it does | Default |
|---|---|---|
| `target_scene` | Scene to load and open (your menu or first level) | (empty) |
| `extra_preload` | More resources to load during the screen (models, sounds, levels). They stay cached in `ChomuLoadingScreen.preloaded` | [] |
| `min_display_time` | Shortest time the loading screen stays on screen (seconds) | 1.5 |
| `fade_from_boot_splash` | Fade from the CHoMU splash into your loader | true |
| `fade_time` | Fade into your game (seconds) | 0.45 |
| `background_color` | Solid background colour | dark |
| `background_image` | Full-screen background art (png/jpg/webp/svg), scaled to fill the screen | (none) |
| `background_dim` | How much to darken the background image (0 to 1) | 0.35 |
| `logo_image` | Your game logo | (none) |
| `title` | Big title text (handy when you have no logo) | (empty) |
| `tips` | Tips that rotate on the screen | [] |
| `tip_interval` | Seconds between tips | 4 |
| `accent_color` | Progress bar and tip colour | orange |
| `bar_background_color` | Colour of the empty part of the bar | white 12% |
| `text_color` | Colour of the status text | white |
| `loading_text` | Status text. `%d` becomes the percent | `Loading... %d%%` |
| `use_sub_threads` | Faster loading using several threads | true |

## Loading between levels

```gdscript
ChomuLoadingScreen.change_scene(get_tree(), "res://levels/level_2.tscn")
```

## Fully custom design

Duplicate `loading_screen.tscn`, add your own nodes and set them to **Access as Unique Name (%)** with these names:
`Background` (TextureRect), `Dim` (ColorRect), `Logo` (TextureRect), `Title` (Label),
`Progress` (ProgressBar or any Range), `Status` (Label), `Tip` (Label).
The nodes you add replace the built-in ones, and anything you leave out is created for you.
To set every value in the Inspector instead of Project Settings, untick `use_project_settings` on the root node.
Connect to the `loading_finished(scene)` signal if you need it.

## The CHoMU boot splash

- When you export from CHoMU Engine 1.1, the "Made with CHoMU Engine" splash goes into your game automatically if
  `application/boot_splash/image` is empty. This works with any export template.
- The engine also adds a short fade (`ChomuBootFade`). Turn it off with the project setting
  `application/boot_splash/chomu_fade_out = false`.
- The splash time comes from `application/boot_splash/minimum_display_time`. If that is 0, it is set to 1500 ms.
- If you export with stock Godot instead, set `application/boot_splash/image` to
  `res://addons/chomu_loading_screen/boot_splash.png`. The addon then does the fade itself.

## License

The addon is part of CHoMU Engine. CHoMU Engine is based on Godot Engine (MIT License, (c) Godot Engine contributors).
