extends Node

var player_level: int = 1
var current_xp: float = 0.0
var xp_to_next_level: float = 100.0

var town_hall_level: int = 1
var total_xp_earned: float = 0.0

# XP rewards
const XP_REWARDS = {
	"building_placed":    25.0,
	"decor_placed":        2.0,
	"building_upgraded":  15.0,
	"npc_arrived":        20.0,
	"quest_completed":    50.0,
	"day_survived":        5.0,
	"trade_completed":    10.0,   # market trades earn a share of this by value
	"dish_unlocked":      30.0,
	"season_completed":   75.0,
	"foraging_trip":      12.0,
	"fishing_trip":       12.0,
}

signal level_up(new_level: int, unlock: String)
signal xp_gained(amount: float, new_total: float)

func add_xp(amount: float, reason: String = "") -> void:
	amount *= RecipeManager.get_xp_multiplier()
	current_xp += amount
	total_xp_earned += amount
	emit_signal("xp_gained", amount, current_xp)
	if reason != "":
		print("[Progression] +%.0f XP — %s (%.0f/%.0f)" % [amount, reason, current_xp, xp_to_next_level])
	while current_xp >= xp_to_next_level:
		_level_up()

func _level_up() -> void:
	current_xp -= xp_to_next_level
	player_level += 1
	xp_to_next_level = _calculate_xp_for_level(player_level)
	var unlock := describe_unlocks(player_level)
	emit_signal("level_up", player_level, unlock)
	print("[Progression] Level up! Now level %d" % player_level)
	if unlock != "":
		print("[Progression] Unlocked: %s" % unlock)

# What reaching a level really opens, read from the same data that opens it:
# [{"id", "name", "icon" or "building", "text"}], the biggest news first.
const FEATURE_INFO: Dictionary = {
	"forage":   ["Foraging", "forage", "Gather food and herbs in the wild"],
	"kitchen":  ["The Kitchen", "kitchen", "Cook what your people ask for"],
	"fish":     ["Fishing", "../icons/fish", "Cast a line in the river or the lake"],
	"ledger":   ["The Ledger", "ledger", "See where your gold comes from"],
	"festival": ["Festivals", "festival", "Host one every season"],
}

func unlocks_at(level: int) -> Array:
	var out: Array = []
	for id in UnlockManager.FEATURES:
		var f: Dictionary = UnlockManager.FEATURES[id]
		if int(f["level"]) != level or not FEATURE_INFO.has(id):
			continue
		var text: String = FEATURE_INFO[id][2]
		var needs := ""
		if f.has("building") and not BuildingManager.has_building_type(f["building"]):
			needs = str(DataManager.get_building(f["building"]).get("name", f["building"]))
			text = "Once you have a %s" % needs
		out.append({"id": id, "name": FEATURE_INFO[id][0], "icon": FEATURE_INFO[id][1], "text": text, "needs": needs})
	var raise: Array = []
	for id in DataManager.buildings.get("buildings", {}):
		var data := DataManager.get_building(id)
		var unlock = data.get("unlock", null)
		if unlock is Dictionary and unlock.has("player_level"):
			var base := int(unlock["player_level"])
			if base == level and level > 1:
				out.append({"id": id, "name": data["name"], "building": id, "text": "You can build one"})
			elif unlock.has("count_per_5_levels") and level > base and (level - base) % 5 == 0:
				out.append({"id": id, "name": "Another %s" % data["name"], "building": id, "text": "You can build one more"})
		for t in data.get("tiers", []):
			var cond = t.get("unlock_condition", null)
			if int(t.get("tier", 1)) > 1 and cond is Dictionary and int(cond.get("player_level", 0)) == level:
				var tier: String = ["", "I", "II", "III"][int(t["tier"])]
				var text := "Can be raised to tier %s from level 3" % tier
				if cond.has("town_hall_tier"):
					text += ", with a tier %s Town Hall" % ["", "I", "II", "III"][int(cond["town_hall_tier"])]
				raise.append({"id": id, "name": "Tier %s %s" % [tier, data["name"]], "building": id, "text": text})
	# New places are only news to someone who already forages or fishes.
	for e in [[ForageManager.GROUNDS, "forage", "forage", "A new place to forage"], [FishingManager.WATERS, "fish", "../icons/fish", "New water to fish"]]:
		for id in e[0]:
			if int(e[0][id].get("min_level", 1)) == level and level > int(UnlockManager.FEATURES[e[1]]["level"]):
				out.append({"id": id, "name": e[0][id]["name"], "icon": e[2], "text": e[3]})
	out.append_array(raise)
	return out

# Buildings a Town Hall of this level (1 to 9, over all tiers) lets you build. The
# old port isn't one: it's there from the start, to be repaired whenever you like.
func town_hall_opens(level: int) -> Array:
	var out: Array = []
	for id in DataManager.buildings.get("buildings", {}):
		var unlock = DataManager.get_building(id).get("unlock", null)
		if id != "trade_port" and unlock is Dictionary and int(unlock.get("town_hall_level", 0)) == level:
			out.append(id)
	return out

func describe_unlocks(level: int) -> String:
	return ", ".join(PackedStringArray(unlocks_at(level).map(func(u): return u["name"])))

func _calculate_xp_for_level(level: int) -> float:
	# Each level requires more XP — exponential curve
	return 100.0 * pow(level, 1.5)

func reward_xp(event: String) -> void:
	var amount = XP_REWARDS.get(event, 0.0)
	if amount > 0:
		add_xp(amount, event)

func get_level_progress() -> float:
	return current_xp / xp_to_next_level

func get_display_string() -> String:
	return "Level %d (%.0f/%.0f XP)" % [player_level, current_xp, xp_to_next_level]

func check_unlock_condition(condition, building_id: String = "") -> bool:
	if condition == null:
		return true
	# String conditions — "default" or anything unrecognised = unlocked
	if condition is String:
		return true
	if condition is Dictionary:
		if condition.has("player_level") and player_level < int(condition["player_level"]):
			return false
		if condition.has("town_hall_level") and town_hall_level < int(condition["town_hall_level"]):
			return false
		if condition.has("town_hall_tier"):
			var th_tier = 0
			for b in BuildingManager.get_buildings_of_type("town_hall"):
				th_tier = max(th_tier, b.tier)
			if th_tier < int(condition["town_hall_tier"]):
				return false
		if condition.has("special_npc_skill"):
			for c in CitizenManager.citizens:
				if c.good_skill == condition["special_npc_skill"]:
					return true
			return false
		# Dynamic cap: 1 instance at the unlock level, +1 per 5 additional player levels
		if condition.has("count_per_5_levels") and building_id != "":
			var base_level  = int(condition.get("player_level", 1))
			var allowed     = 1 + int((player_level - base_level) / 5)
			if BuildingManager.get_count_of_type(building_id) >= allowed:
				return false
	return true
