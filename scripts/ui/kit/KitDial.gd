class_name KitDial
extends Control

# The season dial: a brass ring whose channel is split into the days of the
# season. Finished days are lit, today fills as the sun crosses the sky, and
# the season's emblem sits in the middle. The clock text rides a small plaque
# underneath.

const SEASON_COLORS := [Color("8fce5a"), Color("ffc93f"), Color("ee8438"), Color("8fcdf2")]

var _icon: TextureRect
var _season := -1
var _shown := -1.0

func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP

func setup(px: float) -> KitDial:
	custom_minimum_size = Vector2(px, px)
	size = custom_minimum_size
	_icon = UIKit.rect(null, px * 0.46)
	UIKit.center_in(self, _icon)
	return self

func _process(_d: float) -> void:
	if _season != TimeManager.current_season_index:
		_season = TimeManager.current_season_index
		_icon.texture = UIKit.season_icon(_season)
		if is_inside_tree():
			UIKit.pop(_icon, 1.25)
		_shown = -1.0
	var t := (TimeManager.get_day_in_season() - 1) + clampf(TimeManager.day_timer / TimeManager.DAY_LENGTH_SECONDS, 0.0, 1.0)
	if absf(t - _shown) > 0.01:     # redraw about twice a second, not every frame
		_shown = t
		queue_redraw()

func _draw() -> void:
	var px := size.x
	draw_texture_rect(UIKit.tex("dial"), Rect2(Vector2(-px * 0.055, -px * 0.055), size * 1.11), false)
	var c := size / 2.0
	var k := px * 1.11 / 150.0            # texture units -> pixels
	var r := (66.0 - 9.5) * k
	var w := 6.2 * k
	var n: int = TimeManager.DAYS_PER_SEASON
	var gap := 0.075
	var step := TAU / n
	var col: Color = SEASON_COLORS[clampi(_season, 0, 3)]
	for i in n:
		var a0 := -PI / 2.0 + step * i + gap
		var a1 := -PI / 2.0 + step * (i + 1) - gap
		draw_arc(c, r, a0, a1, 14, Color(1, 0.9, 0.7, 0.13), w, true)
		var f := clampf(_shown - i, 0.0, 1.0)
		if f > 0.02:
			var a := lerpf(a0, a1, f)
			draw_arc(c, r, a0, a, 14, col if f < 1.0 else col.darkened(0.12), w, true)
			draw_arc(c, r + w * 0.22, a0, a, 14, Color(1, 1, 1, 0.28), w * 0.25, true)
			if f < 1.0:
				draw_circle(c + Vector2.from_angle(a) * r, w * 0.85, Color("fff6d6"))
