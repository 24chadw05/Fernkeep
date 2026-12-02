extends Area2D
class_name BuildingNode

# Visual representation of a placed building on the world map.
# Each BuildingNode is spawned by GameManager when a building is placed or loaded from save.
# Click detection uses _unhandled_input + manual bounds check instead of Area2D._input_event,
# because _input_event requires viewport.physics_object_picking = true (off by default in Godot 4).
# The bounds approach also works correctly with camera zoom and Mac trackpad single-tap.

var placed_building: PlacedBuilding = null
# The sprite hangs off a pivot at the middle of the building's base, so pops
# and squishes plant the building on the ground instead of growing from a corner.
var _body: Node2D = null
var _px_size := Vector2.ZERO

# Sprite asset map — add entries here as real sprites are created.
# Any building_id not listed falls back to the white placeholder box.
const SPRITE_MAP: Dictionary = {
	"house":             "res://assets/buildings/House_Cottage.png",
	"town_hall":         "res://assets/buildings/Town_Hall.png",
	"tavern":            "res://assets/buildings/Tavern.png",
	"market":            "res://assets/buildings/Market.png",
	"trade_port":        "res://assets/buildings/Trade_Port.png",
	"guild_hall":        "res://assets/buildings/Guild_Hall.png",
	"magic_tower":       "res://assets/buildings/Magic_Tower.png",
	"farm":              "res://assets/buildings/Farm.png",
	"blacksmith":        "res://assets/buildings/Blacksmith.png",
	"logging_camp":      "res://assets/buildings/Logging_Camp.png",
	"mining_operation":  "res://assets/buildings/Mining_Operation.png",
	"tree":              "res://assets/decor/Tree_1.png",
	"flower_bed":        "res://assets/decor/Flower_Bed.png",
	"well":              "res://assets/buildings/Well_Hay_1.png",
}

func setup(building: PlacedBuilding) -> void:
	placed_building = building
	var bsize   = building.get_size()
	var px_size = Vector2(bsize.x * 64, bsize.y * 64)

	# Collision shape — used for physics queries (not click detection).
	# Centred at px_size / 2 so the top-left corner of the node aligns with the grid origin.
	var shape          = RectangleShape2D.new()
	shape.size         = px_size
	$CollisionShape2D.shape    = shape
	$CollisionShape2D.position = px_size / 2.0

	# Border / selection highlight — resized to match footprint
	$Border.size = px_size

	# Use the chosen variant sprite if set, otherwise fall back to SPRITE_MAP default.
	var sprite_path = building.sprite_path if building.sprite_path != "" else SPRITE_MAP.get(building.building_id, "")
	if building.building_id == "trade_port" and building.is_broken():
		sprite_path = "res://assets/buildings/Trade_Port_Broken.png"
	if sprite_path != "" and ResourceLoader.exists(sprite_path):
		$Visual.visible = false   # hide placeholder when a real sprite exists
		$Border.visible = false   # no footprint shading — let the grass show through

		var tex: Texture2D = load(sprite_path)
		_px_size = px_size
		_body = Node2D.new()
		_body.position = Vector2(px_size.x / 2.0, px_size.y)
		_body.z_index = 1                 # render above border/shadow
		add_child(_body)
		var spr            = Sprite2D.new()
		spr.texture        = tex
		spr.centered       = false        # anchor at top-left to match the grid cell
		spr.scale          = px_size / Vector2(tex.get_width(), tex.get_height())
		spr.position       = Vector2(-px_size.x / 2.0, -px_size.y)
		_body.add_child(spr)
		_add_smoke(sprite_path, px_size / Vector2(tex.get_width(), tex.get_height()))
		_add_night_light(building, px_size)
	else:
		# Placeholder: white filled box with a 1 px inset so the border is visible
		$Visual.position = Vector2(1, 1)
		$Visual.size     = px_size - Vector2(2, 2)

	# Name label removed — buildings are identified by their sprite
	$NameLabel.visible = false

	# Prevent world-space Controls from intercepting GUI hover checks
	$Border.mouse_filter    = Control.MOUSE_FILTER_IGNORE
	$Visual.mouse_filter    = Control.MOUSE_FILTER_IGNORE
	$NameLabel.mouse_filter = Control.MOUSE_FILTER_IGNORE


# ── life: chimney smoke and lamplight ────────────────────────────────────────

# Chimney tops, in art pixels of each sprite (tools/art/buildings.py draws
# them; one art pixel is 4 file pixels). Buildings not listed have no chimney.
const CHIMNEYS: Dictionary = {
	"res://assets/buildings/House_Cottage.png": Vector2(30, 7),
	"res://assets/buildings/House_Timber.png": Vector2(30, 7),
	"res://assets/buildings/House_Stone.png": Vector2(30, 7),
	"res://assets/buildings/House_Hay_3.png": Vector2(26, 7),
	"res://assets/buildings/House_Hay_4_Purple.png": Vector2(30, 7),
	"res://assets/buildings/Fern_h_house1_2x2.png": Vector2(30, 7),
	"res://assets/buildings/Tavern.png": Vector2(44, 5),
	"res://assets/buildings/Grand_Tavern.png": Vector2(52, 5),
	"res://assets/buildings/Restaurant.png": Vector2(44, 7),
	"res://assets/buildings/Guild_Hall.png": Vector2(16, 3),
	"res://assets/buildings/Blacksmith.png": Vector2(11, 2),
}

