class_name Scenery
extends Node2D

# Every tree, bush, rock and flower of the vale (data/map.json lists them).
#
# Trees people can walk behind are y-sorted sprites in this node; the deep forest
# beyond the edge is one batched drawing, and so are the small plants and the
# shadows. All of it comes from one atlas per season (tools/blender/nature.py).

const BIG := ["oak", "oak2", "maple", "birch", "cherry", "apple", "spruce", "spruce2", "pine", "bush", "bush_f", "bush_b", "boulder", "boulder2", "stump", "crag"]
const SMALL := ["fl_mix", "fl_white", "fl_violet", "fl_gold", "tall", "fern", "shroom", "stones", "reeds", "lily", "log", "tall2"]
const SEASONS := ["spring", "summer", "autumn", "winter"]
const CELL := Vector2(256, 320)
const FOOT := Vector2(128, 288)
const SCELL := Vector2(96, 96)
const SFOOT := Vector2(48, 70)
const SHADOW := Vector2(512, 256)
const SHADOW_FOOT := Vector2(128, 224)
const EDGE := 3          # forest trees this close to open ground are y-sorted

static var season: int = 0

var _trees: Dictionary = {}     # cell -> [Sprite2D]
var _shadows: Array = []        # [index, pos, flip, scale, cell]
var _deep: Array = []
var _small: Array = []
var _covered: Dictionary = {}
var _deep_node: Node2D
var _small_node: Node2D
var _shadow_node: Node2D
var landmarks: Array = []
var _plants: Texture2D           # held here: a drawing doesn't keep its texture alive
var _shade_tex: Texture2D

static func atlas(s: int = -1) -> Texture2D:
	return load("res://assets/world/trees_%s.png" % SEASONS[season if s < 0 else s])

static func shadow_atlas() -> Texture2D:
	return load("res://assets/world/tree_shadows%s.png" % ("_winter" if season == 3 else ""))

static var _sway: ShaderMaterial
static func sway() -> ShaderMaterial:
	if _sway == null:
		_sway = ShaderMaterial.new()
		_sway.shader = load("res://assets/shaders/sway.gdshader")
	return _sway

# One standing tree (also used by BuildingNode for planted ones).
static func make_tree(tree_name: String, flip: bool = false, size: float = 1.0) -> Sprite2D:
	var i := maxi(BIG.find(tree_name), 0)
	var s := Sprite2D.new()
	s.texture = atlas()
	s.region_enabled = true
	s.region_rect = Rect2(Vector2(i * CELL.x, 0), CELL)
	s.centered = false
	s.offset = -FOOT if not flip else Vector2(FOOT.x - CELL.x, -FOOT.y)
	s.flip_h = flip
	s.scale = Vector2(size, size)
	if i < 12:
		s.material = sway()
	s.add_to_group("season_tree")
	return s

static func make_tree_shadow(tree_name: String) -> Sprite2D:
	var i := maxi(BIG.find(tree_name), 0)
	var s := Sprite2D.new()
	s.texture = shadow_atlas()
	s.region_enabled = true
	s.region_rect = Rect2(Vector2(i % 8, i / 8) * SHADOW, SHADOW)
	s.centered = false
	s.offset = -SHADOW_FOOT
	s.add_to_group("season_tree_shadow")
	return s

func _ready() -> void:
	y_sort_enabled = true
	MapLayout.terrain(Vector2i.ZERO)
	_deep_node = _batch(0, _draw_deep)
	_deep_node.material = sway()
	_deep_node.position.y = -100000     # behind everything in the y-sort
	_small_node = _batch(-10, _draw_small)
	_shadow_node = _batch(-5, _draw_shadows)
	for e in MapLayout.data["big"]:
		var g := Vector2(e[1], e[2])
		var cell := Vector2i(g.floor())
		var idx := BIG.find(e[0])
		if MapLayout.terrain(cell) == MapLayout.T.FOREST and not _near_open(cell):
			_deep.append([idx, Iso.to_world(g), e[3] == 1, float(e[4])])
			continue
		var s := make_tree(e[0], e[3] == 1, float(e[4]))
		s.position = Iso.to_world(g)
		add_child(s)
		if not _trees.has(cell):
			_trees[cell] = []
		_trees[cell].append(s)
		_shadows.append([idx, s.position, e[3] == 1, float(e[4]), cell])
	for id in MapLayout.LANDMARKS:
		var m := Landmark.new()
		m.setup(id)
		add_child(m)
		landmarks.append(m)
	_deep.sort_custom(func(a, b): return a[1].y < b[1].y)
	for e in MapLayout.data["small"]:
		_small.append([SMALL.find(e[0]), Iso.to_world(Vector2(e[1], e[2])), e[3] == 1, float(e[4]), Vector2i(Vector2(e[1], e[2]).floor())])
	_small.sort_custom(func(a, b): return a[1].y < b[1].y)
	_cover_landmarks()

