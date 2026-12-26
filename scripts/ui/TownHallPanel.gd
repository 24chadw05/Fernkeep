extends KitPanel

# The Town Hall: how the settlement is doing at a glance and what needs doing,
# the hall itself, the stores, and founding a town anew.

const TABS: Array = [
	{"id": "overview", "label": "The town", "icon": "town"},
	{"id": "hall", "label": "The hall", "icon": "build"},
	{"id": "stores", "label": "Stores", "icon": "chest"},
	{"id": "legacy", "label": "Legacy", "icon": "crown"},
]

var current_building: PlacedBuilding = null
var _tab := "overview"
var _tabs: Control
var _popup: ConfirmPopup = null
# _refresh recalculates city happiness, which EMITS city_happiness_updated, which
# we also listen to → guard against the re-entrant refresh loop.
var _refreshing := false

func _ready() -> void:
	make_window("Town Hall", Vector2(1240, 900), "violet", "town")
	SignalBus.open_town_hall_panel.connect(show_panel)
	_tabs = UIKit.tabs(TABS, _tab, _show_tab)
	win.header.add_child(_tabs)
	_popup = ConfirmPopup.new()
	add_child(_popup)
	# Keep it live while open
	TimeManager.new_day.connect(func(_d, _s, _y): refresh_if_open())
	ProgressionManager.level_up.connect(func(_l, _u): refresh_if_open())
	CitizenManager.city_happiness_updated.connect(func(_h): if not _refreshing: refresh_if_open())
	PrestigeManager.prestige_stats_changed.connect(refresh_if_open)
	BuildingManager.building_upgraded.connect(func(_b): refresh_if_open())

func show_panel(building: PlacedBuilding) -> void:
	current_building = building
	open_panel()

func _show_tab(id: String) -> void:
	_tab = id
	UIKit.set_tab(_tabs, id)
	_refresh()
	settle()
	win.scroller().scroll_vertical = 0
	UIKit.stagger(win.list())

func _refresh() -> void:
	if current_building == null or _refreshing:
		return
	_refreshing = true
	UIKit.clear(win.list(12))
	match _tab:
		"overview": _build_overview(win.list())
		"hall": _build_hall(win.list())
		"stores": _build_stores(win.list())
		"legacy": _build_legacy(win.list())
	_refreshing = false

# ── the town ─────────────────────────────────────────────────────────────────

func _build_overview(list: VBoxContainer) -> void:
	var p := KitLedger.projection()
	var hero := UIKit.hbox(14)
	list.add_child(hero)
	hero.add_child(_meter("level", "Level %d" % ProgressionManager.player_level, ProgressionManager.current_xp, ProgressionManager.xp_to_next_level,
		"%s / %s XP" % [UIKit.num(ProgressionManager.current_xp), UIKit.num(ProgressionManager.xp_to_next_level)], "gold"))
	hero.add_child(_meter(UIKit.mood(p.happiness), _mood_word(p.happiness), p.happiness, 100.0, "%d%% happy" % roundi(p.happiness), "green" if p.happiness >= 60.0 else ("gold" if p.happiness >= 40.0 else "red")))
	var next: float = ReputationManager.get_next_title_threshold()
	hero.add_child(_meter("reputation", ReputationManager.get_title(), ReputationManager.reputation, maxf(next, ReputationManager.reputation),
		"%s / %s" % [UIKit.num(ReputationManager.reputation), UIKit.num(next)] if next > 0.0 else UIKit.num(ReputationManager.reputation), "violet"))

	var tiles := UIKit.hbox(12)
	list.add_child(tiles)
	var beds: int = BuildingManager.get_total_housing_capacity()
	tiles.add_child(UIKit.stat("people", "%d/%d" % [CitizenManager.get_citizen_count(), BuildingManager.get_total_citizen_cap()], "Citizens"))
	tiles.add_child(UIKit.stat("bed", "%d/%d" % [CitizenManager.get_citizen_count() - p.homeless, beds], "Beds taken"))
	tiles.add_child(UIKit.stat("build", "%d/%d" % [BuildingManager.get_non_town_hall_count(), BuildingManager.get_building_slot_limit()], "Plots used"))
	var profit: float = p.income - p.wages
	tiles.add_child(UIKit.stat("gold", UIKit.signed(profit), "Profit a day", UIKit.GREEN if profit >= 0.0 else UIKit.RED))

	list.add_child(UIKit.section("Needs your attention"))
	var tasks := _tasks(p)
	if tasks.is_empty():
		list.add_child(UIKit.note("All is well. A good time to build something new.", "green", "check"))
	for t in tasks:
		var card := UIKit.card()
		var row := UIKit.hbox(14)
		card.add_child(row)
		row.add_child(UIKit.icon_rect(t[0], 44))
		var col := UIKit.vbox(0, BoxContainer.ALIGNMENT_CENTER)
		col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		col.add_child(UIKit.label(t[1], "H2"))
		col.add_child(UIKit.label(t[2], "Small", null, true))
		row.add_child(col)
		var b := UIKit.button(t[3], "green", t[4], "", Vector2(180, 66))
		b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(b)
		list.add_child(card)

