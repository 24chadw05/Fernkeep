extends Node

# TutorialManager — the opening: the player founds the town themself, one
# building at a time, and each thing is explained as they do it.
#
# A step is done when the town shows it is done (there is a House, the camp has
# a worker), not when a particular button was pressed. So it doesn't matter in
# what order or by which route the player gets there, and if something is undone
# (the House is sold again) the guide simply steps back to it.
# TutorialOverlay draws the card, the one-line hint and the frame.
#
# It runs only for a true new game: not after prestige, and not for saves made
# before the tutorial existed. Progress is saved per slot.

# next:  the step is left by a button on the card, not by doing something
# build: the building this step asks for
# text may use {gold} {cost} {beds} … — filled in from the real data by facts().
const STEPS: Array = [
	{"id": "welcome", "title": "Welcome, founder", "next": true, "button": "Let's begin",
	 "text": "This is Fernkeep: an old Town Hall, one street, and a port that has seen better days. People will come if there is a home for them and work to do."},
	{"id": "open_build", "title": "Build something",
	 "text": "Everything starts in the Build menu: homes, work, roads and decorations. You have {gold} gold and {wood} wood to begin with."},
	{"id": "house", "title": "A place to live", "build": "house",
	 "text": "A House costs {cost} and has beds for {beds}. Everyone who lives there pays you a little every day.",
	 "hint": "House: {cost}. Beds for {beds}, who each pay you a little every day."},
	{"id": "camp", "title": "A Logging Camp", "build": "logging_camp",
	 "text": "It costs {cost}. A worker there cuts {output} a day, and most buildings and upgrades need wood.",
	 "hint": "Logging Camp: {cost}. A worker cuts {output} a day, for building and upgrades."},
	{"id": "road", "title": "Join it to the road",
	 "text": "People who cross the grass to get to work are unhappy about it. Dirt roads are free: run one from the street to the {loose}.",
	 "hint": "Drag from the street to the {loose}. Dirt roads are free."},
	{"id": "arrival", "title": "Someone at the gates",
	 "text": "A traveller would like to settle here. Welcome them in: they'll take a bed in your House, pay their way and be ready to work.",
	 "hint": "They will pay you a little every day, and can work. Welcome them in."},
	{"id": "work", "title": "Give them a job",
	 "text": "No wood is cut until someone works at the camp. Open Citizens and give {name} the job, for a daily wage.",
	 "hint": "Assign {name} to the Logging Camp. They work for a daily wage."},
	{"id": "tavern", "title": "A Tavern", "build": "tavern",
	 "text": "It costs {cost}. It brings in coin every day, far more with someone behind the bar, and its kitchen is where you'll cook for the town.",
	 "hint": "Tavern: {cost}. It earns coin every day, and later you'll cook here."},
	{"id": "payday", "title": "Waiting for sundown",
	 "text": "When the day ends, its takings are counted. They pay everyone's wages first, and what is left goes into your purse.",
	 "hint": "At sundown the day's takings pay the wages. What is left is yours."},
	{"id": "paid", "title": "Your first payday", "next": true, "button": "Good",
	 "text": "The town took {revenue} gold: {wages} for wages and {payout} for your purse, with rent and taxes on top. If takings ever fall short, your purse pays the wages.",
	 "hint": "Your first payday: {payout} gold after wages."},
	{"id": "done", "title": "Over to you", "next": true, "button": "Start playing",
	 "text": "Quests are open now, and pay gold and experience. {level} {tavern}",
	 "hint": "Quests are open now."},
]

# The first day waits in the afternoon until the Tavern stands, so payday can be
# explained when it comes, soon after, instead of slipping by while they build.
const HOLD_DAY_AT := 36.0

var active: bool = false
var step: int = 0
var books: Dictionary = {}       # the first payday's figures, for its card
var _achieved: Dictionary = {}   # step id → true, for steps the town can't show
var _helped: Dictionary = {}     # building id → {gold, wood}: what the neighbours have chipped in
var _acc := 0.0
var _gate := 0.0

signal step_changed(index: int)
signal finished()

func _ready() -> void:
	SignalBus.open_build_menu.connect(func(): _achieve("welcome"); _achieve("open_build"))
	EconomyManager.day_settled.connect(_on_day_settled)
	for s in [BuildingManager.building_placed, BuildingManager.building_removed, CitizenManager.citizen_arrived]:
		s.connect(func(_x): check.call_deferred())   # once everyone else has heard
	CitizenManager.citizen_assigned.connect(func(_n, _b): check.call_deferred())
	RoadManager.road_painted.connect(func(_c, _t): check.call_deferred())

