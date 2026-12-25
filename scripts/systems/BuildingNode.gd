extends Node2D
class_name BuildingNode

# A placed building on the map: its painted sprite standing on its footprint,
# with a cast shadow, windows that glow after dark, snow on the roof in winter
# and smoke at the chimney. The node sits at the middle of the footprint, so the
# y-sort puts people and trees correctly in front of or behind it.

# The default picture of each type, for menus and cards.
const SPRITE_MAP: Dictionary = {
	"house":             "res://assets/buildings/house_cottage_t1.png",
	"town_hall":         "res://assets/buildings/town_hall_t1.png",
	"tavern":            "res://assets/buildings/tavern_t1.png",
	"market":            "res://assets/buildings/market_t1.png",
	"trade_port":        "res://assets/buildings/trade_port_t1.png",
	"guild_hall":        "res://assets/buildings/guild_hall_t1.png",
	"magic_tower":       "res://assets/buildings/magic_tower_t1.png",
	"farm":              "res://assets/buildings/farm_t1.png",
	"blacksmith":        "res://assets/buildings/blacksmith_t1.png",
	"logging_camp":      "res://assets/buildings/logging_camp_t1.png",
	"mining_operation":  "res://assets/buildings/mining_operation_t1.png",
	"tree":              "res://assets/world/trees/oak.png",
	"flower_bed":        "res://assets/buildings/flower_bed.png",
	"well":              "res://assets/buildings/well.png",
	"lamp":              "res://assets/buildings/lamp.png",
	"bench":             "res://assets/buildings/bench.png",
	"hedge":             "res://assets/buildings/hedge.png",
	"rose_arch":         "res://assets/buildings/rose_arch.png",
	"statue":            "res://assets/buildings/statue.png",
	"fountain":          "res://assets/buildings/fountain.png",
}

# How bright the night is (0..1) and how much snow lies; Atmosphere sets both.
static var night: float = 0.0
static var snow: float = 0.0

var placed_building: PlacedBuilding = null
var key: String = ""
var _body: Node2D          # everything that hops and squishes
var _day: Sprite2D
var _snow: Sprite2D
var _glow: Array = []
var _road_marker: Sprite2D = null

static var _add_mat: CanvasItemMaterial
static func additive() -> CanvasItemMaterial:
	if _add_mat == null:
		_add_mat = CanvasItemMaterial.new()
		_add_mat.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
		_add_mat.light_mode = CanvasItemMaterial.LIGHT_MODE_UNSHADED
	return _add_mat

static func sprite_key(b: PlacedBuilding) -> String:
	return SpriteDB.key_for(b.building_id, b.tier, b.sprite_path, b.is_broken(), str(b.get_spec_info().get("sprite", "")))

static func _spr(tex: Texture2D, anchor: Vector2) -> Sprite2D:
	var s := Sprite2D.new()
	s.texture = tex
	s.centered = false
	s.offset = -anchor
	return s

func setup(building: PlacedBuilding) -> void:
	placed_building = building
	key = sprite_key(building)
	_body = Node2D.new()
	if building.building_id == "tree":
		var sh := Scenery.make_tree_shadow(key)
		sh.z_as_relative = false
		sh.z_index = -5
		add_child(sh)
		add_child(_body)
		_body.add_child(Scenery.make_tree(key, building.id.hash() % 2 == 0))
		return
	var shadow := SpriteDB.tex(key, "shadow")
	if shadow:
		var sh := _spr(shadow, SpriteDB.shadow_anchor(key))
		sh.z_as_relative = false
		sh.z_index = -5
		add_child(sh)
	add_child(_body)
	var a := SpriteDB.anchor(key)
	_day = _spr(SpriteDB.tex(key), a)
	_body.add_child(_day)
	var snow_tex := SpriteDB.tex(key, "snow")
	if snow_tex:
		_snow = _spr(snow_tex, a)
		_body.add_child(_snow)
	var glow_tex := SpriteDB.tex(key, "glow")
	if glow_tex:
		var g := _spr(glow_tex, a)
		g.material = additive()
		_body.add_child(g)
		_glow.append([g, 1.0])
	for p in SpriteDB.points(key, "lights"):
		var l := Sprite2D.new()             # a soft pool of lamplight on the ground
		l.texture = load("res://assets/fx/light.png")
		l.material = additive()
		l.modulate = Color(1.0, 0.68, 0.34)
		l.position = p + Vector2(0, 26)
		l.scale = Vector2(1.7, 0.95)
		l.z_as_relative = false
		l.z_index = -3
		add_child(l)
		_glow.append([l, 0.6])
	for p in SpriteDB.points(key, "smoke"):
		_add_smoke(p)
	for p in SpriteDB.points(key, "arcane"):
		_add_motes(p)
	for p in SpriteDB.points(key, "water"):
		_add_water(p)
	add_to_group("building_node")
	apply_atmosphere()

