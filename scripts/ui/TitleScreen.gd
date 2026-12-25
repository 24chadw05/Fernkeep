extends Control

# The title screen: the wordmark and a short menu down the left, over whatever
# is drawn behind it (the living town). It decides nothing itself — it reports
# what the player chose and whoever opened it acts:
#
#   continue_pressed           carry on with SaveManager.active_slot
#   load_pressed(slot)         play the town in that slot
#   new_game_pressed(slot)     start afresh there (any old town was confirmed away)
#   closed                     the screen has finished fading out
#
# open() shows it, dismiss() fades it out. It works as a child of any
# CanvasLayer; add it after the HUD and panels so it sits on top.

signal continue_pressed
signal load_pressed(slot: int)
signal new_game_pressed(slot: int)
signal closed

const SAVES := preload("res://scenes/ui/SaveSlotsPanel.tscn")
const SETTINGS := preload("res://scenes/ui/SettingsPanel.tscn")

var _col: VBoxContainer
var _pad: MarginContainer
var _logo: Control
var _menu: VBoxContainer
var _saves: KitPanel
var _settings: KitPanel
var _leaving := false

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP     # the town behind isn't playable yet
	var shade := TextureRect.new()
	var grad := Gradient.new()
	grad.colors = PackedColorArray([Color(0.09, 0.05, 0.025, 0.90), Color(0.09, 0.05, 0.025, 0.62), Color(0.09, 0.05, 0.025, 0.0)])
	grad.offsets = PackedFloat32Array([0.0, 0.42, 1.0])
	var gt := GradientTexture2D.new()
	gt.gradient = grad
	shade.texture = gt
	shade.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	shade.stretch_mode = TextureRect.STRETCH_SCALE
	shade.anchor_right = 0.66
	shade.anchor_bottom = 1.0
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(shade)

	_pad = UIKit.margin(null, 90, 30, 0, 30)
	_pad.anchor_bottom = 1.0
	_pad.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_pad)
	_col = UIKit.vbox(20, BoxContainer.ALIGNMENT_CENTER)
	_col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_pad.add_child(_col)
	if ResourceLoader.exists("res://assets/ui/kit/logo.png"):
		var pic := TextureRect.new()
		pic.texture = load("res://assets/ui/kit/logo.png")
		pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		pic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		pic.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_logo = pic
	else:
		_logo = UIKit.centered(UIKit.label("Fernkeep", "LightTitle"))
		_logo.add_theme_font_size_override("font_size", 120)
	_col.add_child(_logo)
	_menu = UIKit.vbox(12)
	_menu.custom_minimum_size = Vector2(430, 0)
	_menu.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_col.add_child(_menu)

	_saves = SAVES.instantiate()
	add_child(_saves)
	_saves.choose_only = true
	_saves.slot_chosen.connect(_on_slot)
	_saves.slots_changed.connect(_build_menu)   # no Continue for a town just deleted
	_settings = SETTINGS.instantiate()
	add_child(_settings)
	for p in [_saves, _settings]:
		UIManager.adopt(p)
	get_viewport().size_changed.connect(_layout)
	_layout()

func open() -> void:
	_leaving = false
	_build_menu()
	_layout()
	visible = true
	modulate.a = 1.0
	_logo.pivot_offset = _logo.custom_minimum_size / 2.0
	_logo.modulate.a = 0.0
	_logo.scale = Vector2(0.92, 0.92)
	var tw := _logo.create_tween().set_parallel(true)
	tw.tween_property(_logo, "modulate:a", 1.0, 0.6)
	tw.tween_property(_logo, "scale", Vector2.ONE, 0.8).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	UIKit.stagger(_menu, 0.09)

func dismiss() -> void:
	if not visible or _leaving:
		return
	_leaving = true
	var tw := create_tween()
	tw.tween_property(self, "modulate:a", 0.0, 0.45)
	await tw.finished
	visible = false
	closed.emit()

func has_town() -> bool:
	for i in range(1, SaveManager.SLOT_COUNT + 1):
		if SaveManager.has_save(i):
			return true
	return false

func _build_menu() -> void:
	UIKit.clear(_menu)
	var big := Vector2(430, 92)
	if SaveManager.has_save(SaveManager.active_slot):
		var info: Dictionary = SaveManager.get_slot_info(SaveManager.active_slot)
		var b := _entry("Continue", "green", func(): continue_pressed.emit(), big, 30)
		_menu.add_child(b)
		var name_: String = str(info.get("name", ""))
		if name_ != "":
			b.text = ""
			var v := UIKit.vbox(-6, BoxContainer.ALIGNMENT_CENTER)
			v.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
			v.offset_bottom = -8
			v.mouse_filter = Control.MOUSE_FILTER_IGNORE
			var l := UIKit.centered(UIKit.label("Continue", "HudNum"))
			l.add_theme_font_size_override("font_size", 29)
			v.add_child(l)
			v.add_child(UIKit.centered(UIKit.label(name_, "HudSub")))
			b.add_child(v)
		_menu.add_child(_entry("New town", "wood", _new_town, Vector2(430, 78)))
	else:
		_menu.add_child(_entry("Found a town", "green", _new_town, big, 30))
	if has_town():
		_menu.add_child(_entry("Your towns", "wood", func(): _saves.open("load"), Vector2(430, 78)))
	var row := UIKit.hbox(12)
	row.add_child(UIKit.expand(_entry("Settings", "wood", func(): _settings.open(), Vector2(0, 78))))
	if not OS.has_feature("mobile"):
		row.add_child(UIKit.expand(_entry("Quit", "wood", func(): get_tree().quit(), Vector2(0, 78))))
	_menu.add_child(row)

func _entry(text: String, role: String, cb: Callable, size_: Vector2, fs: int = 25) -> Button:
	var b := UIKit.button(text, role, func(): if not _leaving: cb.call(), "", size_)
	b.add_theme_font_size_override("font_size", fs)
	return b

# First town ever: straight in. Otherwise pick where it goes.
func _new_town() -> void:
	if has_town():
		_saves.open("new")
	else:
		new_game_pressed.emit(SaveManager.active_slot if SaveManager.active_slot > 0 else 1)

func _on_slot(slot: int) -> void:
	_saves.close()
	if SaveManager.has_save(slot) and _saves.mode == "load":
		load_pressed.emit(slot)
	else:
		new_game_pressed.emit(slot)

func _layout() -> void:
	var s := get_viewport_rect().size
	var ins := UIManager.safe_insets()
	_pad.add_theme_constant_override("margin_left", int(maxf(ins.x + 24.0, s.x * 0.055)))
	_logo.custom_minimum_size = Vector2(minf(680.0, s.x * 0.42), clampf(s.y - 620.0, 190.0, 330.0))
