extends Node
## Static game data: crimes, names, gangs, traits, objects, rooms, staff, modes.

const STATE_NAME := "Westmark"

# ---------------------------------------------------------------- CRIMES
# agg = aggression, cun = cunning, greed, esc = escape drive, inf = influence
# targeted = other prisoners hunt them (protective custody candidate)
const CRIMES := {
	"murder": {"name": "Murder (1st degree)", "sev": 5, "agg": 0.8, "cun": 0.4, "greed": 0.3, "esc": 0.6, "inf": 0.6, "years": [25, 99], "death_row": 0.25},
	"murder2": {"name": "Murder (2nd degree)", "sev": 5, "agg": 0.7, "cun": 0.3, "greed": 0.3, "esc": 0.5, "inf": 0.5, "years": [15, 40]},
	"manslaughter": {"name": "Manslaughter", "sev": 3, "agg": 0.4, "cun": 0.2, "greed": 0.2, "esc": 0.3, "inf": 0.3, "years": [5, 15]},
	"armed_robbery": {"name": "Armed robbery", "sev": 4, "agg": 0.6, "cun": 0.5, "greed": 0.7, "esc": 0.6, "inf": 0.5, "years": [8, 25]},
	"assault": {"name": "Aggravated assault", "sev": 3, "agg": 0.75, "cun": 0.2, "greed": 0.2, "esc": 0.3, "inf": 0.4, "years": [3, 12]},
	"domestic": {"name": "Domestic violence", "sev": 3, "agg": 0.6, "cun": 0.2, "greed": 0.1, "esc": 0.2, "inf": 0.1, "years": [2, 8], "targeted": 0.3},
	"rape": {"name": "Rape", "sev": 5, "agg": 0.6, "cun": 0.3, "greed": 0.1, "esc": 0.4, "inf": 0.0, "years": [12, 40], "targeted": 1.0},
	"sexual_assault": {"name": "Sexual assault", "sev": 4, "agg": 0.5, "cun": 0.3, "greed": 0.1, "esc": 0.3, "inf": 0.0, "years": [6, 20], "targeted": 0.9},
	"kidnapping": {"name": "Kidnapping", "sev": 5, "agg": 0.55, "cun": 0.6, "greed": 0.5, "esc": 0.5, "inf": 0.3, "years": [15, 40]},
	"trafficking_h": {"name": "Human trafficking", "sev": 5, "agg": 0.5, "cun": 0.7, "greed": 0.9, "esc": 0.5, "inf": 0.5, "years": [20, 50], "targeted": 0.5},
	"arson": {"name": "Arson", "sev": 3, "agg": 0.4, "cun": 0.4, "greed": 0.2, "esc": 0.4, "inf": 0.2, "years": [4, 15]},
	"terrorism": {"name": "Domestic terrorism", "sev": 5, "agg": 0.6, "cun": 0.8, "greed": 0.1, "esc": 0.7, "inf": 0.6, "years": [30, 99], "death_row": 0.3},
	"drug_traffic": {"name": "Drug trafficking", "sev": 4, "agg": 0.45, "cun": 0.6, "greed": 0.9, "esc": 0.5, "inf": 0.7, "years": [8, 30]},
	"drug_poss": {"name": "Possession with intent", "sev": 1, "agg": 0.2, "cun": 0.3, "greed": 0.5, "esc": 0.2, "inf": 0.2, "years": [1, 4]},
	"burglary": {"name": "Burglary", "sev": 2, "agg": 0.2, "cun": 0.6, "greed": 0.7, "esc": 0.7, "inf": 0.2, "years": [2, 8]},
	"car_theft": {"name": "Grand theft auto", "sev": 2, "agg": 0.3, "cun": 0.5, "greed": 0.6, "esc": 0.6, "inf": 0.2, "years": [2, 6]},
	"fraud": {"name": "Wire fraud", "sev": 2, "agg": 0.05, "cun": 0.9, "greed": 0.9, "esc": 0.3, "inf": 0.4, "years": [3, 12]},
	"embezzlement": {"name": "Embezzlement", "sev": 2, "agg": 0.05, "cun": 0.85, "greed": 0.8, "esc": 0.2, "inf": 0.3, "years": [3, 10]},
	"cybercrime": {"name": "Neural-data theft", "sev": 3, "agg": 0.05, "cun": 0.95, "greed": 0.7, "esc": 0.5, "inf": 0.3, "years": [4, 14]},
	"ai_fraud": {"name": "Deepfake identity fraud", "sev": 2, "agg": 0.05, "cun": 0.9, "greed": 0.8, "esc": 0.3, "inf": 0.3, "years": [2, 9]},
	"extortion": {"name": "Extortion", "sev": 3, "agg": 0.5, "cun": 0.7, "greed": 0.8, "esc": 0.3, "inf": 0.7, "years": [5, 15]},
	"racketeering": {"name": "Racketeering (RICO)", "sev": 4, "agg": 0.45, "cun": 0.8, "greed": 0.85, "esc": 0.4, "inf": 0.9, "years": [10, 30]},
	"laundering": {"name": "Money laundering", "sev": 2, "agg": 0.1, "cun": 0.85, "greed": 0.8, "esc": 0.2, "inf": 0.5, "years": [4, 12]},
	"gang_violence": {"name": "Gang-related shooting", "sev": 4, "agg": 0.8, "cun": 0.3, "greed": 0.4, "esc": 0.5, "inf": 0.6, "years": [10, 30]},
	"dui_death": {"name": "Vehicular homicide (DUI)", "sev": 3, "agg": 0.2, "cun": 0.1, "greed": 0.1, "esc": 0.2, "inf": 0.1, "years": [4, 12]},
	"drone_smuggle": {"name": "Drone weapons smuggling", "sev": 3, "agg": 0.4, "cun": 0.7, "greed": 0.8, "esc": 0.6, "inf": 0.4, "years": [5, 15]},
	"vandalism": {"name": "Felony vandalism", "sev": 1, "agg": 0.3, "cun": 0.2, "greed": 0.1, "esc": 0.3, "inf": 0.1, "years": [1, 3]},
	"weapons": {"name": "Illegal weapons possession", "sev": 2, "agg": 0.5, "cun": 0.3, "greed": 0.4, "esc": 0.4, "inf": 0.3, "years": [2, 7]},
}

