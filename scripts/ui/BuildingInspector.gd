extends Control

# The side panel for a building: how it's doing, who works or lives there, and
# what it could become. Upgrade and Sell stay put at the bottom; the rest scrolls.

const WIDTH := 540.0

var current_building: PlacedBuilding = null

var _popup: ConfirmPopup = null
var _box: Control
var _head: HBoxContainer
var _list: VBoxContainer
var _scroll: ScrollContainer
var _footer: HBoxContainer
var _hiring := false
var _tween: Tween

func _ready() -> void:
	visible = false
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	SignalBus.open_building_inspector.connect(show_building)
	SignalBus.close_all_panels.connect(_close)
	CitizenManager.citizen_assigned.connect(func(_n, _b): _refresh_if_visible())
	CitizenManager.housing_updated.connect(_refresh_if_visible)
	TimeManager.new_day.connect(func(_d, _s, _y): _refresh_if_visible(), CONNECT_DEFERRED)
	SignalBus.open_build_menu.connect(_place, CONNECT_DEFERRED)
	SignalBus.build_menu_closed.connect(_place)
	BuildingManager.building_upgraded.connect(func(_b): _refresh_if_visible())
	EconomyManager.gold_changed.connect(func(_g): _footer_if_visible())
	get_viewport().size_changed.connect(_place)

	_box = Control.new()
	_box.name = "Panel"
	_box.anchor_left = 1.0
	_box.anchor_right = 1.0
	_box.anchor_bottom = 1.0
	_box.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_box)
	var frame := Panel.new()
	frame.theme_type_variation = "WindowSmall"
	frame.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_box.add_child(frame)
	var col := UIKit.vbox(8)
	var m := UIKit.margin(col, 24, 26, 20, 24)
	m.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_box.add_child(m)
	_head = UIKit.hbox(14)
	col.add_child(_head)
	_list = UIKit.scroll_list(col, 10)
	_scroll = _list.get_parent().get_parent()
	_footer = UIKit.hbox(10)
	col.add_child(_footer)
	var x := UIKit.close_button(_close)
	x.anchor_left = 1.0; x.anchor_right = 1.0
	x.offset_left = -68; x.offset_right = 4; x.offset_top = -4; x.offset_bottom = 68
	_box.add_child(x)

	_popup = ConfirmPopup.new()
	add_child(_popup)
	_place()

func _place() -> void:
	var ins: Vector4 = UIManager.safe_insets()
	_box.offset_right = -10.0 - ins.z
	_box.offset_left = _box.offset_right - WIDTH
	# On phones the panel takes the full height; otherwise it hangs below the HUD.
	_box.offset_top = ins.y + (10.0 if UIManager.is_compact() else 104.0)
	_box.offset_bottom = -10.0 - ins.w * 0.5
	var drawer := get_node_or_null("../BuildMenu")
	if drawer and drawer.visible:      # sit above it, clear of its cards and ✕
		_box.offset_bottom = -drawer.covered_height() - 30.0

func _close() -> void:
	if not visible:
		return
	if _tween:
		_tween.kill()
	_tween = create_tween()
	_tween.tween_property(self, "position:x", WIDTH + 140.0, 0.14).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)
	_tween.tween_callback(func(): visible = false; position.x = 0.0)

# Never while a finger is on one of its buttons: that press would be lost.
var _refreshing := false
func _refresh_if_visible() -> void:
	if not visible or _refreshing:
		return
	_refreshing = true
	await KitButton.let_go(self)
	_refreshing = false
	if visible and current_building:
		_populate(current_building)

var _footing := false
func _footer_if_visible() -> void:
	if not visible or _footing:
		return
	_footing = true
	await KitButton.let_go(self)
	_footing = false
	if visible and current_building:
		_build_footer()

func show_building(building: PlacedBuilding) -> void:
	if current_building != building:
		_hiring = false
	current_building = building
	_populate(building)
	_scroll.scroll_vertical = 0
	if _tween:
		_tween.kill()
	if not visible:
		position.x = WIDTH + 140.0
	visible = true
	_tween = create_tween()
	_tween.tween_property(self, "position:x", 0.0, 0.22).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)

