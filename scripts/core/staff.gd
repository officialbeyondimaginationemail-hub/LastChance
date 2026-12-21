class_name Staff
extends Agent
## A staff member: restoration worker, guard, cook, janitor or doctor.

const QUIRKS := ["Reads the manual twice", "Hums off-key", "Always cold", "Collects bottle caps", "Suspiciously cheerful",
	"Hates Mondays", "Ex-wrestler", "Believes in ghosts", "Chews pens", "Talks to the plants", "Overly polite", "Naps standing up"]

var role := "guard"
var tier := 0                 # index into Data.GUARD_TIERS (guards only)
var wage := 70
var morale := 70.0
var loyalty := 60.0
var corruption := 0.1         # 0..1 risk of being turned by a gang
var quirk := ""
var activity := "idle"        # idle, patrol, respond, work, search, cook, clean, treat, escort, hostage, training
var task := {}                # current job (workers; cooks when hauling)
var carry := ""               # what this staff member is carrying (e.g. "crate")
var work_left := 0.0
var think_cd := 0.0
var cooldown := 0.0           # taser / action cooldown
var target_id := -1
var incident_id := -1
var post := -1                # room id this guard is deployed to (-1 = roaming)
var hostage := false
var turned := false           # corrupted by a gang (smuggles contraband)
var hired_day := 1
var training_until := 0.0     # absolute game minute
var dwell := 0.0              # minutes to stand still after reaching a patrol point
var searched_rooms: Array = []

static func generate(new_role: String, new_id: int, day: int) -> Staff:
	var s := Staff.new()
	s.id = new_id
	s.kind = "staff"
	s.role = new_role
	s.look = Agent.random_look()
	s.name = "%s %s" % [Data.rand_from(Data.FIRST_NAMES), Data.rand_from(Data.LAST_NAMES)]
	s.wage = Data.STAFF[new_role].wage
	s.morale = randf_range(55, 85)
	s.loyalty = randf_range(35, 80)
	s.corruption = randf_range(0.03, 0.45)
	s.quirk = Data.rand_from(QUIRKS)
	s.speed = randf_range(0.8, 1.0)
	s.hired_day = day
	if new_role == "guard":
		s.wage = Data.GUARD_TIERS[0].wage
	return s

func display_name() -> String:
	return name

func title() -> String:
	if role == "guard":
		return Data.GUARD_TIERS[tier].name
	return Data.STAFF[role].name

func power() -> float:
	## Combat / control strength. Only guards fight well.
	if role == "guard":
		return Data.GUARD_TIERS[tier].power * (0.6 + 0.4 * clampf(health / 100.0, 0.0, 1.0))
	return 0.2

func available() -> bool:
	return alive and not gone and not hostage and training_until <= Game.total_min and not on_strike()

func on_strike() -> bool:
	var until := float(Game.flags.get("strike_until", 0.0))
	return Game.total_min < until and Game.total_min > until - 720.0

func to_dict() -> Dictionary:
	var d := base_dict()
	d.merge({"role": role, "tier": tier, "wage": wage, "morale": morale, "loyalty": loyalty, "corruption": corruption,
		"quirk": quirk, "hostage": hostage, "hired_day": hired_day, "training_until": training_until, "turned": turned, "post": post})
	return d

static func from_dict(d: Dictionary) -> Staff:
	var s := Staff.new()
	s.base_from(d)
	s.role = d.role
	s.tier = int(d.tier)
	s.wage = int(d.wage)
	s.morale = float(d.morale)
	s.loyalty = float(d.loyalty)
	s.corruption = float(d.corruption)
	s.quirk = d.quirk
	s.hostage = bool(d.hostage)
	s.hired_day = int(d.hired_day)
	s.training_until = float(d.training_until)
	s.post = int(d.get("post", -1))
	s.turned = bool(d.get("turned", false))
	return s