func _process(delta: float) -> void:
	if not active or SaveManager.at_title:
		return
	if step < _index_of("payday") and blocker() == "":
		TimeManager.day_timer = minf(TimeManager.day_timer, HOLD_DAY_AT)
	# Some things change without a signal (a dismissal, a road lifted).
	_acc += delta
	if _acc >= 0.25:
		_acc = 0.0
		check()
	# Someone is always at the gates when the step needs them, even if the last
	# one was turned away.
	if id() == "arrival" and CitizenManager.get_pending_count() == 0:
		_gate += delta
		if _gate > 0.8:
			CitizenManager.spawn_arrival_now()
	else:
		_gate = 0.0

func _on_day_settled(revenue: float, wages: float, payout: float) -> void:
	if active and id() == "payday":
		books = {"revenue": revenue, "wages": wages, "payout": payout}
		_achieve("payday")

# ── where we are ──────────────────────────────────────────────────────────────

# A new town is founded with the guide already on duty, so that nothing (quests,
# conversations) starts up before it has begun. start() shows the first card.
func prepare() -> void:
	active = true
	step = 0
	books = {}
	_achieved.clear()
	_helped.clear()

func start() -> void:
	prepare()
	step_changed.emit(step)

func skip() -> void:
	if active:
		_finish()

func current() -> Dictionary:
	return STEPS[step] if active and step < STEPS.size() else {}

func id() -> String:
	return current().get("id", "")

# Called by the card's button on "next" steps.
func advance() -> void:
	_achieve(id())

func _achieve(step_id: String) -> void:
	if active:
		_achieved[step_id] = true
		check()

func is_done(step_id: String) -> bool:
	if _achieved.has(step_id):
		return true
	match step_id:
		"open_build": return BuildingManager.has_building_type("house")
		"house", "camp", "tavern": return BuildingManager.has_building_type(STEPS[_index_of(step_id)]["build"])
		"road": return _off_road().is_empty()
		"arrival": return not CitizenManager.citizens.is_empty()
		"work": return _camps().any(func(b): return not b.assigned_staff.is_empty())
	return false

# Home and work both need the street, or the walk between them crosses the grass.
# One of each will do.
func _off_road() -> Array:
	return ["house", "logging_camp"].filter(func(what):
		var built := BuildingManager.get_buildings_of_type(what)
		return not built.is_empty() and not built.any(MapManager.has_road_access))

func _camps() -> Array:
	return BuildingManager.get_buildings_of_type("logging_camp")

# The current step is the first that isn't done. From the first payday on there
# is no going back: by then they have seen all of it.
func check() -> void:
	if not active or SaveManager.at_title or QuestManager.hold:
		return
	var i := step if step >= _index_of("payday") else 0
	while i < STEPS.size() and is_done(STEPS[i].id):
		i += 1
	if i >= STEPS.size():
		_finish()
		return
	if i != step:
		step = i
		step_changed.emit(step)
	_lend_a_hand()

func _finish() -> void:
	active = false
	QuestManager._check_all()      # they were waiting for this
	finished.emit()

func _index_of(step_id: String) -> int:
	for i in STEPS.size():
		if STEPS[i].id == step_id:
			return i
	return -1

# ── what a step needs ─────────────────────────────────────────────────────────

# Every plot taken before the opening's buildings are up: the Town Hall has to
# grow first.
func needs_town_hall() -> bool:
	return current().has("build") and BuildingManager.get_non_town_hall_count() >= BuildingManager.get_building_slot_limit()

# Why this step's building can't be built yet, in words. "" means it can.
func blocker() -> String:
	return BuildingManager.get_build_blocker(current()["build"]) if current().has("build") else ""

# Spent the money on lamps? The neighbours make up what's missing, up to what
# each building costs in all. After that the days run on, and paydays do it.
func _lend_a_hand() -> void:
	if not current().has("build") or blocker() == "":
		return
	var what: String = "town_hall" if needs_town_hall() else current()["build"]
	var wants := {}
	if what == "town_hall":
		var hall: PlacedBuilding = BuildingManager.get_buildings_of_type(what)[0]
		var next := KitBuilding.next_step(hall)
		if next.is_empty():
			return
		wants = next.data.get("resource_cost", {}).duplicate()
		wants["gold"] = hall.get_upgrade_cost()
	else:
		var data := DataManager.get_building_level_data(what, 1, 1)
		wants = data.get("resource_cost", {}).duplicate()
		wants["gold"] = float(data.get("gold_cost", 0)) * QuestManager.get_cost_multiplier()
	var given: Dictionary = _helped.get_or_add(what, {})
	var gift := {}
	for r in wants:
		var have := EconomyManager.gold if r == "gold" else ResourceManager.get_amount(r)
		var n := minf(ceilf(float(wants[r]) - have), ceilf(float(wants[r])) - float(given.get(r, 0.0)))
		if n > 0.0:
			gift[r] = n
			given[r] = float(given.get(r, 0.0)) + n
	if gift.is_empty():
		return
	var said: Array = []
	for r in gift:
		if r == "gold":
			EconomyManager.add_gold(gift[r], "The neighbours")
			said.push_front("%d gold" % int(gift[r]))
		else:
			ResourceManager.add(r, gift[r], "The neighbours")
			said.append("%d %s" % [int(gift[r]), ResourceManager.get_item_label(r).to_lower()])
	SignalBus.show_notification_timed.emit("Your neighbours chip in %s for the %s." % [
		" and ".join(PackedStringArray(said)), DataManager.get_building(what).get("name", what)], 3.5)

