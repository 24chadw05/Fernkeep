class_name KitPeople
extends RefCounted

# Shared pieces for every screen that shows a citizen: how well they fit a job,
# their skills as chips, their finances, and a row offering a job.

static func fit(npc: NPC, building: PlacedBuilding) -> int:
	for pos in building.get_positions():
		if npc.good_skill in pos.get("good_skills", []):
			return 1
		if npc.good_skill in pos.get("bad_skills", []):
			return -1
	return 0

static func fit_chip(value: float) -> PanelContainer:
	if value > 0.0:
		return UIKit.chip("check", "Great fit", "green", "Their skill suits this work: happier, and better at it")
	if value < 0.0:
		return UIKit.chip("cross", "Poor fit", "red", "They dislike this work")
	return UIKit.chip("dot", "Fair fit", "plain", "Neither suited nor unsuited to this work")

static func skill_name(npc: NPC) -> String:
	return str(DataManager.get_citizen_skill(npc.good_skill).get("label", npc.good_skill.capitalize()))

static func flaw_name(npc: NPC) -> String:
	return str(DataManager.get_bad_skill(npc.bad_skill).get("label", npc.bad_skill.capitalize()))

static func wealth_name(npc: NPC) -> String:
	return str(DataManager.get_wealth_level(npc.wealth_level).get("label", "Unknown"))

static func skill_chips(npc: NPC) -> HFlowContainer:
	var f := UIKit.flow(8, 6)
	var good := DataManager.get_citizen_skill(npc.good_skill)
	var c := UIKit.chip("sparkle" if npc.is_special_skill else "check", skill_name(npc), "gold" if npc.is_special_skill else "green", str(good.get("description", "")))
	f.add_child(c)
	if npc.bad_skill != "":
		f.add_child(UIKit.chip("cross", flaw_name(npc), "red", str(DataManager.get_bad_skill(npc.bad_skill).get("description", ""))))
	return f

static func subtitle(npc: NPC) -> String:
	return "Age %d · %s" % [npc.age, wealth_name(npc)]

static func job_name(npc: NPC) -> String:
	if not npc.is_employed:
		return "Out of work"
	var b = BuildingManager.get_building_by_id(npc.job_building_id)
	return b.get_display_name() if b else "Unknown"

static func home_name(npc: NPC) -> String:
	if npc.house_building_id == "":
		return "No home"
	var b = BuildingManager.get_building_by_id(npc.house_building_id)
	return b.get_display_name() if b else "Unknown"

static func pay_word(npc: NPC) -> String:
	return "Rent" if npc.housing_type == "renter" else "Tax"

# What makes up their mood: [[text, value], …]
static func mood_parts(npc: NPC) -> Array:
	var p: Array = [["Contentment", 35.0]]
	if npc.job_fit_bonus != 0.0: p.append(["Suited to the work" if npc.job_fit_bonus > 0.0 else "Unsuited to the work", npc.job_fit_bonus])
	if npc.pay_happiness != 0.0: p.append(["Pay, against a fair wage", npc.pay_happiness])
	if npc.assigned_job == "": p.append(["Out of work", -10.0])
	if npc.house_building_id == "": p.append(["No home", -25.0])
	elif npc.housing_bonus != 0.0: p.append(["Comfort at home", npc.housing_bonus])
	if npc.amenity_bonus != 0.0: p.append(["Town amenities", npc.amenity_bonus])
	if npc.comfort_bonus != 0.0: p.append(["Savings and hobby", npc.comfort_bonus])
	if npc.needs_penalty != 0.0: p.append(["Went without yesterday", -npc.needs_penalty])
	if npc.flaw_penalty() != 0.0: p.append(["Temperament and housemates", -npc.flaw_penalty()])
	if npc.treat_days > 0: p.append(["Enjoyed a home-cooked meal", NPC.TREAT_BONUS])
	if npc.offroad_commute and npc.is_employed and npc.house_building_id != "":
		p.append(["Walks to work across the grass", -NPC.OFFROAD_PENALTY])
	return p

