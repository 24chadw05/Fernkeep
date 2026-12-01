extends Control

@onready var autosave_btn: CheckButton = $Center/Panel/Margin/VBox/AutosaveRow/AutosaveToggle
@onready var res_option: OptionButton  = $Center/Panel/Margin/VBox/ResolutionRow/ResolutionOption
@onready var music_slider: HSlider = $Center/Panel/Margin/VBox/MusicRow/MusicSlider
@onready var sfx_slider: HSlider = $Center/Panel/Margin/VBox/SfxRow/SfxSlider
var _scale_option: OptionButton
var _daynight: CheckButton
const SCALE_CHOICES: Array = [["auto", "Automatic"], ["small", "Small"], ["normal", "Normal"], ["large", "Large"], ["huge", "Huge"]]

func _ready() -> void:
	visible = false
	$Center/Panel/Margin/VBox/Header/CloseButton.pressed.connect(close)
	$Center/Panel/Margin/VBox/ApplyButton.pressed.connect(_on_apply)

	# Populate resolution options
	res_option.add_item("1920 × 1080  (1080p)", 0)
	res_option.add_item("2560 × 1440  (1440p)", 1)
	res_option.add_item("1280 × 720   (720p)",  2)

	# Day & night following the real clock (Atmosphere)
	var dn_row := HBoxContainer.new()
	var dn_lbl := Label.new()
	dn_lbl.text = "Day & night follow your clock"
	dn_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	dn_row.add_child(dn_lbl)
	_daynight = CheckButton.new()
	_daynight.toggled.connect(func(on):
		SaveManager.settings["daynight"] = on
		SaveManager.save_settings()
		var atmo = get_tree().get_root().get_node_or_null("Node2D/Atmosphere")
		if atmo:
			atmo.refresh()
	)
	dn_row.add_child(_daynight)
	$Center/Panel/Margin/VBox.add_child(dn_row)
	$Center/Panel/Margin/VBox.move_child(dn_row, $Center/Panel/Margin/VBox/AutosaveRow.get_index() + 1)

	# Window resolution means nothing on a phone or tablet
	$Center/Panel/Margin/VBox/ResolutionRow.visible = not OS.has_feature("mobile")

	# Interface size: applies immediately, like the volume sliders.
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	var lbl := Label.new()
	lbl.text = "Interface size"
	lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(lbl)
	_scale_option = OptionButton.new()
	_scale_option.custom_minimum_size = Vector2(400, 0)
	for c in SCALE_CHOICES:
		_scale_option.add_item(c[1])
	_scale_option.item_selected.connect(func(i):
		SaveManager.settings["ui_scale"] = SCALE_CHOICES[i][0]
		SaveManager.save_settings()
		UIManager.apply_ui_scale()
	)
	row.add_child(_scale_option)
	var vbox := $Center/Panel/Margin/VBox
	vbox.add_child(row)
	vbox.move_child(row, $Center/Panel/Margin/VBox/ApplyButton.get_index())

	# Volume applies and saves as the slider moves, so the player hears the
	# change immediately rather than after pressing Apply.
	music_slider.value_changed.connect(func(v): _set_volume("music_volume", v))
	sfx_slider.value_changed.connect(func(v):
		_set_volume("sfx_volume", v)
		AudioManager.play("click", 0.0, 120)   # a sample of the new level
	)

func _unhandled_input(event: InputEvent) -> void:
	if visible and event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
		close()
		get_viewport().set_input_as_handled()

func open() -> void:
	# Sync controls to current settings
	autosave_btn.button_pressed = SaveManager.settings.get("autosave", true)
	music_slider.set_value_no_signal(float(SaveManager.settings.get("music_volume", 0.6)))
	_daynight.set_pressed_no_signal(bool(SaveManager.settings.get("daynight", true)))
	var current := str(SaveManager.settings.get("ui_scale", "auto"))
	for i in SCALE_CHOICES.size():
		if SCALE_CHOICES[i][0] == current:
			_scale_option.select(i)
	sfx_slider.set_value_no_signal(float(SaveManager.settings.get("sfx_volume", 0.8)))
	var res = SaveManager.settings.get("resolution", "1920x1080")
	match res:
		"2560x1440": res_option.selected = 1
		"1280x720":  res_option.selected = 2
		_:           res_option.selected = 0
	visible = true

func _set_volume(key: String, value: float) -> void:
	SaveManager.settings[key] = value
	SaveManager.save_settings()
	AudioManager.apply_volumes()

func close() -> void:
	visible = false

func _on_apply() -> void:
	SaveManager.settings["autosave"] = autosave_btn.button_pressed
	match res_option.selected:
		1: SaveManager.settings["resolution"] = "2560x1440"
		2: SaveManager.settings["resolution"] = "1280x720"
		_: SaveManager.settings["resolution"] = "1920x1080"
	SaveManager.save_settings()
	SaveManager.apply_resolution()
	close()
