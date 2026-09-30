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

func _ready() -> void:
	generate_world()

func generate_world() -> void:
	clear()
	for y in range(MapLayout.VIEW_MIN.y - MARGIN, MapLayout.VIEW_MAX.y + MARGIN + 1):
		for x in range(MapLayout.VIEW_MIN.x - MARGIN, MapLayout.VIEW_MAX.x + MARGIN + 1):
			var c := Vector2i(x, y)
			set_cell(0, c, STATIC_SOURCE, _tile_for(c))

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
