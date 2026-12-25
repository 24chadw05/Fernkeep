extends KitPanel

# Quest log — active quests with live progress, then what's been done.

func _ready() -> void:
	make_window("Quests", Vector2(1080, 900), "red", "quests")
	SignalBus.open_quest_panel.connect(open_panel)
	QuestManager.quest_started.connect(refresh_if_open)
	QuestManager.quest_completed.connect(refresh_if_open)
	QuestManager.quest_progress.connect(refresh_if_open)
	QuestManager.choice_pending.connect(refresh_if_open)

func _refresh() -> void:
	var list := win.list(14)
	UIKit.clear(list)
	var active: Array = QuestManager.get_active_quest_ids()
	var done: Array = QuestManager.completed_quests
	if active.is_empty() and done.is_empty():
		list.add_child(UIKit.empty_state("quests", "No quests just now", "Your people will bring you their troubles and ideas as the town grows."))
		return
	if active.is_empty():
		list.add_child(UIKit.note("Nothing on the go. Keep growing and someone will need you soon.", "plain"))
	for id in QuestManager.pending_choices:
		var q := DataManager.get_quest(id)
		var wait := UIKit.card("CardOn")
		var line := UIKit.hbox(18)
		wait.add_child(line)
		var npc := QuestManager.get_speaker(q)
		if npc:
			line.add_child(UIKit.portrait_frame(npc, 84))
		var said := UIKit.vbox(0, BoxContainer.ALIGNMENT_CENTER)
		UIKit.expand(said)
		said.add_child(UIKit.label(str(q.get("name", id)), "H2"))
		said.add_child(UIKit.label("They're waiting on your answer.", "Body", null, true))
		line.add_child(said)
		var hear := UIKit.button("Hear them out", "gold", func(): close_panel(); SignalBus.open_story.emit(id), "", Vector2(230, 76))
		hear.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		line.add_child(hear)
		list.add_child(wait)
	for id in active:
		var card := _quest_card(id)
		if card:
			list.add_child(card)
	if not done.is_empty():
		list.add_child(UIKit.section("Completed", str(done.size())))
		var f := UIKit.flow(8, 8)
		for id in done:
			f.add_child(UIKit.chip("check", str(DataManager.get_quest(id).get("name", id)), "green"))
		list.add_child(f)

func _quest_card(quest_id: String) -> PanelContainer:
	var quest := DataManager.get_quest(quest_id)
	if quest.is_empty():
		return null
	var card := UIKit.card()
	var box := UIKit.vbox(8)
	card.add_child(box)
	box.add_child(UIKit.label(str(quest.get("name", quest_id)), "H1", null, true))
	var quote := str(quest.get("dialogue", {}).get("start", ""))
	if quote != "":
		box.add_child(UIKit.label("“%s”" % UIKit.clean(quote), "Body", UIKit.BLUE, true))
	box.add_child(UIKit.label(UIKit.clean(str(quest.get("description", ""))), "Body", null, true))
	for o in quest.get("objectives", []):
		var p: Dictionary = QuestManager.get_objective_progress(quest_id, o)
		var row := UIKit.hbox(12)
		var text := UIKit.clean(str(o.get("description", "")))
		var done: bool = p.supported and p.done
		row.add_child(UIKit.glyph_rect("check" if done else ("clock" if not p.supported else "dot"), 24, UIKit.GREEN if done else UIKit.MUTED))
		row.add_child(UIKit.label(text, "Strong", UIKit.GREEN if done else (UIKit.INK if p.supported else UIKit.MUTED), true))
		if not p.supported:
			row.add_child(UIKit.chip("", "Not yet"))
		elif not done:
			var bar := UIKit.progress(float(p.current), float(p.target), "gold", 28, "%s / %s" % [UIKit.num(floorf(p.current)), UIKit.num(p.target)])
			bar.size_flags_horizontal = Control.SIZE_SHRINK_END
			bar.custom_minimum_size.x = 220
			row.add_child(bar)
		box.add_child(row)
	var r: Dictionary = quest.get("rewards", {})
	var chips := UIKit.flow(8, 8)
	if float(r.get("gold", 0)) > 0: chips.add_child(UIKit.price(float(r["gold"])))
	if float(r.get("xp", 0)) > 0: chips.add_child(UIKit.chip("xp", "%s XP" % UIKit.num(float(r["xp"])), "blue"))
	if float(r.get("reputation", 0)) > 0: chips.add_child(UIKit.chip("reputation", "%s reputation" % UIKit.num(float(r["reputation"])), "violet"))
	if r.get("unlock_recipe", null) != null: chips.add_child(UIKit.chip("food", "Recipe: %s" % RecipeManager.pretty_name(str(r["unlock_recipe"])), "green"))
	if r.get("unlock_potion", null) != null: chips.add_child(UIKit.chip("potion", "Potion: %s" % RecipeManager.pretty_name(str(r["unlock_potion"])), "violet"))
	if chips.get_child_count() > 0:
		box.add_child(UIKit.section("Reward"))
		box.add_child(chips)
	return card

func show_panel() -> void:
	open_panel()