# The things a mayor would want to know first: [icon, title, why, button, action]
func _tasks(p: Dictionary) -> Array:
	var out: Array = []
	var waiting: int = CitizenManager.get_pending_count()
	var beds: int = CitizenManager.get_available_housing_count()
	if p.homeless > 0:
		out.append(["house", "%s sleeping rough" % UIKit.plural(p.homeless, "citizen"), "They're miserable and pay no rent.", "Build homes", func(): get_node("../BuildMenu").show_tab("buildings")])
	if waiting > 0:
		out.append(["people", "%s at the gates" % UIKit.plural(waiting, "traveller"), ("There %s for them." % ("is a bed" if beds == 1 else "are beds")) if beds > 0 else "There's no bed free for them yet.", "Meet them", func(): SignalBus.open_arrivals_panel.emit()])
	if p.jobless > 0:
		out.append(["job", "%s out of work" % UIKit.plural(p.jobless, "citizen"), "Work makes them happier, and earns you more.", "Find work", func(): SignalBus.open_citizen_panel.emit()])
	var cut_off := 0
	for b in BuildingManager.placed_buildings:
		if b.building_id != "trade_port" and b.get_data().get("category", "") != "decor" and not MapManager.has_road_access(b):
			cut_off += 1
	if cut_off > 0:
		out.append(["road", "%s without a road" % UIKit.plural(cut_off, "building"), "People cross the grass to reach them, and hate it.", "Build roads", func(): get_node("../BuildMenu").show_tab("roads")])
	if UnlockManager.is_open("festival") and FestivalManager.can_host():
		out.append(["festival", UIKit.clean(FestivalManager.current_festival_name()), "You have everything you need to host it.", "Look", func(): SignalBus.open_festival_panel.emit()])
	return out

func _meter(icon: String, title: String, value: float, most: float, caption: String, tone: String) -> PanelContainer:
	var card := UIKit.card()
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var row := UIKit.hbox(14)
	card.add_child(row)
	row.add_child(UIKit.icon_rect(icon, 58))
	var col := UIKit.vbox(6, BoxContainer.ALIGNMENT_CENTER)
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.add_child(UIKit.ellipsis(UIKit.label(title, "H2")))
	col.add_child(UIKit.progress(value, most, tone, 28, caption))
	row.add_child(col)
	return card

func _mood_word(score: float) -> String:
	if score >= 90: return "Thriving"
	if score >= 75: return "Content"
	if score >= 50: return "Restless"
	if score >= 25: return "Unhappy"
	return "Furious"

# ── the hall ─────────────────────────────────────────────────────────────────

func _build_hall(list: VBoxContainer) -> void:
	var b := current_building
	var top := UIKit.hbox(18)
	list.add_child(top)
	top.add_child(UIKit.thumb_box(UIKit.building_thumb(b.building_id, b.sprite_path), Vector2(230, 200)))
	var col := UIKit.vbox(8, BoxContainer.ALIGNMENT_CENTER)
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.add_child(UIKit.label(b.get_display_name(), "H1"))
	col.add_child(KitBuilding.pips(b))
	var chips := UIKit.flow(8, 8)
	chips.add_child(UIKit.chip("people", "Up to %s" % UIKit.plural(BuildingManager.get_total_citizen_cap(), "citizen")))
	chips.add_child(UIKit.chip("build", UIKit.plural(BuildingManager.get_building_slot_limit(), "building plot"), "plain"))
	var extra: int = BuildingManager.get_expansion_points()
	if extra > 0:
		chips.add_child(UIKit.chip("star", "+%d from mastered buildings" % extra, "gold"))
	col.add_child(chips)
	col.add_child(UIKit.label(str(b.get_data().get("description", "")), "Small", null, true))
	if InteriorManager.can_enter(b):
		var inside := UIKit.button("Step inside", "gold", func(): SignalBus.open_interior.emit(b), "home", Vector2(240, 66))
		inside.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		col.add_child(inside)
	top.add_child(col)

	var step := KitBuilding.next_step(b)
	if step.is_empty():
		list.add_child(UIKit.note("Your Town Hall is as grand as it can be.", "green", "star"))
	else:
		list.add_child(UIKit.section("Next: %s" % KitBuilding.step_name(step.tier, step.level)))
		var card := UIKit.card()
		var row := UIKit.hbox(18)
		card.add_child(row)
		var info := UIKit.vbox(8, BoxContainer.ALIGNMENT_CENTER)
		info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		info.add_child(UIKit.label(str(step.data.get("reward", "")), "Strong", null, true))
		info.add_child(UIKit.cost_row(KitBuilding.next_cost(b), 72))
		row.add_child(info)
		var ready := BuildingManager.get_upgrade_blocker(b) == ""
		var up := UIKit.button("Upgrade", "green" if ready else "paper", _show_upgrade_popup, "arrow_up", Vector2(210, 88))
		up.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(up)
		list.add_child(card)

	if b.get_staff_slots() > 0:
		list.add_child(UIKit.section("Staff", "%d of %d" % [b.assigned_staff.size(), b.get_staff_slots()]))
		for id in b.assigned_staff:
			var npc = CitizenManager.get_citizen_by_id(id)
			if npc:
				var c := UIKit.card()
				var r := UIKit.hbox(14)
				c.add_child(r)
				r.add_child(UIKit.portrait_frame(npc, 64))
				r.add_child(UIKit.ellipsis(UIKit.label(npc.get_full_name(), "Strong")))
				r.add_child(UIKit.chip("wage", UIKit.amount(npc.daily_wage), "gold", "Wage a day"))
				list.add_child(c)
		list.add_child(UIKit.button("Manage staff", "paper", func(): SignalBus.open_building_inspector.emit(b), "people", Vector2(0, 70)))