func _add_smoke(sprite_path: String, sprite_scale: Vector2) -> void:
	if not CHIMNEYS.has(sprite_path):
		return
	var p := CPUParticles2D.new()
	p.texture = load("res://assets/fx/smoke.png")
	p.position = CHIMNEYS[sprite_path] * 4.0 * sprite_scale
	p.z_index = 2
	p.amount = 7
	p.lifetime = 3.6
	p.preprocess = 3.6
	p.direction = Vector2(0.25, -1)
	p.spread = 12.0
	p.gravity = Vector2(6, -4)
	p.initial_velocity_min = 14.0
	p.initial_velocity_max = 22.0
	p.scale_amount_min = 0.7
	p.scale_amount_max = 1.0
	var grow := Curve.new()
	grow.add_point(Vector2(0, 0.6))
	grow.add_point(Vector2(1, 1.8))
	p.scale_amount_curve = grow
	var fade := Gradient.new()
	fade.set_color(0, Color(1, 1, 1, 0.75))
	fade.set_color(1, Color(1, 1, 1, 0.0))
	p.color_ramp = fade
	# the forge breathes darker, busier smoke
	if sprite_path.ends_with("Blacksmith.png"):
		p.amount = 10
		p.modulate = Color(0.7, 0.68, 0.66)
	add_child(p)

# A warm pool of light at the door, switched on at night by Atmosphere.
func _add_night_light(building: PlacedBuilding, px_size: Vector2) -> void:
	if building.get_data().get("category", "") == "decor":
		return
	var l := PointLight2D.new()
	l.texture = load("res://assets/fx/light.png")
	l.position = Vector2(px_size.x / 2.0, px_size.y * 0.78)
	l.texture_scale = clampf(px_size.x / 220.0, 0.8, 1.5)
	l.color = Color(1.0, 0.74, 0.4)
	l.energy = 0.0
	l.visible = false
	l.add_to_group("night_light")
	add_child(l)
	var atmo = get_tree().get_root().get_node_or_null("Node2D/Atmosphere")
	if atmo:
		atmo.call_deferred("refresh")

# ── feel ─────────────────────────────────────────────────────────────────────

func _squash(keys: Array) -> void:
	if _body == null:
		return
	var tw := create_tween()
	for k in keys:
		tw.tween_property(_body, "scale", k[0], k[1]).set_trans(Tween.TRANS_SINE)

# Just built: drops in squashed, springs up, settles; dust puffs at its feet.
func play_built() -> void:
	if _body == null:
		return
	_body.scale = Vector2(1.18, 0.55)
	_squash([[Vector2(0.93, 1.1), 0.14], [Vector2(1.04, 0.97), 0.1], [Vector2.ONE, 0.12]])
	for x in [0.15, 0.5, 0.85]:
		FX.burst(self, Vector2(_px_size.x * x, _px_size.y - 6), FX.DUST, 6, 70.0, 120.0, 0.6, 1.0)

# Upgraded: a proud little hop and a shower of sparkles.
func play_upgraded() -> void:
	if _body == null:
		return
	_squash([[Vector2(1.08, 0.9), 0.08], [Vector2(0.95, 1.08), 0.12], [Vector2.ONE, 0.16]])
	FX.burst(self, Vector2(_px_size.x / 2.0, _px_size.y * 0.35), FX.SPARKLE, 18, 160.0, 60.0, 1.1, 1.3)

# Tapped: a quick squish so the player knows the tap landed.
func play_tapped() -> void:
	_squash([[Vector2(1.05, 0.94), 0.06], [Vector2.ONE, 0.12]])

# Payday: a few coins hop out of every business that earned.
func play_payday() -> void:
	FX.burst(self, Vector2(_px_size.x / 2.0, _px_size.y * 0.3), FX.COIN, 4, 120.0, 260.0, 0.9, 0.5)

# ── road access marker ────────────────────────────────────────────────────────
# A little signpost bobs over any building whose door has no road, so it's
# easy to see what still needs connecting. GameManager refreshes every
# building's marker whenever roads or buildings change.
var _road_marker: Sprite2D = null

func update_road_marker() -> void:
	var b := placed_building
	var need: bool = b != null and b.building_id != "trade_port" \
		and DataManager.get_building(b.building_id).get("category", "") != "decor" \
		and not MapManager.has_road_access(b)
	if need and _road_marker == null:
		_road_marker = Sprite2D.new()
		_road_marker.texture = load("res://assets/ui/icons/no_road.png")
		_road_marker.position = Vector2(_px_size.x / 2.0, -14.0)
		_road_marker.z_index = 20
		add_child(_road_marker)
		var tw := _road_marker.create_tween().set_loops()
		tw.tween_property(_road_marker, "position:y", -24.0, 0.7).set_trans(Tween.TRANS_SINE)
		tw.tween_property(_road_marker, "position:y", -14.0, 0.7).set_trans(Tween.TRANS_SINE)
	elif not need and _road_marker != null:
		_road_marker.queue_free()
		_road_marker = null