# Yesterday's purse, one line per cost; whatever they went without is in red.
static func ledger(npc: NPC, into: VBoxContainer) -> void:
	var l: Dictionary = npc.last_ledger
	if l.is_empty():
		into.add_child(UIKit.label("Nothing recorded yet. Check back tomorrow.", "Small", null, true))
		return
	var skipped: Array = l.get("skipped", [])
	var wage := float(l.get("income", 0))
	if wage > 0.0:
		into.add_child(UIKit.stat_row("Wage", "+" + UIKit.amount(wage), UIKit.GREEN))
	else:
		var why := "out of work"
		if npc.assigned_job == "guild_hall": why = "lives off a cut of each deal"
		elif l.get("employed", npc.is_employed): why = "your purse was empty"
		elif npc.is_employed: why = "hadn't started yet"
		into.add_child(UIKit.stat_row("Wage (%s)" % why, "0", UIKit.RED if why == "your purse was empty" else UIKit.MUTED))
	var spent := 0.0
	var lines: Array = []
	if npc.house_building_id != "":
		lines.append([pay_word(npc), "rent", "rent" if npc.housing_type == "renter" else "tax", "couldn't pay", 10])
	lines.append(["Food", "food", "food", "went hungry", 18])
	if npc.kids > 0: lines.append(["Children", "kids", "kids", "couldn't provide", 15])
	if not DataManager.get_hobby(npc.hobby).is_empty(): lines.append(["Hobby", "hobby", "hobby", "gave it up", 6])
	for e in lines:
		if e[1] in skipped:
			into.add_child(UIKit.stat_row("%s (%s)" % [e[0], e[3]], "−%d mood" % e[4], UIKit.RED))
		else:
			var v := float(l.get(e[2], 0))
			spent += v
			into.add_child(UIKit.stat_row(e[0], ("−" if v > 0.0 else "") + UIKit.amount(v)))
	into.add_child(HSeparator.new())
	var net := wage - spent
	into.add_child(UIKit.stat_row("Left over", UIKit.signed_amount(net), UIKit.GREEN if net >= 0.0 else UIKit.RED, "", "Strong"))

# A business offering this person work. Pressing the button calls on_assign(id).
static func job_row(npc: NPC, b: PlacedBuilding, on_assign: Callable) -> PanelContainer:
	var current := b.id == npc.job_building_id
	var card := UIKit.card("CardOn" if current else "")
	var row := UIKit.hbox(14)
	card.add_child(row)
	row.add_child(UIKit.thumb_box(UIKit.building_thumb(b.building_id, b.sprite_path), Vector2(82, 76)))
	var col := UIKit.vbox(5, BoxContainer.ALIGNMENT_CENTER)
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.add_child(UIKit.ellipsis(UIKit.label(b.get_display_name(), "H2")))
	var pay := maxf(npc.daily_wage, CitizenManager.get_fair_wage_at(npc, b) * CitizenManager.HIRE_WAGE_FRACTION)
	var chips := UIKit.flow(8, 6)
	chips.add_child(fit_chip(fit(npc, b)))
	if b.building_id == "guild_hall":
		chips.add_child(UIKit.chip("wage", "A cut of each deal", "gold", "The Taskmaster draws no wage"))
	else:
		chips.add_child(UIKit.chip("wage", "%s a day" % UIKit.amount(pay), "gold", "The wage they would ask here"))
	chips.add_child(UIKit.chip("people", "%d/%d" % [b.assigned_staff.size(), b.get_staff_slots()], "plain", "Workers"))
	col.add_child(chips)
	row.add_child(col)
	var btn: KitButton
	if current:
		btn = UIKit.button("Works here", "paper", Callable(), "", Vector2(160, 72))
		btn.block("%s already works here." % npc.first_name)
	elif not b.can_add_staff():
		btn = UIKit.button("Full", "paper", Callable(), "", Vector2(160, 72))
		btn.block("Every job here is taken.")
	else:
		btn = UIKit.button("Assign", "green", func(): on_assign.call(b.id), "", Vector2(160, 72))
	btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(btn)
	return card

# Every business, best offers first: open and well-suited, then open, then full.
static func workplaces(npc: NPC) -> Array:
	var out: Array = []
	for b in BuildingManager.get_all_buildings():
		if b.get_staff_slots() > 0:
			out.append(b)
	var score := func(b: PlacedBuilding) -> int:
		return (100 if b.id == npc.job_building_id else 0) + (10 if b.can_add_staff() else 0) + fit(npc, b)
	out.sort_custom(func(x, y): return score.call(x) > score.call(y))
	return out
