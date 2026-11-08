# CHoMU Shader Pack v0.2 (Godot 4.7.2 / CHoMU Engine)

Ek reusable addon jo tumhare kisi bhi Godot game mein "look" badal deta hai — **Realistic, Sunset, Night, Rainy, Foggy, Horror, Anime, Cinematic, Noir, Retro** — saath mein realistic material shaders aur ek **Poly Haven asset browser** (game ke andar aur editor dock mein dono jagah).

Saare bundled assets [Poly Haven](https://polyhaven.com) se hain — **CC0** (free, commercial use OK, credit zaroori nahi). Details: `CREDITS.txt`.

---

## Kya-kya milta hai

| Cheez | File | Renderer |
|---|---|---|
| Look presets (10) | `looks/look_presets.gd`, baked `.tres` in `looks/presets/` | Sab presets Mobile pe chalte hain. Forward+ pe extra: SSAO, SSR, volumetric fog (Horror). Har preset ka `_mobile.tres` fallback hai. |
| Post FX (vignette, grain, color grading, chromatic aberration, pixel/posterize, anime edge, scanlines, flicker, letterbox) | `post/post_fx.gdshader` | Forward+, Mobile, Compatibility |
| Toon / Cel + outline (Anime) | `shaders/toon.gdshader` + `toon_outline.gdshader` | Sab |
| Car paint (clearcoat + metallic flakes) | `shaders/car_paint.gdshader` | Forward+/Mobile full; Compatibility pe clearcoat ignore hota hai |
| Wet road + puddles + rain ripples | `shaders/wet_road.gdshader` | Sab (Forward+ pe SSR se asli mirror puddles) |
| Water (depth + refraction + foam) | `shaders/water.gdshader` | Forward+/Mobile — fallback: `water_mobile.gdshader` (sab pe) |
| Window glass + fake interior rooms | `shaders/glass_interior.gdshader` | Sab |
| Triplanar PBR (buildings, bina UV) | `shaders/triplanar_pbr.gdshader` | Sab |
| **ChomuLooks** autoload | `looks/chomu_looks.gd` | `ChomuLooks.apply_look("Horror")` |
| **Shaders / Looks browser** (touch-friendly) | `ui/shader_browser.tscn` | `ChomuLooks.open_browser()` |
| **Poly Haven browser** (online, saare assets) | `ui/polyhaven_browser.tscn` | `ChomuLooks.open_polyhaven()` |
| **CHoMU Assets editor dock** | `editor/assets_dock.gd` | Editor mein: Poly Haven / Shaders / Looks tabs |

Default look = **Realistic** (real HDRI sky, AgX tonemap, halka bloom, SSAO+SSR jahan support ho). Game start pe apne aap lagta hai.

---

## ChomuCity mein kaise lagaye (simple steps)

1. **Copy karo:** `addons/chomu_shaders/` folder ko apne project ke `addons/` mein paste karo
   (jaise `ChomuCity/addons/chomu_shaders/`).
2. Godot / CHoMU editor kholo → **Project → Project Settings → Plugins** → **CHoMU Shader Pack** ko **Enable** karo.
   - Isse `ChomuLooks` autoload apne aap add ho jata hai (Project Settings → Globals/Autoload mein dikh jayega).
   - Agar na dikhe: Autoload tab mein `res://addons/chomu_shaders/looks/chomu_looks.gd` naam `ChomuLooks` se add kar do.
3. Upar toolbar (right side) mein **"Browse Shaders"** button aayega → CHoMU ka apna dark browser window khulta hai:
   **Looks** (preset cards, search, category tabs, before/after slider, one-tap Apply, tweak sliders),
   **Shaders** (material shaders → selected mesh) aur **Poly Haven** (online assets). Bade buttons/sliders — Android editor mein ungli se chalta hai.
   Same cheez right dock mein **"CHoMU Assets"** tab aur **Project → Tools → CHoMU: Browse Shaders / CHoMU: Poly Haven Assets** menu se bhi.
4. Game mein browser kholne ke liye apne pause/settings menu ke button mein bas ye likho:
   ```gdscript
   func _on_looks_button_pressed():
       ChomuLooks.open_browser()        # Shaders / Looks browser
   func _on_assets_button_pressed():
       ChomuLooks.open_polyhaven()      # Poly Haven online assets
   ```
   Browser pause ke time bhi kaam karta hai.
5. Code se look lagana:
   ```gdscript
   ChomuLooks.apply_look("Night")    # Realistic, Sunset, Night, Rainy, Foggy, Horror, Anime, Cinematic, Noir, Retro
   ChomuLooks.set_post_enabled(false) # weak phones pe post FX band
   ```
   Last chosen look `user://chomu_looks.cfg` mein save hota hai aur agli baar apne aap lagta hai.

**Settings (Project Settings mein):**
- `chomu_shaders/default_look` = `Realistic`
- `chomu_shaders/auto_apply_on_start` = `true` (false karo agar apna khud ka Environment rakhna hai)
- `chomu_shaders/catalog_remote_url` = khaali (baad mein apna online shader catalog JSON URL daal sakte ho)

> ChomuCity ka apna WorldEnvironment hai to ChomuLooks usi ka `environment` badal deta hai. Sun = scene ka pehla DirectionalLight3D.

---

## Poly Haven browser (saare assets, online)

Bundle mein sirf chune hue assets hain (offline). **Baaki saare** Poly Haven ke HDRIs / textures / models browser se download hote hain:

- Type tabs: **HDRIs / Textures / Models**, category dropdown, search box, resolution **1k / 2k / 4k**.
- Thumbnail pe tap → naam, author, **License: CC0** dikhega → **Download & Apply**.
- **Game mein:** HDRI → sky change; texture → material us mesh pe jo group `chomu_ph_target` mein ho (warna ek preview sphere banega); model → camera ke saamne spawn.
  Downloads `user://polyhaven_cache/` mein jaate hain.
- **Editor dock mein:** download `res://assets/polyhaven/<type>/<id>/` mein, auto-import, aur **selected node pe auto-apply**:
  HDRI → WorldEnvironment sky (na ho to ban jata hai), texture → selected MeshInstance3D pe material (`<id>_material.tres` save hota hai), model → selected node ke andar add.
  Credits `res://assets/polyhaven/CREDITS.txt` mein jud jaate hain.
- "Bundled (offline)" button → addon ke andar wale assets, bina internet.
- Downloads seedha Poly Haven CDN se (koi apna server nahi chahiye — har user ka device khud download karta hai). Network fail / 429 / 5xx pe **3 retry, exponential backoff** (1s, 2s, 4s + jitter).
- Load kam rakhne ke liye: asset list/categories **24 ghante cache**, thumbnails aur files **dobara download nahi hote**, max 4 parallel requests, User-Agent `CHoMU-Engine-AssetBrowser/1.0`. Koi API key nahi chahiye.

### Android ke liye zaroori
Export preset mein **Permissions → INTERNET** ✅ on karo (Project → Export → Android → Permissions → Internet). Iske bina online browser kuch load nahi karega (bundled/offline mode phir bhi chalega).

---

## Shaders tab (editor)
`catalog.json` padhta hai: har shader ka naam, file, renderers, mobile fallback. Mesh select karo → **Apply to selected**. "Post FX" scene mein ek CanvasLayer+ColorRect add kar deta hai. Remote catalog: `chomu_shaders/catalog_remote_url` set karke **Reload catalog**.

## Demo
`project.godot` kholo → Play. Street (wet road, sidewalks, buildings with fake-interior windows, car-paint car, water pool, Poly Haven street lamps/barrier/hydrant). Buttons: **Shaders / Looks**, **Poly Haven**, **Menu** (pause menu). Mouse/finger drag = camera ghumao.

Command line:
- `godot --headless --path . -- --selftest` (looks + Poly Haven API check)
- `godot --headless --editor --path . -- --chomu-dock-selftest` (editor dock: download + import check)
- `godot --path . -- --shots` (har look ka screenshot + thumbnail)
- `godot -e --path . -- --chomu-editor-shots=/abs/dir` (editor + "Browse Shaders" window ke screenshots)
- `godot --headless --path . --script res://tools/bake_presets.gd` (presets dobara .tres mein bake)

## Pack size
Pack halka rakha hai: bundled HDRIs **1k** (sirf Realistic ka sky 2k), 7 texture sets 1k, 3 chhote models (~40 MB total, mostly HDR/JPG).
Baaki sab (2k/4k/8k, hazaaron assets) Poly Haven tab se on-demand download + cache hota hai.

## Mobile tips
- Mobile renderer use karo (ChomuCity already Mobile pe hai). SSAO/SSR/volumetric fog Mobile pe nahi hote — preset apne aap fallback (thoda zyada fog/ambient) use karta hai.
- Weak phone: `ChomuLooks.set_post_enabled(false)`, `water_mobile.gdshader`, 1k textures.
- Anime look scene ke materials ko toon me convert karta hai; doosra look lagate hi original materials wapas.
