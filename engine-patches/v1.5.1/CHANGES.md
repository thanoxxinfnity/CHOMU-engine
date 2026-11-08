# CHoMU Engine 1.5.1

- **New Project dialog fix (phones / small screens):** all fields now sit inside a ScrollContainer, the Cancel/Create row is pinned at the bottom, the dialog is clamped to 90% of the window, the template grid takes 35% of the height and template descriptions are limited to 3 lines. Files: `project_dialog.cpp`, `project_dialog.h` (drop-in replacements for `editor/project_manager/`).
- **Empty Project starter scene:** new projects open on a realistic starter (HDRI sky with matching sun, photoscanned ground, a boulder, fly camera; CHoMU Ultra on Auto when bundled). Content in `starter/`.
- **Template realism pass:** sun matched to each sky, compressed textures with mipmaps, anti-tiling ground, denser grass; Compatibility/Mobile ambient fill raised (0.85 -> 1.25) so characters are not black silhouettes; Open World starts with the sun behind the default camera.
- Version 1.5.1 (versionCode 40702511), same signing key as 1.4.1/1.5.
- Known: at very small effective widths the dialog content can scroll sideways (long labels); Create/Cancel stay visible.
