# Last Chance: the depth overhaul

Goal: turn "watch the sim" into a management game where every day asks for decisions, the prison visibly runs on systems
you design, and your choices have consequences you can read. Benchmark: the genre leader (Prison Architect). Where it is
deep, match its depth in our own way; where we are unique (the warden on foot in 3D, prisoners you can talk to, a
never-pause hardcore run, intake as detective work, a story), lean in.

## Pillars
1. **You design the routine.** A 24-hour regime per security level decides everything prisoners do.
2. **The prison is a machine you supply.** Food arrives on trucks and is hauled to storage; power has a capacity.
3. **Rehabilitation is a strategy, not a stat.** Programs change who walks out, and the state pays for results.
4. **Security is information.** Guards where you put them, cameras someone watches, informants who talk, contraband you trace.
5. **Rules have consequences.** You set punishments and privileges; prisoners judge them as fair or cruel.
6. **Everything is readable.** Morning report, history graphs, overlays (danger, guards, cameras, power, needs), and a
   "why" behind every rating change.
7. **The story keeps pressure on.** Court, outbreaks, strikes, inspections with checklists, the Ledger.

## Systems

### Regime (schedule)
* 24 hourly slots × 3 security levels (Min/Med/Max). Activities: Sleep, Lockup, Eat, Shower, Work, Yard, Free time,
  Programs, Visits.
* Prisoners follow their own level's regime. Two levels in the same yard or canteen at once cause tension (fights
  between levels are likelier), so staggering them is a real decision.
* Needs follow from the regime (no yard → freedom/fun fall; no work → no income, boredom; too much lockup → anger).
* Presets (Standard / Strict / Rehabilitation / Work camp) plus a click-and-drag editor.

### Policy
* Punishments per offence (fighting, assault on staff, contraband, escape attempt): warning, privileges lost, solitary
  hours, sentence extension. Harsh = fewer repeats but more anger and "abuse" scrutiny; lenient = more repeats.
* Privileges: TV & phone time, family visits frequency, mail, commissary. Each costs money or security, each buys calm.
* Menu: Basic / Standard / Good food. Cost per meal vs hunger, health and mood.

### Logistics
* Supply truck arrives each morning at the gate with the food you ordered (based on population × menu).
* Crates are unloaded in the **Deliveries** zone; workers and cooks haul them into **Storage** (shelves). Kitchen
  cooks from storage. No stock = no hot meal. Unstored crates spoil overnight; smuggled contraband can ride in.
* **Power:** generators supply capacity; stoves, fridges, washers, TVs, cameras, consoles, detectors and lighting draw
  it. Overload = brownout: the systems that draw the most go dark first (cameras and consoles first, then kitchen).
  Generators cost fuel daily.

### Programs & reoffending
* Classroom (desks + board) with a **Teacher**: Education (literacy → GED). Workshop with a **Foreman**: trade
  training. **Psychologist** in the office/infirmary: Anger management, Substance abuse.
* Each prisoner gets recommended programs from his crimes/traits; attendance during the Programs block builds progress;
  passing reduces reoffending risk, raises hope, and pays a state results bonus.
* Released prisoners have a reoffending chance; reoffenders come back on later buses (and remember you). The
  reoffending rate is a rating factor and a graph.

### Security
* **Deployment:** assign guards to rooms/sectors (stations) or roaming patrol. Coverage overlay shows gaps.
* **CCTV:** cameras only report if a staffed **Security room** console watches them. Camera coverage overlay.
* **Metal detectors** at doors catch weapons/tools carried through.
* **Contraband types:** shivs, drugs, phones, tools, cash; sources: visits, deliveries, workshop/kitchen theft; effects
  (drugs → overdoses/addiction, phones → planned escapes, shivs → lethal fights). Searches find it; dogs later.
* **Informants:** recruit cooperative prisoners; they report escape plans, stashes and gang moves; snitches can be
  found out and attacked.

### Needs & misconduct
* Needs: hunger, sleep, hygiene, fun, family, safety, freedom, **comfort** (cell quality: bed, toilet, TV/bookshelf,
  cleanliness, crowding).
* Every offence creates a misconduct record → your policy punishes → prisoner reacts (respect vs anger).

### Reports & readability
* **Morning report** popup each day: yesterday's income/expenses, incidents, escapes, programs passed, rating changes
  and the top three problems with a suggested fix.
* **History** tab: line graphs of rating, money, population, incidents, average needs, reoffending.
* **Overlays** in the 2D view: danger (recent violence), guard coverage, camera coverage, power, needs (per cell block).

### Story & events
* **Court:** caught dirty or rating < 25 → court date. Hire a lawyer tier; outcome depends on evidence, witnesses
  (your staff's loyalty), and lawyer: acquittal, fine, forced reform, or execution (game over).
* Outbreak (dirt + no doctor), hunger strike (food), staff strike (morale/wages), inspection with a published checklist
  a few days ahead, journalist exposé, gang war, celebrity inmate, Ledger storyline beats.

### Building
* Land expansion: buy adjacent plots.
* New rooms: Storage, Deliveries, Classroom, Security, plus new furniture (shelf, school desk, chalkboard, CCTV console,
  metal detector, bench, pool table).

## Definition of done
* Every system above playable through the UI, saved/loaded, covered by a headless test.
* 3 seeds × 30 days soak without errors; the regime/policy/supply choices measurably change outcomes.
* Readability: a new player can answer "why is my rating dropping?" from the UI alone.

## Status (December 2026)
Implemented, saved and loaded, each with a headless test (`tests/*_test.gd`, all in `tests/run_all.sh`):
regime (`regime_test`), policies (`policy_test`), logistics & power (`logistics_test`), programs incl. chapel
(`programs_test`), security (`security_test`), events + inspections + VIP + court (`events_test`), directives and land
(`growth_test`), funding (`funding_test`), placement guidance (`build_guide_shot`). Reports, graphs, the advisor,
overlays and the new UI are checked with off-screen screenshots (`tests/ui_shot*.gd`, `tests/props3d_shot.gd`).

Balance: a 6-seed, 30-day soak with an engaged auto-player survives every seed with varied outcomes (ratings ~60-95);
riots burn out, locked-up inmates get meal trays, an emergency electrician covers prisons with no workers, and the
Warden is escorted out (or evacuates) when riots turn on him.

Not done yet: water network, K9 units and guard towers, death row, more programs, modding.
See `docs/COMPARISON.md` for the honest comparison with Prison Architect.
