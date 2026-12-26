class_name KitButton
extends Button

# A Button that squashes when pressed and is easier to hit than it looks: on
# touch the clickable area grows to a full thumb (see MIN_HIT), which lets small
# buttons sit in dense rows without becoming fiddly. A thumb also rolls a few
# millimetres between landing and lifting, so a held button forgives that (ROLL),
# and a greyed-out one says what's in the way when tapped (why).

const MIN_HIT := 84.0
const ROLL := 64.0         # how far the finger may wander from where it landed

# Why it's greyed out, in a few words. Without one a tap only shakes it.
var why := ""

var squash := 0.94
var hit_grow := true
var _tw: Tween
var _held := false:
	set(v):
		_held = v
		if v: _pressing = self
		elif _pressing == self: _pressing = null
static var _pressing: KitButton = null      # the one under the finger, if any
var _press_at := Vector2.ZERO
var _refused := false      # the finger landed while it was greyed out

func _ready() -> void:
	button_down.connect(_down)
	button_up.connect(_up)
	resized.connect(func(): pivot_offset = size / 2.0)
	pivot_offset = size / 2.0

# Godot pins a button's icon to the edge while centring its text. This keeps the
# two together: a blank stands in for the icon (so text and minimum size work out
# as usual) and the picture is drawn right beside the words.
static var _blank: Texture2D
var _pic: Texture2D

func set_picture(t: Texture2D) -> void:
	if _blank == null:
		_blank = ImageTexture.create_from_image(Image.create_empty(64, 64, false, Image.FORMAT_RGBA8))
	_pic = t
	icon = _blank
	queue_redraw()

# Greyed-out words read as a smudge with the dark outline still round them
var _greyed := false
func _outline() -> void:
	if _greyed: add_theme_constant_override("outline_size", 0)
	else: remove_theme_constant_override("outline_size")

func _draw() -> void:
	if disabled != _greyed:
		_greyed = disabled
		_outline.call_deferred()
	if _pic == null:
		return
	var mode := get_draw_mode()
	var state: String = {DRAW_PRESSED: "pressed", DRAW_HOVER: "hover", DRAW_DISABLED: "disabled", DRAW_HOVER_PRESSED: "pressed"}.get(mode, "normal")
	var sb := get_theme_stylebox(state)
	var px := float(get_theme_constant("icon_max_width"))
	if px <= 0.0:
		px = 32.0
	var gap := float(get_theme_constant("h_separation"))
	var inner := Rect2(sb.get_margin(SIDE_LEFT), sb.get_margin(SIDE_TOP),
		size.x - sb.get_margin(SIDE_LEFT) - sb.get_margin(SIDE_RIGHT), size.y - sb.get_margin(SIDE_TOP) - sb.get_margin(SIDE_BOTTOM))
	var tw := get_theme_font("font").get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, get_theme_font_size("font_size")).x
	var x := inner.position.x + maxf(0.0, (inner.size.x - tw - px - gap) / 2.0)
	var ts := _pic.get_size()
	var k := px / maxf(ts.x, ts.y)
	var box := ts * k
	draw_texture_rect(_pic, Rect2(Vector2(x + (px - box.x) / 2.0, inner.position.y + (inner.size.y - box.y) / 2.0), box), false,
		get_theme_color({"pressed": "icon_pressed_color", "hover": "icon_hover_color", "disabled": "icon_disabled_color"}.get(state, "icon_normal_color")))

# Godot drops a press the moment the pointer is outside this.
func _has_point(p: Vector2) -> bool:
	return _on_me(p) or (_held and p.distance_to(_press_at) <= ROLL)

func _on_me(p: Vector2) -> bool:
	if Rect2(Vector2.ZERO, size).has_point(p):
		return true
	if not hit_grow:
		return false
	var more := ((Vector2(MIN_HIT, MIN_HIT) - size) / 2.0).clampf(0.0, 10.0)
	if not Rect2(-more, size + more * 2.0).has_point(p):
		return false
	# The extra never reaches onto the button next door.
	var q := get_transform() * p
	for c in get_parent().get_children():
		if c != self and c is BaseButton and c.visible and c.get_rect().has_point(q):
			return false
	return true

# Runs before Button's own handling, and for greyed-out buttons too. The first
# finger arrives as a mouse click and then as a touch; the others only as touches.
func _gui_input(e: InputEvent) -> void:
	if not (e is InputEventScreenTouch or (e is InputEventMouseButton and e.button_index == MOUSE_BUTTON_LEFT)):
		return
	if e.pressed:
		if not _held or e is InputEventMouseButton:      # a click always starts afresh
			_held = true
			_press_at = e.position
			_refused = disabled
	elif _held:
		var near := _has_point(e.position)
		_held = false
		if not disabled:
			return
		if scale != Vector2.ONE:
			_up()          # greyed out while held: Button won't say it was let go
		if _refused and near and not e.canceled:
			refuse(why)

func _notification(what: int) -> void:
	match what:
		NOTIFICATION_SCROLL_BEGIN:       # the finger is moving the list, not pressing
			if _held:
				_held = false
				_up()
		NOTIFICATION_VISIBILITY_CHANGED, NOTIFICATION_EXIT_TREE, NOTIFICATION_WM_WINDOW_FOCUS_OUT:
			_held = false

# Returns once no button inside `area` is under a finger. Windows wait for this
# before rebuilding their rows, or the press would go down with the old button.
static func let_go(area: Node) -> void:
	var tree := area.get_tree()
	var until := Time.get_ticks_msec() + 2000        # in case the lift never arrives
	while is_instance_valid(_pressing) and is_instance_valid(area) and area.is_ancestor_of(_pressing) and Time.get_ticks_msec() < until:
		await tree.process_frame

# Greys the button out for a reason, or with "" lets it work again.
func block(reason: String) -> void:
	why = reason
	disabled = reason != ""

# "Not now": a shake, and the reason beside it.
func refuse(reason: String) -> void:
	UIKit.shake(self)
	AudioManager.play("error", 0.05, 250)
	UIKit.hint(self, reason)

func _down() -> void:
	if _tw: _tw.kill()
	_tw = create_tween()
	_tw.tween_property(self, "scale", Vector2(squash, squash), 0.05)

func _up() -> void:
	release_focus()     # or Space and Enter would press it again, even behind a window
	if _tw: _tw.kill()
	_tw = create_tween()
	_tw.tween_property(self, "scale", Vector2.ONE, 0.28).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