func _show_upgrade_popup() -> void:
	var b := current_building
	if b == null:
		return
	var step := KitBuilding.next_step(b)
	if step.is_empty():
		return
	var rows := KitBuilding.upgrade_rows(b)
	var blocker := BuildingManager.get_upgrade_blocker(b)
	if blocker != "":
		rows.append({"type": "warn", "text": blocker})
	_popup.open("Town Hall: %s" % KitBuilding.step_name(step.tier, step.level), rows, "Upgrade", _execute_upgrade, "green" if blocker == "" else "paper")

func _execute_upgrade() -> void:
	if not current_building:
		return
	var blocker = BuildingManager.get_upgrade_blocker(current_building)
	if blocker != "":
		SignalBus.show_notification_timed.emit(blocker, 1.5)
		return
	if BuildingManager.upgrade_building(current_building.id):
		ProgressionManager.town_hall_level = current_building.get_global_level()
		SignalBus.show_notification.emit("Your Town Hall is now %s!" % KitBuilding.step_name(current_building.tier, current_building.level).to_lower())
		_refresh()
		settle()

# ── stores ───────────────────────────────────────────────────────────────────

func _build_stores(list: VBoxContainer) -> void:
	var makers: Dictionary = {}     # resource -> made per day
	for b in BuildingManager.placed_buildings:
		var prod: Dictionary = b.get_level_data().get("resource_production", {})
		for r in prod:
			makers[r] = float(makers.get(r, 0.0)) + float(prod[r]) * b.assigned_staff.size() * BuildingManager.get_yield_multiplier(b)
	var ids: Array = ["wood", "stone", "grain", "vegetables"]
	for r in ResourceManager.ITEM_INFO:
		if not (r in ids) and (ResourceManager.get_amount(r) >= 1.0 or makers.has(r)):
			ids.append(r)
	var worth := 0.0
	var g := UIKit.grid(2, 12, 10)
	for r in ids:
		var have := floorf(ResourceManager.get_amount(r))
		var each := MarketManager.get_current_value(r)
		worth += have * each
		var card := UIKit.card()
		card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var row := UIKit.hbox(14)
		card.add_child(row)
		row.add_child(UIKit.item_slot(r, -1, 64))
		var col := UIKit.vbox(-2, BoxContainer.ALIGNMENT_CENTER)
		col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		col.add_child(UIKit.ellipsis(UIKit.label(ResourceManager.get_item_label(r), "Strong")))
		col.add_child(UIKit.label(("+%s a day" % UIKit.amount(makers[r])) if makers.get(r, 0.0) > 0.0 else "worth %s each" % UIKit.amount(each), "Small", UIKit.GREEN if makers.get(r, 0.0) > 0.0 else UIKit.MUTED))
		row.add_child(col)
		row.add_child(UIKit.label(UIKit.num(have), "Num"))
		g.add_child(card)
	list.add_child(UIKit.section("In the stores", "worth about %s gold" % UIKit.num(worth)))
	list.add_child(g)

# ── legacy (prestige) ────────────────────────────────────────────────────────

