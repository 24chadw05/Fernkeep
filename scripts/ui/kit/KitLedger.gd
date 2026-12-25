class_name KitLedger
extends RefCounted

# What the town earns and pays in a day, as things stand. Used by the Ledger and
# the Town Hall. A game day is 60 real seconds, so income-per-minute IS
# income-per-day.
#
# Careful: this recalculates city happiness, which emits city_happiness_updated.
# Never call it from a handler of that signal without a guard. Pass the happiness
# in when it's already known (the HUD does) and nothing is recalculated.

# What the season, potions and Renown do to everything the town earns.
static func mults_now() -> float:
	return RecipeManager.get_income_multiplier() * TimeManager.get_income_multiplier() * PrestigeManager.get_income_multiplier()

static func projection(happiness: float = -1.0) -> Dictionary:
	var mults := mults_now()
	var businesses: Array = []
	var houses: Array = []
	var total_revenue := 0.0
	var total_wages := 0.0
	var total_rent := 0.0
	for b in BuildingManager.placed_buildings:
		if not b.is_active:
			continue
		if b.building_id == "house":
			var rent: float = BuildingManager.get_live_income_per_minute(b) * mults
			for npc_id in b.assigned_residents:
				var npc = CitizenManager.get_citizen_by_id(npc_id)
				if npc:
					rent += npc.daily_payment
			houses.append({"b": b, "rent": rent})
			total_rent += rent
			continue
		var revenue: float = BuildingManager.get_live_income_per_minute(b) * mults
		var wages := 0.0
		for npc_id in b.assigned_staff:
			var npc = CitizenManager.get_citizen_by_id(npc_id)
			if npc:
				wages += npc.daily_wage
		total_wages += wages
		# Skip pure decor (no income, no staff)
		if revenue <= 0.0 and wages <= 0.0 and b.get_staff_slots() <= 0:
			continue
		businesses.append({"b": b, "revenue": revenue, "wages": wages})
		total_revenue += revenue

	if happiness < 0.0:
		happiness = CitizenManager.calculate_city_happiness()
	var baseline: float = EconomyManager.BASELINE_GOLD_PER_SECOND * 60.0 * (happiness / 100.0) * mults
	var groceries := 0.0
	if BuildingManager.has_building_type("market"):
		for c in CitizenManager.citizens:
			groceries += CitizenManager.get_daily_food_cost(c)
	var homeless := 0
	var jobless := 0
	for c in CitizenManager.citizens:
		if c.house_building_id == "":
			homeless += 1
		if not c.is_employed:
			jobless += 1
	return {
		"businesses": businesses, "houses": houses,
		"revenue": total_revenue, "wages": total_wages, "rent": total_rent,
		"baseline": baseline, "groceries": groceries, "homeless": homeless, "jobless": jobless,
		"income": total_revenue + total_rent + baseline + groceries, "happiness": happiness,
	}
