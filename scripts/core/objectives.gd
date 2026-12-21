class_name Objectives
extends RefCounted
## Government directives: three goals at a time with a deadline and a reward. They give every day a direction.

const POOL := {
	"pop": {"w": 3.0, "days": 8, "money": 2000, "rating": 1.0},
	"programs": {"w": 2.0, "days": 8, "money": 1500, "rating": 2.0},
	"no_death": {"w": 2.0, "days": 7, "money": 1500, "rating": 1.5},
	"no_fight": {"w": 2.0, "days": 3, "money": 1000, "rating": 1.0},
	"classroom": {"w": 1.5, "days": 6, "money": 1000, "rating": 1.0},
	"cctv": {"w": 1.5, "days": 6, "money": 1200, "rating": 1.0},
	"food": {"w": 1.5, "days": 5, "money": 800, "rating": 0.5},
	"rating": {"w": 1.5, "days": 10, "money": 2500, "rating": 0.0},
	"no_escape": {"w": 1.5, "days": 10, "money": 1500, "rating": 1.0},
	"stress": {"w": 1.5, "days": 6, "money": 1000, "rating": 1.0},
	"cells": {"w": 2.0, "days": 10, "money": 3000, "rating": 1.0},
	"storage": {"w": 1.5, "days": 5, "money": 700, "rating": 0.5},
	"informant": {"w": 1.0, "days": 6, "money": 600, "rating": 0.5},
}

var active: Array = []       # {"id","start","due","base","target","streak"}
var done: int = 0
var failed: int = 0

func _cells() -> int:
	return Game.map.rooms_of_type("cell").size()

func _stress() -> float:
	var ps: Array = Game.prisoners.values().filter(func(p): return p.alive and not p.gone and not p.leftover)
	var s := 0.0
	for p in ps:
		s += p.stress()
	return s / maxf(1.0, ps.size())

func _new(id: String) -> Dictionary:
	var d: Dictionary = POOL[id]
	var o := {"id": id, "start": Game.day, "due": Game.day + int(d.days), "base": 0.0, "target": 1.0, "streak": 0}
	match id:
		"pop":
			o.base = 0.0
			o.target = float(Game.population() + 5)
		"programs":
			o.base = float(Game.stats.get("programs_passed", 0))
			o.target = 3.0
		"no_death":
			o.base = float(Game.stats.deaths)
			o.target = float(d.days)
		"no_fight":
			o.base = float(Game.stats.fights)
			o.target = float(d.days)
		"rating":
			o.target = maxf(75.0, roundf(Game.rating + 8.0))
		"no_escape":
			o.base = float(Game.stats.escapes)
			o.target = float(d.days)
		"stress":
			o.target = 28.0
		"cells":
			o.base = float(_cells())
			o.target = 6.0
		"food":
			o.target = 3.0
	return o

func text(o: Dictionary) -> String:
	match String(o.id):
		"pop": return "House %d inmates" % int(o.target)
		"programs": return "Graduate %d inmates from programs" % int(o.target)
		"no_death": return "%d days without a death" % int(o.target)
		"no_fight": return "%d days without a fight" % int(o.target)
		"classroom": return "Open a Classroom with a teacher"
		"cctv": return "Monitor your cameras from a Security Room"
		"food": return "Keep 2+ days of food in storage for 3 days"
		"rating": return "Reach a rating of %d" % int(o.target)
		"no_escape": return "%d days without an escape" % int(o.target)
		"stress": return "Bring average stress under %d" % int(o.target)
		"cells": return "Build %d more working cells" % int(o.target)
		"storage": return "Build a Storage room with shelves"
		"informant": return "Recruit an informant"
	return String(o.id)

