extends KitPanel

# Settings. Everything applies and saves the moment it's changed.

const SCALE_CHOICES: Array = [["auto", "Automatic"], ["small", "Small"], ["normal", "Normal"], ["large", "Large"], ["huge", "Huge"]]
const RESOLUTIONS: Array = [["1280x720", "1280 × 720"], ["1920x1080", "1920 × 1080"], ["2560x1440", "2560 × 1440"]]

func _ready() -> void:
	make_window("Settings", Vector2(900, 930), "blue", "settings")
	SignalBus.close_all_panels.disconnect(close_panel)
	add_dimmer()

func _unhandled_input(event: InputEvent) -> void:
	if is_open() and event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
		close()
		get_viewport().set_input_as_handled()

func open() -> void:
	move_to_front()
	open_panel()

func close() -> void:
	close_panel()

func _refresh() -> void:
	var list := win.list(10)
	UIKit.clear(list)
	list.add_child(UIKit.section("Sound"))
	list.add_child(_slider("music", "Music", "music_volume", 0.6))
	list.add_child(_slider("sound", "Effects", "sfx_volume", 0.8))
	list.add_child(UIKit.section("Game"))
	list.add_child(_switch("Save by itself", "Every few minutes, and when you leave", "autosave", func(_on): pass))
	var light = SaveManager.settings.get("daynight", "cycle")
	if light is bool:
		light = "cycle" if light else "day"
	list.add_child(_choice("Light over town", "How the sun moves", [["cycle", "Day and night"], ["clock", "Follow my clock"], ["day", "Always day"]], str(light), func(v):
		SaveManager.settings["daynight"] = v
		SaveManager.save_settings()
		var atmo = get_tree().get_root().get_node_or_null("Node2D/Atmosphere")
		if atmo:
			atmo.refresh()))
	list.add_child(UIKit.section("Display"))
	list.add_child(_choice("Interface size", "Bigger text and buttons, or more of the map", SCALE_CHOICES, str(SaveManager.settings.get("ui_scale", "auto")), func(v):
		SaveManager.settings["ui_scale"] = v
		SaveManager.save_settings()
		UIManager.apply_ui_scale()))
	if not OS.has_feature("mobile"):     # a phone has only one window size
		list.add_child(_choice("Window size", "", RESOLUTIONS, str(SaveManager.settings.get("resolution", "1920x1080")), func(v):
			SaveManager.settings["resolution"] = v
			SaveManager.save_settings()
			SaveManager.apply_resolution()))

func _row(title: String, caption: String) -> Array:
	var card := UIKit.card()
	var row := UIKit.hbox(18)
	card.add_child(row)
	var col := UIKit.vbox(-2, BoxContainer.ALIGNMENT_CENTER)
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.add_child(UIKit.label(title, "Strong"))
	if caption != "":
		col.add_child(UIKit.label(caption, "Small", null, true))
	row.add_child(col)
	return [card, row]

func _slider(icon: String, title: String, key: String, fallback: float) -> Control:
	var r := _row(title, "")
	var row: HBoxContainer = r[1]
	if ResourceLoader.exists("res://assets/ui/icons/%s.png" % icon):
		row.add_child(UIKit.icon_rect(icon, 40))
		row.move_child(row.get_child(1), 0)
	var pct := UIKit.label("%d%%" % roundi(float(SaveManager.settings.get(key, fallback)) * 100.0), "NumSmall")
	pct.custom_minimum_size = Vector2(62, 0)
	pct.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	var s := UIKit.slider(float(SaveManager.settings.get(key, fallback)), func(v):
		SaveManager.settings[key] = v
		SaveManager.save_settings()
		AudioManager.apply_volumes()
		pct.text = "%d%%" % roundi(v * 100.0)
		if key == "sfx_volume":
			AudioManager.play("click", 0.0, 120))   # a sample of the new level
	row.add_child(s)
	row.add_child(pct)
	return r[0]

func _switch(title: String, caption: String, key: String, after: Callable) -> Control:
	var r := _row(title, caption)
	var t := UIKit.toggle(bool(SaveManager.settings.get(key, true)), func(on):
		SaveManager.settings[key] = on
		SaveManager.save_settings()
		after.call(on))
	r[1].add_child(t)
	return r[0]

func _choice(title: String, caption: String, choices: Array, current: String, on_pick: Callable) -> Control:
	var r := _row(title, caption)
	var o := OptionButton.new()
	o.custom_minimum_size = Vector2(300, 70)
	o.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	for i in choices.size():
		o.add_item(choices[i][1])
		if choices[i][0] == current:
			o.select(i)
	o.item_selected.connect(func(i): on_pick.call(choices[i][0]))
	r[1].add_child(o)
	return r[0]