# Crimes weighted by "difficulty tier". Early game = tier 0.
const CRIME_TIERS := [
	["drug_poss", "burglary", "car_theft", "fraud", "embezzlement", "vandalism", "ai_fraud", "dui_death", "weapons"],
	["assault", "domestic", "manslaughter", "laundering", "cybercrime", "extortion", "arson", "drone_smuggle", "drug_traffic"],
	["armed_robbery", "gang_violence", "racketeering", "murder2", "sexual_assault", "kidnapping"],
	["murder", "rape", "terrorism", "trafficking_h"],
]

# ---------------------------------------------------------------- NAMES
const FIRST_NAMES := ["Marcus", "Dwayne", "Tobias", "Ricky", "Luis", "Dmitri", "Earl", "Jerome", "Cody", "Hector",
	"Vincent", "Tommy", "Andre", "Billy", "Raymond", "Mateo", "Kurt", "Darnell", "Samuel", "Viktor", "Jesse", "Otis",
	"Felix", "Rafael", "Clint", "Leon", "Duke", "Wesley", "Gus", "Malik", "Ivan", "Bo", "Curtis", "Nico", "Roy",
	"Frankie", "Dale", "Jamal", "Ezra", "Silas", "Travis", "Omar", "Benny", "Carlos", "Lenny", "Pete", "Abel", "Reggie"]
const LAST_NAMES := ["Holloway", "Briggs", "Castillo", "Mercer", "Volkov", "Dunn", "Washington", "Kowalski", "Reyes",
	"Moretti", "Pike", "Sullivan", "Grady", "Okafor", "Petrov", "Hayes", "Navarro", "Cobb", "Fitch", "Delgado", "Booker",
	"Varga", "Strickland", "Lam", "Crowe", "Mendez", "Hale", "Rourke", "Jansen", "Abernathy", "Figueroa", "Tate",
	"Kincaid", "Ruiz", "Barlow", "Novak", "Pruitt", "Gentry", "Salazar", "Whitlock"]
const NICKNAMES := ["Knuckles", "Smiles", "Doc", "Tiny", "Preacher", "Spider", "Ghost", "Mumbles", "Lucky", "Ace",
	"Brick", "Slim", "Hammer", "Professor", "Rat", "Bones", "Junior", "Moose", "Sparky", "Chef", "Deacon", "Fingers"]
const HOMETOWNS := ["Ashport (Southside)", "Ashport (Docks)", "Rustfield", "Puerto Seco", "New Halden", "Grayhaven",
	"Copper Flats", "Little Odessa, Ashport", "Kingsbridge", "Millbrook"]

