extends KitPanel

# Everyone in town on the left; the chosen person's life on the right.

var selected_npc: NPC = null
var _filter := "all"
var _choosing_job := false
var _tabs: Control
var _people: VBoxContainer
var _detail: VBoxContainer
var _detail_scroll: ScrollContainer

func _ready() -> void:
	make_window("Citizens", Vector2(1480, 940), "blue", "citizens")
	SignalBus.open_citizen_panel.connect(toggle)
	CitizenManager.citizen_arrived.connect(refresh_if_open)
	CitizenManager.citizen_assigned.connect(refresh_if_open)
	CitizenManager.housing_updated.connect(refresh_if_open)
	TimeManager.new_day.connect(func(_d, _s, _y): refresh_if_open(), CONNECT_DEFERRED)
	var row := UIKit.hbox(20)
	row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	win.body.add_child(row)
	var left := UIKit.vbox(10)
	left.custom_minimum_size = Vector2(440, 0)
	row.add_child(left)
	_tabs = UIKit.tabs([{"id": "all", "label": "All"}, {"id": "jobless", "label": "No work"}, {"id": "unhappy", "label": "Unhappy"}], "all",
		func(id): _filter = id; _build_list(); UIKit.stagger(_people))
	left.add_child(_tabs)
	_people = UIKit.scroll_list(left, 6)
	var right := UIKit.card("Well")
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(right)
	_detail = UIKit.scroll_list(right, 12)
	_detail_scroll = _detail.get_parent().get_parent()

func _refresh() -> void:
	if selected_npc and CitizenManager.get_citizen_by_id(selected_npc.id) == null:
		selected_npc = null
	if selected_npc == null and not CitizenManager.citizens.is_empty():
		selected_npc = CitizenManager.citizens[0]
		for c in CitizenManager.citizens:    # start with whoever needs you most
			if not c.is_employed:
				selected_npc = c
				_choosing_job = true
				break
	_build_list()
	_build_detail()

func _matches(npc: NPC) -> bool:
	match _filter:
		"jobless": return not npc.is_employed
		"unhappy": return npc.happiness < 50.0
	return true

func _build_list() -> void:
	UIKit.clear(_people)
	var shown := 0
	for npc: NPC in CitizenManager.citizens:
		npc.calculate_happiness()
		if not _matches(npc):
			continue
		shown += 1
		_people.add_child(_person_row(npc))
	if shown == 0:
		var text := "Nobody lives here yet."
		if not CitizenManager.citizens.is_empty():
			text = "Everyone has work." if _filter == "jobless" else "No one is unhappy. Well done."
		_people.add_child(UIKit.spacer(0, 30))
		_people.add_child(UIKit.centered(UIKit.label(text, "Body", UIKit.MUTED, true)))
	UIKit.touch_scroll(_people)

func _person_row(npc: NPC) -> Button:
	var b := KitButton.new()
	b.squash = 0.97
	b.theme_type_variation = "RowOn" if selected_npc and selected_npc.id == npc.id else "Row"
	b.custom_minimum_size = Vector2(0, 84)
	b.pressed.connect(_on_citizen_selected.bind(npc.id))
	var row := UIKit.hbox(12)
	row.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	row.offset_left = 14; row.offset_right = -18; row.offset_top = 6; row.offset_bottom = -9
	b.add_child(row)
	row.add_child(UIKit.portrait_frame(npc, 62))
	var col := UIKit.vbox(-2, BoxContainer.ALIGNMENT_CENTER)
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.add_child(UIKit.ellipsis(UIKit.label(npc.get_full_name(), "Strong")))
	col.add_child(UIKit.ellipsis(UIKit.label(KitPeople.job_name(npc), "Small", null if npc.is_employed else UIKit.AMBER)))
	row.add_child(col)
	row.add_child(UIKit.label("%d%%" % roundi(npc.happiness), "Num", UIKit.score_color(npc.happiness)))
	return b

func _on_citizen_selected(npc_id: String) -> void:
	_show_citizen(CitizenManager.get_citizen_by_id(npc_id))

func _show_citizen(npc: NPC) -> void:
	if npc == null:
		return
	selected_npc = npc
	_choosing_job = not npc.is_employed      # someone out of work: show the jobs going
	_build_list()
	_build_detail()
	_detail_scroll.scroll_vertical = 0
	UIKit.stagger(_detail)

func _build_detail() -> void:
	UIKit.clear(_detail)
	var npc := selected_npc
	if npc == null:
		_detail.add_child(UIKit.empty_state("citizens", "No citizens yet",
			"Travellers will come to your gates looking for a home. Give them a house and they'll stay.",
			UIKit.button("See who's waiting", "green", func(): close_panel(); SignalBus.open_arrivals_panel.emit())))
		return
	npc.calculate_happiness()
	_fill_detail(npc)
	UIKit.touch_scroll(_detail)

