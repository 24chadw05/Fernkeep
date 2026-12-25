class_name KitFloat
extends Control

# A fishing float on the water: line, bobber, and rings spreading round it.

var out := false         # is the line in the water?
var biting := false
var _t := 0.0
var _rings: Array = []   # [age, strength]
var _cast := 0.0         # 0 → 1 as the float flies out

func cast_line() -> void:
	out = true
	biting = false
	_cast = 0.0
	create_tween().tween_property(self, "_cast", 1.0, 0.45).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	await get_tree().create_timer(0.42).timeout
	ring(1.6)

func ring(strength: float = 1.0) -> void:
	_rings.append([0.0, strength])

func reel_in() -> void:
	out = false
	biting = false
	ring(1.3)

func _process(delta: float) -> void:
	if not is_visible_in_tree():
		return
	_t += delta
	for r in _rings:
		r[0] += delta
	_rings = _rings.filter(func(r): return r[0] < 1.6)
	if biting and fmod(_t, 0.28) < delta:
		ring(1.0)
	elif out and not biting and fmod(_t, 1.7) < delta:
		ring(0.5)
	queue_redraw()

func _draw() -> void:
	var spot := Vector2(size.x * 0.5, size.y * 0.5)
	for r in _rings:
		var k: float = r[0] / 1.6
		draw_set_transform(spot + Vector2(0, 14), 0.0, Vector2(1.0, 0.42))
		draw_arc(Vector2.ZERO, 14.0 + 95.0 * k * r[1], 0.0, TAU, 48, Color(0.93, 0.98, 1.0, 0.7 * (1.0 - k)), 3.5, true)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	if not out:
		return
	var hand := Vector2(size.x + 260.0, size.y * 0.5 - 300.0)
	var dip := (sin(_t * 26.0) * 6.0 + 12.0) if biting else sin(_t * 2.2) * 3.0
	var at := hand.lerp(spot, _cast) + Vector2(0, -170.0 * sin(PI * _cast) + (dip if _cast >= 1.0 else 0.0))
	# the line hangs in a gentle curve
	var pts := PackedVector2Array()
	var sag := Vector2(0, 20.0 if biting else 90.0)
	for i in 21:
		var u := i / 20.0
		pts.append(hand.lerp(at + Vector2(0, -26), u) + sag * sin(PI * u))
	draw_polyline(pts, Color(1, 1, 1, 0.65), 2.0, true)
	draw_line(at + Vector2(0, -34), at + Vector2(0, -12), Color("3a2210"), 4.0, true)
	draw_circle(at, 17.0, Color("3a2210"), true, -1.0, true)
	draw_circle(at, 14.5, Color("f7efe0"), true, -1.0, true)
	draw_colored_polygon(_half(at, 14.5), Color("d23a28"))
	draw_circle(at + Vector2(-5, -6), 3.6, Color(1, 1, 1, 0.75), true, -1.0, true)
	# waterline across the lower half
	draw_set_transform(at + Vector2(0, 12), 0.0, Vector2(1.0, 0.36))
	draw_circle(Vector2.ZERO, 22.0, Color(0.33, 0.60, 0.66, 0.8), true, -1.0, true)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

func _half(c: Vector2, r: float) -> PackedVector2Array:
	var p := PackedVector2Array()
	for i in 17:
		p.append(c + Vector2.from_angle(PI + PI * i / 16.0) * r)
	return p
