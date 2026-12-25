class_name KitWindow
extends Control

# The standard window: walnut-and-brass frame, a ribbon title riding over the
# top edge, a round close button on the corner, and three stacked areas —
#   header  one fixed line of chips / tabs / stats   (hidden while empty)
#   body    the content; use list() for a scrolling column
#   footer  fixed action buttons                     (hidden while empty)
# UIManager looks for a child called "Panel", which is this node.

signal closed

var header: VBoxContainer
var body: VBoxContainer
var footer: HBoxContainer
var close_button: Button
var _title: Label
var _icon: TextureRect
var _ribbon: Control
var _list: VBoxContainer

var hug_height := 0.0     # set by KitPanel; UIManager keeps the window no taller

const RIBBON_H := 78.0

func setup(title: String, half_size: Vector2, accent: String = "red", icon_name: String = "") -> KitWindow:
	name = "Panel"
	anchor_left = 0.5; anchor_right = 0.5; anchor_top = 0.5; anchor_bottom = 0.5
	offset_left = -half_size.x; offset_right = half_size.x
	offset_top = -half_size.y; offset_bottom = half_size.y
	mouse_filter = Control.MOUSE_FILTER_STOP

	var frame := Panel.new()
	frame.name = "Frame"
	frame.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(frame)

	var col := UIKit.vbox(12)
	var m := UIKit.margin(col, 38, 56, 38, 36)
	m.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(m)
	header = UIKit.vbox(10)
	col.add_child(header)
	body = UIKit.vbox(10)
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	col.add_child(body)
	footer = UIKit.hbox(14, BoxContainer.ALIGNMENT_END)
	col.add_child(footer)
	for area: Control in [header, footer]:
		area.visible = false
		area.child_entered_tree.connect(func(_c): area.visible = true)

	_ribbon = PanelContainer.new()
	var sb := KitBox.new()
	sb.texture = UIKit.tex("ribbon_" + accent)
	sb.margin = Vector4(62, 0, 62, 0)
	sb.content_margin_left = 62; sb.content_margin_right = 62
	sb.content_margin_top = 6; sb.content_margin_bottom = 18
	_ribbon.add_theme_stylebox_override("panel", sb)
	_ribbon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ribbon.anchor_left = 0.5; _ribbon.anchor_right = 0.5
	_ribbon.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_ribbon.offset_top = -26.0
	_ribbon.offset_bottom = -26.0 + RIBBON_H
	_ribbon.custom_minimum_size = Vector2(380, RIBBON_H)
	add_child(_ribbon)
	var row := UIKit.hbox(12, BoxContainer.ALIGNMENT_CENTER)
	_ribbon.add_child(row)
	if icon_name != "":
		_icon = UIKit.icon_rect(icon_name, 40)
		row.add_child(_icon)
	_title = UIKit.label("", "Title")
	_title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(_title)

	close_button = UIKit.close_button(func(): closed.emit())
	close_button.anchor_left = 1.0; close_button.anchor_right = 1.0
	close_button.offset_left = -60.0; close_button.offset_right = 12.0
	close_button.offset_top = -14.0; close_button.offset_bottom = 58.0
	add_child(close_button)
	resized.connect(_fit_title)
	set_title(title)
	return self

func set_title(text: String) -> void:
	_title.text = UIKit.clean(text)
	_fit_title()

func set_icon(texture: Texture2D) -> void:
	if _icon:
		_icon.texture = texture

# Long names shrink to stay on the ribbon, between the frame's corners.
func _fit_title() -> void:
	var room := size.x - 124.0 - 190.0 - (52.0 if _icon else 0.0)
	if size.x < 10.0:
		return
	var fs := 40
	var f := _title.get_theme_font("font")
	while fs > 24 and f.get_string_size(_title.text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x > room:
		fs -= 2
	_title.add_theme_font_size_override("font_size", fs)

# The body as one scrolling column (created on first use).
func list(sep: int = 10) -> VBoxContainer:
	if _list == null:
		_list = UIKit.scroll_list(body, sep)
	return _list

func scroller() -> ScrollContainer:
	return list().get_parent().get_parent()

# How tall the window needs to be to show everything without scrolling, or 0 if
# it should keep the size it was designed at (its body isn't a single list).
func natural_height() -> float:
	if _list == null or scroller().get_parent() != body:
		return 0.0
	var h := 56.0 + 36.0 + _list.get_parent_control().get_combined_minimum_size().y + 6.0
	for area: Control in [header, footer]:
		if area.visible:
			h += area.get_combined_minimum_size().y + 12.0
	for c in body.get_children():
		if c != scroller() and c is Control and c.visible:
			h += c.get_combined_minimum_size().y + 10.0
	return h
