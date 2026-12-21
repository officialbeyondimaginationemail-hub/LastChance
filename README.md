# LAST CHANCE

*You were the best criminal organization manager in the country. Now you're on death row. Run a prison as well as you ran your empire and you live. Fail, and you and the prison burn.*

A hardcore, never-pause prison management sim made in **Godot 4.8** (GDScript). Manage the prison from a 2D pixel-art view, drop into 3D to walk the halls, and talk to prisoners who have AI brains. Design document: `last_chance_gdd.md` (v0.1).

## Run it

```powershell
& "$env:LOCALAPPDATA\Microsoft\WinGet\Packages\GodotEngine.GodotEngine_Microsoft.Winget.Source_8wekyb3d8bbwe\Godot_v4.8-stable_win64.exe" --path .
```

Or open the folder in the Godot editor and press F5. The first launch imports the project (a few seconds).

**Local AI conversations** use the NobodyWho plugin (`addons/nobodywho`) and the model `models/prisoner-brain.gguf` (Qwen2.5-1.5B-Instruct, Q4_K_M). The model loads the first time you talk to someone (~15 s, then ~0.25 s per reply on the RTX 2050) and unloads after 4 idle minutes. If it can't load, prisoners fall back to scripted replies and nothing else breaks.

## How to play

1. **Restoration (warden safe).** Hire a Restoration Worker (Staff). Use the **Clear** tool on junk, cracked walls, the generator, squatters and rats; salvage pays. Use **Build** to fit out cells, canteen, kitchen, showers and the two desks; every room on the map is labelled with what it still needs, and the placement ghost turns red with the reason when a spot won't work. Hire 2 guards and a cook, then **Request approval** (Overview). Short on cash? **Funding** (grant or loan) and **Sell placed items**.
2. **Hardcore begins.** A bus comes **every morning at 09:00** and brings up to N inmates (you choose N and which security levels you accept in **Overview → Grow your prison**), never more than your free cells. Open **INTAKE** (`I`), read each file, interview (files lie), stamp a security level, or let the **records office** stamp them from their files. Unstamped inmates leave with the next morning's bus. To grow past 9 inmates, build cells (the South Cell Wing prefab, or buy land and free-build).
3. **Run the prison.** Every system below is a decision you make, and the **Needs attention** panel, the **morning report** and the **Reports** window (graphs) tell you what's going wrong and how to fix it.

## Systems

| System | Where | What you decide |
|---|---|---|
| **Regime** | Regime tab / `R` | A 24-hour schedule per security level (sleep, lockup, eat, shower, work, yard, free time, programs, visits). Levels sharing rooms mix, and predators find prey. Presets and a "stagger" button. |
| **Policies** | Policy tab | Punishment per offence (warning → privileges → solitary → sentence extension), menu, TV, phones, mail, commissary, visits, pat-downs, use of force, intake search, solitary conditions, program enrollment, parole board. Every choice trades control against anger, money or abuse scrutiny; inmates react when rules get harsher. |
| **Logistics** | Operations tab | A supply truck brings food at 07:00 (choose 1-3 days of stock). Workers (and cooks between meals) carry crates into Storage or the Kitchen; crates left outside spoil overnight; no stock means cold rations. Power: generators (fuel, breakdowns) vs. every appliance and room light; overloads cut the least important loads first; blackouts. |
| **Programs** | Operations tab, inmate panel | Education (teacher, classroom), Trade Training (foreman, workshop), Anger Management and Substance Abuse (psychologist). Attendance in Programs hours, exams, a state grant per pass, permanently lower aggression/addiction, higher parole odds. Reoffenders come back on a later bus. |
| **Security** | Security tab | Post guards to rooms; unseen fights go unanswered until the shouting carries; cameras only count when a guard watches a powered CCTV console in a Security Room; metal detectors; drugs, addiction and overdoses; informants (who can be exposed). |
| **Events & court** | pop-ups | 16 events with real choices (outbreak, hunger strike, staff walkout, journalist, celebrity inmate, gang war, labor contract, grid offer, heatwave, lawsuit, tip-off, supplier strike, grieving family, drones, budget cuts, charity), inspections every ~10 days with the checklist published 3 days ahead, the Representative's tour, and the **court** (choose counsel; acquittal, fine, forced reform, or execution). |
| **Directives** | Overview | Three government goals at a time with deadlines and rewards. |
| **Tension** | top bar, mood faces | Every inmate shows a mood face (green calm → yellow tense → orange angry → red furious; blue scared). They complain about their worst need, rattle the bars when locked up, and smash fixtures when no guard is near. Three or more furious inmates in one room stage a **sit-in**: hear them out (and keep the promise), break it up, or ignore it and risk a riot. Click log lines with ⌖ to jump to the spot. |
| **Land** | Build tab | Buy plots east, west or north; the fence moves out. |
| **Overlays** | bottom bar / `O` | Rooms, danger (recent violence), security coverage, power, needs, gangs, stress. |

