# LAST CHANCE: Game Design Document (v0.1)

> [!IMPORTANT]
> **Status: v1 playable core implemented** (see `README.md` for what is in, what is not, and how to run it). This copy of the design document lives with the project; the original is untouched in Downloads.

---

## 1. Pitch

**You were the best criminal organization manager in the country. Now you're on death row.**
A government representative walks into your cell and makes you an offer: run a prison as well as you ran your empire, and you live. Fail, and *you and the prison burn.*

Last Chance is a **hardcore, never-pause prison management sim**. You control the prison from a **2D pixel-art management view**, and you can drop into a **3D walk mode** at any time to walk the halls, talk to prisoners by **voice**, search cells, and rule by fear or respect. Every prisoner has an **AI brain**: feelings, memories, relationships, gangs and agendas.

| | |
|---|---|
| **Setting** | Near-future USA (fictional state), slightly dystopian. Biometric locks, drones, and an overreaching government |
| **Tone** | Realistic and gritty, with light and funny moments |
| **Mode** | Endless sandbox. The story arrives as events. Permadeath |
| **Engine** | Godot 4 (desktop, Windows first) |

---

## 2. Story

### Opening cutscene: the death-row cell
- The player, in a near-future supermax. The execution date is set.
- **The Representative** (government handler, cold, dry humor) offers the deal.
- He hands over the deed to a **small abandoned prison** on a flat piece of land, plus a **$10,000 restoration grant**.
- *"You have an opportunity, Player."*

### Ongoing story (event-driven, endless)
- **Your past comes back.** Old rivals get sentenced to *your* prison. Your old crew contacts you with offers (contraband, money, favors). Your old organization exists as **its own gang**.
- **The old prison's secrets.** Hidden tunnels, sealed files and an old scandal you uncover during restoration and afterward.
- **Government politics.** Inspections, budget cuts, new laws, journalists, court cases.
- **The Representative** checks in regularly. He's your tutorial guide early on and your judge later.

---

## 3. Core rules

### Hardcore
- **No pause.** Speed controls are 1x / 2x / 3x. **Menus don't stop time.**
- **One autosave per run.** Death or execution deletes the run.
- **The warden is safe during restoration.** Hardcore starts when the prison opens.

### Game over
1. **The warden is killed** (riot, an attack in 3D mode, an assassination).
2. **The Government Rating hits zero:** the government executes you.

### Government Rating (the master score)
Everything feeds it. Things that **lower** it:

