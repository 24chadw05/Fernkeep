extends Node

const DEFAULT_RESOURCES: Dictionary = {
	"wood": 50.0,
	"stone": 30.0,
	"herbs": 0.0,
	"fish": 0.0,
	"grain": 0.0,
	"vegetables": 0.0,
	"enchanted_ore": 0.0,
	"rare_ingredients": 0.0,
}

var resources: Dictionary = DEFAULT_RESOURCES.duplicate()

# Central item registry — display name + icon for every resource in the game.
# Order here = display order in the inventory. Used by InventoryPanel,
# MarketPanel, and anything else that shows items.
const ITEM_INFO: Dictionary = {
	# Raw materials
	"wood":              {"label": "Wood",              "icon": "res://assets/items/wood.png"},
	"stone":             {"label": "Stone",             "icon": "res://assets/items/stone.png"},
	"enchanted_ore":     {"label": "Enchanted Ore",     "icon": "res://assets/items/enchanted_ore.png"},
	# Farm & forage
	"grain":             {"label": "Grain",             "icon": "res://assets/items/grain.png"},
	"vegetables":        {"label": "Vegetables",        "icon": "res://assets/items/vegetables.png"},
	"herbs":             {"label": "Herbs",             "icon": "res://assets/forage/herbs.png"},
	"mushroom":          {"label": "Mushrooms",         "icon": "res://assets/forage/mushroom.png"},
	"wild_honey":        {"label": "Wild Honey",        "icon": "res://assets/forage/wild_honey.png"},
	"basic_fruit":       {"label": "Fruit",             "icon": "res://assets/forage/basic_fruit.png"},
	"better_fruit":      {"label": "Orchard Fruit",     "icon": "res://assets/items/better_fruit.png"},
	"premium_fruit":     {"label": "Premium Fruit",     "icon": "res://assets/items/premium_fruit.png"},
	"seasonal_crops":    {"label": "Seasonal Crops",    "icon": "res://assets/items/seasonal_crops.png"},
	"rare_flowers":      {"label": "Rare Flowers",      "icon": "res://assets/forage/rare_flowers.png"},
	"rare_herbs":        {"label": "Rare Herbs",        "icon": "res://assets/items/rare_herbs.png"},
	# Fish
	"fish":              {"label": "Fish",              "icon": "res://assets/fishing/fish.png"},
	"river_fish":        {"label": "River Fish",        "icon": "res://assets/fishing/river_fish.png"},
	"lake_trout":        {"label": "Lake Trout",        "icon": "res://assets/fishing/lake_trout.png"},
	"legendary_fish":    {"label": "Legendary Fish",    "icon": "res://assets/fishing/legendary_fish.png"},
	# Pantry
	"water":             {"label": "Water",             "icon": "res://assets/items/water.png"},
	"boar_meat":         {"label": "Boar Meat",         "icon": "res://assets/items/boar_meat.png"},
	# Enchanted & legendary
	"enchanted_berries": {"label": "Enchanted Berries", "icon": "res://assets/forage/enchanted_berries.png"},
	"enchanted_mushroom":{"label": "Enchanted Mushroom","icon": "res://assets/forage/enchanted_mushroom.png"},
	"enchanted_crops":   {"label": "Enchanted Crops",   "icon": "res://assets/items/enchanted_crops.png"},
	"enchanted_fruit":   {"label": "Enchanted Fruit",   "icon": "res://assets/items/enchanted_fruit.png"},
	"legendary_herbs":   {"label": "Legendary Herbs",   "icon": "res://assets/items/legendary_herbs.png"},
	"rare_ingredients":  {"label": "Rare Ingredients",  "icon": "res://assets/items/rare_ingredients.png"},
}

func get_item_label(resource_id: String) -> String:
	return ITEM_INFO.get(resource_id, {}).get("label", resource_id.replace("_", " ").capitalize())

func get_item_icon_path(resource_id: String) -> String:
	return ITEM_INFO.get(resource_id, {}).get("icon", "")

# ── what is it for? ──────────────────────────────────────────────────────────