# ── contents ─────────────────────────────────────────────────────────────────

func _populate(b: PlacedBuilding) -> void:
	var decor: bool = b.get_data().get("category", "") == "decor"
	var keep := _scroll.scroll_vertical
	UIKit.clear(_head)
	UIKit.clear(_list)

	_head.add_child(UIKit.thumb_box(UIKit.building_thumb(b.building_id, b.sprite_path), Vector2(124, 104), b.is_broken()))
	var title := UIKit.vbox(2, BoxContainer.ALIGNMENT_CENTER)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var n := UIKit.label(b.get_display_name(), "H1", null, true)
	n.add_theme_font_size_override("font_size", 27)
	n.max_lines_visible = 2
	title.add_child(n)
	if b.is_broken():
		title.add_child(UIKit.label("In ruins", "Small", UIKit.RED))
	elif not decor:
		title.add_child(KitBuilding.pips(b))
	_head.add_child(title)
	_head.add_child(UIKit.spacer(34, 1))

	if b.is_broken():
		_list.add_child(UIKit.note("Run down and shut. Repair it and it will open for trade.", "amber", "warn"))
	elif not decor and b.building_id != "trade_port" and not MapManager.has_road_access(b):
		_list.add_child(UIKit.note("No road to the door. People cross the grass to get here, and commuters hate it.", "amber", "warn"))
	var about := str(b.get_data().get("description", ""))
	if decor and about != "":
		_list.add_child(UIKit.label(about, "Body", null, true))

	if not decor and not b.is_broken():
		_build_stats(b)
		_build_inside(b)
		_build_tavern(b)
		_build_production(b)
		if b.building_id == "house":
			_build_residents(b)
		elif b.get_staff_slots() > 0:
			_build_staff(b)
	_build_footer()
	UIKit.touch_scroll(_list)
	if keep > 0:
		await get_tree().process_frame
		_scroll.scroll_vertical = keep

func _build_stats(b: PlacedBuilding) -> void:
	var g := UIKit.grid(2, 10, 8)
	_list.add_child(g)
	var daily := _calc_daily_income(b)
	var tip := "After wages" if b.building_id != "house" else "Rent and tax included"
	g.add_child(_tile("gold", UIKit.signed(daily), "a day, all told", UIKit.GREEN if daily >= 0.0 else UIKit.RED, tip))
	if b.get_staff_slots() > 0:
		var prod := BuildingManager.get_productivity(b)
		g.add_child(_tile("job", "%d%%" % roundi(prod * 100.0), "productivity", UIKit.score_color(prod * 70.0),
			"Fuller and happier staff earn more. Base income is %s a day." % UIKit.amount(b.get_income_per_minute())))
	else:
		g.add_child(_tile("house", "%d/%d" % [b.assigned_residents.size(), b.get_housing_capacity()], "beds taken") if b.building_id == "house"
			else _tile("gold", UIKit.amount(b.get_income_per_minute()), "passive income"))
	g.add_child(_tile("chest", UIKit.num(_calc_property_value(b)), "worth"))
	if b.building_id != "house":
		var pop := _calc_popularity(b)
		g.add_child(_tile("reputation", str(roundi(pop)), "popularity", UIKit.score_color(pop)))
	else:
		var rent := 0.0
		for id in b.assigned_residents:
			var npc = CitizenManager.get_citizen_by_id(id)
			if npc:
				rent += npc.daily_payment
		g.add_child(_tile("wage", UIKit.amount(rent), "rent a day", UIKit.GOLD))

func _tile(icon: String, value: String, caption: String, color: Color = UIKit.INK, tip: String = "") -> PanelContainer:
	var t := UIKit.stat(icon, value, caption, color)
	t.tooltip_text = tip
	var v: Label = t.get_meta("value")
	v.add_theme_font_size_override("font_size", 25)
	(t.get_child(0).get_child(0) as Control).custom_minimum_size = Vector2(38, 38)
	return t