# Called by Atmosphere when the light or the season moves on.
func apply_atmosphere() -> void:
	for g in _glow:
		g[0].visible = night > 0.03
		g[0].modulate.a = night * g[1]
	if _snow:
		_snow.visible = snow > 0.01
		_snow.modulate.a = snow
		_day.visible = snow < 0.99

# The middle of the roof, for floating coins and signs (local pixels).
func top() -> Vector2:
	return Vector2(0, -_height() * 0.72)

func _height() -> float:
	return SpriteDB.anchor(key).y if _day else 200.0

# Does this building's picture cover that world point?
static var _masks: Dictionary = {}
func covers(world_pos: Vector2) -> bool:
	if _day == null:       # a planted tree: its crown, near enough
		var d := (world_pos - global_position) / Vector2(62.0, 78.0) + Vector2(0, 1.35)
		return d.length_squared() < 1.0
	var p := Vector2i((world_pos - global_position + SpriteDB.anchor(key)).floor())
	if not _masks.has(key):
		var im := _day.texture.get_image()
		if im.is_compressed():
			im.decompress()
		var bm := BitMap.new()
		bm.create_from_image_alpha(im, 0.35)
		_masks[key] = bm
	var m: BitMap = _masks[key]
	var s := m.get_size()
	return p.x >= 0 and p.y >= 0 and p.x < s.x and p.y < s.y and m.get_bitv(p)

# ── life ──────────────────────────────────────────────────────────────────────

func _particles(tex: String, at: Vector2, amount: int, life: float) -> CPUParticles2D:
	var p := CPUParticles2D.new()
	p.texture = load(tex)
	p.position = at
	p.amount = amount
	p.lifetime = life
	p.preprocess = life
	_body.add_child(p)
	return p

static func ramp(points: Array) -> Gradient:
	var g := Gradient.new()
	g.offsets = PackedFloat32Array(points.map(func(e): return e[0]))
	g.colors = PackedColorArray(points.map(func(e): return e[1]))
	return g

static func curve(points: Array) -> Curve:
	var c := Curve.new()
	c.max_value = 4.0
	for p in points:
		c.add_point(p)
	return c

func _add_smoke(at: Vector2) -> void:
	var forge := placed_building.building_id == "blacksmith"
	var p := _particles("res://assets/fx/smoke.png", at, 14 if forge else 9, 5.0)
	p.direction = Vector2(0.3, -1)
	p.spread = 9.0
	p.gravity = Vector2(7, -5)
	p.initial_velocity_min = 16.0
	p.initial_velocity_max = 26.0
	p.angular_velocity_min = -14.0
	p.angular_velocity_max = 14.0
	p.angle_max = 360.0
	p.scale_amount_min = 0.16
	p.scale_amount_max = 0.24
	p.scale_amount_curve = curve([Vector2(0, 0.5), Vector2(1, 3.2)])
	var c := Color(0.36, 0.34, 0.35) if forge else Color(0.88, 0.87, 0.88)
	p.color_ramp = ramp([[0.0, Color(c, 0.0)], [0.08, Color(c, 0.5)], [0.5, Color(c, 0.26)], [1.0, Color(c, 0.0)]])