# What a good is used for, in short phrases, worked out from the game's own data
# so it can't go stale: ["Building and upgrades", "Cooking: Bread and Cheese",
# "Sells for about 7"]. Dishes and potions are named once their recipe is known.
func uses_of(resource_id: String) -> Array:
	var out: Array = []
	var recipes: Dictionary = DataManager.recipes
	_add_building_use(out, resource_id)
	_add_recipe_use(out, "Cooking", resource_id, recipes.get("dishes", {}), RecipeManager.unlocked_dishes)
	_add_recipe_use(out, "Potions", resource_id, recipes.get("potions", {}), RecipeManager.unlocked_potions)
	for type in RoadManager.ROAD_COSTS:
		if RoadManager.ROAD_COSTS[type].has(resource_id) or RoadManager.BRIDGE_COSTS[type].has(resource_id):
			out.append("Roads and bridges")
			break
	if _in_any_room(resource_id):
		out.append("Furnishing rooms")
	var fairs: Array = []
	for season in FestivalManager.FESTIVALS:
		var f: Dictionary = FestivalManager.FESTIVALS[season]
		if f["cost"].has(resource_id):
			fairs.append(str(f["name"]).trim_prefix("The "))
	if not fairs.is_empty():
		out.append("Festivals: %s" % ", ".join(PackedStringArray(fairs)))
	for q in QuestManager.active_quests:
		for o in DataManager.get_quest(str(q)).get("objectives", []):
			if o.get("type", "") == "gather" and str(o.get("ingredient", "")) == resource_id:
				out.append("Quest: %s" % DataManager.get_quest(str(q)).get("name", q))
	var worth := MarketManager.get_unit_sell_price(resource_id)
	if worth > 0.0:
		out.append("Sells for about %d" % maxi(1, roundi(worth)))
	return out

func _add_recipe_use(out: Array, what: String, resource_id: String, all: Dictionary, known: Array) -> void:
	var names: Array = []
	var later := false
	for id in all:
		if all[id] is Dictionary and all[id].get("ingredients", {}).has(resource_id):
			if id in known:
				# what they could make today comes first
				if what == "Cooking" and CookingManager._within_reach(all[id]):
					names.push_front(str(all[id].get("name", id)))
				else:
					names.append(str(all[id].get("name", id)))
			else:
				later = true
	if names.size() > 2 or ", ".join(PackedStringArray(names)).length() > 34:
		out.append("%s: %s" % [what, names[0]] + (" and %d more" % (names.size() - 1) if names.size() > 1 else ""))
	elif not names.is_empty():
		out.append("%s: %s" % [what, ", ".join(PackedStringArray(names))])
	elif later:
		out.append("%s: a recipe to find" % what)

# Names the buildings when only one or two are made with it.
func _add_building_use(out: Array, resource_id: String) -> void:
	var build: Array = []
	var upgrades := false
	var all: Dictionary = DataManager.buildings.get("buildings", {})
	for id in all:
		for t in all[id].get("tiers", []):
			for l in t.get("levels", []):
				if not l.get("resource_cost", {}).has(resource_id):
					continue
				if int(t.get("tier", 1)) == 1 and int(l.get("level", 1)) == 1:
					build.append(str(all[id].get("name", id)))
				else:
					upgrades = true
	if build.size() > 2:
		out.append("Building and upgrades")
	elif not build.is_empty():
		out.append("Building: %s" % " and ".join(PackedStringArray(build)))
	elif upgrades:
		out.append("Upgrading buildings")

func _in_any_room(resource_id: String) -> bool:
	for room in InteriorManager.rooms.values():
		if room is Dictionary:
			for item in room.get("items", []):
				if item.get("resources", {}).has(resource_id):
					return true
	return false

signal resource_changed(resource_id: String, new_amount: float)

func reset() -> void:
	resources = DEFAULT_RESOURCES.duplicate()
	for key in resources:
		emit_signal("resource_changed", key, resources[key])

func add(resource_id: String, amount: float, reason: String = "") -> void:
	if not resources.has(resource_id):
		resources[resource_id] = 0.0
	resources[resource_id] += amount
	emit_signal("resource_changed", resource_id, resources[resource_id])
	if reason != "":
		print("[ResourceManager] +%.2f %s — %s" % [amount, resource_id, reason])

func spend(resource_id: String, amount: float, reason: String = "") -> bool:
	if not can_afford(resource_id, amount):
		print("[ResourceManager] Cannot afford %.2f %s (have %.2f)" % [amount, resource_id, get_amount(resource_id)])
		return false
	resources[resource_id] -= amount
	emit_signal("resource_changed", resource_id, resources[resource_id])
	return true

func can_afford(resource_id: String, amount: float) -> bool:
	return resources.get(resource_id, 0.0) >= amount

func can_afford_cost(cost: Dictionary) -> bool:
	for resource_id in cost.keys():
		if not can_afford(resource_id, float(cost[resource_id])):
			return false
	return true

func spend_cost(cost: Dictionary, reason: String = "") -> bool:
	if not can_afford_cost(cost):
		return false
	for resource_id in cost.keys():
		spend(resource_id, float(cost[resource_id]), reason)
	return true

func get_amount(resource_id: String) -> float:
	return resources.get(resource_id, 0.0)

func get_display(resource_id: String) -> String:
	return str(get_amount(resource_id))

func to_dict() -> Dictionary:
	return resources.duplicate()

func from_dict(data: Dictionary) -> void:
	# Autoloads survive the scene reload that switches slots, so the stores have to
	# be wiped first — merging would carry the previous city's goods into this one.
	resources = DEFAULT_RESOURCES.duplicate()
	for key in data.keys():
		resources[key] = float(data[key])
	for key in resources:
		emit_signal("resource_changed", key, resources[key])
