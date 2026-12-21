# Last Chance – 3D models

All models are generated procedurally by Python scripts in `tools/blender/` (Blender 5.3, background mode).
Rebuild everything with `python tools/blender/build_all.py` (≈10 min), then `godot --headless --path . --import`.
Verification: `godot --path . --script res://tests/model_test.gd -- <out_dir>` (loads every model, checks names,
recolours materials, attaches the pistol, renders screenshots; exits 1 on any failure).

## Global conventions (verified in Godot 4.8)

* Units metres. Authored in Blender Z-up with the **front facing Blender −Y**, exported with the default glTF
  +Y-up conversion. **In Godot: up = +Y, front = +Z** (verified: the character's eyes are at +Z of the head bone,
  the pistol muzzle ends up at +Z in front of an aiming guard).
* Origin = floor level at the footprint centre unless stated (doors / camera / hand items differ, see below).
* Blender → Godot coordinates: `(x, y, z)_blender → (x, z, −y)_godot`. All positions below are **Godot** coordinates.
* Embedded textures are extracted by Godot's importer into `assets/models/<model>_T_*.png` (+ `.import`); keep them.
* Materials import as `StandardMaterial3D` named exactly as listed. Most materials use **vertex colours** (baked
  ambient occlusion / skin tint) and Godot enables `vertex_color_use_as_albedo` for them automatically; the vertex
  colour multiplies `albedo_color`, so tinting at runtime works as expected.

## character.glb

One rigged adult male (1.80 m, 7.5 heads, A-pose rest), every variant is a separate skinned `MeshInstance3D`
under `Armature/Skeleton3D`. **All variant meshes are visible after instancing – the game must hide the ones it
does not use** (show one `Outfit_*`, zero or one `Hair_*`, optional `Beard`, optional `Cap`).

| Mesh | Tris | Materials | Notes |
|---|---|---|---|
| `Body` | 4808 | `Skin` | head, neck, upper chest, forearms + hands (torso/legs under clothes removed) |
| `Eyes` | 448 | `Eyes` | eyeballs (textured sclera/iris); never recoloured |
| `Brows` | 240 | `Hair` | always visible (recolours with Hair) |
| `Shoes` | 898 | `Shoes` | always visible |
| `Outfit_Jumpsuit` | 4600 | `Cloth`, `ClothAccent` (collar trim + chest number patch) | prisoner |
| `Outfit_Uniform` | 4993 | `Cloth` (shirt), `ClothAccent` (trousers, epaulettes, buttons, badge), `Leather` (duty belt, holster, pouches) | guard |
| `Outfit_Suit` | 4997 | `Cloth` (jacket + trousers), `ClothAccent` (shirt V, collar, cuffs), `Tie` | warden |
| `Outfit_Coat` | 4799 | `Cloth` (knee-length coat), `ClothAccent` (trousers, shirt V/collar) | doctor / cook |
| `Outfit_Rags` | 4800 | `Cloth` (torn hoodie), `ClothAccent` (patched trousers) | squatter |
| `Hair_Buzz` | 799 | `Hair` | |
| `Hair_Short` | 1499 | `Hair` | |
| `Hair_Long` | 1600 | `Hair` | slicked back into a ponytail |
| `Hair_Afro` | 1512 | `Hair` | |
| `Beard` | 897 | `Hair` | full short beard + moustache |
| `Cap` | 1000 | `CapCloth`, `Metal` (badge) | guard peaked cap; use with `Hair_Buzz` or no hair |

Typical visible total: Body + Eyes + Brows + Shoes + outfit + hair ≈ 11.6–12.0k tris (+900 with beard).

**Recolouring:** duplicate the surface material and set `albedo_color`, e.g.
```gdscript
for mi in character.find_children("*", "MeshInstance3D", true, false):
    for s in mi.mesh.get_surface_count():
        var m: Material = mi.mesh.surface_get_material(s)
        if m and m.resource_name == "Skin":
            var d: StandardMaterial3D = m.duplicate(); d.albedo_color = skin; mi.set_surface_override_material(s, d)
```
Base colours are neutral-ish (Skin medium tan, Cloth orange, ClothAccent light grey, Hair dark brown, CapCloth navy);
the detail (AO, lips/cheek tint, brow/lash shading) lives in vertex colours, so any tint multiplies cleanly.
Recolourable by name: `Skin`, `Hair`, `Cloth`, `ClothAccent`, `CapCloth`, `Leather`, `Tie`, `Shoes`.

