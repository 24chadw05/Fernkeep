extends Node

# AdventureManager — tavern quests. Travellers leave notices on the tavern wall;
# you pick one, take up to two townsfolk, and walk out into the vale.
# A quest is a run of encounters (data/adventures.json). Every encounter offers a
# few ways through: a way that suits a companion's trade is far likelier to work.
# Failing costs a heart. What you find goes in the satchel; you may turn back
# between encounters and keep it all, but running out of hearts loses half, and
# only finishing earns the reward on the notice.

signal board_changed()
signal adventure_finished(result: Dictionary)

const BOARD_SIZE: int = 3
const HEARTS: int = 2
const MAX_PARTY: int = 2
const SKILL_BONUS: float = 0.30
const REST_DAYS: int = 3

var data: Dictionary = {}
var board: Array = []              # posting ids
var completed: int = 0
var ready_in: int = 0              # days until the next outing
var tales: Array = []              # posting ids finished at least once

# the outing in progress: {"posting", "party", "hearts", "satchel", "steps", "at", "gold"}
var run: Dictionary = {}

func _ready() -> void:
	var f := FileAccess.open("res://data/adventures.json", FileAccess.READ)
	if f:
		var d = JSON.parse_string(f.get_as_text())
		if d is Dictionary:
			data = d
	if data.is_empty():
		push_error("[AdventureManager] data/adventures.json is missing or broken")
	TimeManager.new_day.connect(_on_new_day)

func _on_new_day(_d: int, _s: String, _y: int) -> void:
	ready_in = maxi(0, ready_in - 1)
	if BuildingManager.has_building_type("tavern"):
		roll_board()

func posting(id: String) -> Dictionary:
	return data.get("postings", {}).get(id, {})

func roll_board() -> void:
	var lvl := ProgressionManager.player_level
	var pool: Array = data.get("postings", {}).keys().filter(func(id): return int(posting(id).get("min_level", 1)) <= lvl)
	pool.shuffle()
	# tales not yet told come first
	pool.sort_custom(func(a, b): return int(a in tales) < int(b in tales))
	board = pool.slice(0, BOARD_SIZE)
	board_changed.emit()

func blocker() -> String:
	if not BuildingManager.has_building_type("tavern"):
		return "Build a tavern first"
	if ready_in > 0:
		return "Your people need %s of rest first" % UIKit.plural(ready_in, "day")
	return ""

func get_board() -> Array:
	if board.is_empty() and BuildingManager.has_building_type("tavern"):
		roll_board()
	return board

func start(id: String, party: Array) -> bool:
	# The board turns over each morning, but a notice already taken down to choose
	# companions for still counts.
	if blocker() != "" or posting(id).is_empty():
		return false
	var p := posting(id)
	var pool: Array = []
	for e in data.get("encounters", []):
		if p["place"] in e["places"]:
			pool.append(e)
	pool.shuffle()
	run = {"posting": id, "party": party.slice(0, MAX_PARTY), "hearts": HEARTS, "satchel": {}, "gold": 0.0,
		"steps": pool.slice(0, int(p.get("length", 3))), "at": 0}
	ready_in = REST_DAYS
	board.erase(id)
	board_changed.emit()
	return true

func encounter() -> Dictionary:
	if run.is_empty() or int(run["at"]) >= run["steps"].size():
		return {}
	return run["steps"][run["at"]]

# Who in the party can help with this choice (null = nobody).
func helper(choice: Dictionary) -> NPC:
	for npc in run.get("party", []):
		if npc.good_skill in choice.get("skills", []):
			return npc
	return null

func odds(choice: Dictionary) -> float:
	var o := float(choice.get("odds", 0.5)) - float(posting(run["posting"]).get("danger", 0)) * 0.05
	if helper(choice):
		o += SKILL_BONUS
	return clampf(o, 0.05, 0.97)