# ---------------------------------------------------------------- GANGS
# Gangs form from hometown + crime types. "ledger" is the Warden's old organization.
const GANGS := {
	"iron_saints": {"name": "Iron Saints MC", "type": "Biker club", "color": Color(0.55, 0.55, 0.6), "towns": ["Rustfield", "Copper Flats"], "crimes": ["drug_traffic", "assault", "weapons", "car_theft"], "tattoo": "Winged skull with a halo"},
	"cuervos": {"name": "Los Cuervos", "type": "Cartel", "color": Color(0.15, 0.6, 0.35), "towns": ["Puerto Seco"], "crimes": ["drug_traffic", "drone_smuggle", "murder", "kidnapping", "trafficking_h"], "tattoo": "Black crow over the heart"},
	"kings": {"name": "Southside Kings", "type": "Street gang", "color": Color(0.85, 0.7, 0.1), "towns": ["Ashport (Southside)", "Kingsbridge"], "crimes": ["armed_robbery", "gang_violence", "drug_poss", "murder2"], "tattoo": "Five-point crown on the hand"},
	"moretti": {"name": "Moretti Family", "type": "Mafia", "color": Color(0.6, 0.1, 0.15), "towns": ["New Halden", "Ashport (Docks)"], "crimes": ["extortion", "racketeering", "laundering", "murder"], "tattoo": "None. They don't do tattoos."},
	"bratva": {"name": "Odessa Bratva", "type": "Organized crime", "color": Color(0.2, 0.3, 0.75), "towns": ["Little Odessa, Ashport"], "crimes": ["cybercrime", "trafficking_h", "extortion", "weapons"], "tattoo": "Eight-pointed stars on the shoulders"},
	"ledger": {"name": "The Ledger", "type": "Your old organization", "color": Color(0.85, 0.85, 0.85), "towns": ["Grayhaven"], "crimes": ["racketeering", "laundering", "fraud", "extortion"], "tattoo": "A small open book on the wrist"},
}

# ---------------------------------------------------------------- PERSONALITY
const TRAITS := {
	"violent": {"agg": 0.25}, "cowardly": {"agg": -0.25, "fear": 15}, "smart": {"cun": 0.25}, "manipulative": {"cun": 0.2, "inf": 0.15},
	"religious": {"agg": -0.1, "hope": 15}, "addict": {"greed": 0.15}, "stoic": {"agg": -0.05}, "paranoid": {"fear": 20},
	"charismatic": {"inf": 0.3}, "hothead": {"agg": 0.2}, "loner": {"inf": -0.2}, "snitch": {"inf": -0.1},
}
const QUIRKS := {
	"conspiracy": "Conspiracy theorist",
	"rapper": "Wannabe rapper",
	"innocent": "Innocent of everything (allegedly)",
	"philosopher": "Amateur philosopher",
	"gym": "Fitness obsessed",
	"poet": "Writes terrible poetry",
	"gambler": "Will bet on anything",
	"comedian": "Thinks he's a comedian",
	"lawyer": "Jailhouse lawyer",
	"prepper": "Doomsday prepper",
	"cat": "Talks to an imaginary cat named Judge",
	"critic": "Food critic",
	"none": "",
}
const QUIRK_LINES := {
	"conspiracy": ["The cameras aren't for security, Warden. They're for the lizards.", "You ever notice the meatloaf has a serial number? Think about it.", "This prison was built on a ley line. That's why my teeth hum."],
	"rapper": ["Yo, Warden, check it: locked in a cell, but my bars still sell.", "I'm workin' on a mixtape. Title's 'Concrete Dreams'. You want a feature?", "Lunch was mid, the beat is hard, I'm the illest in this yard."],
	"innocent": ["I was framed. All eleven times.", "That wasn't my DNA. That was my evil twin's. I don't have a twin, which is suspicious.", "I'm innocent, Warden. Ask anyone. Don't ask the jury though."],
	"philosopher": ["If a prisoner screams in solitary and no guard hears it, did he riot?", "Are the walls keeping us in, or keeping you out? Deep, right?", "Freedom is a state of mind. Also a state of not being here."],
	"gym": ["Two hundred push-ups before breakfast. What's breakfast? I wouldn't know. Push-ups.", "You call that a weight bench? I've seen sturdier toothpicks.", "Gains don't stop for incarceration, Warden."],
	"poet": ["Roses are gray, the walls are too, the food is bad, and so are you.", "I wrote a haiku about the toilet. It's mostly about despair.", "Oh concrete, my concrete, thou art cold and smell of feet."],
	"gambler": ["Ten bucks says the next riot starts in the canteen.", "I'll bet you a pudding cup you don't last the month, Warden.", "Odds you're getting executed? I've got you at three to one."],
	"comedian": ["Why did the prisoner bring a ladder to the yard? Same reason you should hire more guards.", "I'd tell you a joke about the food, but it's already a joke.", "My cellmate snores so loud the guards think it's a riot."],
	"lawyer": ["Section 4, subsection B: inmates have the right to edible pudding.", "I'm filing a habeas corpus on behalf of everybody in Block A.", "That search was unconstitutional and I've drafted forty pages about it."],
	"prepper": ["When the grid goes down, I'll be the only one with forty pounds of hoarded crackers.", "I've got a bunker plan for this whole wing. Mostly it's under my bunk.", "Society collapses in three weeks. Tops."],
	"cat": ["Judge says you look tired, Warden.", "Shh. Judge is sleeping. Don't wake him.", "Judge doesn't like the new guard. Judge is a good judge of character."],
	"critic": ["The gruel lacked conviction. Ironic, given where we are.", "Two stars. The rat in the kitchen was the best part.", "I'd like to speak to the chef. Formally. In writing."],
}