### Controls (2D)
| Input | Action |
|---|---|
| WASD / arrows, middle-drag | pan |
| Mouse wheel | zoom |
| Left click | select (prisoner, staff, or a cell's occupant) / apply tool |
| Left drag | apply tool over a rectangle (Shift = hollow box for walls) |
| **Right click** | **radial menu**: on a prisoner (inspect, talk, go there in 3D, pat down / toss cell by a guard, solitary), on a guard (report, train, fire), on a door (lock, hold open, automatic), on empty ground (tool wheel). With a tool active, right click cancels it. |
| **Q** | tool wheel (Select, Clear, Furnish, Wall, Door, Floor, Room, Demolish, Cancel, Intake) |
| `1` `2` `3` | game speed (there is **no pause**) |
| `TAB` | toggle 3D walk mode |
| `I` | open intake |
| `O` | cycle map overlay: rooms / danger / security / power / needs / gangs / stress |
| `R` | regime editor |
| `F5` | save now |
| `Esc` | menu (the game keeps running) |

### Controls (3D walk mode)
| Input | Action |
|---|---|
| WASD, mouse, Shift | move, look, sprint |
| `V` | first / third person |
| **Left mouse** | use the equipped item: punch, baton strike, cuff, taser shot (7 m), pistol shot (headshots count), flashlight on/off |
| **Right mouse** | aim (pistol / taser / flashlight) |
| **Hold Q** | equipment wheel: Hands, Baton, Cuffs, Taser, Pistol, Flashlight. `1`-`6` or the scroll wheel also switch. |
| **Tap E** | talk to the prisoner in front of you (or get a guard's report, or lock/unlock the door you face) |
| **Hold E** | action wheel: talk, pat down, toss cell, intimidate, shove, cuff, bribe, solitary, order a beating. On a guard: report / follow me. On a door: lock / hold open / automatic. |
| `R` | reload (15-round magazines; restock magazines and taser cartridges at the Armory in the Modes tab) |
| `TAB` | back to the 2D map |
| `Esc` | release / recapture the mouse; `F1` hides the key legend |

Prisoners can fight back if you push a hothead too far, and the Warden can die. Gunshots panic everyone nearby.

### Doors
Every door is real: it opens when someone walks up and closes behind them. Cell doors lock at lights-out (22:00) once their inmate is home and unlock at 06:00; lockdown and curfew lock them too. Solitary doors lock while occupied. You can lock any door, hold it open, or put it back on automatic (right-click it in 2D, or hold E at it in 3D). Locked doors physically stop prisoners; staff have keys; rioters break through. Doors animate in both views, and have a lamp in 3D (green open, red locked).

### Sound
All sound is synthesised at startup (no audio files): gunshots, taser, punches, doors sliding and swinging, locks, footsteps, the lights-out buzzer, the bus horn, the riot alarm, UI clicks and a low prison ambience.


### Art
All 3D models are made in Blender 5.3 by scripts in `tools/blender/` (rigged 1.80 m character with 5 outfits, 4 hair styles, beard, cap and 15 animations; pistol, taser, baton, cuffs, radio, flashlight; animated cell/security doors and gate; 27 furniture and junk props; a rat). Regenerate with:

```powershell
& "C:\Program Files\Blender Foundation\Blender 5.3\blender.exe" -b --factory-startup --python tools/blender/build_all.py
```

then re-import in Godot. Details (origins, bones, animation names, poses) are in `assets/models/MODELS.md`.

### Options
Title screen or in-game menu: master volume, 3D mouse sensitivity, fullscreen, and local AI on/off. Saved to `user://settings.cfg`.

## What's in v1 (per GDD section 16)

| # | Feature | Status |
|---|---|---|
| 1 | Opening cutscene + restoration tutorial (Representative hints and popups) | done |
| 2 | 2D pixel view: strip/salvage, then free building (walls, doors, floors, rooms, objects, cell-wing prefab) | done |
| 3 | Intake screen: read files, interview, stamp security level | done |
| 4 | Prisoners with the predictive brain: needs, emotions, memory, relationships, crime-driven behavior | done |
| 5 | Gangs with leaders, rivalries, turf-driven fights, recruitment, power meter | done (6 gangs incl. your old org) |
| 6 | Staff: guards, cook, janitor, doctor, workers; guard promotion tiers | done (tiers 1-5; training costs time and money) |
| 7 | 3D walk mode: first/third person, search, pat-down, taze, restrain, punch, shoot, bribe, talk | done (procedural world and low-poly humanoids, ~145 fps) |
| 8 | Local LLM conversations (typed) | done; keyword layer feeds fear/respect/leaks back to the predictive brain |
| 9 | Fight to riot chain, escapes (fence, tunnel, gate rush) | done; negotiate, tear gas, riot team, lethal force |
| 10 | Government Rating, money loop, hardcore autosave, game over | done |

Not yet (GDD "later versions"): court system, cover-ups, Internal Affairs, research tree, land expansion, black-market loop, voice in/out, death row, protective custody wing, visitors beyond the story events.

## Project layout

```
project.godot          autoloads: Data, Game, Brain, Dialogue
scripts/autoload/      data.gd (static tables) · game.gd (state, clock, money, rating, jobs, intake, save) ·
                       brain.gd (needs/emotion/gang/fight/riot/escape sim + staff AI + warden actions) ·
                       dialogue.gd (LLM + scripted fallback + conversation effects)
scripts/core/          agent / prisoner / staff / prison_map · llm_bridge.gd (only file that names NobodyWho classes)
scripts/view/          map_view.gd (2D renderer + tools)
scripts/ui/            hud, intake_window, chat_window, title_screen, ui_kit
scripts/view3d/        3D walk mode
scripts/main.gd        root: title flow, HUD, day/night tint, 3D toggle, game over
tests/                 headless + windowed tests (see below)
addons/nobodywho/      LLM plugin (Windows build only)
models/                prisoner-brain.gguf
```

Time: 1x = 2.4 game minutes per second (a day is 10 real minutes). The sim steps at 0.5 game minutes.

## Tests

```powershell
$g = "$env:LOCALAPPDATA\Microsoft\WinGet\Packages\GodotEngine.GodotEngine_Microsoft.Winget.Source_8wekyb3d8bbwe\Godot_v4.8-stable_win64_console.exe"
& $g --headless --path . --script res://tests/sim_test.gd -- 30 4242   # full loop, N days, seed
& $g --headless --path . --script res://tests/llm_test.gd              # NobodyWho + model smoke test
& $g --path . --script res://tests/input_test.gd -- <dir>              # synthetic mouse/keys, save+continue, game over, FPS
& $g --path . --script res://tests/shot_test.gd -- <dir>               # screenshots of every screen
& $g --path . --script res://tests/riot_test.gd -- <dir>               # forced riot
bash tests/soak.sh                                                      # 3 seeds x 45 days
bash tests/run_all.sh <dir>                                             # everything (HEADLESS_ONLY=1 skips windowed tests)
bash tests/shot.sh res://tests/ui_shot.gd <dir>                         # screenshots off-screen, without stealing focus
```

Also: `walk_test.gd` (3D screenshots; `-- headless` for a smoke test), `walk_integration_test.gd` (main.gd <-> 3D seam), `chat_llm_test.gd` (chat window -> local LLM end to end), `perf_test.gd` (FPS and sim cost with a big population).

Note: under `--script`, autoload names are not compile-time identifiers, so tests bind them from `root.get_node(...)`.

## Known limits
- 3D: inmates sit to eat and lie down to sleep; other activities are standing. No agent-vs-warden collision. Walls are one tile thick.
- The local LLM (1.5B) is sometimes soft or off-script; the keyword layer decides gameplay effects.
- No water network (power only), no death row, no K9 units yet.
- Land can be bought east, west and north (the gate side is fixed).

## Local AI (optional)
The AI conversation files are too large for GitHub, so they are not in the repository. Without them the game runs normally and inmates use scripted replies. To enable AI conversations:
1. Download the NobodyWho Godot plugin (v14.0.0, Windows build) from https://github.com/nobodywho-ooo/nobodywho/releases and put its files in `addons/nobodywho/` (so that `addons/nobodywho/nobodywho.gdextension` exists).
2. Download `qwen2.5-1.5b-instruct-q4_k_m.gguf` from https://huggingface.co/Qwen/Qwen2.5-1.5B-Instruct-GGUF and save it as `models/prisoner-brain.gguf`.
3. Open the project once in Godot (or run `--import`).

## Cleanup

`_downloads/nobodywho-godot.zip` (350 MB) was only needed to install the addon; only the Windows binaries were extracted. You can delete it.
