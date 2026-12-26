extends CanvasLayer

# A few words beside a control: why a greyed-out button won't work. There is only
# ever one, so tapping again and again renews it instead of piling up messages.
# Use UIKit.hint(control, text).

const MOST := 470.0        # wider than this and it wraps

static var _now: CanvasLayer = null

var _of: Control
var _host: Control         # the window it's in
var _at: Rect2
var _text := ""
var _box: PanelContainer
var _left := 0.0

static func show_for(c: Control, text: String) -> void:
	if not c.is_inside_tree() or text == "":
		return
	if is_instance_valid(_now) and not _now.is_queued_for_deletion():
		if _now._of == c and _now._text == text:
			_now._left = _seconds(text)
			return
		_now.queue_free()
	_now = new()
	_now._of = c
	_now._text = text
	_now._host = c
	while _now._host.get_parent() is Control:
		_now._host = _now._host.get_parent()
	c.get_tree().root.add_child(_now)

static func _seconds(text: String) -> float:
	return 1.3 + text.length() * 0.035

func _ready() -> void:
	layer = 110            # over windows, questions and the tutorial, under urgent messages
	process_mode = Node.PROCESS_MODE_ALWAYS
	_left = _seconds(_text)
	_box = UIKit.card("Tray")
	_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var row := UIKit.hbox(10)
	row.add_child(UIKit.glyph_rect("info", 26, UIKit.CREAM_GOLD))
	var l := UIKit.label(_text, "LightBody")
	if l.get_theme_font("font", "Label").get_string_size(_text, HORIZONTAL_ALIGNMENT_LEFT, -1, 22).x > MOST:
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.custom_minimum_size.x = MOST
	row.add_child(l)
	_box.add_child(UIKit.margin(row, 4, 2))
	_box.modulate.a = 0.0
	add_child(_box)
	_box.create_tween().tween_property(_box, "modulate:a", 1.0, 0.1).set_delay(0.02)

# The next tap anywhere else means it has been read.
func _input(e: InputEvent) -> void:
	if e is InputEventMouseButton and e.pressed and not _at.has_point(e.position):
		_left = minf(_left, 0.18)

# Stays with its button, above it so the thumb doesn't hide the words, and goes
# when the window does. Lists are often rebuilt under the player's finger; the
# words then stay where the button was.
func _process(delta: float) -> void:
	_left -= delta
	var here := is_instance_valid(_of) and _of.is_inside_tree()
	if _left <= 0.0 or not is_instance_valid(_host) or not _host.is_visible_in_tree() or UIManager.is_closing(_host) \
			or (here and not _of.is_visible_in_tree()):
		queue_free()
		return
	if here:
		_at = _of.get_global_transform_with_canvas() * Rect2(Vector2.ZERO, _of.size)
	if _left < 0.18:
		_box.modulate.a = _left / 0.18
	_box.reset_size()
	var view := _box.get_viewport_rect().size
	if not Rect2(Vector2.ZERO, view).has_point(_at.get_center()):      # slid or scrolled away
		queue_free()
		return
	var ins: Vector4 = UIManager.safe_insets()
	var y := _at.position.y - _box.size.y - 8.0
	if y < ins.y + 6.0:
		y = _at.end.y + 8.0
	_box.position = Vector2(
		clampf(_at.get_center().x - _box.size.x / 2.0, ins.x + 8.0, maxf(ins.x + 8.0, view.x - ins.z - _box.size.x - 8.0)),
		clampf(y, ins.y + 6.0, maxf(ins.y + 6.0, view.y - _box.size.y - 8.0)))