### Skeleton (`Armature/Skeleton3D`)
`Hips` (root, pelvis, rest y=0.95) → `Spine` → `Chest` → `Neck` → `Head`;
`Chest` → `Shoulder.L/.R` → `UpperArm.L/.R` → `LowerArm.L/.R` → `Hand.L/.R`;
`Hips` → `UpperLeg.L/.R` → `LowerLeg.L/.R` → `Foot.L/.R`; plus `WeaponSocket` (child of `Hand.R`, non-deforming).
`.L` = the character's left = Godot +X. Rest pose is an A-pose (arms 45° down); every animation poses the arms.

### WeaponSocket
* Bone in the right palm, rest position ≈ (−0.603, 0.983, −0.010) (A-pose).
* Bone axes: **local +Y = thumb side / "up" of the held item, local +Z = forward (barrel)**, local −Y = grip down.
* Attach any hand item (pistol, taser, baton, radio, flashlight, cuffs) with **identity transform**:
  ```gdscript
  var att := BoneAttachment3D.new(); att.bone_name = "WeaponSocket"; skeleton.add_child(att)
  att.add_child(load("res://assets/models/pistol.glb").instantiate())
  ```
  In `AimPistol` the barrel then points straight ahead (+Z) at eye level with the grip down (verified in
  `tests/model_test.gd`, screenshot `03_aim_closeup.png`).

### Animations (AnimationPlayer at the scene root; 30 fps, in place – no root motion)
Looping animations get `loop_mode = LOOP_LINEAR` from `character.glb.import` (`_subresources`); keep that file or
set the loop mode in code. Looping clips are seamless (last frame == first frame).

| Name | Length | Loop | Notes |
|---|---|---|---|
| `Idle` | 3.0 s | yes | breathing, weight shift, head drift |
| `Walk` | 1.1 s | yes | for **1.30 m/s** (stride 1.43 m); planted feet via IK, heel-toe roll, hip/chest counter-rotation, arm swing |
| `Run` | 0.7 s | yes | for **≈3.2 m/s** (stride 2.24 m), forward lean, flight phase |
| `Punch` | 0.6 s | no | right jab from a guard stance |
| `BatonSwing` | 0.7 s | no | right-hand overhead/diagonal strike and recover (baton in WeaponSocket) |
| `AimPistol` | 1.0 s | yes | right arm extended at eye line, left hand supporting, slight sway |
| `Taze` | 1.0 s | yes | same as aim, lower (chest height) |
| `Fight` | 1.0 s | yes | boxing stance bob |
| `Restrained` | 2.0 s | yes | wrists together behind the back, head down |
| `Hostage` | 2.0 s | yes | kneeling, hands behind the head |
| `Cower` | 1.5 s | yes | crouched, arms over the head, trembling |
| `Sit` | 2.0 s | yes | seated, hands on thighs |
| `Sleep` | 3.0 s | yes | lying on the back, slow breathing |
| `Dead` | 1.0 s | yes (static) | lying on the back on the floor, limbs splayed, head turned |
| `Hit` | 0.4 s | no | flinch back and recover |

### Where the posed body is relative to the origin (Godot coordinates, character unrotated, facing +Z)
* **Sit** – hip joints at **y = 0.535**, pelvis ≈ z −0.065; buttocks rest on a **0.45 m** seat spanning about
  z −0.17…+0.15 (seat centre ≈ origin); knees at z ≈ +0.36, feet flat on the floor at z ≈ +0.40.
  To seat someone: put the character origin on the seat centre at floor level, facing away from the seat back
  (toward the table).
