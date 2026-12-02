extends TileMap

# Paints the ground from MapLayout: 100x100 land with a forest treeline to the
# north (the dirt trail leaves it at the centre), cliffs to the east, a rocky
# beach and sea to the south, and a sandy beach to the west where a
# boardwalk runs from the shore out to the Trade Port.
#
# Atlas columns in FERN_static_atlas.png (64x64 tiles, one row) — see
# tools/art/world.py, which generates it:
#   0-10 grass variants · 11-12 sand · 13-14 earth · 15 void · 16 water
#   17 forest · 18 treeline edge · 19 forest trail · 20 cliff rock · 21 cliff face
#   22 rocky beach · 23 shallow water · 24/25 boardwalk north/south row
#   26/27 broken boardwalk north/south row

const STATIC_SOURCE = 1

const GRASS_TILES: Array[Vector2i] = [
	Vector2i(0, 0), Vector2i(1, 0), Vector2i(2, 0), Vector2i(3, 0),
	Vector2i(4, 0), Vector2i(5, 0), Vector2i(6, 0), Vector2i(7, 0),
	Vector2i(8, 0), Vector2i(9, 0), Vector2i(10, 0),
]
const SAND_TILES: Array[Vector2i] = [Vector2i(11, 0), Vector2i(12, 0)]
const WATER_TILE := Vector2i(16, 0)
const FOREST_TILE := Vector2i(17, 0)
const FOREST_EDGE_TILE := Vector2i(18, 0)
const TRAIL_TILE := Vector2i(19, 0)
const CLIFF_TILE := Vector2i(20, 0)
const CLIFF_FACE_TILE := Vector2i(21, 0)
const ROCKY_TILE := Vector2i(22, 0)
const SHALLOW_TILE := Vector2i(23, 0)
# [north row, south row] — the north row carries the rail, the south row the pilings
const BOARDWALK_TILES: Array[Vector2i] = [Vector2i(24, 0), Vector2i(25, 0)]
const BOARDWALK_BROKEN_TILES: Array[Vector2i] = [Vector2i(26, 0), Vector2i(27, 0)]

# Paint a little beyond what the camera can reach, so no edge ever shows void.
const MARGIN: int = 4

var _port_repaired: bool = false

# Animated tiles (FERN_anim_atlas: 4 frames each) and ground details
# (FERN_detail_atlas: one 16x16 sprite per column). Both atlases are generated
# by tools/art/living.py and registered here in code, so the scene's TileSet
# only has to know about the static atlas.
const ANIM_SOURCE := 2
const DETAIL_SOURCE := 3
const WINTER_SOURCE := 4   # FERN_winter_atlas: snowy versions of grass 0-10
var _winter: bool = false
const ANIM_WATER := Vector2i(0, 0)
const ANIM_SHALLOW := Vector2i(4, 0)
const ANIM_FOREST := Vector2i(8, 0)
const DETAIL_LAYER := 1
# detail columns by kind (see living.detail_atlas)
const D_FLOWERS := [0, 1, 2, 3, 13]
const D_GRASS := [4, 5, 12]
const D_SOLID := [6, 7, 8, 9, 10, 11]   # bushes, stones, mushrooms, log
const D_REEDS := 14
const D_PEBBLES := 15

# The forest edge is a staggered double row of full-size trees standing on the
# treeline, so the woods have real 3/4 depth instead of a flat strip of tiles.
# The trail is kept clear for people walking in.
const TREELINE_TEXTURES: Array = [
	"res://assets/decor/Forest_Tree_1.png",
	"res://assets/decor/Forest_Tree_2.png",
	"res://assets/decor/Forest_Tree_3.png",
]
const TRUNK_BASE := 52.0   # px from a forest tree sprite's centre down to its roots
var _treeline: Node2D

func _ready() -> void:
	_register_sources()
	generate_world()
	_plant_treeline()

func _register_sources() -> void:
	if not tile_set.has_source(ANIM_SOURCE):
		var anim := TileSetAtlasSource.new()
		anim.texture = load("res://assets/tilesets/FERN_anim_atlas.png")
		anim.texture_region_size = Vector2i(64, 64)
		for spec in [[ANIM_WATER, 0.55], [ANIM_SHALLOW, 0.45], [ANIM_FOREST, 0.9]]:
			var at: Vector2i = spec[0]
			anim.create_tile(at)
			anim.set_tile_animation_columns(at, 4)
			anim.set_tile_animation_frames_count(at, 4)
			anim.set_tile_animation_mode(at, TileSetAtlasSource.TILE_ANIMATION_MODE_RANDOM_START_TIMES)
			for f in 4:
				anim.set_tile_animation_frame_duration(at, f, float(spec[1]))
		tile_set.add_source(anim, ANIM_SOURCE)
	if not tile_set.has_source(DETAIL_SOURCE):
		var det := TileSetAtlasSource.new()
		det.texture = load("res://assets/tilesets/FERN_detail_atlas.png")
		det.texture_region_size = Vector2i(64, 64)
		for i in 16:
			det.create_tile(Vector2i(i, 0))
		tile_set.add_source(det, DETAIL_SOURCE)
	if not tile_set.has_source(WINTER_SOURCE):
		var win := TileSetAtlasSource.new()
		win.texture = load("res://assets/tilesets/FERN_winter_atlas.png")
		win.texture_region_size = Vector2i(64, 64)
		for i in 14:   # 0-10 snowy grass, 11 forest, 12 treeline edge, 13 forest trail
			win.create_tile(Vector2i(i, 0))
		tile_set.add_source(win, WINTER_SOURCE)
	while get_layers_count() <= DETAIL_LAYER:
		add_layer(-1)
	set_layer_name(DETAIL_LAYER, "Details")

