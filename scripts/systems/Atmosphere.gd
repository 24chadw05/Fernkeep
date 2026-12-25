extends Node2D

# Atmosphere — the vale's light and weather.
#
#  * Day and night: soft dawn, plain daylight, a golden dusk, then a blue night
#    when windows and lamps glow. By default a whole day passes in twenty minutes
#    of play; Settings can tie it to the real clock or keep it always day.
#  * Seasons: World's ground shader greens, browns or whitens the land, Scenery
#    swaps its trees, buildings fade in their snowy roofs.
#  * Weather: spring petals, autumn leaves, winter snow, fireflies on warm
#    nights, and now and then a shower of rain.
#  * Mist at the edge of the map and cloud shadows (sky.gdshader).

const DAY_MINUTES := 20.0
const NIGHT := Color(0.34, 0.41, 0.68)
# hour -> tint; lerped between neighbours
const CURVE: Array = [
	[0.0, NIGHT], [4.6, NIGHT], [5.8, Color(0.80, 0.68, 0.80)], [6.8, Color(1.0, 0.87, 0.78)], [8.2, Color.WHITE],
	[16.2, Color.WHITE], [17.8, Color(1.0, 0.89, 0.72)], [19.0, Color(1.0, 0.74, 0.58)], [20.0, Color(0.66, 0.56, 0.78)],
	[21.2, NIGHT], [24.0, NIGHT],
]

signal night_changed(amount: float)
signal weather_changed(raining: bool)

var debug_hour: float = -1.0    # tests set this to pin the time of day
var raining := false
var night := 0.0

var _modulate := CanvasModulate.new()
var _sky := Polygon2D.new()
var _acc := 10.0
var _drift: CPUParticles2D       # petals, leaves, snow, fireflies
var _rain: CPUParticles2D
var _kind := "-"
var _wet := 0.0
var _spell := 240.0              # seconds until the weather may turn
var _clock := 8.5                # the vale's own time of day
var _last_night := -1.0
var _snow_tween: Tween

func _ready() -> void:
	z_index = 40
	add_child(_modulate)
	var m := ShaderMaterial.new()
	m.shader = load("res://assets/shaders/sky.gdshader")
	m.set_shader_parameter("noise", load("res://assets/world/noise.png"))
	_sky.material = m
	_sky.polygon = PackedVector2Array([Vector2(-16000, -11000), Vector2(16000, -11000), Vector2(16000, 12000), Vector2(-16000, 12000)])
	add_child(_sky)
	_drift = _emitter()
	_rain = _emitter()
	_rain.texture = load("res://assets/fx/streak.png")
	_rain.amount = 520
	_rain.lifetime = 0.9
	_rain.direction = Vector2(-0.12, 1)
	_rain.spread = 1.5
	_rain.gravity = Vector2.ZERO
	_rain.initial_velocity_min = 1100.0
	_rain.initial_velocity_max = 1500.0
	_rain.angle_min = -7.0
	_rain.angle_max = -7.0
	_rain.scale_amount_min = 0.9
	_rain.scale_amount_max = 1.5
	_rain.color = Color(0.85, 0.92, 1.0, 0.55)
	TimeManager.new_season.connect(func(_s, _y): _apply_season(true))
	TimeManager.clock_set.connect(func(): _apply_season(false))
	_apply_season.call_deferred(false)
	refresh.call_deferred()

func _emitter() -> CPUParticles2D:
	var p := CPUParticles2D.new()
	p.emission_shape = CPUParticles2D.EMISSION_SHAPE_RECTANGLE
	p.emitting = false
	p.z_index = 1
	add_child(p)
	return p

func mode() -> String:
	var v = SaveManager.settings.get("daynight", "cycle")
	if v is bool:
		return "cycle" if v else "day"
	return str(v)

func hour_now() -> float:
	if debug_hour >= 0.0:
		return debug_hour
	match mode():
		"day":
			return 12.0
		"clock":
			var t := Time.get_time_dict_from_system()
			return float(t.hour) + float(t.minute) / 60.0
	return _clock

func _process(delta: float) -> void:
	_clock = fmod(_clock + delta * 24.0 / (DAY_MINUTES * 60.0), 24.0)
	# weather falls across whatever part of the world is on screen
	var cam := get_viewport().get_camera_2d()
	if cam:
		var half := get_viewport_rect().size / 2.0 / cam.zoom.x
		for p in [_drift, _rain]:
			p.global_position = cam.get_screen_center_position() - Vector2(0, half.y * 0.25)
			p.emission_rect_extents = Vector2(half.x * 1.2, half.y * 1.1)
	_spell -= delta
	if _spell <= 0.0:
		set_rain(not raining and TimeManager.current_season_index != 3 and randf() < [0.55, 0.3, 0.55, 0.0][TimeManager.current_season_index])
	var wet := move_toward(_wet, 1.0 if raining else 0.0, delta / 8.0)
	if wet != _wet:
		_wet = wet
		_acc = 10.0
		var w := get_node_or_null("../World")
		if w:
			w.set_wet(_wet)
	_acc += delta
	if _acc >= 0.25:
		_acc = 0.0
		_update_light()