func _build_production(b: PlacedBuilding) -> void:
	var production: Dictionary = b.get_level_data().get("resource_production", {})
	if production.is_empty():
		return
	var staff := b.assigned_staff.size()
	_list.add_child(UIKit.section("Brings in each day"))
	if staff == 0:
		_list.add_child(UIKit.note("Standing idle. Hire someone and it will start producing.", "amber", "warn"))
		return
	var card := UIKit.card()
	var col := UIKit.vbox(6)
	card.add_child(col)
	var mult := BuildingManager.get_yield_multiplier(b)
	for res_id in production:
		var per_day := float(production[res_id]) * staff * mult
		var row := UIKit.hbox(12)
		row.add_child(UIKit.item_slot(res_id, -1, 54))
		var l := UIKit.label(ResourceManager.get_item_label(res_id), "Strong")
		row.add_child(UIKit.ellipsis(l))
		row.add_child(UIKit.label("+" + UIKit.amount(per_day), "Num", UIKit.GREEN))
		row.add_child(UIKit.price(per_day * MarketManager.get_current_value(res_id), true, "≈ "))
		col.add_child(row)
	_list.add_child(card)

# ── through the door ─────────────────────────────────────────────────────────

func _build_inside(b: PlacedBuilding) -> void:
	if InteriorManager.get_room(b).is_empty():
		return
	if InteriorManager.can_enter(b):
		var total := InteriorManager.get_items(b).size()
		_list.add_child(UIKit.button("Step inside · %d of %d furnished" % [b.furnishings.size(), total], "gold",
			func(): SignalBus.open_interior.emit(b), "home", Vector2(0, 74)))
	else:
		_list.add_child(UIKit.note("Upgrade it once and you can step inside and furnish it.", "plain", "lock"))

# ── tavern extras ────────────────────────────────────────────────────────────

func _build_tavern(b: PlacedBuilding) -> void:
	if b.building_id != "tavern":
		return
	var menu := UIKit.button("Menu · %d of %d dishes" % [b.menu.size(), b.get_menu_slots()], "gold",
		func(): SignalBus.open_tavern_menu.emit(current_building), "food", Vector2(0, 74))
	_list.add_child(menu)
	_list.add_child(UIKit.button("Notice board", "blue", func(): SignalBus.open_adventure_panel.emit(), "quests", Vector2(0, 74)))
	if b.specialization != "":
		_list.add_child(UIKit.note(UIKit.clean(str(b.get_spec_info().get("blurb", "Specialised."))), "violet", "star"))
	elif b.can_specialize():
		_list.add_child(UIKit.section("Choose a speciality"))
		_list.add_child(UIKit.label("A one-time choice for a tavern at its peak. It costs %s gold and can't be undone." % UIKit.num(BuildingManager.SPECIALIZE_COST), "Small", null, true))
		for spec_id in PlacedBuilding.SPECIALIZATIONS:
			var btn := UIKit.button(str(PlacedBuilding.SPECIALIZATIONS[spec_id]["label"]), "violet", _confirm_specialize.bind(spec_id), "", Vector2(0, 68))
			_list.add_child(btn)

func _confirm_specialize(spec_id: String) -> void:
	if not current_building:
		return
	var info: Dictionary = PlacedBuilding.SPECIALIZATIONS[spec_id]
	_popup.open("Open the %s" % info["label"], [
		{"type": "unlock", "text": info["blurb"]},
		{"type": "warn", "text": "This choice is permanent."},
		{"type": "cost", "cost": {"gold": BuildingManager.SPECIALIZE_COST}},
	], "Open it", func():
		if BuildingManager.specialize_tavern(current_building, spec_id):
			_populate(current_building))

# ── people ───────────────────────────────────────────────────────────────────

