extends Node

# UnlockManager — which parts of the game are open yet. A new town starts with
# the few things the opening walks through; the rest arrive a couple at a time
# over the first levels, each with a short lesson (LessonPanel, LessonBook).
#
# Three things are kept for every part of the game:
#   opened  it has come up in this town (the order it did so is the lesson order)
#   seen    its lesson has been read; carries over when a town is founded anew
#   used    its dock button has been tapped, so it no longer says "New"

signal feature_unlocked(id: String)
signal lesson_seen(id: String)

# level: the player level it opens at.
# guided: stays shut until the opening tutorial is finished or skipped.
# building: also needs one of these standing.
const FEATURES: Dictionary = {
	"quests":   {"level": 1, "guided": true},
	"forage":   {"level": 2},
	"kitchen":  {"level": 2, "building": "tavern"},
	"fish":     {"level": 3},
	"ledger":   {"level": 3},
	"festival": {"level": 4},
}

# Everything with a lesson, in the order to teach things that open together.
const LESSONS: Array = [
	"quests", "town_hall", "forage", "kitchen", "adventure", "decor",
	"fish", "ledger", "mining_operation", "farm", "festival",
	"market", "stall", "guild_hall", "trade_port", "magic_tower", "blacksmith", "caravan",
]
# Taught when they can first be built; buildings.json says when that is.
const BUILDINGS: Array = ["mining_operation", "farm", "market", "guild_hall", "magic_tower", "blacksmith"]
# Lessons that wait for a good moment are given by this level at the latest.
const LATEST_LEVEL: int = 5
const TRADE_PORT_TOWN_HALL: int = 4

var _opened: Dictionary = {}
var _seen: Dictionary = {}
var _used: Dictionary = {}
var _decorated := false        # the player has put up a decoration of their own
var _kitchen_slept_on := false # a day has gone by since the kitchen was explained
var _fresh := false            # founded, but the opening tutorial hasn't begun yet
var _queued := false

func _ready() -> void:
	ProgressionManager.level_up.connect(func(_l, _u): check_soon())
	TutorialManager.finished.connect(_on_tutorial_finished)
	TutorialManager.step_changed.connect(func(_i): _fresh = false)
	BuildingManager.building_placed.connect(_on_building_placed)
	BuildingManager.building_upgraded.connect(func(_b): check_soon())
	BuildingManager.building_removed.connect(func(_b): check_soon())
	CitizenManager.citizen_arrived.connect(func(_n): check_soon())
	CaravanManager.caravan_arrived.connect(func(_n, _d): check_soon())
	TimeManager.new_day.connect(func(_d, _s, _y): _on_new_day())

# ── is it open? ──────────────────────────────────────────────────────────────

func is_open(id: String) -> bool:
	if FEATURES.has(id):
		var f: Dictionary = FEATURES[id]
		if f.get("guided", false) and (TutorialManager.active or _fresh):
			return false
		if f.has("building") and not BuildingManager.has_building_type(f["building"]):
			return false
		return ProgressionManager.player_level >= int(f["level"])
	if id in BUILDINGS:
		return ProgressionManager.check_unlock_condition(DataManager.get_building(id).get("unlock", null))
	match id:
		"adventure": return BuildingManager.has_building_type("tavern")
		"stall": return BuildingManager.has_building_type("market")
		"caravan": return RecipeManager.get_best_tier("market") >= 2
	return true          # the Town Hall, decorations and the old port are always there

# The moment to teach it. Some things are open long before they matter.
func _is_due(id: String) -> bool:
	if TutorialManager.active or _fresh or not is_open(id):
		return false
	var late: bool = ProgressionManager.player_level >= LATEST_LEVEL
	match id:
		"town_hall": return late or ProgressionManager.town_hall_level >= 2 or BuildingManager.get_non_town_hall_count() >= BuildingManager.get_building_slot_limit()
		"decor": return late or _decorated
		"adventure": return late or _kitchen_slept_on
		"trade_port": return ProgressionManager.town_hall_level >= TRADE_PORT_TOWN_HALL or BuildingManager.has_working_trade_port()
		"caravan": return CaravanManager.active
	return true

# Every caller goes through here: the Town Hall's own level is only written down
# after the signal for its upgrade, and a town being loaded reports in pieces.
func check_soon() -> void:
	if _queued:
		return
	_queued = true
	_check.call_deferred()

func _check() -> void:
	_queued = false
	if SaveManager.at_title or not SaveManager.town_ready or QuestManager.hold:
		return
	for id in LESSONS:
		if not _opened.has(id) and _is_due(id):
			_opened[id] = true
			feature_unlocked.emit(id)

func _on_building_placed(b: PlacedBuilding) -> void:
	# a new town's own lamps and benches go up before it is ready
	if SaveManager.town_ready and not TutorialManager.active and b.get_data().get("category", "") == "decor":
		_decorated = true
	check_soon()

func _on_new_day() -> void:
	if _seen.has("kitchen"):
		_kitchen_slept_on = true
	check_soon()

func _on_tutorial_finished() -> void:
	# TutorialManager says "finished" when it is wiped too, for a town with nothing in it yet
	if BuildingManager.placed_buildings.is_empty():
		reset()
		return
	_fresh = false
	check_soon()

# ── lessons ──────────────────────────────────────────────────────────────────

func has_opened(id: String) -> bool:
	return _opened.has(id) or _seen.has(id)

# The next lesson owed, or "".
func next_lesson() -> String:
	for id in _opened:
		if not _seen.has(id):
			return id
	return ""

func mark_seen(id: String) -> void:
	if not _seen.has(id):
		_seen[id] = true
		lesson_seen.emit(id)

func seen_count() -> int:
	return _seen.size()

# ── the "New" tag ────────────────────────────────────────────────────────────

func is_new(id: String) -> bool:
	return _opened.has(id) and not _used.has(id) and is_open(id)

func mark_used(id: String) -> void:
	_used[id] = true

# ── save / load / reset ──────────────────────────────────────────────────────

# A new town. Someone founding anew has had the lessons, so those stay learned.
func reset() -> void:
	_opened.clear()
	_decorated = false
	_kitchen_slept_on = false
	_fresh = PrestigeManager.prestige_count == 0
	if _fresh:
		_seen.clear()
		_used.clear()
	check_soon()

func to_dict() -> Dictionary:
	return {"opened": _opened.keys(), "seen": _seen.keys(), "used": _used.keys(), "decorated": _decorated}

# Call last, once the rest of the town is in place. Saves from before lessons
# existed have no entry: whatever is open in them counts as known already.
func from_dict(data: Dictionary) -> void:
	_fresh = false
	_kitchen_slept_on = false
	_decorated = bool(data.get("decorated", false))
	_opened = _set_of(data.get("opened", []))
	_seen = _set_of(data.get("seen", []))
	_used = _set_of(data.get("used", []))
	if data.is_empty() and not TutorialManager.active:
		for id in LESSONS:
			if is_open(id):
				_opened[id] = true
				_seen[id] = true
				_used[id] = true
	check_soon()

func _set_of(ids: Array) -> Dictionary:
	var out := {}
	for id in ids:
		if str(id) in LESSONS:
			out[str(id)] = true
	return out
