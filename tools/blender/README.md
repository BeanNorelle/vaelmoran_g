# Vaelmoran character pipeline (Blender → Godot)

Scripts for preparing the playable Vaelmoran female: rigging clothing and carried
items to her body, cutting hideable body pieces, adding animations, fitting shoes,
checking the results, and exporting to the game.

All of them run headless in Blender 5.3:

```powershell
& "C:/Program Files/Blender Foundation/Blender 5.3/blender.exe" -b IN.blend --python tools/blender/SCRIPT.py -- ARGS
```

Run from the repo root (or pass the scripts' full paths). Each script prints its
usage if called without arguments.

## Source files and versioning

- Character blends live outside the repo, in
  `C:/Users/Bean-PC/Documents/ChatGPT/Vaelmora/VaelmoraPrototype/reference/character/`,
  named `vaelmoran_female_NNN.blend`.
- **Every edit is saved as the next number** (168 → 169). Never overwrite an existing
  version. The scripts that save refuse to write over an existing file.
- The blends are saved with the armature in **Rest Position**. All rigging works in
  that rest (T) pose. `export_glb.py` switches to Pose Position before exporting:
  exporting in Rest Position gives motionless clips.

## Conventions the game relies on

| What | Rule |
|---|---|
| Rig | Mixamo skeleton (`mixamorig:*` bones) on an object named `Armature` |
| Base body | mesh `vaelmoran_female` |
| Body pieces | meshes `body_*` cut from the body, custom property `body_part` = their name |
| Garments and carried items | custom property `hides_body_parts` = comma list of body pieces they cover (may be empty) |
| Game link | a catalog item in `ui/inventory/item_catalog.gd` with `"model": "<garment mesh name>"` shows that mesh while worn |

Godot imports custom properties as the `extras` metadata on each MeshInstance3D;
`characters/vaelmoran_outfit.gd` shows the worn garments and hides every body piece
they list. Anything worn over both the Body and Legs slots also hides
`body_thighs_lower`.

Body pieces so far: `body_torso`, `body_waist`, `body_hips`, `body_thighs_upper`,
`body_thighs_lower`, `body_shins`, `body_upperarms`, `body_forearms`.

## Scripts

| Script | Does |
|---|---|
| `export_glb.py OUT.glb` | Export everything parented to the armature (hidden meshes too), extras on, one animation per action |
| `merge_animations.py SOURCE.glb OUT.blend [OLD=NEW…]` | Add another export's animations, skipping exact duplicates (compared by keyframes, not names); rename clashes with `OLD=NEW` |
| `rig_garment.py OUT.blend OBJ[=NAME][:shoes]… [--arms-down]` | Rig clothing from the body's weights: sleeves follow arms, skirts follow each thigh, shoes follow legs. `--arms-down` for garments modelled with lowered arms |
| `rig_worn_item.py OBJ NAME OUT.blend [--dry]` | Rig a bag or pack: straps follow torso and shoulders only, the bulk moves as one piece |
| `strip_head_weights.py OUT.blend GARMENT…` | Remove head/hair weights from collars so head turns don't drag them |
| `split_body_piece.py OUT.blend band NAME LO HI` / `arms SLEEVE` | Cut a hideable body piece out of `vaelmoran_female` |
| `fit_shoes.py OUT.blend [SHOES] [TOE] [HEEL] [--dry]` | Shorten shoes that run past the foot, leaving the fit around the foot alone |
| `checks/hole_test.py OUT_DIR PIECES SHOW` | Can you see through her when PIECES are hidden under SHOW? Aim for 0 hole pixels |
| `checks/stretch_check.py OBJ… [--render DIR]` | Faces stretched >3x / >6x across 13 animations |
| `checks/skin_through.py OUT_DIR GARMENT [PIECES] [TAG]` | Skin pixels showing through shoes; compare old vs new |

`_common.py` holds the shared parts (body weight sampling, smoothing, seam welding,
saving without overwriting).

### Typical new garment

1. Import it in Blender, placed on the T-posed body, and save as the next version.
2. `rig_garment.py` (or `rig_worn_item.py` for bags), saving as the next version again.
3. In Blender, set its `hides_body_parts` (Object Properties → Custom Properties).
   Cut a new body piece with `split_body_piece.py` if nothing fits.
4. Check: `checks/stretch_check.py`, and `checks/hole_test.py` for the pieces it hides.
5. Export and bring it into the game (below), then add `"model"` to its catalog item.

## Bringing a new version into the game

1. Export:
   ```powershell
   & "C:/Program Files/Blender Foundation/Blender 5.3/blender.exe" -b "C:/Users/Bean-PC/Documents/ChatGPT/Vaelmora/VaelmoraPrototype/reference/character/vaelmoran_female_NNN.blend" --python tools/blender/export_glb.py -- characters/vaelmoran_female_NNN.glb
   ```
2. Let Godot import it once (open the editor, or run
   `Godot_v4.7.2-stable_win64_console.exe --headless --path . --import`), then in
   `characters/vaelmoran_female_NNN.glb.import` set
   `import_script/path="res://characters/import_vaelmoran.gd"`.
3. Force a reimport. Changing only the import script does not trigger one: delete
   `.godot/imported/vaelmoran_female_NNN.glb-*` and import again, or use Reimport in
   the editor's Import tab. `import_vaelmoran.gd` renames the idle and relaxed run,
   loops the relaxed run, fixes the old run's posture, and puts her in the default
   outfit.
4. Point the game at it: `spores/walker.tscn` (the Character ext_resource),
   `CHARACTER` in `ui/inventory/inventory_screen.gd`, and the file name in the
   comments of `item_catalog.gd`, `vaelmoran_outfit.gd` and `import_vaelmoran.gd`.
5. `git rm` the previous export (`characters/vaelmoran_female_<old>*`) so only the
   current one is in the project.

Binary assets (`.glb`, `.blend`, images, audio) go through Git LFS
(see `.gitattributes`).
