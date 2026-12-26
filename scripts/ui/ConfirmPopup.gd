extends Control
class_name ConfirmPopup

# Usage:
#   var popup = ConfirmPopup.new()
#   add_child(popup)
#   popup.open("Title", rows, "Confirm Label", func(): do_thing())
#
# Row types:
#   {"type": "header",  "text": "SECTION"}
#   {"type": "row",     "label": "...", "old": "...", "new": "...", "highlight": 1/-1/0}
#   {"type": "note",    "text": "..."}
#   {"type": "unlock",  "text": "..."}
#   {"type": "cost",    "text": "..."}   or {"type": "cost", "cost": {"gold": 120, "wood": 5}}
#   {"type": "warn",    "text": "..."}
#
# The popup lives on its own layer, so it centres on the screen no matter how
# small a panel it was added to. `role` colours the confirm button.

var role := "green"
var _on_confirm: Callable = Callable()
var _layer: CanvasLayer
var _root: Control
var _box: PanelContainer

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	visible = false
	# Esc and tapping outside a window clear everything, a question included
	SignalBus.close_all_panels.connect(func(): if visible: _dismiss())

func open(title: String, rows: Array, confirm_label: String, on_confirm: Callable, role_: String = "green") -> void:
	_on_confirm = on_confirm
	role = role_
	_clear()
	_build(title, rows, confirm_label)
	visible = true

func _clear() -> void:
	if _layer:
		remove_child(_layer)
		_layer.queue_free()
	_layer = null

func _notification(what: int) -> void:
	# Esc / Android back closes the popup before anything beneath it
	if what == NOTIFICATION_WM_GO_BACK_REQUEST and visible:
		_on_cancel()

func _build(title: String, rows: Array, confirm_label: String) -> void:
	_layer = CanvasLayer.new()
	_layer.layer = 60
	add_child(_layer)
	_root = Control.new()
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_STOP
	UIManager.just_opened()
	_root.gui_input.connect(func(e: InputEvent): UIManager.backdrop_input(e, null, _on_cancel))     # tapping outside is a no
	_layer.add_child(_root)
	var dim := ColorRect.new()
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.color = Color(0.07, 0.045, 0.025, 0.62)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(center)

	_box = UIKit.card("WindowBox")
	_box.mouse_filter = Control.MOUSE_FILTER_STOP
	center.add_child(_box)
	var vp := get_viewport_rect().size
	var col := UIKit.vbox(12)
	col.custom_minimum_size = Vector2(minf(720.0, vp.x - 140.0), 0)
	_box.add_child(col)
	var head := UIKit.centered(UIKit.label(UIKit.clean(title), "H1", null, true))
	head.add_theme_font_override("font", get_theme_font("font", "Title"))
	head.add_theme_font_size_override("font_size", 34)
	col.add_child(head)

	var body := UIKit.vbox(8)
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for row: Dictionary in rows:
		var c := _make(row)
		if c:
			body.add_child(c)
	# Long popups scroll inside; short ones hug their content.
	var s := UIKit.scroll()
	s.size_flags_vertical = Control.SIZE_FILL
	s.add_child(UIKit.margin(body, 4, 2, 12, 4))
	(s.get_child(0) as Control).size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.add_child(s)
	var fit := func():
		s.custom_minimum_size.y = minf((s.get_child(0) as Control).get_combined_minimum_size().y, vp.y - 290.0)
	fit.call()
	(s.get_child(0) as Control).minimum_size_changed.connect(fit)

	var buttons := UIKit.hbox(14, BoxContainer.ALIGNMENT_CENTER)
	var cancel := UIKit.button("Cancel", "paper", _on_cancel, "", Vector2(190, 80))
	var ok := UIKit.button(confirm_label, role, _on_confirm_pressed, "", Vector2(300, 80))
	buttons.add_child(cancel)
	buttons.add_child(ok)
	col.add_child(buttons)

	dim.modulate.a = 0.0
	_box.modulate.a = 0.0
	await get_tree().process_frame
	if not is_instance_valid(_box):
		return
	fit.call()
	_box.pivot_offset = _box.size / 2.0
	_box.scale = Vector2(0.9, 0.9)
	var tw := _box.create_tween().set_parallel(true)
	tw.tween_property(dim, "modulate:a", 1.0, 0.14)
	tw.tween_property(_box, "modulate:a", 1.0, 0.12)
	tw.tween_property(_box, "scale", Vector2.ONE, 0.24).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)

func _make(row: Dictionary) -> Control:
	match row.get("type", "row"):
		"header":
			return UIKit.section(str(row.get("text", "")))
		"row":
			return _make_row(row)
		"note":
			return UIKit.label(UIKit.clean(str(row.get("text", ""))), "Body", null, true)
		"unlock":
			return UIKit.note(UIKit.clean(str(row.get("text", ""))), "green", "sparkle")
		"warn":
			return UIKit.note(UIKit.clean(str(row.get("text", ""))), "red", "warn")
		"cost":
			if row.has("cost"):
				var c := UIKit.cost_row(row["cost"], 84)
				c.alignment = FlowContainer.ALIGNMENT_CENTER
				return c
			return UIKit.note(UIKit.clean(str(row.get("text", ""))), "gold", "info")
	return null

func _make_row(row: Dictionary) -> Control:
	var h := UIKit.hbox(12)
	var l := UIKit.label(str(row.get("label", "")), "Strong")
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(l)
	h.add_child(UIKit.label(str(row.get("old", "")), "NumSmall", UIKit.MUTED))
	h.add_child(UIKit.glyph_rect("arrow", 20, Color("a87b3c")))
	var hi := int(row.get("highlight", 0))
	var v := UIKit.label(str(row.get("new", "")), "Num", UIKit.GREEN if hi > 0 else (UIKit.RED if hi < 0 else UIKit.INK))
	h.add_child(v)
	return h

func _unhandled_key_input(event: InputEvent) -> void:
	if visible and event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		_on_cancel()

# One answer per question: a double-click must not sell or buy twice.
func _on_confirm_pressed() -> void:
	if not visible:
		return
	var act := _on_confirm
	_on_confirm = Callable()
	_dismiss()
	if act.is_valid():
		act.call()

func _on_cancel() -> void:
	_dismiss()

func _dismiss() -> void:
	visible = false
	if _layer == null:
		return
	var layer := _layer
	var root := _root
	_layer = null
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for b in root.find_children("*", "BaseButton", true, false):
		b.mouse_filter = Control.MOUSE_FILTER_IGNORE   # dead while it fades
	var tw := root.create_tween()
	tw.tween_property(root, "modulate:a", 0.0, 0.10)
	tw.tween_callback(layer.queue_free)