func _fill_detail(npc: NPC) -> void:
	var head := UIKit.hbox(18)
	head.add_child(UIKit.portrait_frame(npc, 124))
	var col := UIKit.vbox(6, BoxContainer.ALIGNMENT_CENTER)
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.add_child(UIKit.ellipsis(UIKit.label(npc.get_full_name(), "H1")))
	col.add_child(UIKit.label("%s · %s in town" % [KitPeople.subtitle(npc), UIKit.plural(npc.days_in_town, "day")], "Small"))
	col.add_child(KitPeople.skill_chips(npc))
	head.add_child(col)
	_detail.add_child(head)

	_detail.add_child(UIKit.section("Work and home"))
	_detail.add_child(_job_card(npc))
	if _choosing_job:
		for b in KitPeople.workplaces(npc):
			if b.id != npc.job_building_id:
				_detail.add_child(KitPeople.job_row(npc, b, _on_assign))
	_detail.add_child(_home_card(npc))

	var two := UIKit.hbox(14)
	two.add_child(_mood_card(npc))
	two.add_child(_purse_card(npc))
	_detail.add_child(two)

func _job_card(npc: NPC) -> PanelContainer:
	var card := UIKit.card()
	var row := UIKit.hbox(14)
	card.add_child(row)
	var b = BuildingManager.get_building_by_id(npc.job_building_id) if npc.is_employed else null
	if b:
		row.add_child(UIKit.thumb_box(UIKit.building_thumb(b.building_id, b.sprite_path), Vector2(82, 76)))
	else:
		row.add_child(UIKit.icon_rect("job", 60))
	var col := UIKit.vbox(5, BoxContainer.ALIGNMENT_CENTER)
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.add_child(UIKit.ellipsis(UIKit.label(KitPeople.job_name(npc), "H2")))
	if b:
		var chips := UIKit.flow(8, 6)
		chips.add_child(KitPeople.fit_chip(npc.job_fit_bonus))
		chips.add_child(UIKit.chip("wage", "%s a day" % UIKit.amount(npc.daily_wage), "gold"))
		col.add_child(chips)
	else:
		col.add_child(UIKit.label("Idle hands are unhappy hands.", "Small", null, true))
	row.add_child(col)
	if npc.is_employed:
		row.add_child(UIKit.button("Dismiss", "paper", _on_unassign, "", Vector2(130, 68)))
	row.add_child(UIKit.button("Hide jobs" if _choosing_job else ("Change" if npc.is_employed else "Find work"), "paper" if _choosing_job else "green",
		func(): _choosing_job = not _choosing_job; _build_detail(), "", Vector2(140, 68)))
	return card

func _home_card(npc: NPC) -> PanelContainer:
	var card := UIKit.card()
	var row := UIKit.hbox(14)
	card.add_child(row)
	var b = BuildingManager.get_building_by_id(npc.house_building_id) if npc.house_building_id != "" else null
	if b:
		row.add_child(UIKit.thumb_box(UIKit.building_thumb(b.building_id, b.sprite_path), Vector2(82, 66)))
	else:
		row.add_child(UIKit.icon_rect("house", 60))
	var col := UIKit.vbox(2, BoxContainer.ALIGNMENT_CENTER)
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.add_child(UIKit.ellipsis(UIKit.label(KitPeople.home_name(npc), "H2", null if b else UIKit.RED)))
	col.add_child(UIKit.label("Renter" if npc.housing_type == "renter" else "Owns their home", "Small"))
	row.add_child(col)
	row.add_child(UIKit.chip("gold", "%s %s a day" % [KitPeople.pay_word(npc), UIKit.amount(npc.daily_payment)], "gold"))
	return card

func _mood_card(npc: NPC) -> PanelContainer:
	var card := UIKit.card()
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var col := UIKit.vbox(5)
	card.add_child(col)
	col.add_child(UIKit.stat_row("Happiness", "%d%%" % roundi(npc.happiness), UIKit.score_color(npc.happiness), UIKit.mood(npc.happiness), "H2"))
	col.add_child(UIKit.progress(npc.happiness, 100.0, "green" if npc.happiness >= 70.0 else ("gold" if npc.happiness >= 45.0 else "red"), 20))
	for p in KitPeople.mood_parts(npc):
		col.add_child(UIKit.stat_row(p[0], UIKit.signed_amount(p[1]), UIKit.GREEN if p[1] >= 0.0 else UIKit.RED, "", "Small"))
	return card

func _purse_card(npc: NPC) -> PanelContainer:
	var card := UIKit.card()
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var col := UIKit.vbox(5)
	card.add_child(col)
	col.add_child(UIKit.stat_row("Savings", UIKit.num(npc.savings), UIKit.GOLD, "gold", "H2"))
	var hobby := DataManager.get_hobby(npc.hobby)
	var bits: Array = []
	if not hobby.is_empty():
		bits.append("Enjoys %s" % str(hobby.get("label", npc.hobby)).to_lower())
	if npc.kids > 0:
		bits.append(UIKit.plural(npc.kids, "child", "children"))
	if not bits.is_empty():
		col.add_child(UIKit.label(" · ".join(PackedStringArray(bits)), "Small", null, true))
	col.add_child(UIKit.section("Yesterday"))
	KitPeople.ledger(npc, col)
	return card

func _on_assign(building_id: String) -> void:
	if selected_npc and CitizenManager.assign_to_building(selected_npc.id, building_id):
		_choosing_job = false
		_refresh()

func _on_unassign() -> void:
	if selected_npc:
		CitizenManager.unassign_from_building(selected_npc.id)
		_refresh()
