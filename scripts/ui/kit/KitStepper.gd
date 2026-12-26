class_name KitStepper
extends HBoxContainer

# − 12 + : a quantity picker big enough for thumbs. Hold a side to run; it
# speeds up the longer it's held. Tapping the number jumps to the maximum and
# back, the way traders actually buy.

signal value_changed(value: int)

var value := 1
var lo := 1
var hi := 9999
var _label: Label
var _minus: KitButton
var _plus: KitButton
var _dir := 0
var _held := 0.0
var _acc := 0.0

func setup(v: int, lo_: int, hi_: int, on_change: Callable, width: float) -> void:
	lo = lo_
	hi = maxi(lo_, hi_)
	add_theme_constant_override("separation", 4)
	size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_minus = UIKit.glyph_button("minus", "paper", Callable(), 60)
	_plus = UIKit.glyph_button("plus", "paper", Callable(), 60)
	_label = UIKit.centered(UIKit.label("", "Num"))
	_label.custom_minimum_size = Vector2(width, 0)
	_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_label.mouse_filter = Control.MOUSE_FILTER_PASS
	_label.gui_input.connect(func(e: InputEvent):
		if e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT:
			set_value(lo if value == hi else hi))
	add_child(_minus)
	add_child(_label)
	add_child(_plus)
	for pair in [[_minus, -1], [_plus, 1]]:
		var d: int = pair[1]
		pair[0].button_down.connect(func(): _dir = d; _held = 0.0; _acc = 0.0; set_value(value + d))
		pair[0].button_up.connect(func(): _dir = 0)
	if on_change.is_valid():
		value_changed.connect(on_change)
	value = clampi(v, lo, hi)
	_show()

func set_range(lo_: int, hi_: int) -> void:
	lo = lo_
	hi = maxi(lo_, hi_)
	value = clampi(value, lo, hi)
	_show()

func set_value(v: int) -> void:
	v = clampi(v, lo, hi)
	if v == value:
		return
	value = v
	_show()
	value_changed.emit(value)

func _show() -> void:
	_label.text = UIKit.commas(value)
	_minus.block("%s is the fewest." % UIKit.commas(lo) if value <= lo else "")
	_plus.block("%s is the most." % UIKit.commas(hi) if value >= hi else "")
	# A button greyed out while held never reports being let go: stop running,
	# or the number would carry on by itself the next time there was room.
	if (_dir < 0 and _minus.disabled) or (_dir > 0 and _plus.disabled):
		_dir = 0

func _process(delta: float) -> void:
	if _dir == 0:
		return
	_held += delta
	if _held < 0.35:
		return
	_acc += delta * clampf(8.0 + (_held - 0.35) * 26.0, 8.0, 90.0)
	var n := int(_acc)
	if n > 0:
		_acc -= n
		set_value(value + n * _dir)
