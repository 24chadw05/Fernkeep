extends Node

# InteriorManager — furnishing the insides of buildings (from level 2 up).
# data/interiors.json lists six furnishings per room. Each costs gold and
# materials once and pays back for good, through one or more effects:
#   income      fraction added to this building's takings
#   comfort     happiness for whoever works or lives here
#   reputation  gained each new day
#   anything RecipeManager understands (productivity_bonus, …) works town-wide
# What a building has is kept on the building itself (PlacedBuilding.furnishings).

signal furnished(building: PlacedBuilding, item_id: String)

const MIN_LEVEL: int = 2
const LOCAL_KEYS: Array = ["income", "comfort", "reputation"]

var rooms: Dictionary = {}

func _ready() -> void:
	var f := FileAccess.open("res://data/interiors.json", FileAccess.READ)
	if f:
		var d = JSON.parse_string(f.get_as_text())
		if d is Dictionary:
			rooms = d
	if rooms.is_empty():
		push_error("[InteriorManager] data/interiors.json is missing or broken")
	TimeManager.new_day.connect(_on_new_day)

func has_room(b: PlacedBuilding) -> bool:
	return rooms.has(b.building_id) and not b.is_broken()

func can_enter(b: PlacedBuilding) -> bool:
	return has_room(b) and b.get_global_level() >= MIN_LEVEL

func get_room(b: PlacedBuilding) -> Dictionary:
	return rooms.get(b.building_id, {})

func get_items(b: PlacedBuilding) -> Array:
	return get_room(b).get("items", [])

func get_item(b: PlacedBuilding, item_id: String) -> Dictionary:
	for i in get_items(b):
		if i["id"] == item_id:
			return i
	return {}

func is_owned(b: PlacedBuilding, item_id: String) -> bool:
	return item_id in b.furnishings

# Why this can't be bought right now ("" = it can).
func blocker(b: PlacedBuilding, item_id: String) -> String:
	var item := get_item(b, item_id)
	if item.is_empty():
		return "Unknown furnishing"
	if is_owned(b, item_id):
		return "Already here"
	if b.get_global_level() < int(item.get("level", MIN_LEVEL)):
		return "Needs building level %d" % int(item.get("level", MIN_LEVEL))
	if not EconomyManager.can_afford(float(item.get("gold", 0))):
		return "Not enough gold"
	if not ResourceManager.can_afford_cost(item.get("resources", {})):
		return "Not enough materials"
	return ""

func buy(b: PlacedBuilding, item_id: String) -> bool:
	if blocker(b, item_id) != "":
		return false
	var item := get_item(b, item_id)
	if not EconomyManager.spend_gold(float(item.get("gold", 0)), "Furnishing: " + str(item["name"])):
		return false
	var cost: Dictionary = item.get("resources", {})
	for r in cost:
		ResourceManager.spend(r, float(cost[r]), str(item["name"]))
	b.furnishings.append(item_id)
	ProgressionManager.add_xp(15.0, "Furnishing")
	CitizenManager.calculate_city_happiness()
	furnished.emit(b, item_id)
	if b.furnishings.size() == get_items(b).size():
		ReputationManager.add_reputation(10.0, "%s is the talk of the vale" % b.get_display_name())
		SignalBus.show_notification.emit("%s is fully furnished!" % b.get_display_name())
	return true

func local_effect(b: PlacedBuilding, key: String) -> float:
	var total := 0.0
	for id in b.furnishings:
		total += float(get_item(b, id).get("effect", {}).get(key, 0.0))
	return total

func income_multiplier(b: PlacedBuilding) -> float:
	return 1.0 + local_effect(b, "income")

# Happiness a citizen gets from the rooms they live and work in.
func comfort_for(npc: NPC) -> float:
	var total := 0.0
	for id in [npc.house_building_id, npc.job_building_id]:
		if id != "":
			var b := BuildingManager.get_building_by_id(id)
			if b:
				total += local_effect(b, "comfort")
	return minf(total, 14.0)

# Town-wide effects from every furnished room. A second copy of the same
# furnishing elsewhere adds nothing, so a street of cottages can't stack one perk.
func town_effect(key: String) -> float:
	if key in LOCAL_KEYS:
		return 0.0
	var seen := {}
	var total := 0.0
	for b in BuildingManager.placed_buildings:
		for id in b.furnishings:
			var tag: String = b.building_id + "/" + str(id)
			if seen.has(tag):
				continue
			seen[tag] = true
			total += float(get_item(b, id).get("effect", {}).get(key, 0.0))
	return total

func describe(effect: Dictionary) -> String:
	var parts: PackedStringArray = []
	if effect.has("income"): parts.append("+%d%% takings here" % roundi(float(effect["income"]) * 100.0))
	if effect.has("comfort"): parts.append("+%d happiness for people here" % int(effect["comfort"]))
	if effect.has("reputation"): parts.append("+%s reputation a day" % str(effect["reputation"]))
	var town := RecipeManager.describe_effect(effect)
	if town != "": parts.append(town)
	return ", ".join(parts)

func _on_new_day(_d: int, _s: String, _y: int) -> void:
	var rep := 0.0
	for b in BuildingManager.placed_buildings:
		rep += local_effect(b, "reputation")
	if rep > 0.0:
		ReputationManager.add_reputation(minf(rep, 6.0), "Handsome interiors")
