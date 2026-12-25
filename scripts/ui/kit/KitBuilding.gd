class_name KitBuilding
extends RefCounted

# Shared pieces for screens about a building: what an upgrade changes, and the
# "Tier 2 · Level 1" pips.

const TIER_NAMES := ["", "I", "II", "III"]

# {"tier", "level", "data"} of the next step up, or {} at the top.
static func next_step(b: PlacedBuilding) -> Dictionary:
	if b.is_broken():
		return {"tier": 1, "level": 1, "data": DataManager.get_building_level_data(b.building_id, 1, 1)}
	var level := b.level + 1
	var tier := b.tier
	if level > 3:
		level = 1
		tier += 1
	if tier > 3:
		return {}
	var data := DataManager.get_building_level_data(b.building_id, tier, level)
	return {} if data.is_empty() else {"tier": tier, "level": level, "data": data}

# Everything the next step costs, gold first.
static func next_cost(b: PlacedBuilding) -> Dictionary:
	var step := next_step(b)
	if step.is_empty():
		return {}
	var cost := {"gold": maxf(b.get_upgrade_cost(), 0.0)}
	var res: Dictionary = step.data.get("resource_cost", {})
	for r in res:
		cost[r] = float(res[r])
	return cost

static func can_pay(cost: Dictionary) -> bool:
	for r in cost:
		if (EconomyManager.gold if r == "gold" else ResourceManager.get_amount(r)) < float(cost[r]):
			return false
	return true

static func step_name(tier: int, level: int) -> String:
	return "Tier %s, level %d" % [TIER_NAMES[clampi(tier, 0, 3)], level]

# Rows for ConfirmPopup.
static func upgrade_rows(b: PlacedBuilding) -> Array:
	var step := next_step(b)
	if step.is_empty():
		return []
	var cur := b.get_level_data()
	var next: Dictionary = step.data
	var rows: Array = []
	var a := DataManager.get_base_income_per_minute(b.building_id, b.tier, b.level)
	var z := DataManager.get_base_income_per_minute(b.building_id, step.tier, step.level)
	if not b.is_broken() and (a > 0.0 or z > 0.0):
		rows.append({"type": "row", "label": "Base income a day", "old": UIKit.amount(a), "new": UIKit.amount(z), "highlight": 1 if z > a else 0})
	for e in [["staff_slots", "Jobs", 1], ["citizen_cap", "Citizens" if b.building_id == "town_hall" else "Beds", 1], ["building_slots", "Building plots", 1],
			["quest_slots", "Contracts", 1], ["potion_slots", "Potion slots", 1], ["headhunt_cost", "Headhunting fee", -1]]:
		var was := 0 if b.is_broken() else int(cur.get(e[0], 0))
		var now := int(next.get(e[0], 0))
		if was > 0 or now > 0:
			rows.append({"type": "row", "label": e[1], "old": str(was), "new": str(now), "highlight": 1 if (now - was) * int(e[2]) > 0 else 0})
	var reward := str(next.get("reward", ""))
	if reward != "":
		rows.append({"type": "unlock", "text": reward})
	rows.append({"type": "header", "text": "Cost"})
	rows.append({"type": "cost", "cost": next_cost(b)})
	return rows

# Three pips per tier, filled up to the current level.
static func pips(b: PlacedBuilding) -> HBoxContainer:
	var row := UIKit.hbox(5)
	row.add_child(UIKit.label("Tier %s" % TIER_NAMES[clampi(b.tier, 0, 3)], "Small"))
	row.add_child(UIKit.spacer(2, 1))
	for i in 3:
		var on := i < b.level
		row.add_child(UIKit.rect(UIKit.tex("diamond"), 20, Color.WHITE if on else Color(0.42, 0.36, 0.30, 0.35)))
	row.tooltip_text = step_name(b.tier, b.level)
	return row

# Buildings with a window of their own still have staff and upgrades: this opens
# the side panel that manages them.
static func manage_button(b: PlacedBuilding) -> Button:
	var open := b.get_staff_slots() - b.assigned_staff.size()
	var btn := UIKit.button("Staff and upgrades", "paper", func(): SignalBus.open_building_inspector.emit(b), "job", Vector2(0, 66))
	if open > 0:
		var badge := UIKit.attach_badge(btn, Vector2(6, -8))
		UIKit.set_badge(badge, open)
		btn.tooltip_text = "%s to fill" % UIKit.plural(open, "job")
	return btn
