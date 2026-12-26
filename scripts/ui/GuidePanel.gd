extends KitPanel

# The Guide: every lesson so far, to read again, and what opens next.

func _ready() -> void:
	make_window("Guide", Vector2(1240, 900), "green", "book")
	SignalBus.close_all_panels.disconnect(close_panel)
	add_dimmer()

func _unhandled_input(event: InputEvent) -> void:
	if is_open() and event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
		close_panel()
		get_viewport().set_input_as_handled()

func open() -> void:
	move_to_front()
	open_panel()

func _refresh() -> void:
	var list := win.list(12)
	UIKit.clear(list)
	var next: int = ProgressionManager.player_level + 1
	var coming := ProgressionManager.unlocks_at(next)
	if not coming.is_empty():
		list.add_child(UIKit.section("Coming at level %d" % next, "%s XP to go" % UIKit.num(ceilf(ProgressionManager.xp_to_next_level - ProgressionManager.current_xp))))
		var g := UIKit.grid(3, 10, 10)
		for u in coming:
			g.add_child(_soon(u))
		list.add_child(g)
	var hall: Array = ProgressionManager.town_hall_opens(ProgressionManager.town_hall_level + 1)
	if not hall.is_empty():
		list.add_child(UIKit.section("With the next Town Hall upgrade"))
		var h := UIKit.grid(3, 10, 10)
		for id in hall:
			h.add_child(_soon({"building": id, "name": DataManager.get_building(id)["name"], "text": "You can build one"}))
		list.add_child(h)
	list.add_child(UIKit.section("How things work"))
	var g2 := UIKit.grid(2, 10, 10)
	for id in UnlockManager.LESSONS:
		if UnlockManager.has_opened(id):
			g2.add_child(_entry(id))
	if g2.get_child_count() == 0:
		g2.free()
		list.add_child(UIKit.note("Lessons are kept here as the town grows.", "plain"))
	else:
		list.add_child(g2)

func _soon(u: Dictionary) -> PanelContainer:
	var card := UIKit.card()
	UIKit.expand(card)
	var row := UIKit.hbox(12)
	card.add_child(row)
	row.add_child(UIKit.rect(UIKit.building_thumb(u["building"]) if u.has("building") else UIKit.icon(u["icon"]), 58))
	var col := UIKit.vbox(-2, BoxContainer.ALIGNMENT_CENTER)
	UIKit.expand(col)
	col.add_child(UIKit.label(u["name"], "Strong", null, true))
	col.add_child(UIKit.label(u["text"], "Small", null, true))
	row.add_child(col)
	return card

func _entry(id: String) -> Button:
	var p := LessonBook.page(id)
	var btn := UIKit.button("", "paper", func(): get_node("../LessonPanel").show_lesson(id, true), "", Vector2(0, 92))
	btn.theme_type_variation = "Row"
	btn.name = "Lesson_" + id
	UIKit.expand(btn)
	var row := UIKit.hbox(14)
	row.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	row.offset_left = 16; row.offset_right = -18; row.offset_top = 5; row.offset_bottom = -9
	btn.add_child(row)
	row.add_child(UIKit.icon_rect(p["icon"], 52))
	row.add_child(UIKit.ellipsis(UIKit.label(p["title"], "H2")))
	row.add_child(UIKit.glyph_rect("right", 18, Color("a87b3c")))
	return btn