func _add_motes(at: Vector2) -> void:
	var p := _particles("res://assets/fx/sparkle.png", at, 12, 3.2)
	p.material = additive()
	p.emission_shape = CPUParticles2D.EMISSION_SHAPE_SPHERE
	p.emission_sphere_radius = 26.0
	p.direction = Vector2(0, -1)
	p.spread = 40.0
	p.gravity = Vector2.ZERO
	p.initial_velocity_min = 5.0
	p.initial_velocity_max = 16.0
	p.scale_amount_min = 0.12
	p.scale_amount_max = 0.3
	p.color_ramp = ramp([[0.0, Color(0.6, 0.5, 1, 0)], [0.3, Color(0.7, 0.75, 1, 0.9)], [1.0, Color(0.5, 0.9, 1, 0)]])

func _add_water(at: Vector2) -> void:
	var p := _particles("res://assets/fx/drop.png", at, 26, 0.85)
	p.direction = Vector2(0, -1)
	p.spread = 24.0
	p.gravity = Vector2(0, 260)
	p.initial_velocity_min = 70.0
	p.initial_velocity_max = 105.0
	p.scale_amount_min = 0.14
	p.scale_amount_max = 0.26
	p.color_ramp = ramp([[0.0, Color(0.85, 0.96, 1, 0.9)], [0.8, Color(0.8, 0.94, 1, 0.7)], [1.0, Color(0.8, 0.94, 1, 0)]])

# ── feel ──────────────────────────────────────────────────────────────────────

func _squash(keys: Array) -> void:
	var tw := create_tween()
	for k in keys:
		tw.tween_property(_body, "scale", k[0], k[1]).set_trans(Tween.TRANS_SINE)

# Just built: drops in squashed, springs up, settles; dust rolls out at its feet.
func play_built() -> void:
	_body.scale = Vector2(1.14, 0.5)
	_squash([[Vector2(0.95, 1.09), 0.14], [Vector2(1.03, 0.975), 0.1], [Vector2.ONE, 0.12]])
	var s := Vector2(placed_building.get_size())
	for g in [Vector2(-0.5, 0.5), Vector2(0, 0.5), Vector2(0.5, 0.5), Vector2(0.5, 0), Vector2(0.5, -0.5)]:
		FX.burst(self, Iso.to_world(g * s), FX.DUST, 7, 70.0, -10.0, 1.1, 0.55)

# Upgraded: a proud little hop and a shower of sparkles.
func play_upgraded() -> void:
	_squash([[Vector2(1.06, 0.92), 0.08], [Vector2(0.96, 1.07), 0.12], [Vector2.ONE, 0.16]])
	FX.burst(self, top(), FX.SPARKLE, 26, 200.0, 60.0, 1.3, 0.7)

# Tapped: a quick squish so the player knows the tap landed.
func play_tapped() -> void:
	_squash([[Vector2(1.035, 0.955), 0.06], [Vector2.ONE, 0.14]])

# Payday: a few coins hop out of every business that earned.
func play_payday() -> void:
	FX.burst(self, top(), FX.COIN, 5, 150.0, 300.0, 1.0, 0.3)

# ── road access marker ────────────────────────────────────────────────────────
# A signpost bobs over any building whose door has no road, so it's easy to see
# what still needs connecting. GameManager refreshes them when roads change.

func update_road_marker() -> void:
	var b := placed_building
	var need: bool = b != null and b.building_id != "trade_port" \
		and b.get_data().get("category", "") != "decor" and not MapManager.has_road_access(b)
	if need and _road_marker == null:
		_road_marker = Sprite2D.new()
		_road_marker.texture = load("res://assets/ui/icons/no_road.png")
		_road_marker.scale = Vector2.ONE * 104.0 / _road_marker.texture.get_width()
		_road_marker.z_index = 20
		var y := -_height() - 14.0
		_road_marker.position = Vector2(0, y)
		add_child(_road_marker)
		var tw := _road_marker.create_tween().set_loops()
		tw.tween_property(_road_marker, "position:y", y - 12.0, 0.7).set_trans(Tween.TRANS_SINE)
		tw.tween_property(_road_marker, "position:y", y, 0.7).set_trans(Tween.TRANS_SINE)
	elif not need and _road_marker != null:
		_road_marker.queue_free()
		_road_marker = null