const PSYCH_NOTES := ["Shows little remorse.", "Cooperative during evaluation.", "History of self-harm.", "Displays narcissistic traits.",
	"Responds well to structure.", "Explosive temper when disrespected.", "Highly intelligent, manipulative.", "Signs of PTSD.",
	"Substance withdrawal expected.", "Claims to hear voices.", "Calm, calculating, patient.", "Seeks approval from authority figures.",
	"Paranoid about other inmates.", "Strong religious convictions.", "Charming. Do not trust."]
const FAMILY_LINES := ["Mother visits monthly.", "Estranged from family.", "Wife and two kids in %s.", "Raised by grandmother, deceased.",
	"Brother also incarcerated.", "No known family.", "Daughter, 6, writes letters.", "Father was a cop.", "Sister in law enforcement.",
	"Ex-wife has a restraining order.", "Large family, very loyal.", "Orphan, foster system."]
const HISTORY_LINES := ["First offense.", "Two prior convictions.", "Long juvenile record.", "Prior escape attempt at Grayhaven County Jail.",
	"Former military.", "Former corrections officer (!).", "Ex-boxer.", "Dropped out of law school.", "Ran a successful business before arrest.",
	"Known associate of organized crime.", "Prior assault on a guard.", "Model prisoner in previous facility.", "Prior conviction for smuggling contraband."]

# ---------------------------------------------------------------- MAP OBJECTS
# block = blocks walking. need = what restoring/upgrading requires.
const OBJECTS := {
	"bed": {"name": "Bunk", "cost": 150, "block": false},
	"toilet": {"name": "Toilet", "cost": 120, "block": false},
	"table": {"name": "Canteen table", "cost": 200, "block": true},
	"stove": {"name": "Stove", "cost": 600, "block": true},
	"fridge": {"name": "Fridge", "cost": 400, "block": true},
	"shower": {"name": "Shower head", "cost": 180, "block": false},
	"desk": {"name": "Office desk", "cost": 250, "block": true},
	"workbench": {"name": "Workbench", "cost": 500, "block": true},
	"laundry": {"name": "Washing machine", "cost": 450, "block": true},
	"weights": {"name": "Weight bench", "cost": 300, "block": false},
	"tv": {"name": "TV", "cost": 350, "block": true},
	"camera": {"name": "CCTV camera", "cost": 400, "block": false},
	"phone": {"name": "Payphone", "cost": 300, "block": true},
	"medbed": {"name": "Medical bed", "cost": 700, "block": false},
	"generator": {"name": "Generator", "cost": 2500, "block": true},
	"bookshelf": {"name": "Bookshelf", "cost": 220, "block": true},
	"shelf": {"name": "Storage shelf", "cost": 150, "block": true},
	"crate": {"name": "Supply crate", "block": false, "item": true},
	"school_desk": {"name": "School desk", "cost": 120, "block": false},
	"chalkboard": {"name": "Chalkboard", "cost": 150, "block": true},
	"cctv_console": {"name": "CCTV console", "cost": 1200, "block": true},
	"metal_detector": {"name": "Metal detector", "cost": 900, "block": false},
	"bench": {"name": "Bench", "cost": 80, "block": false},
	"pool_table": {"name": "Pool table", "cost": 600, "block": true},
	# broken / restoration junk
	"bed_rusty": {"name": "Rusted bunk", "salvage": 25, "junk": true, "block": false},
	"toilet_broken": {"name": "Smashed toilet", "salvage": 10, "junk": true, "block": false},
	"stove_broken": {"name": "Dead stove", "salvage": 60, "junk": true, "block": true},
	"crt": {"name": "Old CRT terminal", "salvage": 80, "junk": true, "block": true},
	"server": {"name": "Obsolete server rack", "salvage": 220, "junk": true, "block": true},
	"shower_broken": {"name": "Corroded shower", "salvage": 15, "junk": true, "block": false},
	"camera_broken": {"name": "Analog camera (dead)", "salvage": 30, "junk": true, "block": false},
	"generator_broken": {"name": "Seized generator", "salvage": 0, "junk": true, "repair": 1800, "block": true},
	"debris": {"name": "Debris pile", "salvage": 5, "junk": true, "block": true},
	"rat_nest": {"name": "Rat nest", "salvage": 0, "junk": true, "block": false},
}

## Where each buildable object belongs (required rooms first, then sensible extras).
const OBJECT_ROOMS := {
	"bed": ["cell"], "toilet": ["cell"], "table": ["canteen", "visitation"], "stove": ["kitchen"], "fridge": ["kitchen"],
	"shower": ["shower"], "desk": ["office", "reception"], "workbench": ["workshop"], "laundry": ["laundry"],
	"weights": ["yard", "common"], "tv": ["common"], "camera": ["corridor", "yard", "canteen"], "phone": ["visitation", "common"],
	"medbed": ["infirmary"], "bookshelf": ["chapel", "common", "classroom"], "generator": [],
	"shelf": ["storage"], "school_desk": ["classroom"], "chalkboard": ["classroom"], "cctv_console": ["security"],
	"metal_detector": ["corridor"], "bench": ["chapel", "yard", "common", "visitation"], "pool_table": ["common"],
}