# Try a choice. Returns {"success", "text", "loot", "gold", "hearts", "over"}.
func choose(index: int) -> Dictionary:
	var c: Dictionary = encounter()["choices"][index]
	var ok := randf() < odds(c)
	var side: Dictionary = c["win"] if ok else c["lose"]
	var loot: Dictionary = side.get("loot", {})
	for r in loot:
		run["satchel"][r] = int(run["satchel"].get(r, 0)) + int(loot[r])
	run["gold"] += float(side.get("gold", 0))
	run["hearts"] = clampi(int(run["hearts"]) - int(side.get("hurt", 0 if ok else 1)) + int(side.get("heal", 0)), 0, HEARTS)
	run["at"] += 1
	var over: bool = run["hearts"] <= 0 or run["at"] >= run["steps"].size()
	return {"success": ok, "text": side.get("text", ""), "loot": loot, "gold": float(side.get("gold", 0)), "hearts": run["hearts"], "over": over}

# End the outing, however it went, and hand everything over.
func finish() -> Dictionary:
	if run.is_empty():
		return {}
	var p := posting(run["posting"])
	var beaten: bool = run["hearts"] <= 0
	var done: bool = not beaten and run["at"] >= run["steps"].size()
	var satchel: Dictionary = {}
	for r in run["satchel"]:
		var n: int = run["satchel"][r]
		n = int(ceil(n / 2.0)) if beaten else n
		if n > 0:
			satchel[r] = n
			ResourceManager.add(r, float(n), "Adventure")
	var gold := float(run["gold"]) * (0.5 if beaten else 1.0)
	var rep := 0.0
	if done:
		gold += float(p.get("gold", 0)) * (1.0 + 0.08 * (ProgressionManager.player_level - 1))
		rep = float(p.get("reputation", 0))
		completed += 1
		if not (run["posting"] in tales):
			tales.append(run["posting"])
		for r in p.get("loot", {}):
			satchel[r] = int(satchel.get(r, 0)) + int(p["loot"][r])
			ResourceManager.add(r, float(p["loot"][r]), "Adventure")
		ProgressionManager.add_xp(float(p.get("xp", 40)), "Tavern quest")
		for npc in run["party"]:
			npc.treat_days = maxi(npc.treat_days, 2)      # a good story lasts a while
	gold = roundf(gold)
	if gold > 0.0:
		EconomyManager.add_gold(gold, "Tavern quest")
	if rep > 0.0:
		ReputationManager.add_reputation(rep, str(p.get("title", "A tavern quest")))
	var out := {"done": done, "beaten": beaten, "gold": gold, "loot": satchel, "reputation": rep, "posting": run["posting"], "text": p.get("ending", "") if done else ""}
	run = {}
	adventure_finished.emit(out)
	return out

func reset() -> void:
	board.clear(); completed = 0; ready_in = 0; tales.clear(); run = {}
	board_changed.emit()

func to_dict() -> Dictionary:
	return {"board": board.duplicate(), "completed": completed, "ready_in": ready_in, "tales": tales.duplicate(), "run": _run_to_dict()}

# An outing survives the app being closed: people by id, encounters by number.
func _run_to_dict() -> Dictionary:
	if run.is_empty():
		return {}
	var out := run.duplicate(true)
	out["party"] = run["party"].map(func(npc): return npc.id)
	out["steps"] = run["steps"].map(func(e): return data["encounters"].find(e))
	return out

func _run_from_dict(d: Dictionary) -> Dictionary:
	if d.is_empty() or posting(str(d.get("posting", ""))).is_empty():
		return {}
	var all: Array = data.get("encounters", [])
	var satchel := {}
	for r in d.get("satchel", {}):
		satchel[r] = int(d["satchel"][r])
	return {"posting": str(d["posting"]), "hearts": int(d.get("hearts", HEARTS)), "gold": float(d.get("gold", 0.0)),
		"satchel": satchel, "at": int(d.get("at", 0)),
		"party": d.get("party", []).map(CitizenManager.get_citizen_by_id).filter(func(n): return n != null),
		"steps": d.get("steps", []).map(func(i): return int(i)).filter(func(i): return i >= 0 and i < all.size()).map(func(i): return all[i])}

func from_dict(d: Dictionary) -> void:
	board = d.get("board", []).filter(func(id): return not posting(id).is_empty())
	completed = int(d.get("completed", 0))
	ready_in = int(d.get("ready_in", 0))
	tales = d.get("tales", []).duplicate()
	run = _run_from_dict(d.get("run", {}))
	board_changed.emit()