func generate_world() -> void:
	clear()
	for y in range(MapLayout.VIEW_MIN.y - MARGIN, MapLayout.VIEW_MAX.y + MARGIN + 1):
		for x in range(MapLayout.VIEW_MIN.x - MARGIN, MapLayout.VIEW_MAX.x + MARGIN + 1):
			var c := Vector2i(x, y)
			_paint_ground(c)
			restore_detail(c)

func _plant_treeline() -> void:
	if _treeline:
		_treeline.queue_free()
	_treeline = Node2D.new()
	_treeline.name = "Treeline"
	_treeline.add_to_group("season_tint")   # Atmosphere tints it with the ground
	add_child(_treeline)
	var texs: Array = TREELINE_TEXTURES.map(func(path): return load(path))
	var trail_x := MapLayout.TRAIL_X * 64.0 + 32.0
	for row in 2:   # the back row first, so the front row overlaps it
		var base_y := float(MapLayout.LAND_MIN.y - 1 + row) * 64.0 - 4.0 - (24.0 if row == 0 else 0.0)
		var x := MapLayout.LAND_MIN.x * 64.0 + (0.0 if row == 1 else 40.0)
		var k := 0
		while x < (MapLayout.LAND_MAX.x + 1) * 64.0:
			var h := _hash(Vector2i(k, row * 97 + 13))
			k += 1
			if absf(x - trail_x) > 100.0:
				var s := Sprite2D.new()
				s.texture = texs[h % texs.size()]
				s.set_meta("summer", TREELINE_TEXTURES[h % texs.size()])
				if _winter:
					s.texture = load(TREELINE_TEXTURES[h % texs.size()].replace(".png", "_Snow.png"))
				s.position = Vector2(x, base_y - TRUNK_BASE + float(h % 9))
				if row == 0:
					s.self_modulate = Color(0.8, 0.84, 0.82)   # further into the shade
				_treeline.add_child(s)
			x += 62.0 + float(h % 34)

func _paint_ground(c: Vector2i) -> void:
	match MapLayout.terrain(c):
		MapLayout.T.WATER, MapLayout.T.PORT:
			set_cell(0, c, ANIM_SOURCE, ANIM_WATER)
		MapLayout.T.SHALLOW:
			set_cell(0, c, ANIM_SOURCE, ANIM_SHALLOW)
		MapLayout.T.FOREST:
			if _winter:
				set_cell(0, c, WINTER_SOURCE, Vector2i(11, 0))
			else:
				set_cell(0, c, ANIM_SOURCE, ANIM_FOREST)
		MapLayout.T.FOREST_EDGE when _winter:
			set_cell(0, c, WINTER_SOURCE, Vector2i(12, 0))
		MapLayout.T.TRAIL when _winter:
			set_cell(0, c, WINTER_SOURCE, Vector2i(13, 0))
		MapLayout.T.GRASS:
			set_cell(0, c, WINTER_SOURCE if _winter else STATIC_SOURCE, _tile_for(c))
		_:
			set_cell(0, c, STATIC_SOURCE, _tile_for(c))

# Snow over the grass in winter (and the flowers under it); melts in spring.
func set_winter(on: bool) -> void:
	if on == _winter:
		return
	_winter = on
	for y in range(MapLayout.LAND_MIN.y, MapLayout.LAND_MAX.y + 1):
		for x in range(MapLayout.LAND_MIN.x, MapLayout.LAND_MAX.x + 1):
			var c := Vector2i(x, y)
			if MapLayout.terrain(c) != MapLayout.T.GRASS:
				continue
			_paint_ground(c)
			if not _covered(c):
				erase_cell(DETAIL_LAYER, c)
				restore_detail(c)
	# the woods: canopy, treeline and trail, and the trees standing at the edge
	for y in range(MapLayout.VIEW_MIN.y - MARGIN, MapLayout.LAND_MIN.y):
		for x in range(MapLayout.VIEW_MIN.x - MARGIN, MapLayout.VIEW_MAX.x + MARGIN + 1):
			var c := Vector2i(x, y)
			var t := MapLayout.terrain(c)
			if t == MapLayout.T.FOREST or t == MapLayout.T.FOREST_EDGE or t == MapLayout.T.TRAIL:
				_paint_ground(c)
	if _treeline:
		for s in _treeline.get_children():
			var path: String = s.get_meta("summer")
			s.texture = load(path.replace(".png", "_Snow.png") if on else path)