func set_rain(on: bool) -> void:
	_spell = randf_range(60.0, 110.0) if on else randf_range(200.0, 420.0)
	if on == raining:
		return
	raining = on
	_rain.emitting = on
	weather_changed.emit(on)

func light_at(h: float) -> Color:
	for i in range(CURVE.size() - 1):
		var a: Array = CURVE[i]
		var b: Array = CURVE[i + 1]
		if h >= float(a[0]) and h <= float(b[0]):
			return (a[1] as Color).lerp(b[1], (h - float(a[0])) / maxf(float(b[0]) - float(a[0]), 0.001))
	return Color.WHITE

func _update_light() -> void:
	var col := light_at(hour_now())
	# lamps: fully on when it's dark, off by day
	night = clampf((0.98 - col.g) / (0.98 - NIGHT.g), 0.0, 1.0)
	_modulate.color = col * Color.WHITE.lerp(Color(0.80, 0.85, 0.93), _wet)
	var m: ShaderMaterial = _sky.material
	m.set_shader_parameter("tint", Vector3(0.86, 0.91, 0.95) * Vector3(_modulate.color.r, _modulate.color.g, _modulate.color.b))
	m.set_shader_parameter("clouds", (1.0 - night) * (1.0 - _wet))
	_update_drift()
	if absf(night - _last_night) > 0.008:
		_last_night = night
		BuildingNode.night = night
		get_tree().call_group("building_node", "apply_atmosphere")
		night_changed.emit(night)

func refresh() -> void:
	_last_night = -1.0
	_update_light()

func _update_drift() -> void:
	var season := clampi(TimeManager.current_season_index, 0, 3)
	var kind: String = ["petals", "", "leaves", "snow"][season]
	if night > 0.6 and season < 2:
		kind = "fireflies"
	if kind == _kind:
		return
	_kind = kind
	_drift.emitting = kind != ""
	if kind == "":
		return
	var p := _drift
	p.texture = load("res://assets/fx/%s.png" % {"petals": "petal", "leaves": "leaf", "snow": "flake", "fireflies": "light"}[kind])
	p.material = BuildingNode.additive() if kind == "fireflies" else null
	p.lifetime = 10.0
	p.preprocess = 10.0
	p.amount = {"petals": 34, "leaves": 40, "snow": 240, "fireflies": 46}[kind]
	p.direction = Vector2(0.45, 1) if kind != "fireflies" else Vector2(0, -1)
	p.spread = 18.0 if kind != "fireflies" else 180.0
	p.gravity = Vector2(9, 14) if kind != "fireflies" else Vector2.ZERO
	p.initial_velocity_min = 26.0 if kind != "fireflies" else 5.0
	p.initial_velocity_max = 62.0 if kind != "fireflies" else 18.0
	p.angle_max = 360.0
	var spin := 110.0 if kind in ["petals", "leaves"] else 0.0
	p.angular_velocity_min = -spin
	p.angular_velocity_max = spin
	p.scale_amount_min = {"petals": 0.28, "leaves": 0.32, "snow": 0.16, "fireflies": 0.05}[kind]
	p.scale_amount_max = {"petals": 0.5, "leaves": 0.6, "snow": 0.5, "fireflies": 0.11}[kind]
	p.color = {"petals": Color(1.0, 0.80, 0.88), "leaves": Color(0.95, 0.58, 0.24), "snow": Color.WHITE, "fireflies": Color(1.0, 0.93, 0.45)}[kind]
	if kind == "fireflies":
		p.color_ramp = BuildingNode.ramp([[0.0, Color(1, 1, 1, 0)], [0.12, Color(1, 1, 1, 1)], [0.3, Color(1, 1, 1, 0.15)], [0.45, Color(1, 1, 1, 1)], [0.62, Color(1, 1, 1, 0.1)], [0.8, Color(1, 1, 1, 1)], [1.0, Color(1, 1, 1, 0)]])
	else:
		p.color_ramp = BuildingNode.ramp([[0.0, Color(1, 1, 1, 0)], [0.12, Color(1, 1, 1, 0.95)], [0.85, Color(1, 1, 1, 0.95)], [1.0, Color(1, 1, 1, 0)]])

func _apply_season(animate: bool) -> void:
	var s := clampi(TimeManager.current_season_index, 0, 3)
	if s == 3:
		set_rain(false)
	_update_drift()
	var world := get_node_or_null("../World")
	if world:
		world.set_season(s, animate)
	var trees := get_node_or_null("../Trees")
	if trees:
		trees.set_season(s)
	var snow := 1.0 if s == 3 else 0.0
	if _snow_tween:
		_snow_tween.kill()
	if animate:
		_snow_tween = create_tween()
		_snow_tween.tween_method(_set_snow, BuildingNode.snow, snow, 5.0)
	else:
		_set_snow(snow)

func _set_snow(v: float) -> void:
	BuildingNode.snow = v
	get_tree().call_group("building_node", "apply_atmosphere")
