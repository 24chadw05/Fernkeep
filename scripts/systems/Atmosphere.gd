extends Node2D

# Atmosphere — the world's light and weather, layered over the map:
#
#  * Day & night follow the player's own clock (like a cozy game should): soft
#    dawn, plain daylight, a golden dusk, then a blue night when every building
#    glows from its windows (BuildingNode adds a light to the "night_light"
#    group). Can be switched off in Settings ("daynight").
#  * Seasons tint the ground: fresh spring, sun-warmed summer, golden autumn,
#    frosty winter — eased in over a few seconds when the season turns.
#  * Cloud shadows drift slowly across the town.
#  * Seasonal weather drifts across the screen: spring petals, autumn leaves,
#    winter snow, and fireflies on summer nights.
#
# The game's own days are only a minute long, which is far too fast for a
# lighting cycle — hence the real clock.

const NIGHT := Color(0.5, 0.53, 0.78)
# hour -> tint; lerped between neighbours
const CURVE: Array = [
	[0.0, NIGHT], [5.0, NIGHT], [6.5, Color(0.93, 0.78, 0.74)], [8.0, Color.WHITE],
	[17.0, Color.WHITE], [18.6, Color(1.0, 0.82, 0.64)], [20.0, Color(0.62, 0.6, 0.82)],
	[21.5, NIGHT], [24.0, NIGHT],
]
const SEASON_TINTS: Array = [
	Color(1.0, 1.0, 1.0),        # Spring
	Color(1.04, 1.03, 0.9),      # Summer
	Color(1.16, 0.95, 0.7),      # Autumn
	Color(0.96, 0.98, 1.04),     # Winter (the snow itself is its own tiles)
]
const CLOUDS := 4
const CLOUD_SPEED := Vector2(14.0, 3.0)   # px/s

var debug_hour: float = -1.0    # tests set this to pin the time of day

var _modulate: CanvasModulate
var _clouds: Array = []
var _cloud_tex: Texture2D
var _acc := 10.0
var _last_night := -1.0
var _weather: CPUParticles2D
var _night := 0.0

func _ready() -> void:
	_modulate = CanvasModulate.new()
	add_child(_modulate)
	z_index = 40   # clouds pass over buildings and people
	_cloud_tex = load("res://assets/fx/cloud_shadow.png")
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	for i in CLOUDS:
		var s := Sprite2D.new()
		s.texture = _cloud_tex
		s.scale = Vector2(2.0, 2.0) * rng.randf_range(0.8, 1.3)
		s.position = Vector2(
			rng.randf_range(MapLayout.VIEW_MIN.x, MapLayout.VIEW_MAX.x) * 64.0,
			rng.randf_range(MapLayout.VIEW_MIN.y, MapLayout.VIEW_MAX.y) * 64.0)
		add_child(s)
		_clouds.append(s)
	_weather = CPUParticles2D.new()
	_weather.local_coords = true   # weather is screen weather: it moves with the view
	_weather.emission_shape = CPUParticles2D.EMISSION_SHAPE_RECTANGLE
	_weather.z_index = 1
	add_child(_weather)
	TimeManager.new_season.connect(func(_s, _y): _apply_season(true))
	SaveManager.game_loaded.connect(func(): _apply_season(false))
	call_deferred("_apply_season", false)
	_update_light()

func _process(delta: float) -> void:
	var lo := Vector2(MapLayout.VIEW_MIN) * 64.0 - Vector2(800, 400)
	var hi := Vector2(MapLayout.VIEW_MAX) * 64.0 + Vector2(800, 400)
	for s in _clouds:
		s.position += CLOUD_SPEED * delta
		if s.position.x > hi.x:
			s.position.x = lo.x
		if s.position.y > hi.y:
			s.position.y = lo.y
	# weather falls across whatever part of the world is on screen
	var cam := get_viewport().get_camera_2d()
	if cam:
		var half := get_viewport_rect().size / 2.0 / cam.zoom.x
		_weather.global_position = cam.get_screen_center_position() - Vector2(0, half.y * 0.3)
		_weather.emission_rect_extents = Vector2(half.x * 1.2, half.y * 0.9)
	_acc += delta
	if _acc >= 5.0:          # light changes slowly; no need to touch it every frame
		_acc = 0.0
		_update_light()

func hour_now() -> float:
	if debug_hour >= 0.0:
		return debug_hour
	var t := Time.get_time_dict_from_system()
	return float(t.hour) + float(t.minute) / 60.0