func _near_open(c: Vector2i) -> bool:
	for d in range(1, EDGE + 1):
		for o in [Vector2i(d, 0), Vector2i(-d, 0), Vector2i(0, d), Vector2i(0, -d), Vector2i(d, d), Vector2i(-d, -d), Vector2i(d, -d), Vector2i(-d, d)]:
			if MapLayout.terrain(c + o) != MapLayout.T.FOREST:
				return true
	return false

func _batch(z: int, fn: Callable) -> Node2D:
	var n := Node2D.new()
	n.z_as_relative = false
	n.z_index = z
	n.draw.connect(fn)
	add_child(n)
	return n

func _quad(node: Node2D, tex: Texture2D, src: Rect2, foot: Vector2, at: Vector2, flip: bool, sc: float) -> void:
	var f := foot if not flip else Vector2(src.size.x - foot.x, foot.y)
	var r := Rect2(at - f * sc, src.size * sc)
	if flip:
		r.size.x = -r.size.x
	node.draw_texture_rect_region(tex, r, src)

func _draw_deep() -> void:
	var tex := atlas()
	var off := Vector2(0, 100000)
	for e in _deep:
		_quad(_deep_node, tex, Rect2(Vector2(e[0] * CELL.x, 0), CELL), FOOT, e[1] + off, e[2], e[3])

func _draw_small() -> void:
	_plants = load("res://assets/world/plants_%s.png" % SEASONS[season])
	for e in _small:
		if not _covered.has(e[4]):
			_quad(_small_node, _plants, Rect2(Vector2(e[0] * SCELL.x, 0), SCELL), SFOOT, e[1], e[2], e[3])

func _draw_shadows() -> void:
	_shade_tex = shadow_atlas()
	for e in _shadows:
		if not _covered.has(e[4]) and not MapLayout.cleared.has(e[4]):
			_quad(_shadow_node, _shade_tex, Rect2(Vector2(e[0] % 8, e[0] / 8) * SHADOW, SHADOW), SHADOW_FOOT, e[1], false, e[3])

# Plants give way under a building or road, and come back when it's gone.
func cover(origin: Vector2i, size: Vector2i, on: bool) -> void:
	for y in size.y:
		for x in size.x:
			var c := origin + Vector2i(x, y)
			if on:
				_covered[c] = true
			elif not RoadManager.is_road(c):
				_covered.erase(c)
			_sync(c)
	_small_node.queue_redraw()
	_shadow_node.queue_redraw()

func _sync(c: Vector2i) -> void:
	for s in _trees.get(c, []):
		s.visible = not _covered.has(c) and not MapLayout.cleared.has(c)

func trees_at(c: Vector2i) -> Array:
	return _trees.get(c, []).filter(func(s): return s.visible)

# A grove cell was felled: its trees topple, then vanish.
func fell(c: Vector2i) -> void:
	for s in _trees.get(c, []):
		if not s.visible:
			continue
		var tw := create_tween()
		tw.tween_property(s, "rotation", 1.35 * (1.0 if randf() < 0.5 else -1.0), 0.7).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
		tw.parallel().tween_property(s, "modulate:a", 0.0, 0.25).set_delay(0.6)
		tw.tween_callback(func():
			s.visible = false
			s.rotation = 0.0
			s.modulate.a = 1.0)
	_shadow_node.queue_redraw()

# Loading a town: put every tree back where the save says it stands.
func resync() -> void:
	for c in _trees:
		_sync(c)
	_shadow_node.queue_redraw()
	_small_node.queue_redraw()

func uncover_all() -> void:
	_covered.clear()
	_cover_landmarks()
	resync()

func _cover_landmarks() -> void:
	for id in MapLayout.LANDMARKS:
		cover(MapLayout.LANDMARKS[id]["origin"], MapLayout.LANDMARKS[id]["size"], true)

func landmark_under(at: Vector2) -> Landmark:
	for m in landmarks:
		if m.is_hit(at):
			return m
	return null

func set_season(index: int) -> void:
	season = index
	for s in get_tree().get_nodes_in_group("season_tree"):
		s.texture = atlas()
	for s in get_tree().get_nodes_in_group("season_tree_shadow"):
		s.texture = shadow_atlas()
	for n in [_deep_node, _small_node, _shadow_node]:
		n.queue_redraw()
