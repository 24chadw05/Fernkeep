extends KitPanel

# Your towns: three slots, each with its own settlement.

signal slot_chosen(slot: int)

# When set, choosing a slot only emits slot_chosen (the title screen decides
# what happens next) instead of switching towns here.
var choose_only := false
# "load": play what's there. "new": pick where a new town goes.
var mode := "load"
var _popup: ConfirmPopup

func _ready() -> void:
	make_window("Your Towns", Vector2(1040, 760), "green", "town")
	SignalBus.close_all_panels.disconnect(close_panel)
	add_dimmer()
	_popup = ConfirmPopup.new()
	add_child(_popup)

func _unhandled_input(event: InputEvent) -> void:
	if is_open() and event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
		close()
		get_viewport().set_input_as_handled()

func open(mode_: String = "load") -> void:
	mode = mode_
	win.set_title("Found a New Town" if mode == "new" else "Your Towns")
	move_to_front()
	open_panel()

func close() -> void:
	close_panel()

func _refresh() -> void:
	var list := win.list(12)
	UIKit.clear(list)
	for i in range(1, SaveManager.SLOT_COUNT + 1):
		list.add_child(_slot_row(i, SaveManager.get_slot_info(i)))

func _slot_row(slot: int, info: Dictionary) -> Control:
	var current := slot == SaveManager.active_slot and not choose_only
	var card := UIKit.card("CardOn" if current else "")
	var row := UIKit.hbox(18)
	card.add_child(row)
	var pic := UIKit.thumb_box(UIKit.building_thumb("town_hall") if info["exists"] else UIKit.glyph("plus"), Vector2(140, 124))
	if not info["exists"]:
		(pic.get_child(0) as Control).modulate = Color(UIKit.MUTED, 0.5)
	row.add_child(pic)
	var col := UIKit.vbox(6, BoxContainer.ALIGNMENT_CENTER)
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(col)
	if info["exists"]:
		var name_edit := LineEdit.new()
		name_edit.text = str(info.get("name", "Town %d" % slot))
		name_edit.placeholder_text = "Name this town"
		name_edit.max_length = 24
		name_edit.custom_minimum_size = Vector2(0, 62)
		name_edit.text_submitted.connect(func(_t): name_edit.release_focus())
		name_edit.focus_exited.connect(func():
			if name_edit.text.strip_edges() != "":
				SaveManager.set_slot_name(slot, name_edit.text.strip_edges()))
		col.add_child(name_edit)
		var chips := UIKit.flow(8, 6)
		if current:
			chips.add_child(UIKit.chip("check", "Playing now", "green"))
		if str(info.get("timestamp", "")) != "":
			chips.add_child(UIKit.chip("clock", "Saved %s" % info["timestamp"]))
		col.add_child(chips)
	else:
		col.add_child(UIKit.label("Empty plot", "H2"))
		col.add_child(UIKit.label("Room for another town.", "Small"))
	var acts := UIKit.vbox(6, BoxContainer.ALIGNMENT_CENTER)
	row.add_child(acts)
	if not info["exists"]:
		acts.add_child(UIKit.button("Found a town", "green", _launch.bind(slot), "", Vector2(210, 76)))
	elif mode == "new":
		acts.add_child(UIKit.button("Replace", "crimson", _ask_replace.bind(slot, info), "", Vector2(210, 76)))
	else:
		if not current:
			acts.add_child(UIKit.button("Play", "green", _launch.bind(slot), "", Vector2(210, 76)))
		acts.add_child(UIKit.button("Delete", "paper", _ask_delete.bind(slot, info), "", Vector2(210, 62)))
	return card

func _launch(slot: int) -> void:
	if choose_only:
		slot_chosen.emit(slot)
		return
	# Bank the city that's running now before leaving it. Switching slots reloads
	# the scene, and anything since the last autosave (up to 5 minutes) was lost.
	SaveManager.save()
	SaveManager.active_slot = slot
	SaveManager.settings["last_slot"] = slot
	SaveManager.save_settings()
	SaveManager.pending_new_game = not SaveManager.has_save(slot)
	var tree := get_tree()
	UIKit.fade_through(func(): tree.reload_current_scene(), 0.3, "To the road…")

func _ask_replace(slot: int, info: Dictionary) -> void:
	_popup.open("Replace %s?" % info.get("name", "this town"), [
		{"type": "warn", "text": "The town already here will be gone for good."}],
		"Replace it", func(): slot_chosen.emit(slot), "crimson")

func _ask_delete(slot: int, info: Dictionary) -> void:
	_popup.open("Delete %s?" % info.get("name", "this town"), [
		{"type": "warn", "text": "Its streets, its people and all its gold will be gone for good."}],
		"Delete it", func(): _delete(slot), "crimson")

func _delete(slot: int) -> void:
	SaveManager.delete_slot(slot)
	_refresh()
	settle()
