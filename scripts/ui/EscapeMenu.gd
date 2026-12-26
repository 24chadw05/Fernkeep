extends KitPanel

# The pause menu, and what Esc does: first press closes whatever is open, the
# next brings this up.

func _ready() -> void:
	make_window("Fernkeep", Vector2(520, 730), "red")
	SignalBus.close_all_panels.disconnect(close_panel)
	add_dimmer()
	var col := UIKit.vbox(12, BoxContainer.ALIGNMENT_CENTER)
	col.size_flags_vertical = Control.SIZE_EXPAND_FILL
	win.body.add_child(col)
	for e in [["Back to town", "green", "", close_panel], ["Save now", "paper", "save", _on_save], ["Guide", "paper", "book", _on_guide], ["Towns", "paper", "town", _on_new_save],
			["Settings", "paper", "settings", _on_settings], ["Save and quit", "paper", "", _on_quit]]:
		if e[0] == "Save and quit" and OS.has_feature("mobile"):
			continue        # a phone app is left, not quit; leaving saves
		var b := UIKit.button(e[0], e[1], e[3], e[2] if e[2] != "save" or ResourceLoader.exists("res://assets/ui/icons/save.png") else "", Vector2(0, 84))
		b.add_theme_font_size_override("font_size", 25)
		col.add_child(b)

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE and not SaveManager.at_title:
		if is_open():
			_close()
		elif _any_panel_open() or SignalBus.build_mode_active:
			SignalBus.cancel_road_mode_requested.emit()
			SignalBus.close_all_panels.emit()
		else:
			_open()
		get_viewport().set_input_as_handled()

func _any_panel_open() -> bool:
	for sibling in get_parent().get_children():
		if sibling != self and sibling is Control and sibling.visible and not (sibling.name in ["Scrim", "TitleScreen"]):
			return true
	return false

func _open() -> void:
	move_to_front()
	open_panel()

func _close() -> void:
	close_panel()

func _on_save() -> void:
	SaveManager.save()  # the HUD Menu button flashes on SaveManager.saved
	close_panel()

func _on_new_save() -> void:
	var panel = get_node_or_null("../SaveSlotsPanel")
	if panel:
		panel.open()

func _on_guide() -> void:
	var panel = get_node_or_null("../GuidePanel")
	if panel:
		panel.open()

func _on_settings() -> void:
	var panel = get_node_or_null("../SettingsPanel")
	if panel:
		panel.open()

func _on_quit() -> void:
	SaveManager.save()
	get_tree().quit()