# ── words ─────────────────────────────────────────────────────────────────────

func text_of(key: String) -> String:
	var t := str(current().get(key, ""))
	return t.format(facts()) if "{" in t else t

# Every figure the guide quotes, from the same data the game runs on.
func facts() -> Dictionary:
	var wages := roundf(books.get("wages", 0.0))
	var payout := roundf(books.get("payout", 0.0))
	var f := {"gold": UIKit.num(floorf(EconomyManager.gold)), "wood": UIKit.num(floorf(ResourceManager.get_amount("wood"))),
		"payout": UIKit.num(payout), "wages": UIKit.num(wages),
		"revenue": UIKit.num(wages + payout if payout > 0.0 else roundf(books.get("revenue", 0.0))),   # so the sum adds up
		"name": newcomer().first_name if newcomer() else "your citizen",
		"tavern": "Welcome more travellers as they come." if BuildingManager.get_buildings_of_type("tavern").any(func(b): return not b.assigned_staff.is_empty()) \
			else "Your Tavern wants a worker, so welcome the next traveller too.",
		"level": "Level 2 has brought foraging trips and the Tavern's kitchen." if ProgressionManager.player_level >= 2 \
			else "Level 2 will bring foraging trips and the Tavern's kitchen."}
	f["loose"] = " and the ".join(PackedStringArray(_off_road().map(func(what): return DataManager.get_building(what).get("name", what))))
	if current().has("build"):
		var data := DataManager.get_building_level_data(current()["build"], 1, 1)
		var bits: Array = ["%d gold" % ceili(float(data.get("gold_cost", 0)) * QuestManager.get_cost_multiplier())]
		for r in data.get("resource_cost", {}):
			bits.append("%d %s" % [int(data["resource_cost"][r]), ResourceManager.get_item_label(r).to_lower()])
		f["cost"] = " and ".join(PackedStringArray(bits))
		var beds := int(data.get("citizen_cap", 0))
		f["beds"] = "two" if beds == 2 else str(beds)
		for r in data.get("resource_production", {}):
			f["output"] = "%s %s" % [UIKit.amount(float(data["resource_production"][r])), ResourceManager.get_item_label(r).to_lower()]
	return f

# Whoever still needs a job, or else the first who came.
func newcomer() -> NPC:
	for c in CitizenManager.citizens:
		if not c.is_employed:
			return c
	return CitizenManager.citizens[0] if not CitizenManager.citizens.is_empty() else null

# ── save / load / reset ───────────────────────────────────────────────────────

func reset() -> void:
	active = false
	step = 0
	books = {}
	_achieved.clear()
	_helped.clear()
	finished.emit()

func to_dict() -> Dictionary:
	return {"active": active, "id": id(), "step": step, "achieved": _achieved.keys(), "helped": _helped.duplicate(true), "books": books}

# Saves from before the tutorial existed load with an empty dict: inactive.
func from_dict(data: Dictionary) -> void:
	active = bool(data.get("active", false))
	step = 0
	books = data.get("books", {})
	_achieved.clear()
	_helped.clear()
	if active and not data.has("id"):
		# From the older opening, which saved only a number. The town itself says
		# how far they got; its last two steps have nothing left to teach.
		var old := int(data.get("step", 0))
		if old > 0:
			_achieved["welcome"] = true
		active = old < 7
	elif active:
		for a in data.get("achieved", []):
			_achieved[str(a)] = true
		_helped = data.get("helped", {}).duplicate(true)
		step = _index_of(str(data["id"]))
		active = step >= 0       # a step this version doesn't know: let them play
		step = maxi(step, 0)
	if active:
		_resume.call_deferred()        # the overlay may not exist yet
	else:
		finished.emit()

func _resume() -> void:
	if active:
		check()
		step_changed.emit(step)