func _build_staff(b: PlacedBuilding) -> void:
	_list.add_child(UIKit.section("Staff", "%d of %d" % [b.assigned_staff.size(), b.get_staff_slots()]))
	for npc_id in b.assigned_staff:
		var npc = CitizenManager.get_citizen_by_id(npc_id)
		if npc:
			_list.add_child(_employee_card(npc))
	var open := b.get_staff_slots() - b.assigned_staff.size()
	if open <= 0:
		return
	var idle: Array = CitizenManager.get_unassigned_citizens()
	if not _hiring:
		var btn := UIKit.button("Hire · %s open" % UIKit.plural(open, "job"), "green", func(): _hiring = true; _populate(current_building), "plus", Vector2(0, 72))
		_list.add_child(btn)
		return
	if idle.is_empty():
		_list.add_child(UIKit.note("Everyone in town already has work. Welcome more travellers at the gates, or move someone from another job.", "plain"))
		return
	_list.add_child(UIKit.section("Looking for work"))
	idle.sort_custom(func(x, y): return KitPeople.fit(x, b) > KitPeople.fit(y, b))
	for npc in idle:
		var card := UIKit.card()
		var row := UIKit.hbox(10)
		card.add_child(row)
		row.add_child(UIKit.portrait_frame(npc, 64))
		var col := UIKit.vbox(4, BoxContainer.ALIGNMENT_CENTER)
		col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		col.add_child(UIKit.ellipsis(UIKit.label(npc.get_full_name(), "Strong")))
		var chips := UIKit.flow(6, 4)
		chips.add_child(KitPeople.fit_chip(KitPeople.fit(npc, b)))
		col.add_child(chips)
		row.add_child(col)
		row.add_child(_info_button(npc))
		row.add_child(UIKit.button("Hire", "green", func():
			_hiring = CitizenManager.get_unassigned_citizens().size() > 1 and b.get_staff_slots() - b.assigned_staff.size() > 1
			CitizenManager.assign_to_building(npc.id, b.id)
			_refresh_if_visible(), "", Vector2(100, 66)))
		_list.add_child(card)

func _employee_card(npc: NPC) -> PanelContainer:
	npc.calculate_happiness()
	var card := UIKit.card()
	var box := UIKit.vbox(8)
	card.add_child(box)
	var top := UIKit.hbox(12)
	box.add_child(top)
	top.add_child(UIKit.portrait_frame(npc, 72))
	var col := UIKit.vbox(5, BoxContainer.ALIGNMENT_CENTER)
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.add_child(UIKit.ellipsis(UIKit.label(npc.get_full_name(), "Strong")))
	var chips := UIKit.flow(6, 5)
	chips.add_child(UIKit.chip(UIKit.mood(npc.happiness), "%d%%" % roundi(npc.happiness), UIKit.score_tone(npc.happiness), "Happiness"))
	chips.add_child(UIKit.chip("wage", UIKit.amount(npc.daily_wage), "gold", "Wage a day"))
	chips.add_child(KitPeople.fit_chip(npc.job_fit_bonus))
	col.add_child(chips)
	top.add_child(col)
	top.add_child(_info_button(npc))
	var acts := UIKit.hbox(8)
	box.add_child(acts)
	var up := UIKit.button("Raise", "gold", _show_raise_popup.bind(npc.id), "", Vector2(0, 62))
	if npc.daily_wage >= npc.base_daily_wage * 2.5:
		up.block("Already earning the most this job can pay.")
		up.tooltip_text = up.why
	acts.add_child(UIKit.expand(up))
	acts.add_child(UIKit.expand(UIKit.button("Move", "paper", func(): _on_reassign(npc.id), "", Vector2(0, 62))))
	acts.add_child(UIKit.expand(UIKit.button("Dismiss", "paper", func(): _on_fire(npc.id), "", Vector2(0, 62))))
	return card

# Opens the citizen's full profile.
func _info_button(npc: NPC) -> Button:
	var b := UIKit.disc_button(UIKit.glyph("info"), "paper", func(): SignalBus.open_character_profile.emit(npc), 58, 0.42)
	(b.get_child(0) as Control).modulate = UIKit.MUTED
	b.tooltip_text = "About %s" % npc.get_full_name()
	b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	return b