func progress(o: Dictionary) -> float:
	## 0..1
	match String(o.id):
		"pop": return clampf(Game.population() / float(o.target), 0.0, 1.0)
		"programs": return clampf((float(Game.stats.get("programs_passed", 0)) - float(o.base)) / float(o.target), 0.0, 1.0)
		"no_death", "no_fight", "no_escape", "food": return clampf(float(o.streak) / float(o.target), 0.0, 1.0)
		"classroom":
			var ok := false
			for r in Game.map.rooms_of_type("classroom"):
				if Game.map.room_functional(r):
					ok = true
			return 1.0 if ok and not Game.staff_of("teacher").is_empty() else (0.5 if ok else 0.0)
		"cctv": return 1.0 if Brain.monitoring() else 0.0
		"rating": return clampf(Game.rating / float(o.target), 0.0, 1.0)
		"stress":
			var st := _stress()
			return 1.0 if st <= float(o.target) else clampf(1.0 - (st - float(o.target)) / 40.0, 0.0, 0.99)
		"cells":
			var built := 0
			for r in Game.map.rooms_of_type("cell"):
				if Game.map.room_functional(r):
					built += 1
			return clampf((built - float(o.base)) / float(o.target), 0.0, 1.0)
		"storage":
			for r in Game.map.rooms_of_type("storage"):
				if Game.map.room_functional(r):
					return 1.0
			return 0.0
		"informant":
			return 1.0 if Game.prisoners.values().any(func(p): return p.alive and not p.gone and p.informant) else 0.0
	return 0.0

func reward_text(o: Dictionary) -> String:
	var d: Dictionary = POOL[o.id]
	return "%s%s" % [UIKit.money(float(d.money)), ("  +%.1f rating" % float(d.rating)) if float(d.rating) > 0.0 else ""]

func daily() -> void:
	if Game.phase != "open":
		return
	for o in active.duplicate():
		match String(o.id):
			"no_death":
				o.streak = int(o.streak) + 1 if float(Game.stats.deaths) == float(o.base) else 0
				o.base = float(Game.stats.deaths)
			"no_fight":
				o.streak = int(o.streak) + 1 if float(Game.stats.fights) == float(o.base) else 0
				o.base = float(Game.stats.fights)
			"no_escape":
				o.streak = int(o.streak) + 1 if float(Game.stats.escapes) == float(o.base) else 0
				o.base = float(Game.stats.escapes)
			"food":
				o.streak = int(o.streak) + 1 if Game.logi.meals_stored(Game.map) >= Game.population() * 6 else 0
		if progress(o) >= 1.0:
			_complete(o)
		elif Game.day > int(o.due):
			active.erase(o)
			failed += 1
			Game.add_log("Directive missed: %s." % text(o), "warn")
	refill()

func check_now() -> void:
	## Instant goals (build something) complete as soon as they're met.
	for o in active.duplicate():
		if String(o.id) in ["classroom", "cctv", "storage", "informant", "pop", "programs", "rating", "cells", "stress"] and progress(o) >= 1.0:
			_complete(o)
	refill()

func _complete(o: Dictionary) -> void:
	active.erase(o)
	done += 1
	var d: Dictionary = POOL[o.id]
	Game.add_money(float(d.money), "gov")
	if float(d.rating) > 0.0:
		Game.change_rating(float(d.rating), "Directive met")
	Game.add_log("DIRECTIVE MET: %s. Reward %s." % [text(o), reward_text(o)], "good")
	Sfx.play("horn", -16.0)

func refill() -> void:
	if Game.phase != "open":
		return
	var tries := 0
	while active.size() < 3 and tries < 40:
		tries += 1
		var total := 0.0
		for id in POOL:
			total += float(POOL[id].w)
		var r := randf() * total
		var pick := ""
		for id in POOL:
			r -= float(POOL[id].w)
			if r <= 0.0:
				pick = id
				break
		if pick == "" or active.any(func(o): return o.id == pick):
			continue
		var o := _new(pick)
		if progress(o) >= 1.0:
			continue      # already satisfied: not a goal
		active.append(o)

func to_dict() -> Dictionary:
	return {"active": active, "done": done, "failed": failed}

func from_dict(d: Dictionary) -> void:
	active = Array(d.get("active", []))
	done = int(d.get("done", 0))
	failed = int(d.get("failed", 0))