| Category | Examples |
|---|---|
| Control | Uncontrolled areas, gang leaders with too much power |
| Riots | Size, duration, deaths, damage |
| Escapes | Number and severity (escaped murderer ≫ escaped thief) |
| Staff | Unhappy staff, strikes, corruption scandals |
| Abuse of power | Witnessed brutality (the government only cares when it's excessive) |
| Reputation | Media stories, journalist investigations |
| Services | Bad food, healthcare, hygiene, overcrowding |
| Gang violence | Assaults, murders, turf wars |
| Deaths | Uncovered prisoner and staff deaths (big hit) |

Things that **raise** it: low violence, rehabilitation and parole success, passed inspections, meeting goals, good press.

### Court system
You end up in court when:
- the government finds out you've been dirty (black market, cover-ups, bribes), or
- your rating falls into the **danger zone**.

Court means **expensive lawyers** (your Legal Counsel and hired outside counsel), evidence and witness testimony (your staff can testify *against* you). Possible outcomes: acquittal, fines, forced reforms, losing land or privileges, or execution.

---

## 4. Game flow

```mermaid
flowchart LR
    A["Cutscene: death-row cell"] --> B["Restoration phase (tutorial, warden safe)"]
    B --> C["Government approval for intake"]
    C --> D["Prison opens: HARDCORE begins"]
    D --> E["Endless loop: intake, manage, build, survive events"]
    E --> F{"Rating hits 0 or warden dies?"}
    F -- Yes --> G["Run deleted"]
    F -- No --> E
```

### Phase 1: Restoration (tutorial)
- You start with **$10k** and a broken prison with **3 security wings built in** (minimum / medium / maximum).
- **Strip out broken old tech** and salvage it for cash.
- **Clear out** squatters, animals and a few leftover inmates already living there.
- **Find secrets:** old tunnels, files about the prison's past.
- **Hire your first small crew.**
- **The Representative** walks you through it.
- **Free building is locked** until restoration is 100% complete.
- Finish by getting **government approval for prisoner intake**.

### Phase 2: Running the prison (endless)
- Prisoners arrive **small and easy at first**, then in **larger, more dangerous groups** as time goes on.
- **Land is small.** You must **request more land from the government**, which depends on your rating.

---

## 4b. Prison Modes
Prison-wide states you switch from the management view. Each one changes how prisoners, staff and doors behave, and how the government sees you.

| Mode | Effect | Cost / risk |
|---|---|---|
| **Normal** | Daily schedule runs | — |
| **Lockdown** | All prisoners go back to their cells, doors lock, activities stop | Anger and stress rise over time, no labor income. A long lockdown hurts your rating |
| **Shakedown** | Guards search every cell for contraband | Staff are busy, prisoners get annoyed, but contraband and escape plans are found |
| **Evacuation** | Everyone moves to the yard/muster point (fire, gas leak, structural damage) | Prime time for escape attempts and fights |
| **Riot Response** | Armed staff deploy and lethal force is authorized | Deaths, scrutiny |
| **Curfew** | Free time is cut short, everyone is in cells early | Mild anger, fewer incidents at night |
| **Visitation Day** | Families visit and the family-contact need is restored | Contraband smuggling risk |

## 5. Building (after restoration)
- **Free building** in the 2D pixel-art view: walls, rooms, doors, objects.
- **Contractors** do the building. **They only build in sectors that are 100% safe.** If there's unrest, contraband or nearby gang activity, they refuse, so you have to lock the area down first.
- **Research** unlocks special classes and tech:
  - Protective Custody, Solitary, Psych Ward (the "insane"), Supermax
  - Near-future security tech: drones, biometric doors, body scanners, smart cameras
- **Death Row** is assigned by the courts (prisoners arrive already sentenced). It still needs to be researched and built.

---

## 6. Prisoners: the AI brain

### Two-layer AI (keeps it running smoothly)
| Layer | When it runs | What it does |
|---|---|---|
| **Predictive brain** (lightweight sim) | Always, for every prisoner | Needs, emotions, memory, relationships, gang logic, decisions (utility AI). Very cheap |
| **Generative brain** (local LLM) | **Only while you're talking to that prisoner** | Free conversation, in character, with knowledge of their file, mood and memories |

What you say in a conversation **feeds back into the predictive brain** (they remember, their mood changes, word spreads).

### Each prisoner has
- **A file:** name, photo, crimes, sentence, history, family, psych notes, gang tattoos and affiliations. **Files can lie or leave things out**, and that's not the prison's fault.
- **Needs:** hunger, sleep, hygiene, recreation, family contact, safety, freedom.
- **Emotions:** fear, anger, hope, depression, loyalty, respect for the warden.
- **Personality traits:** violent, cowardly, smart, manipulative, religious, addict, and also **funny quirks** (conspiracy theorist, wannabe rapper, "innocent of everything" guy, and so on).
- **Memory:** what you, staff and other prisoners did to them *and to their friends*.
- **Relationships:** friends, enemies, cellmates, rivals.
- **Environmental input:** prison quality and **how staff treat them**.

### Crime drives behavior
The crime sets a **strong starting tendency**, and their experiences **change them over time, for better or worse.**

| Crime category | Example tendencies |
|---|---|
| Murder / violent assault | Violent, intimidating, fights for status |
| Fraud / white collar | Manipulates, bribes staff, runs schemes |
| Theft / burglary | Steals tools and contraband, plans escapes |
| Drug trafficking | Runs the black market and smuggling routes |
| Organized crime / gang leaders | Recruits, builds power |
| Sex crimes | **Shown in files only, never depicted.** Targeted by other prisoners, so they need protective custody |
| Arson, terrorism, cybercrime, kidnapping, and more | Each has its own profile |

> [!NOTE]
> All crimes can appear in prisoner records (the rap sheet, backstory and court documents), written frankly. **Sexual violence is never depicted or acted out in the game.**

### Intake (the "deciphering" game)
- New prisoners arrive in a bus. You **read their file** and can **interview them** first.
- **You stamp the security level.** Get it wrong and people die or escape.

### Leaving the prison
Sentences end. You decide **parole hearings**. Prisoners can be **transferred**, **die**, or be **executed** (death row). Paroled prisoners who reoffend hurt your rating.

---

## 7. Gangs & power
- **Types:** fictional versions of real-world gangs (bikers, cartel, street gangs, mafia, race-based prison gangs) **plus your old organization**.
- **Gangs form on their own** based on race, crime type, hometown and friendships. Prisoners can be **recruited or quit**.
- **Leaders** come up from the population. **Take out a leader** and the gang splits or a power struggle starts.
- **Turf wars** over the yard, showers, cafeteria, and the contraband trade.
- **Diplomacy:** make deals with leaders, or play gangs against each other.
- **Power meter:** if leaders gain too much power, **you lose control** of areas, and then the prison.
- **A united front:** gangs *can* all unite against you. It's rare and very dangerous.
- **Corruption:** gangs corrupt your **staff and admin**. Root them out (Internal Affairs, informants), or the prison falls apart **and you take the blame.**

---

## 8. Staff

### Departments
- **Security:** guards (tree below), dogs, snipers and towers, security personnel
- **Services:** cooks, janitors, maintenance
- **Medical:** doctors, nurses, psychiatrists
- **Programs:** counselors, teachers, chaplain
- **Admin team:** Deputy Warden (runs things while you're in 3D), Chief of Security, Finance Officer, Legal Counsel, Intake/Records Officer, HR, PR Officer
- **Visitors:** government inspectors, journalists, families, lawyers

Every staff member has **personality, morale, loyalty and corruption risk**. Staff **talk to each other**, and prisoners can overhear things they shouldn't.

### Guard progression (approved)
| Tier | Rank | Gear / abilities |
|---|---|---|
| 1 | Security Officer | Baton, radio, reports incidents. Can't restrain |
| 2 | Correctional Officer | + Taser, cuffs, pepper spray. Restrains, pats down, searches cells |
| 3 | Senior Officer | Leads a squad of 4, better contraband detection, body cam |
| 4a | First Responder → Tactical Response Team | Riot gear, beanbag guns, tear gas → heavy armor, rifles, hostage rescue |
| 4b | Armed Guard → Marksman | Towers and perimeter → long-range sniper |
| 4c | K9 Handler → K9 Specialist | Drug detection, tracking escapees |
| 4d | Investigator → Internal Affairs | Informants → hunts corrupt staff |
| 5 | Lieutenant → Captain | Command bonuses for whole wings |
| Top | Chief of Security (only 1) | Your right hand |

Each promotion costs **training time and money**, and pay goes up.

---

## 9. 3D walk mode (the warden on foot)
- **Toggle first and third person.** Semi-realistic, normal-looking body proportions.
- **Actions:** talk/interrogate · search cells · pat down · intimidate · shove/restrain · **taze · punch · shoot** · bribe, make deals, recruit informants · hand out punishments on the spot · order guards to beat someone · annoy/bully.
- **You can die here** (hardcore). Walking into a riot is a real risk.
- **Find evidence:** a poster hiding a tunnel, missing spoons, contraband stashes.

### Voice conversations
- **Push-to-talk on your mic**, transcribed locally to text. A text box is the fallback.
- Prisoners **answer out loud**, each with their own voice.
- **Nearby prisoners can overhear** unless you're somewhere secluded. Overheard info spreads.

---

## 10. Violence, cover-ups & consequences
- Anyone can **die** from beatings or gunfire.
- Brutality makes prisoners **angry**, and that **spreads through friend groups and gangs**.
- If the government **sees** excessive abuse, your rating drops.
- **Cover-ups:** bribe the coroner, fake reports, keep staff quiet, delete camera footage, plant a weapon.
  - Staff who know can **snitch later** or **blackmail you**.
  - **Inspectors and journalists** can uncover it, which leads to **court**.
- **A death you don't cover up = a big rating hit.**

---

## 11. Riots
- They **start small** (a fight) and **spread** if not contained.
- They can **break out on their own** when stress is high, or be **planned** by a group.
- Prisoners **grab weapons, take hostages** (staff too), and **barricade** areas.
- **Your response:** negotiate · tear gas · riot team · lethal force · go in personally (3D).
- Damage costs money to repair. Riots **raise stress** for everyone afterward.

## 12. Escapes
- **Long-term plans:** tunnels, stolen tools, bribed guards, mapping weak spots.
- **Sudden attempts:** climbing fences, rushing gates during chaos.
- **Inside help:** corrupt staff, families smuggling things in.
- **Discover plans** through searches, informants and overheard talk.
- **Manhunts** outside the walls (K9, drones, marksmen).

---

## 13. Economy
| Income | Risk |
|---|---|
| Government pays per prisoner per day | None |
| Prison labor (workshops, laundry, farms) | Tools become weapons and escape gear |
| Grants (low violence, rehabilitation) | None |
| **Black market** (your old skills) | Court if caught |
| **Bribes and gang deals** | Court, and gangs gain power |

**Expenses:** staff pay, training, food, utilities, construction, research, lawyers, repairs, bribes.

---

## 14. Humor
- Prisoners with quirks: conspiracy theorists, wannabe rappers, the "I'm innocent of everything" guy.
- Absurd events: a smuggled pet, a talent show, a food fight.
- Sarcastic advisors and staff commentary.
- AI conversations where prisoners **roast you**.

---

## 15. Tech plan (researched)

**Your PC:** 8 GB RAM, NVIDIA RTX 2050 (4 GB VRAM) + Intel UHD. **Godot is not installed yet.**

| System | Choice | Notes |
|---|---|---|
| Engine | **Godot 4** (GDScript, C++ where needed for speed) | Free. Handles a 2D pixel view and a 3D world in one project |
| Prisoner conversations | **NobodyWho** plugin (runs llama.cpp inside Godot) | Offline, uses the GPU via Vulkan, streams replies, can force structured output (so the AI can report mood changes back to the game) |
| LLM model | **Qwen family, ~0.6B–1.7B, Q4 quantization** | About 0.5–1.2 GB. Loaded **only during conversations**. Bigger model option once you get a new PC |
| Speech → text | **Godot Whisper** plugin (whisper.cpp), `tiny.en` / `base.en` model | Push-to-talk, local |
| Text → speech | **Piper TTS** (small local voices) | A different voice per prisoner (voice/pitch variations) |
| Predictive brain | Custom **utility AI** + needs/emotion sim, ticked in batches | Built to handle hundreds of prisoners |
| 3D crowds | Low-detail models at a distance, simulation-only for prisoners off screen | Keeps a large prison playable on an RTX 2050 |
| Art | Kenney / Quaternius / Mixamo (3D) + free pixel-art packs (2D) | Replace them later |
| Save | Single autosave slot, deleted on death | |

> [!WARNING]
> **Performance reality check.** 8 GB of RAM is tight when the game, the LLM, Whisper and Piper all run at once. The plan is to load the AI only when a conversation starts, keep models tiny, and keep the 3D crowd count limited in walk mode. A **"large" prison (150–500)** is the long-term goal. The first version will target about 30–60 prisoners and scale up from there.

---

## 16. Version 1: playable core (first build)
Goal: **a small, playable slice of the full loop.** Everything else gets added on top.

1. Opening cutscene (simple) → restoration phase with the Representative tutorial
2. 2D pixel management view: strip out and salvage, then basic free building after restoration
3. Intake screen: read files, stamp a security level
4. 15–30 prisoners with the predictive brain (needs, emotions, crime-based behavior, relationships)
5. 1–2 basic gangs with leaders
6. A few staff types (guards tiers 1–2, cook, janitor)
7. 3D walk mode (first/third person) with talking (text first, then voice), search, taze and restrain
8. Local LLM conversations
9. A basic fight-to-riot chain and one escape type (fence or tunnel)
10. Government Rating, the money loop, hardcore autosave, game over

**Later versions:** court system, cover-ups, corruption and Internal Affairs, full guard tree, research, land expansion, black market, more gangs and events, voice output, big prison scaling.

---

## 17. Open questions for you
All answered: **customizable warden** · **typed chat in v1, voice in v2** · **v1 scope approved** · project lives in `c:\Users\crewd\dev\LastChance` · **prison modes added** (section 4b).