func _update_light() -> void:
	var enabled := bool(SaveManager.settings.get("daynight", true))
	var h := hour_now() if enabled else 12.0
	var col := Color.WHITE
	for i in range(CURVE.size() - 1):
		var a: Array = CURVE[i]
		var b: Array = CURVE[i + 1]
		if h >= float(a[0]) and h <= float(b[0]):
			var t := (h - float(a[0])) / maxf(float(b[0]) - float(a[0]), 0.001)
			col = (a[1] as Color).lerp(b[1], t)
			break
	_modulate.color = col
	# lamps: fully on when it's dark, off by day
	var night := clampf((1.0 - col.v) / (1.0 - NIGHT.v), 0.0, 1.0)
	_night = night
	_update_weather()
	if absf(night - _last_night) > 0.01:
		_last_night = night
		for l in get_tree().get_nodes_in_group("night_light"):
			l.visible = night > 0.05
			l.energy = 0.8 * night
	# clouds are a daytime thing — at night they'd just be dark blobs
	for s in _clouds:
		s.modulate.a = 1.0 - night

func refresh() -> void:
	_last_night = -1.0
	_update_light()

# One emitter, reconfigured per season. Summer only has weather at night.
func _update_weather() -> void:
	if _weather == null:
		return
	var season := clampi(TimeManager.current_season_index, 0, 3)
	var kind: String = ["petals", "fireflies" if _night > 0.5 else "", "leaves", "snow"][season]
	if _weather.get_meta("kind", "-") == kind:
		return
	_weather.set_meta("kind", kind)
	_weather.emitting = kind != ""
	if kind == "":
		return
	_weather.texture = load({"petals": "res://assets/fx/leaf.png", "leaves": "res://assets/fx/leaf.png",
		"snow": "res://assets/fx/smoke.png", "fireflies": "res://assets/fx/sparkle.png"}[kind])
	_weather.lifetime = 9.0
	_weather.preprocess = 9.0
	_weather.amount = {"petals": 26, "leaves": 34, "snow": 90, "fireflies": 30}[kind]
	_weather.direction = Vector2(0.35, 1)
	_weather.spread = 20.0
	_weather.gravity = Vector2(10, 18) if kind != "fireflies" else Vector2.ZERO
	_weather.initial_velocity_min = 20.0
	_weather.initial_velocity_max = 45.0
	_weather.angular_velocity_min = -90.0
	_weather.angular_velocity_max = 90.0
	_weather.scale_amount_min = 0.8
	_weather.scale_amount_max = 1.4
	var fade := Gradient.new()
	match kind:
		"petals":
			_weather.color = Color(1.0, 0.72, 0.82)
		"leaves":
			_weather.color = Color(0.95, 0.55, 0.2)
		"snow":
			_weather.color = Color(1, 1, 1)
			_weather.scale_amount_min = 0.5
			_weather.scale_amount_max = 0.9
			_weather.angular_velocity_min = 0.0
			_weather.angular_velocity_max = 0.0
		"fireflies":
			_weather.color = Color(1.0, 0.95, 0.45)
			_weather.direction = Vector2(0, -1)
			_weather.spread = 180.0
			_weather.initial_velocity_min = 4.0
			_weather.initial_velocity_max = 14.0
	fade.set_color(0, Color(1, 1, 1, 0.0))
	fade.add_point(0.15, Color(1, 1, 1, 1.0))
	fade.add_point(0.8, Color(1, 1, 1, 1.0))
	fade.set_color(fade.get_point_count() - 1, Color(1, 1, 1, 0.0))
	_weather.color_ramp = fade

func _apply_season(animate: bool) -> void:
	_update_weather()
	var w := get_parent().get_node_or_null("TileMap")
	if w and w.has_method("set_winter"):
		w.set_winter(TimeManager.current_season_index == 3)
	var world := get_parent().get_node_or_null("TileMap") as TileMap
	if world == null:
		return
	var tint: Color = SEASON_TINTS[clampi(TimeManager.current_season_index, 0, 3)]
	for n in get_tree().get_nodes_in_group("season_tint"):
		if animate:
			create_tween().tween_property(n, "modulate", tint, 4.0)
		else:
			n.modulate = tint
	for layer in world.get_layers_count():
		if animate:
			var from := world.get_layer_modulate(layer)
			create_tween().tween_method(func(c): world.set_layer_modulate(layer, c), from, tint, 4.0)
		else:
			world.set_layer_modulate(layer, tint)
