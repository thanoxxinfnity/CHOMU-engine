# CHoMU realistic human character pack — credits & licences

Shared by CHoMU templates (first used by Third-Person Adventure v14). Everything in
this folder is **CC0 1.0** (public domain) and free to redistribute, modify and sell.
No Mixamo content is used.

| File | What it is |
|---|---|
| `chomu_human_male.glb` | Realistic adult male: head/eyes/eyebrows from Quaternius "Superhero_Male_FullBody", clothed "Male_Peasant" outfit body (tunic, trousers, boots, bare forearms/hands), "Simple Parted" hair (baked dark-brown tint), 65-bone humanoid skeleton, 10 animations. ~13k body tris |
| `chomu_human_female.glb` | Realistic adult female: head/eyes/eyebrows from "Superhero_Female_FullBody", "Female_Peasant" outfit (blouse, corset, trousers, boots, gloves), "Long" hair (baked chestnut tint), same skeleton + 10 animations |

## Sources (all CC0 1.0 — https://creativecommons.org/publicdomain/zero/1.0/)
- **Universal Base Characters [Standard]** by Quaternius — https://quaternius.com/packs/universalbasecharacters.html ,
  downloaded from https://quaternius.itch.io/universal-base-characters (free tier, file `Universal Base Characters[Standard].zip`, itch upload 15861669).
  Body meshes, PBR textures (base colour "Dark" skin variant, normal, roughness), eyes, eyebrows, hairstyles
  (`Hairstyles/Rigged to Head Bone/glTF`). `License_Standard.txt` in the pack: CC0 1.0.
- **Modular Character Outfits – Fantasy [Standard]** by Quaternius — https://quaternius.com/packs/modularcharacteroutfitsfantasy.html ,
  downloaded from https://quaternius.itch.io/modular-character-outfits-fantasy (free tier, `Modular Character Outfits - Fantasy[Standard].zip`, itch upload 16289385),
  `Exports/glTF (Godot-Unreal)/Outfits/{Male,Female}_Peasant.gltf` (+ Regular-body skin textures). `License_Standard.txt`: CC0 1.0.
- **Universal Animation Library [Standard]** (UAL1, v2.x rig naming) by Quaternius — https://quaternius.com/packs/universalanimationlibrary.html ,
  downloaded from https://quaternius.itch.io/universal-animation-library (free tier, `Universal Animation Library[Standard].zip`, itch upload 17958403),
  file `Unreal-Godot/UAL1_Standard.glb` (root motion disabled). `License.txt` in the pack: CC0 1.0.

Quaternius does not require credit; it is given anyway. Support: https://www.patreon.com/quaternius

## Skeleton
UE-style humanoid: `root > pelvis > spine_01..03 > neck_01 > Head`, `clavicle/upperarm/lowerarm/hand_{l,r}` with
5 fingers × 3 bones (+leaf), `thigh/calf/foot/ball_{l,r}`. Works with Godot's `SkeletonProfileHumanoid` retargeting
and with every other Quaternius UAL/UAL2 clip.

## Animations in each .glb
glTF names (Godot strips `_Loop` and marks those clips looping on import, so they appear as `Idle`, `Walk`, `Run`, `Sprint`, `Jump`, `Dance`):

| glTF clip | Source UAL1 clip | Loop |
|---|---|---|
| Idle_Loop | Idle_Loop | yes |
| Walk_Loop | Walk_Loop | yes |
| Run_Loop | Jog_Fwd_Loop | yes |
| Sprint_Loop | Sprint_Loop | yes |
| Jump_Start | Jump_Start | no |
| Jump_Loop | Jump_Loop (in-air) | yes |
| Jump_Land | Jump_Land | no |
| Interact | Interact | no |
| Roll | Roll | no |
| Dance_Loop | Dance_Loop | yes |

## How the .glb files were built (reproducible)
`tools/build_chars.py <UBC dir> <UAL1_Standard.glb> <Outfits pack dir> <out dir>` — pure Python + Pillow, no Blender:
1. copies the base-character node tree and skeleton; from the base body mesh keeps only the triangles whose vertices
   are dominantly skinned to `Head`/`neck_01` (= the head), plus the eyes and eyebrows meshes;
2. adds the outfit meshes and the head-rigged hair mesh, remapping their skin joints onto the body skeleton by bone name
   (the outfit pack uses the identical rig/rest pose); bakes a hair colour into the neutral-grey hair texture;
3. copies the chosen UAL1 clips: **rotation** tracks for every bone, **translation** only for `root` and `pelvis`
   (pelvis scaled by the body/mannequin pelvis-height ratio, so the body keeps its own bone lengths), scale tracks dropped;
4. re-encodes textures to JPEG (2048 face/outfit colour+normal, 1024 roughness/hands skin/hair, 256 eyes) and writes one self-contained .glb.

Known limits: the free tiers ship only the "Superhero" head/body, the Peasant/Ranger outfits and no skin/eye/hair colour
shaders (those are in Quaternius' paid Source tiers); style is "realistic proportions, clean stylised PBR", not photoscan. Rotation-only retargeting means small
pose differences versus the original mannequin (e.g. hands may sit a few cm closer to the hips).

Other helpers in `tools/` used for the Third-Person Adventure props: `glb_recompress.py` (re-encodes embedded glb
images), `prune_leaves.py` (keeps a random subset of whole leaf islands of a Poly Haven tree, scaled up, before gltfpack).
