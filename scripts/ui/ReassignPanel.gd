extends KitPanel

# Finding someone (new) work: every business in town, best offers first.

var current_npc: NPC = null

func _ready() -> void:
	make_window("Find Work", Vector2(1080, 860), "green", "job")
	SignalBus.open_reassign_panel.connect(show_panel)

func show_panel(npc: NPC) -> void:
	if npc == null:
		return
	current_npc = npc
	open_panel()

func _refresh() -> void:
	var npc := current_npc
	UIKit.clear(win.header)
	var list := win.list()
	UIKit.clear(list)
	var head := UIKit.hbox(16)
	head.add_child(UIKit.portrait_frame(npc, 92))
	var col := UIKit.vbox(5, BoxContainer.ALIGNMENT_CENTER)
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.add_child(UIKit.label(npc.get_full_name(), "H1"))
	var chips := KitPeople.skill_chips(npc)
	if npc.is_employed:
		chips.add_child(UIKit.chip("wage", "%s a day now" % UIKit.amount(npc.daily_wage), "gold"))
	col.add_child(chips)
	head.add_child(col)
	win.header.add_child(head)
	win.header.add_child(UIKit.section("Workplaces"))

	var places := KitPeople.workplaces(npc)
	if places.is_empty():
		list.add_child(UIKit.empty_state("job", "Nowhere to work yet", "Build a farm, a tavern or a market and there will be jobs to fill.",
			UIKit.button("Open the build menu", "gold", func(): close_panel(); get_node("../BuildMenu").show_tab("buildings"))))
	for b in places:
		list.add_child(KitPeople.job_row(npc, b, _on_assign))

func _on_assign(building_instance_id: String) -> void:
	if current_npc == null:
		return
	if CitizenManager.assign_to_building(current_npc.id, building_instance_id):
		var b = BuildingManager.get_building_by_id(building_instance_id)
		SignalBus.show_notification.emit("%s now works at %s." % [
			current_npc.get_full_name(), b.get_display_name() if b else "their new job"])
		close_panel()
