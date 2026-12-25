class_name KitHearth
extends Control

# The kitchen fire: a stone hearth with a pot over flames that grow with the
# heat, and bubbles and steam once it's simmering. 420 × 320.

var heat := 0.2
var simmering := false
var _t := 0.0
var _back: Texture2D
var _pot: Texture2D
var _bits: Array = []      # steam: [x, y, age, size]

const SIZE := Vector2(420, 320)

func _init() -> void:
	custom_minimum_size = SIZE
	mouse_filter = Control.MOUSE_FILTER_IGNORE

func _ready() -> void:
	_back = UIKit.tex("hearth")
	_pot = UIKit.tex("hearth_pot")

func _process(delta: float) -> void:
	if not is_visible_in_tree():
		return
	_t += delta
	for b in _bits:
		b[2] += delta
		b[1] -= delta * 46.0
	_bits = _bits.filter(func(b): return b[2] < 1.5)
	if simmering and _bits.size() < 14 and randf() < delta * 9.0:
		_bits.append([randf_range(-52, 52), 0.0, 0.0, randf_range(12, 24)])
	queue_redraw()

func _tongue(x: float, w: float, h: float, phase: float, col: Color) -> void:
	var base := Vector2(SIZE.x * 0.5 + x, SIZE.y * 0.845)
	var pts := PackedVector2Array()
	var lean := sin(_t * 7.0 + phase) * w * 0.28
	for i in 13:
		var u := i / 12.0
		var half := w * 0.5 * sin(PI * minf(0.16 + u * 0.84, 1.0)) * (1.0 - u * 0.25)
		pts.append(base + Vector2(-half + lean * u * u, -h * u))
	for i in range(12, -1, -1):
		var u := i / 12.0
		var half := w * 0.5 * sin(PI * minf(0.16 + u * 0.84, 1.0)) * (1.0 - u * 0.25)
		pts.append(base + Vector2(half + 0.5 + lean * u * u, -h * u))
	draw_colored_polygon(pts, col)

func _draw() -> void:
	if _back:
		draw_texture_rect(_back, Rect2(Vector2.ZERO, SIZE), false)
	var glow := UIKit.tex("glow")
	var flick := 0.92 + 0.08 * sin(_t * 11.0) * sin(_t * 5.3)
	var g := (150.0 + 250.0 * heat) * flick
	draw_texture_rect(glow, Rect2(Vector2(SIZE.x * 0.5 - g * 0.5, SIZE.y * 0.74 - g * 0.5), Vector2(g, g)), false, Color(1.0, 0.55, 0.16, 0.35 + 0.5 * heat))
	var h := 26.0 + 122.0 * heat
	for layer in [[1.0, Color("e2521b")], [0.72, Color("ff9a24")], [0.42, Color("ffe27a")]]:
		var k: float = layer[0]
		for e in [[-62, 46, 0.62, 0.0], [-32, 56, 0.86, 1.7], [0, 62, 0.8, 3.1], [32, 56, 0.84, 4.4], [62, 46, 0.6, 5.6]]:
			var hh: float = h * e[2] * k * (0.88 + 0.12 * sin(_t * 9.0 + e[3] * 2.0))
			_tongue(e[0], e[1] * (0.55 + 0.45 * k), hh, e[3], layer[1])
	if _pot:
		var wobble := sin(_t * 30.0) * 1.2 if simmering else 0.0
		draw_texture_rect(_pot, Rect2(Vector2(wobble, 0), SIZE), false)
	for b in _bits:
		var k: float = b[2] / 1.5
		var s: float = b[3] * (1.0 + 1.6 * k) * 2.0
		draw_texture_rect(glow, Rect2(Vector2(SIZE.x * 0.5 + b[0] + sin(_t * 2.0 + b[3]) * 8.0 - s * 0.5, SIZE.y * 0.36 + b[1] - s * 0.5), Vector2(s, s)), false, Color(1, 1, 1, 0.42 * (1.0 - k)))