func _build_residents(b: PlacedBuilding) -> void:
	_list.add_child(UIKit.section("Living here", "%d of %d" % [b.assigned_residents.size(), b.get_housing_capacity()]))
	if b.assigned_residents.is_empty():
		_list.add_child(UIKit.note("Empty for now. Welcome a traveller at the gates and they'll move in.", "plain"))
	for npc_id in b.assigned_residents:
		var npc = CitizenManager.get_citizen_by_id(npc_id)
		if not npc:
			continue
		npc.calculate_happiness()
		var card := UIKit.card()
		var row := UIKit.hbox(12)
		card.add_child(row)
		row.add_child(UIKit.portrait_frame(npc, 68))
		var col := UIKit.vbox(5, BoxContainer.ALIGNMENT_CENTER)
		col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		col.add_child(UIKit.ellipsis(UIKit.label(npc.get_full_name(), "Strong")))
		var chips := UIKit.flow(6, 5)
		chips.add_child(UIKit.chip(UIKit.mood(npc.happiness), "%d%%" % roundi(npc.happiness), UIKit.score_tone(npc.happiness), "Happiness"))
		chips.add_child(UIKit.chip("gold", "%s %s" % [KitPeople.pay_word(npc), UIKit.amount(npc.daily_payment)], "gold", "Paid to you every day"))
		col.add_child(chips)
		row.add_child(col)
		row.add_child(_info_button(npc))
		_list.add_child(card)

func _on_fire(npc_id: String) -> void:
	var npc = CitizenManager.get_citizen_by_id(npc_id)
	CitizenManager.unassign_from_building(npc_id)
	if npc:
		SignalBus.show_notification.emit("%s has been let go." % npc.get_full_name())
	_refresh_if_visible()

func _on_reassign(npc_id: String) -> void:
	var npc = CitizenManager.get_citizen_by_id(npc_id)
	if npc:
		SignalBus.open_reassign_panel.emit(npc)

# ── footer: upgrade / sell ───────────────────────────────────────────────────

var _footer_key := ""

func _build_footer() -> void:
	var b := current_building
	if b == null:
		return
	var decor: bool = b.get_data().get("category", "") == "decor"
	var cost := {} if decor else KitBuilding.next_cost(b)
	var pay := KitBuilding.can_pay(cost)
	var key := "%s %s %s %s" % [b.id, b.get_global_level(), cost, pay]
	if key == _footer_key and _footer.get_child_count() > 0:
		return
	_footer_key = key
	UIKit.clear(_footer)
	# The coastal Trade Port belongs to the map: it can't be sold (or rebuilt).
	if not (b.building_id in ["trade_port", "town_hall"]):
		_footer.add_child(UIKit.button("Sell", "paper", _on_sell, "", Vector2(110, 80)))
	if cost.is_empty():
		if not decor:
			var done := UIKit.label("As fine as it can be", "Strong", UIKit.GREEN)
			done.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			_footer.add_child(UIKit.centered(done))
		return
	var up := UIKit.button("%s · %s" % ["Repair" if b.is_broken() else "Upgrade", UIKit.num(cost.gold)], "green" if pay else "paper",
		_show_upgrade_popup, "gold", Vector2(0, 80))
	_footer.add_child(UIKit.expand(up))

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
	_popup.open(
		("Repair the %s" % b.get_data().get("name", b.building_id)) if b.is_broken() else "%s: %s" % [b.get_display_name(), KitBuilding.step_name(step.tier, step.level)],
		rows, "Repair" if b.is_broken() else "Upgrade", _execute_upgrade, "green" if blocker == "" else "paper")

func _execute_upgrade() -> void:
	if not current_building:
		return
	var blocker = BuildingManager.get_upgrade_blocker(current_building)
	if blocker != "":
		SignalBus.show_notification_timed.emit(blocker, 1.5)
		return
	if BuildingManager.upgrade_building(current_building.id):
		_populate(current_building)
		UIKit.pop(_head, 1.05)
		SignalBus.show_notification.emit("%s is now %s!" % [current_building.get_display_name(), KitBuilding.step_name(current_building.tier, current_building.level).to_lower()])

