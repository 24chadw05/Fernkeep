extends Node

# Prestige — the Phase-4 endgame reset. Once the town hall reaches Tier 3 the
# player can "found anew": the city wipes back to a fresh start, but they keep
# a permanent Renown bonus (a stacking income multiplier) and pick an alternate
# start scenario that reshapes the opening city.

const PRESTIGE_TOWN_HALL_LEVEL: int = 7   # global level 7 = Tier 3 reached
const RENOWN_INCOME_PER_POINT: float = 0.02  # each Renown point = +2% permanent income

# Alternate starts (GDD). Each reshapes the opening city and adds a signature perk.
const SCENARIOS: Dictionary = {
	"hamlet": {
		"name": "The Forgotten Hamlet",
		"blurb": "A humble start — a couple of crumbling houses and a dream.",
		"perk": {"arrival_chance_bonus": 0.10},
		"perk_text": "Word of mouth: newcomers arrive 10% faster.",
		"gold": 500.0,
		"resources": {"wood": 10.0},
		"buildings": ["house", "house"],
	},
	"ruined_castle": {
		"name": "The Ruined Castle",
		"blurb": "Old stone walls and a full coffer, but few homes still stand.",
		"perk": {"upgrade_discount": 0.12},
		"perk_text": "Old foundations: upgrades cost 12% less.",
		"gold": 1500.0,
		"resources": {"stone": 120.0, "wood": 40.0},
		"buildings": ["house"],
	},
	"dwarven_camp": {
		"name": "The Dwarven Mining Camp",
		"blurb": "Little gold, but a working mine and a mountain of ore.",
		"perk": {"mine_yield": 0.50, "productivity_bonus": 0.03},
		"perk_text": "Deep veins: mines yield half as much again, and everyone works a little harder.",
		"gold": 300.0,
		"resources": {"stone": 100.0, "enchanted_ore": 25.0},
		"buildings": ["mining_operation", "house"],
	},
	"elven_outpost": {
		"name": "The Elven Outpost",
		"blurb": "Nestled in the greenwood — rich in herbs, timber, and a farm.",
		"perk": {"rare_find_chance_bonus": 0.06, "wood_yield": 0.25, "farm_yield_bonus": 0.10},
		"perk_text": "Friends of the wood: rarer finds, fuller farms and better timber.",
		"gold": 400.0,
		"resources": {"wood": 80.0, "herbs": 50.0},
		"buildings": ["farm", "house", "house"],
	},
	"merchant_republic": {
		"name": "The Merchant Republic",
		"blurb": "Coin to spare and a market already trading on day one.",
		"perk": {"market_sell_bonus": 0.15, "income_bonus": 0.03},
		"perk_text": "Silver tongues: goods sell for 15% more.",
		"gold": 2500.0,
		"resources": {},
		"buildings": ["market", "house"],
	},
}

# Legacies: one is chosen every time the town is founded anew, and kept for good.
const LEGACIES: Dictionary = {
	"green_thumb":  {"name": "Green Thumb",      "text": "+15% farm output",              "perk": {"farm_yield_bonus": 0.15}},
	"open_road":    {"name": "The Open Road",    "text": "Newcomers arrive 15% faster",   "perk": {"arrival_chance_bonus": 0.15}},
	"good_name":    {"name": "A Good Name",      "text": "+15% reputation gained",        "perk": {"reputation_gain_bonus": 0.15}},
	"master_mason": {"name": "Master Masons",    "text": "Upgrades cost 8% less",         "perk": {"upgrade_discount": 0.08}},
	"old_songs":    {"name": "The Old Songs",    "text": "+5 town happiness",             "perk": {"city_happiness_bonus": 5.0}},
	"keen_eyes":    {"name": "Keen Eyes",        "text": "Rarer finds in the wild",       "perk": {"rare_find_chance_bonus": 0.05}},
	"steady_hands": {"name": "Steady Hands",     "text": "+6% staff productivity",        "perk": {"productivity_bonus": 0.06}},
	"long_memory":  {"name": "Long Memory",      "text": "+15% experience",               "perk": {"xp_gain_bonus": 0.15}},
}

var legacies: Array = []
var prestige_count: int = 0
var renown: float = 0.0
var start_scenario: String = "hamlet"

signal prestige_stats_changed()

# The permanent income multiplier all earnings are scaled by.
func get_income_multiplier() -> float:
	return 1.0 + renown * RENOWN_INCOME_PER_POINT

# The sum of a perk from the founding story and every legacy.
func perk(key: String) -> float:
	var total := float(SCENARIOS.get(start_scenario, {}).get("perk", {}).get(key, 0.0)) if prestige_count > 0 else 0.0
	for id in legacies:
		total += float(LEGACIES.get(id, {}).get("perk", {}).get(key, 0.0))
	return total

func available_legacies() -> Array:
	return LEGACIES.keys().filter(func(id): return not (id in legacies))

func can_prestige() -> bool:
	return ProgressionManager.town_hall_level >= PRESTIGE_TOWN_HALL_LEVEL

# Renown banked for founding anew right now — rewards a bigger, more developed city.
func renown_reward() -> float:
	# Decor is left out: a hundred hedges are not a hundred buildings.
	var buildings = BuildingManager.placed_buildings.filter(
		func(b): return b.get_data().get("category", "") != "decor").size()
	var reward = ProgressionManager.player_level * 1.0 \
		+ buildings * 2.0 \
		+ ProgressionManager.town_hall_level * 3.0 \
		+ CitizenManager.citizens.size() * 1.0
	return floorf(reward)

func get_scenario(scenario_id: String) -> Dictionary:
	return SCENARIOS.get(scenario_id, SCENARIOS["hamlet"])

# Bank the renown, remember the chosen start, then let GameManager wipe & rebuild.
func execute_prestige(scenario_id: String, legacy_id: String = "") -> void:
	if not SCENARIOS.has(scenario_id):
		scenario_id = "hamlet"
	renown += renown_reward()
	prestige_count += 1
	if LEGACIES.has(legacy_id) and not (legacy_id in legacies):
		legacies.append(legacy_id)
	start_scenario = scenario_id
	emit_signal("prestige_stats_changed")
	print("[Prestige] Founded anew (#%d) as '%s'. Renown now %.0f (+%.0f%% income)." % [
		prestige_count, scenario_id, renown, (get_income_multiplier() - 1.0) * 100.0
	])
	SignalBus.prestige_requested.emit()

# Only a brand-new game wipes prestige progress — prestiging itself keeps it.
func reset() -> void:
	prestige_count = 0
	legacies.clear()
	renown = 0.0
	start_scenario = "hamlet"
	emit_signal("prestige_stats_changed")

func to_dict() -> Dictionary:
	return {
		"prestige_count": prestige_count,
		"renown": renown,
		"legacies": legacies.duplicate(),
		"start_scenario": start_scenario,
	}

func from_dict(data: Dictionary) -> void:
	prestige_count = int(data.get("prestige_count", 0))
	renown = float(data.get("renown", 0.0))
	legacies = data.get("legacies", []).filter(func(id): return LEGACIES.has(id))
	start_scenario = str(data.get("start_scenario", "hamlet"))
	emit_signal("prestige_stats_changed")