func object_rooms_text(obj: String) -> String:
	var names := []
	for r in OBJECT_ROOMS.get(obj, []):
		names.append(ROOMS[r].name)
	return " / ".join(names) if not names.is_empty() else "anywhere"

const BUILD_OBJECTS := ["bed", "toilet", "table", "stove", "fridge", "shower", "desk", "workbench", "laundry", "weights", "tv", "camera", "phone", "medbed", "bookshelf",
	"shelf", "school_desk", "chalkboard", "cctv_console", "metal_detector", "bench", "pool_table", "generator"]

# ---------------------------------------------------------------- ROOMS
const ROOMS := {
	"cell": {"name": "Cell", "color": Color(0.9, 0.55, 0.2), "need": ["bed", "toilet"]},
	"canteen": {"name": "Canteen", "color": Color(0.3, 0.7, 0.3), "need": ["table"]},
	"kitchen": {"name": "Kitchen", "color": Color(0.9, 0.9, 0.3), "need": ["stove", "fridge"], "staff_only": true},
	"shower": {"name": "Showers", "color": Color(0.3, 0.7, 0.95), "need": ["shower"]},
	"yard": {"name": "Yard", "color": Color(0.5, 0.8, 0.4), "need": []},
	"office": {"name": "Warden's Office", "color": Color(0.6, 0.4, 0.8), "need": ["desk"], "staff_only": true},
	"reception": {"name": "Reception / Intake", "color": Color(0.8, 0.8, 0.8), "need": ["desk"], "staff_only": true},
	"infirmary": {"name": "Infirmary", "color": Color(0.95, 0.4, 0.4), "need": ["medbed"]},
	"workshop": {"name": "Workshop", "color": Color(0.7, 0.5, 0.3), "need": ["workbench"]},
	"laundry": {"name": "Laundry", "color": Color(0.6, 0.85, 0.85), "need": ["laundry"]},
	"common": {"name": "Common Room", "color": Color(0.8, 0.6, 0.7), "need": ["tv"]},
	"solitary": {"name": "Solitary", "color": Color(0.4, 0.4, 0.4), "need": []},
	"corridor": {"name": "Corridor", "color": Color(0.5, 0.5, 0.5), "need": []},
	"storage": {"name": "Storage", "color": Color(0.62, 0.52, 0.36), "need": ["shelf"], "staff_only": true},
	"deliveries": {"name": "Deliveries", "color": Color(0.55, 0.55, 0.5), "need": [], "staff_only": true},
	"classroom": {"name": "Classroom", "color": Color(0.85, 0.78, 0.4), "need": ["school_desk", "chalkboard"]},
	"security": {"name": "Security Room", "color": Color(0.35, 0.45, 0.75), "need": ["cctv_console"], "staff_only": true},
	"chapel": {"name": "Chapel", "color": Color(0.75, 0.68, 0.9), "need": ["bench", "bookshelf"]},
	"visitation": {"name": "Visitation", "color": Color(0.9, 0.7, 0.5), "need": ["table", "phone"]},
}

const SECURITY_NAMES := ["Minimum", "Medium", "Maximum"]
const SECURITY_COLORS := [Color(0.3, 0.6, 1.0), Color(1.0, 0.6, 0.15), Color(0.95, 0.2, 0.2)]
const DAILY_PAY := [45, 65, 95] # government pays per prisoner per day by security level

# ---------------------------------------------------------------- STAFF
const STAFF := {
	"worker": {"name": "Restoration Worker", "hire": 150, "wage": 40, "desc": "Strips old tech, clears debris, repairs and builds."},
	"guard": {"name": "Security Officer", "hire": 300, "wage": 70, "desc": "Baton and radio. Patrols and reports incidents."},
	"cook": {"name": "Cook", "hire": 200, "wage": 50, "desc": "Needed for hot meals. No cook = cold rations, angry inmates."},
	"janitor": {"name": "Janitor", "hire": 150, "wage": 40, "desc": "Keeps the place clean. Dirt breeds misery and disease."},
	"doctor": {"name": "Doctor", "hire": 600, "wage": 140, "desc": "Treats injuries in the infirmary."},
	"teacher": {"name": "Teacher", "hire": 350, "wage": 80, "desc": "Runs Education classes in the classroom."},
	"psychologist": {"name": "Psychologist", "hire": 700, "wage": 150, "desc": "Runs Anger Management and Substance Abuse therapy in the classroom."},
	"chaplain": {"name": "Chaplain", "hire": 300, "wage": 70, "desc": "Runs Faith & Counselling in the chapel. Hope is contagious."},
	"foreman": {"name": "Workshop Foreman", "hire": 400, "wage": 90, "desc": "Runs Trade Training in the workshop and keeps an eye on the tools."},
}
const GUARD_TIERS := [
	{"name": "Security Officer", "train": 0, "wage": 70, "power": 0.6, "gear": "Baton, radio"},
	{"name": "Correctional Officer", "train": 800, "wage": 95, "power": 1.0, "gear": "Taser, cuffs, pepper spray"},
	{"name": "Senior Officer", "train": 1600, "wage": 130, "power": 1.35, "gear": "Squad lead, body cam"},
	{"name": "First Responder", "train": 2600, "wage": 180, "power": 1.9, "gear": "Riot gear, beanbag shotgun, tear gas"},
	{"name": "Armed Guard", "train": 3200, "wage": 210, "power": 2.3, "gear": "Rifle, perimeter authority"},
]