* **Sleep** – lying on the back along the local Z axis: **head toward −Z** (head joint ≈ z −0.55), feet toward +Z
  (ankles ≈ z +0.95), hip joints at **y = 0.61**, z ≈ +0.08. The back rests on a surface at **y = 0.50**.
  For `bunk.glb` (long axis X, mattress top y = 0.50, pillow at +X): put the character origin on the bunk origin and
  set `rotation.y = -PI/2` (head → +X). The 1.8 m body slightly overhangs the 1.4 m mattress at the −X end.
* **Dead** – same axis as Sleep (head −Z, feet +Z), back on the floor: hip joints at y = 0.11; arms and legs splayed
  (fits roughly in x ±0.65, z −0.75…+1.05).
* **Hostage** – kneeling, knees at z ≈ +0.12 on the floor, shins/feet behind (toward −Z).
* **Cower** – crouched over the origin, ~0.9 m tall.

## Hand-held equipment
Origin = where the right palm grips the item; forward (barrel/beam/shaft) = Godot **+Z**, up = +Y (grip down −Y).
Attach with identity transform under the `WeaponSocket` BoneAttachment3D.

| File | Tris | Size (m) | Materials | Notes |
|---|---|---|---|---|
| `pistol.glb` | 1710 | 0.03 × 0.16 × 0.21 | `GunMetal`, `Polymer` | compact service pistol; child node **`Muzzle`** at the barrel tip (≈ +0.156 forward, +0.05 up) |
| `taser.glb` | 1260 | 0.04 × 0.15 × 0.20 | `Polymer`, `TaserYellow` (+`Steel`, `Lens`) | child node **`Muzzle`** at the cartridge front |
| `baton.glb` | 1656 | 0.59 long | `Rubber` | expandable tactical baton, ridged grip, 0.48 m of shaft forward of the origin |
| `cuffs.glb` | 2112 | 0.19 × 0.08 | `Steel` | origin at the chain centre |
| `radio.glb` | 1228 | 0.06 × 0.24 tall | `Polymer`, `Rubber`, `Screen` | upright with antenna, display facing forward |
| `flashlight.glb` | 2020 | 0.16 long | `GunMetal`, `Lens` (emissive), `Rubber` | beam forward |

## Doors (wall = 3.0 m high, 1.5 m thick, door in the middle of the thickness)