func _show_raise_popup(npc_id: String) -> void:
	var npc = CitizenManager.get_citizen_by_id(npc_id)
	if not npc:
		return
	var cap = npc.base_daily_wage * 2.5
	if npc.daily_wage >= cap:
		return
	var new_wage = minf(npc.daily_wage * 1.1, cap)
	var fair_wage = CitizenManager.get_fair_wage(npc)
	# Project post-raise happiness (pay component changes, the rest stays)
	var new_pay_h = clamp((new_wage / fair_wage - 0.8) * 100.0, -20.0, 25.0)
	var proj_h = clamp(npc.calculate_happiness() - npc.pay_happiness + new_pay_h, 0.0, 100.0)
	# Work efficiency: income mult = 0.5 + (happiness / 100)
	var cur_eff = 0.5 + (npc.happiness / 100.0)
	var new_eff = 0.5 + (proj_h / 100.0)
	var rows: Array = [
		{"type": "row", "label": "Wage a day", "old": UIKit.amount(npc.daily_wage), "new": UIKit.amount(new_wage), "highlight": -1},
		{"type": "row", "label": "Happiness", "old": "%d%%" % roundi(npc.happiness), "new": "%d%%" % roundi(proj_h), "highlight": 1 if proj_h > npc.happiness else 0},
		{"type": "row", "label": "Work rate", "old": "%d%%" % roundi(cur_eff * 100.0), "new": "%d%%" % roundi(new_eff * 100.0), "highlight": 1 if new_eff > cur_eff else 0},
	]
	rows.append_array(_raise_unlocks(npc, new_wage))
	rows.append({"type": "note", "text": "Happy staff work harder, and better pay lets them afford more rent."})
	if new_wage >= cap:
		rows.append({"type": "warn", "text": "This is the most this job can pay."})
	_popup.open("A raise for %s" % npc.get_full_name(), rows, "Give the raise", func(): _execute_raise(npc_id, new_wage, fair_wage), "gold")

# What the extra money pays for: anything they went without yesterday that the
# new wage should cover (spending priority: rent → food → kids → hobby).
func _raise_unlocks(npc: NPC, new_wage: float) -> Array:
	var rows: Array = []
	var skipped: Array = npc.last_ledger.get("skipped", [])
	if skipped.is_empty():
		return rows
	var left := new_wage
	var rent := minf(npc.base_daily_payment, new_wage * CitizenManager.RENT_INCOME_CAP)
	var ok_rent := left >= rent
	if ok_rent: left -= rent
	var food := CitizenManager.get_daily_food_cost(npc)
	var ok_food := left >= food
	if ok_food: left -= food
	var kid := CitizenManager.KID_COST * npc.kids
	var ok_kids := left >= kid
	if npc.kids > 0 and ok_kids: left -= kid
	var hobby := DataManager.get_hobby(npc.hobby)
	var ok_hobby := not hobby.is_empty() and left >= float(hobby.get("daily_cost", 0.0))
	if "rent" in skipped and ok_rent:
		rows.append({"type": "unlock", "text": "They could pay %s again: %s a day back to you" % [KitPeople.pay_word(npc).to_lower(), UIKit.amount(rent)]})
	if "food" in skipped and ok_food:
		rows.append({"type": "unlock", "text": "They could afford food again (+18 happiness)"})
	if "kids" in skipped and npc.kids > 0 and ok_kids:
		rows.append({"type": "unlock", "text": "They could provide for their children again (+15 happiness)"})
	if "hobby" in skipped and ok_hobby:
		rows.append({"type": "unlock", "text": "They could take up %s again (+%d happiness)" % [str(hobby.get("label", npc.hobby)).to_lower(), 6 + int(hobby.get("happiness_bonus", 0))]})
	return rows

