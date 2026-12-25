class_name KitTrip
extends Control

# The stage for a trip out of town (foraging, fishing): a painted scene filling
# the screen, a title plaque, the trips left, a way home, and a satchel along the
# bottom that fills with what you find.

var stage: Control             # draw the minigame in here (inside the safe area)
var satchel: HBoxContainer
var say: Label                 # one line of what's happening
var _trips: Label
var _slots: Dictionary = {}
var _root: MarginContainer
var _backdrop: TextureRect

func build(title: String, scene: String, tint: Color) -> void:
	visible = false
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	var bg := ColorRect.new()
	bg.color = tint
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(bg)
	_backdrop = TextureRect.new()
	_backdrop.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_backdrop.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	_backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_backdrop.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_backdrop)
	set_scene(scene)
	stage = Control.new()
	stage.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	stage.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(stage)

	_root = UIKit.margin(UIKit.vbox(0), 16, 12, 16, 12)
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_root)
	var col: VBoxContainer = _root.get_child(0)
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var top := UIKit.hbox(12)
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(top)
	var plaque := UIKit.card("Plaque")
	var row := UIKit.hbox(18)
	plaque.add_child(UIKit.margin(row, 12, 4, 12, 4))
	row.add_child(UIKit.label(title, "LightTitle"))
	_trips = UIKit.label("", "HudSub")
	_trips.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(_trips)
	top.add_child(plaque)
	top.add_child(UIKit.spacer())
	top.add_child(UIKit.button("Head home", "gold", leave, "house", Vector2(230, 78)))
	var gap := UIKit.spacer()
	gap.size_flags_vertical = Control.SIZE_EXPAND_FILL
	col.add_child(gap)
	var tray := UIKit.card("Tray")
	tray.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	var line := UIKit.hbox(16)
	line.custom_minimum_size = Vector2(620, 80)
	tray.add_child(UIKit.margin(line, 10, 2, 10, 2))
	line.add_child(UIKit.icon_rect("bag", 48))
	say = UIKit.label("", "LightBody", null, true)
	say.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	say.custom_minimum_size = Vector2(320, 0)
	line.add_child(say)
	satchel = UIKit.hbox(8)
	line.add_child(satchel)
	col.add_child(tray)

# Swaps the painted backdrop: "forest", "lake", ... for assets/ui/kit/scene_<name>.jpg
# (the full "scene_forest" works too). A picture that doesn't exist leaves the
# one that's showing.
func set_scene(name: String) -> void:
	if _backdrop == null or name == "":
		return
	var path := "res://assets/ui/kit/scene_%s.jpg" % name.trim_prefix("scene_")
	if not ResourceLoader.exists(path):
		return
	var picture := load(path) as Texture2D
	if picture:
		_backdrop.texture = picture

func begin() -> void:
	UIKit.clear(satchel)
	_slots.clear()
	var ins := UIManager.safe_insets()
	_root.add_theme_constant_override("margin_left", int(16 + ins.x))
	_root.add_theme_constant_override("margin_right", int(16 + ins.z))
	_root.add_theme_constant_override("margin_top", int(12 + ins.y))
	_root.add_theme_constant_override("margin_bottom", int(12 + ins.w * 0.5))
	UIManager.cancel_close(self)
	visible = true
	modulate.a = 0.0
	create_tween().tween_property(self, "modulate:a", 1.0, 0.25)

func set_trips(n: int) -> void:
	_trips.text = "%s left today" % UIKit.plural(n, "trip")

# The free area between the plaque and the satchel.
func field() -> Rect2:
	var ins := UIManager.safe_insets()
	var s := get_viewport_rect().size
	return Rect2(ins.x + 24, ins.y + 106, s.x - ins.x - ins.z - 48, s.y - ins.y - ins.w * 0.5 - 106 - 122)

# Something found: it flies from where it was into the satchel.
func collect(res_id: String, count: int, from: Vector2) -> void:
	if not _slots.has(res_id):
		var slot := UIKit.item_slot(res_id, count, 74)
		satchel.add_child(slot)
		_slots[res_id] = slot
	var s: Control = _slots[res_id]
	await get_tree().process_frame
	if not is_instance_valid(s):
		return
	UIKit.fly(self, from, s.get_global_rect().get_center(), "item:" + res_id, 1, func():
		if is_instance_valid(s):
			(s.get_meta("label") as Label).text = str(count)
			UIKit.pop(s))

func leave() -> void:
	pass

# The end of a trip: everything brought back, and the way home.
func haul_card(title: String, haul: Dictionary) -> Control:
	var card := UIKit.card("WindowBox")
	var col := UIKit.vbox(16)
	col.custom_minimum_size = Vector2(520, 0)
	card.add_child(col)
	col.add_child(UIKit.centered(UIKit.label(title, "H1")))
	if haul.is_empty():
		col.add_child(UIKit.centered(UIKit.label("Nothing this time. Better luck tomorrow.", "Body")))
	else:
		var row := UIKit.hbox(12, BoxContainer.ALIGNMENT_CENTER)
		for r in haul:
			var c := UIKit.vbox(0)
			c.custom_minimum_size = Vector2(104, 0)
			var slot := UIKit.item_slot(r, haul[r], 88)
			slot.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
			c.add_child(slot)
			c.add_child(UIKit.centered(UIKit.label(ResourceManager.get_item_label(r), "Small")))
			row.add_child(c)
		col.add_child(row)
	var b := UIKit.button("Head home", "green", leave, "", Vector2(300, 84))
	b.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	col.add_child(b)
	return card

func show_card(card: Control) -> void:
	card.anchor_left = 0.5; card.anchor_right = 0.5; card.anchor_top = 0.45; card.anchor_bottom = 0.45
	card.grow_horizontal = Control.GROW_DIRECTION_BOTH
	card.grow_vertical = Control.GROW_DIRECTION_BOTH
	stage.add_child(card)
	UIKit.pop(card)