# ---------------------------------------------------------------- REGIME (daily schedule, one per security level)
const REGIME_ACTS := {
	"sleep": {"name": "Sleep", "short": "Zz", "color": Color(0.16, 0.2, 0.42), "desc": "In cells, doors locked, lights out."},
	"lockup": {"name": "Lockup", "short": "Lk", "color": Color(0.38, 0.22, 0.24), "desc": "Locked in cells. Safe, but boring and frustrating."},
	"eat": {"name": "Eat", "short": "Ea", "color": Color(0.3, 0.62, 0.3), "desc": "Meal in the canteen (needs food stock and a cook for hot food)."},
	"shower": {"name": "Shower", "short": "Sh", "color": Color(0.25, 0.55, 0.8), "desc": "Wash up. Hygiene."},
	"work": {"name": "Work", "short": "Wk", "color": Color(0.72, 0.5, 0.25), "desc": "Workshop, laundry or kitchen jobs. Earns money, tools may go missing."},
	"yard": {"name": "Yard", "short": "Yd", "color": Color(0.45, 0.68, 0.32), "desc": "Outdoor exercise. Freedom and fun. Fence escapes happen here."},
	"free": {"name": "Free time", "short": "Fr", "color": Color(0.55, 0.5, 0.62), "desc": "Prisoners choose: common room, yard, showers, socialising."},
	"programs": {"name": "Programs", "short": "Pg", "color": Color(0.82, 0.72, 0.3), "desc": "Classes and therapy for enrolled prisoners (others get free time)."},
	"visits": {"name": "Visits", "short": "Vi", "color": Color(0.85, 0.45, 0.6), "desc": "Family visits (needs a visitation room). Contraband risk."},
}
const REGIME_ORDER := ["sleep", "lockup", "eat", "shower", "work", "yard", "free", "programs", "visits"]
const REGIME_PRESETS := {
	"standard": {"name": "Standard", "desc": "Balanced day: work mornings, yard afternoons.",
		"hours": ["sleep", "sleep", "sleep", "sleep", "sleep", "sleep", "shower", "eat", "work", "work", "work", "work", "eat", "yard", "yard", "free", "free", "eat", "free", "free", "free", "lockup", "sleep", "sleep"]},
	"strict": {"name": "Strict", "desc": "Long lockups, short yard. Few incidents, rising anger.",
		"hours": ["sleep", "sleep", "sleep", "sleep", "sleep", "sleep", "shower", "eat", "lockup", "work", "work", "lockup", "eat", "lockup", "yard", "lockup", "lockup", "eat", "lockup", "lockup", "lockup", "sleep", "sleep", "sleep"]},
	"rehab": {"name": "Rehabilitation", "desc": "Programs every day, more free time. Calmer, costs work income.",
		"hours": ["sleep", "sleep", "sleep", "sleep", "sleep", "sleep", "shower", "eat", "programs", "programs", "work", "work", "eat", "yard", "yard", "programs", "free", "eat", "visits", "free", "free", "lockup", "sleep", "sleep"]},
	"work": {"name": "Work camp", "desc": "Long shifts. Good money, tired and resentful inmates.",
		"hours": ["sleep", "sleep", "sleep", "sleep", "sleep", "sleep", "eat", "work", "work", "work", "work", "work", "eat", "work", "work", "work", "work", "eat", "yard", "free", "lockup", "sleep", "sleep", "sleep"]},
}

