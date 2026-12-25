class_name MapLayout
extends RefCounted

# The shape of the vale, in grid cells. One source of truth that the ground
# shader, BuildGrid, MapManager and the camera all read, so they can never
# disagree about where the beach ends. The map itself is drawn by
# tools/world/make_map.py into data/map.json (one letter per cell).
#
#            north: forest, with the trail in at x = 0
#   west: wooded hills        a river winds       east: rocky coast
#         and a lake          down to the bay
#            south: sandy beach, and the boardwalk to the Trade Port

enum T { GRASS, SAND, ROCKY, WATER, SHALLOW, FOREST, TRAIL, RIVER, WOODS, BOARDWALK, PORT }

const LETTERS := {"g": T.GRASS, "s": T.SAND, "k": T.ROCKY, "w": T.WATER, "h": T.SHALLOW, "f": T.FOREST,
	"t": T.TRAIL, "r": T.RIVER, "o": T.WOODS, "b": T.BOARDWALK, "p": T.PORT}

const VIEW_MIN := Vector2i(-60, -60)
const VIEW_MAX := Vector2i(59, 59)
const SIZE := 120

# Where the trail leaves the forest. Roads grow out from here.
const ENTRANCE := Vector2i(0, -44)
const PORT_SIZE := Vector2i(4, 3)
const PORT_ORIGIN := Vector2i(11, 44)

static var _cells: PackedByteArray = []
static var data: Dictionary = {}
# Groves the player has cleared (cell -> true). MapManager owns and saves it.
static var cleared: Dictionary = {}

static func _load() -> void:
	var f := FileAccess.open("res://data/map.json", FileAccess.READ)
	data = JSON.parse_string(f.get_as_text())
	_cells.resize(SIZE * SIZE)
	for y in SIZE:
		var row: String = data["rows"][y]
		for x in SIZE:
			_cells[y * SIZE + x] = LETTERS[row[x]]

static func terrain(c: Vector2i) -> int:
	if _cells.is_empty():
		_load()
	var x := c.x - VIEW_MIN.x
	var y := c.y - VIEW_MIN.y
	if x < 0 or y < 0 or x >= SIZE or y >= SIZE:
		return T.FOREST if x < 0 or y < 0 else T.WATER
	var t := _cells[y * SIZE + x]
	if t == T.WOODS and cleared.has(c):
		return T.GRASS
	return t

# Fixed places nothing may be built on (see Landmark.gd).
const LANDMARKS := {
	"ruins": {"origin": Vector2i(24, -24), "size": Vector2i(4, 4)},
	"standing_stones": {"origin": Vector2i(8, 12), "size": Vector2i(4, 4)},
	"apiary": {"origin": Vector2i(-13, -14), "size": Vector2i(3, 2)},
	"jetty": {"origin": Vector2i(-33, 16), "size": Vector2i(3, 2)},
}
static var _marks: Dictionary = {}

static func landmark_at(c: Vector2i) -> String:
	if _marks.is_empty():
		for id in LANDMARKS:
			var o: Vector2i = LANDMARKS[id]["origin"]
			var s: Vector2i = LANDMARKS[id]["size"]
			for y in s.y:
				for x in s.x:
					_marks[o + Vector2i(x, y)] = id
	return _marks.get(c, "")

static func is_boardwalk_cell(c: Vector2i) -> bool:
	return terrain(c) == T.BOARDWALK

static func is_land(c: Vector2i) -> bool:
	var t := terrain(c)
	return t == T.GRASS or t == T.SAND or t == T.ROCKY

# Buildings go on open grass. Roads may cross the beaches, and bridge the river.
static func is_buildable(c: Vector2i) -> bool:
	return terrain(c) == T.GRASS and landmark_at(c) == ""

static func is_road_paintable(c: Vector2i) -> bool:
	return (is_land(c) or terrain(c) == T.RIVER) and landmark_at(c) == ""

static func needs_bridge(c: Vector2i) -> bool:
	return terrain(c) == T.RIVER

# Ground people can walk on. The river only where there's a bridge.
static func is_walkable(c: Vector2i) -> bool:
	if landmark_at(c) != "":
		return false
	var t := terrain(c)
	return t == T.GRASS or t == T.SAND or t == T.ROCKY or t == T.TRAIL or t == T.BOARDWALK \
		or (t == T.RIVER and RoadManager.is_road(c))

# Paths that count as "on the road" without being player-built roads.
static func is_path_like(c: Vector2i) -> bool:
	var t := terrain(c)
	return t == T.TRAIL or t == T.BOARDWALK

# Where visitors appear and leave: deep enough in the forest to be in the mist.
static func forest_gate() -> Vector2i:
	return Vector2i(ENTRANCE.x, -57)
