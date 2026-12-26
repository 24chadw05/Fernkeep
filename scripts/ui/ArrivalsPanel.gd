extends KitPanel

# Travellers waiting at the gates, hoping to settle.

func _ready() -> void:
	make_window("At the Gates", Vector2(1120, 860), "green", "house")
	SignalBus.open_arrivals_panel.connect(open_panel)
	CitizenManager.arrival_queue_changed.connect(refresh_if_open)
	CitizenManager.housing_updated.connect(refresh_if_open)

func _refresh() -> void:
	UIKit.clear(win.header)
	var list := win.list(12)
	UIKit.clear(list)
	var pending: Array = CitizenManager.pending_arrivals
	var beds: int = CitizenManager.get_available_housing_count()
	var room: int = CitizenManager.get_room_in_town()

	var bar := UIKit.hbox(10)
	bar.add_child(UIKit.chip("people", "%d waiting" % pending.size()))
	bar.add_child(UIKit.chip("bed", UIKit.plural(beds, "free bed"), "green" if beds > 0 else "red"))
	bar.add_child(UIKit.chip("reputation", "Demand %d/100" % roundi(CitizenManager.demand_score), "gold", "How many people want to live here"))
	win.header.add_child(bar)
	if beds <= 0 and not pending.is_empty():
		var why := "You need a house before anyone can move in." if BuildingManager.get_housing_buildings().is_empty() \
			else "Every bed is taken. Build or upgrade a house to make room."
		var row := UIKit.hbox(12)
		row.add_child(UIKit.note(why, "red", "warn"))
		row.add_child(UIKit.button("Build", "gold", func(): close_panel(); get_node("../BuildMenu").show_tab("buildings"), "build", Vector2(140, 66)))
		win.header.add_child(row)
	elif room <= 0 and not pending.is_empty():
		win.header.add_child(UIKit.note("Your Town Hall can look after %s. Upgrade it to welcome more." % UIKit.plural(BuildingManager.get_total_citizen_cap(), "citizen"), "red", "warn"))

	if pending.is_empty():
		list.add_child(UIKit.empty_state("house", "No one at the gates",
			"Travellers come as word of your town spreads. Good work, happy people and free beds all bring more."))
		return
	for npc in pending:
		list.add_child(_card(npc, beds > 0 and room > 0))

func _card(npc: NPC, can_accept: bool) -> Control:
	var card := UIKit.card("CardOn" if npc.is_special_skill else "")
	var row := UIKit.hbox(18)
	card.add_child(row)
	row.add_child(UIKit.portrait_frame(npc, 118))

	var info := UIKit.vbox(6, BoxContainer.ALIGNMENT_CENTER)
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var title := UIKit.hbox(12)
	title.add_child(UIKit.label(npc.get_full_name(), "H2"))
	title.add_child(UIKit.ellipsis(UIKit.label(KitPeople.subtitle(npc), "Small")))
	info.add_child(title)
	info.add_child(KitPeople.skill_chips(npc))
	var facts := UIKit.flow(8, 6)
	facts.add_child(UIKit.chip("gold", "Pays %s a day" % UIKit.amount(npc.daily_payment), "gold",
		"Rent, paid to you every day" if npc.housing_type == "renter" else "Property tax, paid to you every day"))
	facts.add_child(UIKit.chip("chest", "%s saved" % UIKit.num(npc.savings)))
	if npc.kids > 0:
		facts.add_child(UIKit.chip("people", UIKit.plural(npc.kids, "child", "children"), "plain", "Children cost their parents money every day"))
	var hobby := DataManager.get_hobby(npc.hobby)
	if not hobby.is_empty():
		facts.add_child(UIKit.chip("heart", str(hobby.get("label", npc.hobby))))
	info.add_child(facts)
	row.add_child(info)

	var buttons := UIKit.vbox(6, BoxContainer.ALIGNMENT_CENTER)
	var accept := UIKit.button("Welcome", "green", func(): CitizenManager.accept_arrival(npc), "", Vector2(176, 70))
	accept.block("" if can_accept else ("No free bed. Build or upgrade a house first." if CitizenManager.get_available_housing_count() <= 0
		else "The town is full. Upgrade the Town Hall to welcome more."))
	accept.tooltip_text = "" if can_accept else "No room yet"
	buttons.add_child(accept)
	buttons.add_child(UIKit.button("Turn away", "paper", func(): CitizenManager.decline_arrival(npc), "", Vector2(176, 62)))
	row.add_child(buttons)
	return card

func show_panel() -> void:
	open_panel()