# ---------------------------------------------------------------- PROGRAMS
const PROGRAMS := {
	"education": {"name": "Education (GED)", "room": "classroom", "staff": "teacher", "hours": 10.0, "seat": "school_desk", "per_seat": 1, "reform": 25.0,
		"desc": "Reading, writing, a diploma. Hope and parole odds rise."},
	"trade": {"name": "Trade Training", "room": "workshop", "staff": "foreman", "hours": 12.0, "seat": "workbench", "per_seat": 2, "reform": 20.0,
		"desc": "A skill that pays outside. Trained inmates also earn 30% more in the workshop."},
	"anger": {"name": "Anger Management", "room": "classroom", "staff": "psychologist", "hours": 8.0, "seat": "school_desk", "per_seat": 1, "reform": 20.0,
		"desc": "For violent men. Passing permanently lowers aggression."},
	"substance": {"name": "Substance Abuse", "room": "classroom", "staff": "psychologist", "hours": 8.0, "seat": "school_desk", "per_seat": 1, "reform": 20.0,
		"desc": "For addicts. Cuts drug demand, and with it the smuggling."},
	"faith": {"name": "Faith & Counselling", "room": "chapel", "staff": "chaplain", "hours": 6.0, "seat": "bench", "per_seat": 3, "reform": 12.0,
		"desc": "Open to anyone. Raises hope and lowers anger; a gentle start for hard cases."},
}
const PROGRAM_ORDER := ["education", "trade", "anger", "substance", "faith"]
const PROGRAM_GRANT := 150      # state pays per program passed

# ---------------------------------------------------------------- POLICIES
const PUNISH := {
	"warning": {"name": "Warning", "desc": "A stern word. Little deterrence.", "anger": 1.0, "deter": 0.04, "abuse": 0.0},
	"privileges": {"name": "Lose privileges (24h)", "desc": "No TV, phone or commissary for a day.", "anger": 4.0, "deter": 0.12, "abuse": 0.0},
	"solitary_short": {"name": "Solitary (6h)", "desc": "Six hours alone. Solid deterrence.", "anger": 8.0, "deter": 0.22, "abuse": 0.15, "mins": 360.0},
	"solitary_long": {"name": "Solitary (24h)", "desc": "A full day in the hole. Strong deterrence, breeds hatred and depression.", "anger": 14.0, "deter": 0.36, "abuse": 0.5, "mins": 1440.0},
	"extend": {"name": "Extend sentence (+10 days)", "desc": "Time added. Kills hope; hopeless men have nothing to lose.", "anger": 9.0, "deter": 0.3, "abuse": 0.1, "days": 10.0},
}
const PUNISH_ORDER := ["warning", "privileges", "solitary_short", "solitary_long", "extend"]
const POLICY_GROUPS := ["Punishment", "Food & privileges", "Security", "Justice"]
const POLICIES := {
	"punish_fight": {"group": "Punishment", "name": "Fighting", "punish": true, "default": "solitary_short"},
	"punish_assault": {"group": "Punishment", "name": "Assaulting staff or the Warden", "punish": true, "default": "solitary_long"},
	"punish_contraband": {"group": "Punishment", "name": "Contraband found", "punish": true, "default": "privileges"},
	"punish_escape": {"group": "Punishment", "name": "Escape attempt / tunnel", "punish": true, "default": "extend"},
	"menu": {"group": "Food & privileges", "name": "Menu", "default": "standard", "options": {
		"basic": {"name": "Basic", "desc": "$0.70 a meal. Fills a stomach. Nobody is happy about it."},
		"standard": {"name": "Standard", "desc": "$1.50 a meal. Decent."},
		"good": {"name": "Good", "desc": "$2.60 a meal. Real food. Calmer, healthier, more hopeful inmates."}}},
	"tv": {"group": "Food & privileges", "name": "TV & games", "default": "on", "options": {
		"on": {"name": "Allowed", "desc": "Common room is fun. TVs draw power."},
		"off": {"name": "Banned", "desc": "Common rooms are dull. Boredom builds."}}},
	"phone": {"group": "Food & privileges", "name": "Phone calls", "default": "on", "options": {
		"on": {"name": "Allowed", "desc": "Payphones keep families close. Calls can arrange smuggling."},
		"monitored": {"name": "Monitored", "desc": "Calls are recorded ($0.50/inmate/day). Smuggling plans get caught."},
		"off": {"name": "Banned", "desc": "Family need falls fast."}}},
	"mail": {"group": "Food & privileges", "name": "Mail", "default": "open", "options": {
		"open": {"name": "Open", "desc": "Letters lift spirits. Drugs arrive soaked into paper."},
		"screened": {"name": "Screened", "desc": "Letters are photocopied ($0.40/inmate/day). No drugs."},
		"none": {"name": "Suspended", "desc": "No mail at all. Families feel far away."}}},
	"commissary": {"group": "Food & privileges", "name": "Commissary", "default": "on", "options": {
		"on": {"name": "Open", "desc": "Inmates buy snacks and soap: +$1.20/inmate/day and small comforts. Cash circulates."},
		"off": {"name": "Closed", "desc": "No shop. No income, no cash economy, some resentment."}}},
	"visits": {"group": "Security", "name": "Visits", "default": "contact", "options": {
		"contact": {"name": "Contact", "desc": "Hugs across the table. Big family boost, contraband passes hand to hand."},
		"glass": {"name": "Behind glass", "desc": "Phones through glass. Smaller boost, little smuggling."}}},
	"patdowns": {"group": "Security", "name": "Routine pat-downs", "default": "random", "options": {
		"none": {"name": "None", "desc": "Guards only search when ordered."},
		"random": {"name": "Random", "desc": "Guards pat down someone now and then."},
		"frequent": {"name": "Frequent", "desc": "Constant searches. Little contraband, lots of resentment."}}},
	"force": {"group": "Security", "name": "Use of force", "default": "standard", "options": {
		"minimal": {"name": "Minimal", "desc": "Talk first. Fights last longer; no abuse complaints."},
		"standard": {"name": "Standard", "desc": "By the book."},
		"heavy": {"name": "Heavy", "desc": "Fights end fast and hurt. Fear rises, so do abuse reports."}}},
	"intake_search": {"group": "Security", "name": "Intake strip search", "default": "on", "options": {
		"on": {"name": "Yes", "desc": "New arrivals are searched. Catches what they smuggle in. Humiliating."},
		"off": {"name": "No", "desc": "Faster, friendlier, leakier."}}},
	"solitary": {"group": "Justice", "name": "Solitary conditions", "default": "humane", "options": {
		"humane": {"name": "Humane", "desc": "Books, a light, an hour outside."},
		"harsh": {"name": "Harsh", "desc": "Dark and silent. Deterrence x1.5, depression and abuse reports x2."}}},
	"enrollment": {"group": "Justice", "name": "Program enrollment", "default": "auto", "options": {
		"auto": {"name": "Automatic", "desc": "Every inmate is enrolled in the programs his file says he needs."},
		"manual": {"name": "Manual", "desc": "You enroll inmates one by one (inspector panel)."}}},
	"parole": {"group": "Justice", "name": "Parole decisions", "default": "manual", "options": {
		"manual": {"name": "Warden decides", "desc": "Every hearing lands on your desk."},
		"lenient": {"name": "Board: lenient", "desc": "The board paroles most inmates. Crowding falls, reoffending rises."},
		"strict": {"name": "Board: strict", "desc": "Only the clearly reformed walk. Safer streets, fuller cells."}}},
}