# Cells under a building or road keep their detail cleared.
func _covered(c: Vector2i) -> bool:
	if RoadManager.is_road(c):
		return true
	var bg = get_parent().get_node_or_null("BuildGrid")
	return bg != null and bg.grid.has(c)

# ── ground details ───────────────────────────────────────────────────────────
# Deterministic: the same cell always gets the same flower or stone, so
# nothing needs saving — details are cleared under buildings and roads and put
# back exactly as they were when those are removed.

static func _hash(c: Vector2i) -> int:
	var h := (c.x * 73856093) ^ (c.y * 19349663)
	h = (h ^ (h >> 13)) * 1274126177
	return absi(h ^ (h >> 16))

func _detail_for(c: Vector2i) -> int:
	var t := MapLayout.terrain(c)
	var h := _hash(c)
	var roll := h % 1000
	if t == MapLayout.T.GRASS:
		# flowers drift in patches: more of them where a low-frequency hash agrees
		var patch := _hash(Vector2i(c.x >> 3, c.y >> 3)) % 3 == 0
		if _winter:
			# under the snow only the sturdy things show: bushes, stones, logs
			return D_SOLID[(h >> 4) % D_SOLID.size()] if roll >= 130 and roll < 148 else -1
		if roll < (90 if patch else 25):
			return D_FLOWERS[(h >> 4) % D_FLOWERS.size()]
		if roll < 130:
			return D_GRASS[(h >> 4) % D_GRASS.size()]
		if roll < 148:
			return D_SOLID[(h >> 4) % D_SOLID.size()]
		return -1
	if t == MapLayout.T.SAND:
		var by_sea := MapLayout.terrain(c + Vector2i.LEFT) == MapLayout.T.SHALLOW
		if by_sea and roll < 120:
			return D_REEDS
		if roll < 50:
			return D_PEBBLES
	return -1

func clear_detail(c: Vector2i) -> void:
	erase_cell(DETAIL_LAYER, c)

func restore_detail(c: Vector2i) -> void:
	var d := _detail_for(c)
	if d >= 0:
		set_cell(DETAIL_LAYER, c, DETAIL_SOURCE, Vector2i(d, 0))

func clear_details_rect(origin: Vector2i, size: Vector2i) -> void:
	for x in range(origin.x, origin.x + size.x):
		for y in range(origin.y, origin.y + size.y):
			clear_detail(Vector2i(x, y))

func restore_details_rect(origin: Vector2i, size: Vector2i) -> void:
	for x in range(origin.x, origin.x + size.x):
		for y in range(origin.y, origin.y + size.y):
			restore_detail(Vector2i(x, y))

func _tile_for(c: Vector2i) -> Vector2i:
	match MapLayout.terrain(c):
		MapLayout.T.GRASS:
			return GRASS_TILES[absi(c.x * 3 + c.y * 7) % GRASS_TILES.size()]
		MapLayout.T.SAND:
			return SAND_TILES[absi(c.x + c.y) % SAND_TILES.size()]
		MapLayout.T.ROCKY:
			return ROCKY_TILE
		MapLayout.T.SHALLOW:
			return SHALLOW_TILE
		MapLayout.T.FOREST:
			return FOREST_TILE
		MapLayout.T.FOREST_EDGE:
			return FOREST_EDGE_TILE
		MapLayout.T.TRAIL:
			return TRAIL_TILE
		MapLayout.T.CLIFF:
			return CLIFF_TILE
		MapLayout.T.CLIFF_FACE:
			return CLIFF_FACE_TILE
		MapLayout.T.BOARDWALK:
			var row := 0 if c.y == MapLayout.BOARDWALK_ROWS.x else 1
			return BOARDWALK_TILES[row] if _port_repaired else BOARDWALK_BROKEN_TILES[row]
		_:
			return WATER_TILE   # open sea, and the water under the port's pilings

# The boardwalk to the Trade Port is rotten until the port is repaired.
func set_port_repaired(repaired: bool) -> void:
	if repaired == _port_repaired:
		return
	_port_repaired = repaired
	for y in range(MapLayout.BOARDWALK_ROWS.x, MapLayout.BOARDWALK_ROWS.y + 1):
		for x in range(MapLayout.BOARDWALK_X.x, MapLayout.BOARDWALK_X.y + 1):
			var c := Vector2i(x, y)
			set_cell(0, c, STATIC_SOURCE, _tile_for(c))