func _execute_raise(npc_id: String, new_wage: float, fair_wage: float) -> void:
	var npc = CitizenManager.get_citizen_by_id(npc_id)
	if not npc:
		return
	npc.daily_wage = new_wage
	npc.recalculate_pay_happiness(fair_wage)
	CitizenManager.update_daily_payment(npc)
	SignalBus.show_notification.emit("%s got a raise: %s gold a day, and %d%% happy." % [npc.get_full_name(), UIKit.amount(npc.daily_wage), roundi(npc.happiness)])
	if current_building:
		_populate(current_building)

func _on_sell() -> void:
	if not current_building:
		return
	var b := current_building
	# Refund 50 % of the T1-L1 build cost — upgrades are a sunk cost
	var refund := float(DataManager.get_building_level_data(b.building_id, 1, 1).get("gold_cost", 0)) * 0.5
	var rows: Array = [{"type": "note", "text": "You'll get %s gold back. Anything spent on upgrades is lost." % UIKit.num(refund)}]
	if not b.assigned_residents.is_empty():
		rows.append({"type": "warn", "text": "%s will lose their home." % UIKit.plural(b.assigned_residents.size(), "person", "people")})
	if not b.assigned_staff.is_empty():
		rows.append({"type": "warn", "text": "%s will lose their job." % UIKit.plural(b.assigned_staff.size(), "person", "people")})
	_popup.open("Sell the %s?" % b.get_display_name(), rows, "Sell for %s" % UIKit.num(refund), func(): _execute_sell(b, refund), "crimson")

func _execute_sell(b: PlacedBuilding, refund: float) -> void:
	EconomyManager.add_gold(refund, "Sold " + b.get_display_name())
	SignalBus.show_notification.emit("Sold %s for %.0f gold." % [b.get_display_name(), refund])
	BuildingManager.remove_building(b.id)
	current_building = null
	_close()

# ── calculations ─────────────────────────────────────────────────────────────

func _calc_property_value(building: PlacedBuilding) -> float:
	var base_cost = float(building.get_level_data().get("gold_cost", 100))
	# Rough cumulative investment across tiers
	var investment = base_cost * building.get_global_level()
	var tier_mult = 1.0 + (building.tier - 1) * 0.6
	# Occupied slots add value
	var max_slots: int
	var filled: int
	if building.building_id == "house":
		max_slots = building.get_housing_capacity()
		filled = building.assigned_residents.size()
		for npc_id in building.assigned_residents:   # wealthy residents add prestige
			var npc = CitizenManager.get_citizen_by_id(npc_id)
			if npc:
				investment += npc.wealth_level * 15.0
	else:
		max_slots = building.get_staff_slots()
		filled = building.assigned_staff.size()
	return investment * tier_mult * (1.0 + (float(filled) / max(max_slots, 1)) * 0.35)

func _calc_daily_income(building: PlacedBuilding) -> float:
	# A game-day is 60 real seconds = 1 real minute, so income/min == income/day
	var total = BuildingManager.get_live_income_per_minute(building) * KitLedger.mults_now()
	if building.building_id == "house":
		for npc_id in building.assigned_residents:
			var npc = CitizenManager.get_citizen_by_id(npc_id)
			if npc:
				total += npc.daily_payment
		return total
	for npc_id in building.assigned_staff:   # businesses: less the wages of staff here
		var npc = CitizenManager.get_citizen_by_id(npc_id)
		if npc:
			total -= npc.daily_wage
	return total

func _calc_popularity(building: PlacedBuilding) -> float:
	var score = 50.0
	var max_slots = building.get_staff_slots()
	if max_slots > 0:
		var filled = building.assigned_staff.size()
		score += (float(filled) / max_slots) * 20.0  # fully staffed = +20
		var total_happiness = 0.0
		for npc_id in building.assigned_staff:
			var npc = CitizenManager.get_citizen_by_id(npc_id)
			if npc:
				npc.calculate_happiness()
				total_happiness += npc.happiness
		if filled > 0:
			score += (total_happiness / filled / 100.0) * 20.0  # happy staff = +20
	score += (building.tier - 1) * 5.0  # T2: +5, T3: +10
	return clamp(score, 0.0, 100.0)