# ---------------------------------------------------------------- PRISON MODES
const MODES := {
	"normal": {"name": "Normal", "desc": "Daily schedule runs as planned."},
	"lockdown": {"name": "Lockdown", "desc": "Everyone back to their cells, doors locked. Stops incidents, but anger builds and labor stops."},
	"shakedown": {"name": "Shakedown", "desc": "Guards tear through every cell hunting contraband and tunnels. Inmates hate it."},
	"evacuation": {"name": "Evacuation", "desc": "Everyone to the yard muster point. Use for fires and disasters. Escape risk is high."},
	"riot_response": {"name": "Riot Response", "desc": "Lethal force authorized. Guards hit much harder. The government is watching."},
	"curfew": {"name": "Curfew", "desc": "Free time cancelled, everyone in cells early. Mild anger, quiet nights."},
	"visitation": {"name": "Visitation Day", "desc": "Families visit. Big morale boost, but contraband slips in."},
}

# ---------------------------------------------------------------- RANDOM EVENTS (humor + chaos)
const FUNNY_EVENTS := [
	{"id": "pet", "text": "A guard found a ferret living in %s's cell. He has named it 'Parole'. Inmates are emotionally invested.", "mood": 4},
	{"id": "talent", "text": "An unauthorized talent show broke out in the canteen. %s's interpretive dance received a standing ovation.", "mood": 6},
	{"id": "foodfight", "text": "Food fight in the canteen! Nobody was hurt, but the mashed potatoes didn't make it.", "mood": 2, "dirt": true},
	{"id": "letter", "text": "%s received a letter from his mom. It was mostly about his posture. He cried anyway.", "mood": 2},
	{"id": "bird", "text": "A pigeon got stuck in the showers. Three inmates and one guard spent an hour trying to rescue it. Morale up.", "mood": 3},
	{"id": "chess", "text": "%s has beaten every inmate at chess and is now challenging the guards. Money is changing hands.", "mood": 2},
	{"id": "cake", "text": "Someone smuggled in a birthday cake for %s. No file inside. Surprisingly wholesome.", "mood": 3},
]

const ADVISOR_QUIPS := [
	"Deputy: \"Morale is low, Warden. Lower than the ceiling in Block C. And that ceiling is collapsing.\"",
	"Finance: \"We spent forty dollars on spoons. Where are the spoons, Warden?\"",
	"Deputy: \"The inmates are calling you 'The Accountant'. I don't think it's a compliment.\"",
	"Chief of Security: \"I'd tell you everything's under control, but I was raised not to lie.\"",
	"Deputy: \"The Representative called. He didn't say anything. He just breathed. Then hung up.\"",
]

# ---------------------------------------------------------------- HELPERS
func rand_from(arr: Array):
	return arr[randi() % arr.size()]

func crime_tier_for_day(day: int) -> int:
	if day < 4: return 0
	if day < 9: return 1
	if day < 16: return 2
	return 3