func _build_legacy(list: VBoxContainer) -> void:
	var tiles := UIKit.hbox(12)
	list.add_child(tiles)
	tiles.add_child(UIKit.stat("crown", UIKit.num(PrestigeManager.renown), "Renown", UIKit.VIOLET))
	tiles.add_child(UIKit.stat("gold", "+%d%%" % roundi((PrestigeManager.get_income_multiplier() - 1.0) * 100.0), "Income, for ever", UIKit.GOLD))
	tiles.add_child(UIKit.stat("town", str(PrestigeManager.prestige_count), "Towns founded before"))
	if not PrestigeManager.legacies.is_empty():
		var kept := UIKit.flow(8, 8)
		for id in PrestigeManager.legacies:
			var l: Dictionary = PrestigeManager.LEGACIES.get(id, {})
			kept.add_child(UIKit.chip("star", "%s: %s" % [l.get("name", id), l.get("text", "")], "violet"))
		list.add_child(UIKit.section("Legacies you carry"))
		list.add_child(kept)
	var ready: bool = PrestigeManager.can_prestige()
	list.add_child(UIKit.section("Found a town anew"))
	list.add_child(UIKit.label("Leave this town to its people and begin again somewhere new. You start from nothing, but your renown goes with you and every town after earns more.", "Body", null, true))
	if ready:
		list.add_child(UIKit.note("Ready. Founding anew earns %s renown." % UIKit.num(PrestigeManager.renown_reward()), "violet", "star"))
		var open: Array = PrestigeManager.available_legacies()
		if not open.is_empty():
			if not (_legacy in open):
				_legacy = open[0]
			list.add_child(UIKit.section("Take one legacy with you", "yours in every town after"))
			var g := UIKit.grid(2, 10, 10)
			for id in open:
				var info: Dictionary = PrestigeManager.LEGACIES[id]
				var b := UIKit.button("%s\n%s" % [info["name"], info["text"]], "violet" if id == _legacy else "paper", func(): _legacy = id; _refresh(); settle(), "", Vector2(0, 92))
				UIKit.expand(b)
				g.add_child(b)
			list.add_child(g)
			list.add_child(UIKit.section("Then choose where to begin"))
		for id in PrestigeManager.SCENARIOS:
			list.add_child(_scenario(id))
	else:
		var card := UIKit.card()
		var col := UIKit.vbox(8)
		card.add_child(col)
		var now := current_building.get_global_level()
		var goal: int = PrestigeManager.PRESTIGE_TOWN_HALL_LEVEL
		col.add_child(UIKit.stat_row("Raise your Town Hall to Tier III", "%d of %d steps" % [mini(now, goal), goal], UIKit.INK, "lock", "Strong"))
		col.add_child(UIKit.progress(now, goal, "violet", 24))
		list.add_child(card)

var _legacy := ""

func _scenario(id: String) -> PanelContainer:
	var info: Dictionary = PrestigeManager.SCENARIOS[id]
	var card := UIKit.card()
	var row := UIKit.hbox(16)
	card.add_child(row)
	var col := UIKit.vbox(6, BoxContainer.ALIGNMENT_CENTER)
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.add_child(UIKit.label(str(info.get("name", id)), "H2"))
	col.add_child(UIKit.label(str(info.get("blurb", "")), "Small", null, true))
	var chips := UIKit.flow(8, 6)
	chips.add_child(UIKit.price(float(info.get("gold", 0))))
	var res: Dictionary = info.get("resources", {})
	for r in res:
		chips.add_child(UIKit.chip("item:" + r, UIKit.num(float(res[r])), "plain", ResourceManager.get_item_label(r)))
	if str(info.get("perk_text", "")) != "":
		chips.add_child(UIKit.chip("star", str(info["perk_text"]), "violet"))
	col.add_child(chips)
	row.add_child(col)
	var b := UIKit.button("Begin here", "violet", func(): _confirm_prestige(id), "", Vector2(180, 76))
	b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(b)
	return card

func _confirm_prestige(scenario_id: String) -> void:
	var info: Dictionary = PrestigeManager.get_scenario(scenario_id)
	var after: float = PrestigeManager.renown + PrestigeManager.renown_reward()
	_popup.open("Found anew: %s" % info.get("name", "a new beginning"), [
		{"type": "row", "label": "Renown", "old": UIKit.num(PrestigeManager.renown), "new": UIKit.num(after), "highlight": 1},
		{"type": "row", "label": "Income bonus, for ever", "old": "+%d%%" % roundi((PrestigeManager.get_income_multiplier() - 1.0) * 100.0), "new": "+%d%%" % roundi(after * PrestigeManager.RENOWN_INCOME_PER_POINT * 100.0), "highlight": 1},
		{"type": "unlock", "text": "Legacy: %s" % PrestigeManager.LEGACIES.get(_legacy, {}).get("name", "none left to take")},
		{"type": "warn", "text": "You leave behind all your gold, goods, buildings and citizens. This can't be undone."},
	], "Found anew", func(): PrestigeManager.execute_prestige(scenario_id, _legacy), "violet")