| File | Tris | Size (m) | Origin / animation |
|---|---|---|---|
| `door_cell.glb` | 3392 | 1.30 × 2.30 × 0.06 (+ hanger rollers to 2.38) | bottom-centre of the leaf. **Slide along local X** by up to 1.3 m (into the wall). Barred leaf: kick plate, 10 round bars, flat straps, food-slot plate with flap, lock box on the +X edge. Mats `PaintedSteel`, `DarkSteel`, `Steel` |
| `door_cell_frame.glb` | 2824 | 1.50 × 2.455 × 0.34 | bottom-centre of the opening; jambs at x ±0.70, overhead track housing 2.29–2.45, floor track, lock receiver on the +X jamb |
| `door_security.glb` | 4276 | 1.30 × 2.30 × 0.06 | **origin at the hinge edge, bottom**. The leaf extends toward **+X** from the hinge (hinge on the leaf's left when seen from the front). **Rotate around local Y** to swing. Wired-glass window, push plate (front), pull handle (back), kick plates, 3 hinges, card reader with green LED, door closer. Mats `DoorPaint`, `Stainless`, `WiredGlass`, `Plastic`, `DarkSteel`, `LED_Green` |
| `door_frame.glb` | 1380 | 1.50 × 2.45 × 0.25 | bottom-centre; place the security leaf at local x = −0.65 (hinge jamb at −X) |
| `gate.glb` | 3770 | 1.54 × 3.51 × 0.62 | bottom-centre; **slide along X**. Galvanised frame, alpha-tested double-sided chain-link (`ChainLink`), rollers, barbed-wire outriggers on top |

Example (cell door half open): frame at P, leaf at P + (0.65, 0, 0) — see `tests/model_test.gd`.

## Furniture & props (front = +Z, origin floor centre, footprint ≤ 1.45 m)
Built by `tools/blender/build_props.py`. Junk variants share their clean model's frame so they can be swapped in place.

| File | Tris | Size X×Y(up)×Z (m) | Notes |
|---|---|---|---|
| `bunk.glb` | 3208 | 1.43 × 0.61 × 0.71 | **long axis X**, **mattress top at y = 0.50**, centred on the origin, pillow at +X, folded blanket at −X. Free-standing; its flat back is at z = −0.36, so offset it by −0.39 m in Z to sit against the tile's back wall (z = −0.75) |
| `bunk_rusty.glb` | 3120 | 1.44 × 0.58 × 0.71 | rusty, stained/torn mattress, tilted leg |
| `toilet.glb` | 2852 | 0.60 × 1.10 × 0.72 | stainless combo; bowl rim 0.42, sink 0.98; back flat at z = −0.36 |
| `toilet_broken.glb` | 2940 | 0.64 × 1.10 × 0.88 | dented, grimy, button on the floor |
| `table.glb` | 3528 | 1.43 × 0.75 × 1.43 | round stainless top at y = 0.75; **4 stools at radius 0.555 on the ±X and ±Z axes, seat top y = 0.45** (seat an eater at a stool centre facing the table centre) |
| `desk.glb` | 3492 | 1.30 × 1.22 × 1.30 | desk top 0.75 with monitor, keyboard, papers, mug; office chair on the +Z (front) side |
| `shower.glb` | 2428 | 0.50 × 2.03 × 0.59 | wall at **z = −0.75** (tile back edge); head ≈1.9 m, valve 1.12 m, drain on the floor |
| `shower_broken.glb` | 1996 | | rusty bent pipe, head on the floor |
| `stove.glb` | 3848 | 0.90 × 1.26 × 0.87 | 4 burners, oven; cooktop 0.89 |
| `stove_broken.glb` | 3384 | | door hanging open, missing parts |
| `fridge.glb` | 2728 | 1.31 × 1.93 × 0.88 | two-door commercial unit |
| `medbed.glb` | 3452 | 1.42 × 1.93 × 0.88 | long axis X, head (raised backrest) at +X, mattress ≈0.66, rails, IV pole |
| `generator.glb` / `generator_broken.glb` | 3974 / 3686 | 1.40 × 1.17 × 0.73 | diesel set on fuel-tank skid |
| `tv.glb` | 1388 | 1.20 × 1.11 × 0.40 | flat TV on a low stand |
| `workbench.glb` | 3886 | 1.40 × 1.90 × 0.75 | top 0.90, vice, pegboard with tools |
| `bookshelf.glb` | 2020 | 1.00 × 1.90 × 0.32 | ~100 books |
| `weights.glb` | 3564 | 1.40 × 1.28 × 1.10 | bench press (pad 0.465), barbell on hooks at 1.05, dumbbells |
| `laundry.glb` | 2664 | 0.87 × 1.24 × 0.96 | industrial front-loader |
| `camera.glb` | 1292 | | **origin at the wall mount** (back of the mount plate at z = 0), camera sticks out toward +Z, tilted down 22° |
| `camera_broken.glb` | 1137 | | same mount, drooping, cracked lens, dangling wires |
| `phone.glb` | 2672 | 0.33 × 0.73 × 0.18 | wall at z = −0.75, box centre at 1.20 m |
| `debris.glb` | 3827 | 1.32 × 0.65 × 1.12 | rubble, bricks, boxes, planks, rebar |
| `server.glb` | 3412 | 0.85 × 2.01 × 0.85 | dusty rack, LEDs, loose cables |
| `crt.glb` | 1768 | 0.70 × 1.11 × 0.63 | beige CRT terminal on a small table |
| `rat_nest.glb` | 3788 | 0.72 × 0.15 × 0.76 | shredded nest |
| `rat.glb` | 2296 | 0.27 long | skinned (`RatArmature`: Body, Head, Tail1–3); animation **`Scurry`** 0.533 s loop (set loop in code) |

## Triangle summary
Character: 11.6–12.0k visible (all variants in file ≈ 41k). Equipment 1.2–2.1k each. Doors 1.4–4.3k. Props 1.1–4.0k.

## Gotchas
* Hide unused variant meshes after instancing (all are visible by default).
* glTF keeps Blender bone axes: bone-local axes in Godot are not "Godot-style" (Y is along the bone). Only
  `WeaponSocket` is meant for attachment (axes documented above); for other bones use `BoneAttachment3D` and
  orient children yourself.
* `Sleep`/`Dead`/`Sit`/`Hostage`/`Cower` move the `Hips` bone; the node origin stays at floor level.
* Animations do not translate the root: move the character node at the speeds given above to avoid foot sliding.
* Embedded textures are extracted next to the .glb by the importer (`*_T_*.png`).

## Props (overhaul set)
Built by `tools/blender/build_props2.py` (reuses the `build_props.py` kit; registered in `build_all.py`). Same
conventions as above: Godot coordinates, **front = +Z**, origin at floor level, footprint centre unless stated.
Wall props (shelf, chalkboard) follow `shower`/`phone`: origin = tile floor centre, **back on the tile's −Z edge
(z = −0.75)**, so place them at the tile centre and rotate the tile, not the model. Text (stencils, truck panel,
chalk writing, camera-feed overlays) is in small embedded textures on single quads (`*_T_st_*`, `*_T_tr_*`, …);
stencil/decal quads use alpha scissor (`StencilFood`, `StencilRice`, `StencilEnd`, `TruckDecal`).

| File | Tris | Size X×Y(up)×Z (m) | Placement / notes |
|---|---|---|---|
| `shelf.glb` | 3228 | 1.40 × 1.90 (cartons on top reach 2.02) × 0.48 | **wall prop**: back posts at z = −0.74, front at z = −0.26. Boltless slotted-angle shelving, 4 decks with tops at **y = 0.16, 0.73, 1.30, 1.90**; X-braced back; cartons, #10 cans, small cans, folded tarp. Mats `ShelfPost`, `PaintedGrey`, `Cardboard`, `Tape`, `Paper`, `Tin`, `LabelRed/Green/Orange`, `Tarp`, `Rubber`, `DarkSteel` |
| `crate.glb` | 3790 | 1.01 × 0.76 × 0.94 | free-standing, dressed on all sides. Two planked crates (0.88 × 0.42 × 0.43 m) side by side along Z + lidded plastic tote on top (crate lids at y = 0.40). "FOOD / RATIONS" stencil faces +Z, "RICE 2 X 25 KG" faces −Z, "THIS SIDE UP" on the ±X ends, "BEANS" label on the tote (+Z). Mats `CrateWood`, `CrateCleat`, `Rope`, `PlasticBlue`, `ToteLabel` |
| `school_desk.glb` | 1872 | 0.61 × 0.84 × 0.90 | one-piece desk + chair on a chrome sled frame. **The student faces +Z**, the writing surface is in front of the seat (+Z side), the seat back toward −Z. **Seat centre (0, 0.45, −0.17)** (seat top 0.45); desk top **y = 0.72**, spanning z = +0.02 … +0.455, x ±0.30. To seat someone: character origin at (0, 0, −0.17) in the desk's frame, same rotation as the desk (no extra turn) — knees/feet (z ≈ +0.19/+0.23) end up under the desk. Book rack under the seat. Mats `ChromeTube`, `PlasticSeat`, `Laminate`, `Plastic`, `Rubber` |
| `chalkboard.glb` | 888 | 1.40 × 1.01 × 0.075 | **wall prop**: back on z = −0.75, protrudes to z = −0.675 (chalk tray). Green board in an aluminium frame; writing area 1.35 × 0.90 at **y = 0.925 … 1.825** facing +Z (texture `ChalkSurface` with lesson text); tray at y ≈ 0.90 with chalk + felt eraser. Mats `ChalkSurface`, `Aluminium`, `BoardBack`, `Chalk`, `ChalkYellow`, `Felt`, `WoodDark` |
| `metal_detector.glb` | 1702 | 1.18 × 2.21 (beacons; header top 2.14) × 0.63 | walk-through arch, **walk axis = Z**. Clear opening **0.90 wide (x ±0.45) × 1.98 high**; pillars 0.12 × 0.56 centred at x = ±0.51 (collide only with those + the header). Control panel with emissive "READY" display (`DetectorDisplay`), zone LED columns on the pillar fronts and green/red beacons all face **+Z** (the approach side); yellow "WALK THROUGH SLOWLY" stickers on the outer ±X faces; bolted base plates. Mats `PanelGrey`, `PanelDark`, `LED_*`, `DetectorSticker`, `DetectorDisplay` |
| `cctv_console.glb` | 3612 | 1.40 × 1.60 × 1.37 | security desk, **long axis X**, monitors face **+Z**. Desk top y = 0.76 spanning z = −0.687 … +0.013; 3 × 2 monitors on a post mount (screens `CCTVFeed`, emissive texture with 6 camera feeds incl. one "NO SIGNAL"); recorder pedestal (−X), drawers (+X), keyboard, PTZ joystick, gooseneck mic, log binder, mug. Office chair **seat centre (−0.05, 0.46, +0.343)** (seat top 0.46), the operator faces **−Z** (toward the monitors): character origin there with `rotation.y = PI` |
| `bench.glb` | 1408 | 1.40 × 0.86 × 0.61 | outdoor bench, **long axis X**, two cast-concrete legs (x ±0.53) with bolted steel slats (chipped green paint `BenchPaint`), floor anchor cleats. **Seat top y = 0.45, seat centre (0, 0.45, +0.01)**; sitter faces **+Z**, backrest toward −Z (top 0.86 at z ≈ −0.30). Seat up to 3 people at x = −0.45, 0, +0.45. Mats `Concrete`, `BenchPaint`, `Galvanized` |
| `pool_table.glb` | 3548 | **1.62** × 0.81 × 0.92 | 5-ft table, **long axis X — overhangs a 1.5 m tile by 0.06 m at each X end**. Cloth (bed) **y = 0.745**, rail top 0.79; playing area 1.40 × 0.70 (x ±0.70, z ±0.35); 6 pockets (corners at (±0.71, ±0.36), sides at (0, ±0.38)). Worn felt (`Felt`), 4 balls and a cue lying on the cloth, chalk on the +X rail (all part of the static mesh). Mats `TableWood`, `WoodDark`, `Felt`, `PocketRubber`, `Pearl`, `Ball*`, `Cue*` |
| `truck.glb` | 7232 | 2.56 (body 2.38, mirrors to ±1.28) × 3.00 × 6.62 | box delivery truck, **not tile-bound**, origin ground centre, **long axis Z, cab toward +Z** (cab front z = +3.15, bumper to +3.31; rear bumper −3.31). Front axle z = +2.15, rear (dual) axle z = −1.45, wheel radius 0.457 (wheels are part of the mesh, no animation). Cargo box x ±1.18, y 1.0 … 3.0, z −3.15 … +1.35 (cab z +1.45 … +3.15); **rear roll-up door** (closed) at z ≈ −3.18, x ±1.06, y 1.13 … 2.87; **curb-side cargo door** (closed) on **−X**, z +0.05 … +0.95, y 1.15 … 2.85, fold-down step below it. Driver side = +X. Plain "SUPPLIES / INSTITUTIONAL FOOD SERVICE" panels on both box sides (`TruckPanel`), "UNIT 07" on the cab doors (`TruckDecal`). Mats `CabPaint`, `BoxPaint`, `DoorPaint`, `StripeBlue`, `Aluminium`, `Glass`, `Tyre`, `WheelPaint`, `HeadlightLens`, `TailLight` (emissive), `LED_Amber`, `DarkSteel`, `Chrome`, `Plastic`, `Rubber` |

Overhaul set triangle range: 0.9–3.8k per prop, truck 7.2k. Rebuild just this set with
`blender -b --factory-startup --python tools/blender/build_props2.py -- [name ...]` (previews go to `$LC_SCRATCH`).
