class_name KitButton
extends Button

# A Button that squashes when pressed and is easier to hit than it looks: on
# touch the clickable area grows to a full thumb (see MIN_HIT), which lets small
# buttons sit in dense rows without becoming fiddly.

const MIN_HIT := 84.0

var squash := 0.94
var hit_grow := true
var _tw: Tween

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

func _has_point(p: Vector2) -> bool:
	var r := Rect2(Vector2.ZERO, size)
	if hit_grow:
		r = r.grow_individual(minf(10.0, maxf(0.0, (MIN_HIT - size.x) / 2.0)), minf(10.0, maxf(0.0, (MIN_HIT - size.y) / 2.0)),
			minf(10.0, maxf(0.0, (MIN_HIT - size.x) / 2.0)), minf(10.0, maxf(0.0, (MIN_HIT - size.y) / 2.0)))
	return r.has_point(p)

func _down() -> void:
	if _tw: _tw.kill()
	_tw = create_tween()
	_tw.tween_property(self, "scale", Vector2(squash, squash), 0.05)

func _up() -> void:
	release_focus()     # or Space and Enter would press it again, even behind a window
	if _tw: _tw.kill()
	_tw = create_tween()
	_tw.tween_property(self, "scale", Vector2.ONE, 0.28).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
