extends Control

# A small tray above the build drawer: pick which style of house (or tree) to
# place. Slides in from the left.

signal sprite_selected(building_id: String, sprite_path: String)

const HIDDEN_X: float = -900.0

var _building_id: String = ""
var _title: Label
var _row: HBoxContainer
var _box: Control

func _ready() -> void:
	visible = false
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	SignalBus.close_all_panels.connect(_slide_out)
	_box = UIKit.card("Drawer")
	_box.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_box)
	var col := UIKit.vbox(6)
	_box.add_child(col)
	var head := UIKit.hbox(12)
	_title = UIKit.label("", "H2")
	_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(_title)
	head.add_child(UIKit.close_button(_slide_out, 58))
	col.add_child(head)
	_row = UIKit.hbox(8)
	col.add_child(_row)

func show_for_building(building_id: String, variants: Array) -> void:
	_building_id = building_id
	_title.text = "Choose a style: %s" % str(DataManager.get_building(building_id).get("name", building_id))
	UIKit.clear(_row)
	var tight: bool = UIManager.is_compact()      # short screens: stay clear of the top bar
	for variant in variants:
		var b := KitButton.new()
		b.theme_type_variation = "Row"
		b.custom_minimum_size = Vector2(136 if tight else 150, 112 if tight else 164)
		var col := UIKit.vbox(2, BoxContainer.ALIGNMENT_CENTER)
		col.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		col.offset_top = 6; col.offset_bottom = -12
		b.add_child(col)
		var path: String = variant["path"]
		col.add_child(UIKit.rect(UIKit.building_thumb(building_id, path), 58 if tight else 104))
		col.add_child(UIKit.centered(UIKit.label(variant["label"], "Strong")))
		b.pressed.connect(func(): _on_sprite_chosen(path))
		_row.add_child(b)
	_slide_in()

func _on_sprite_chosen(sprite_path: String) -> void:
	sprite_selected.emit(_building_id, sprite_path)
	_slide_out()

var _slide: Tween
func _slide_in() -> void:
	visible = true
	_box.reset_size()
	await get_tree().process_frame
	var vp := get_viewport_rect().size
	var ins: Vector4 = UIManager.safe_insets()
	var menu := get_node_or_null("../BuildMenu")
	var bottom: float = menu.covered_height() if menu and menu.has_method("covered_height") else 390.0
	position = Vector2(HIDDEN_X, vp.y - bottom - _box.size.y - 8.0)
	UIKit.stagger(_row, 0.04)
	if _slide:
		_slide.kill()      # or the last goodbye would hide it again
	_slide = create_tween()
	var tween := _slide
	tween.tween_property(self, "position:x", ins.x + 14.0, 0.22).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC)

func _slide_out() -> void:
	if not visible:
		return
	if _slide:
		_slide.kill()
	_slide = create_tween()
	var tween := _slide
	tween.tween_property(self, "position:x", HIDDEN_X, 0.16).set_ease(Tween.EASE_IN).set_trans(Tween.TRANS_CUBIC)
	tween.tween_callback(func(): visible = false)
