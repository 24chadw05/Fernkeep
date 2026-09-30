class_name MapLayout
extends RefCounted

# The shape of the world, in grid cells (64px each). One source of truth that
# WorldGenerator paints, BuildGrid validates against, MapManager paths over and
# the camera clamps to — so they can never disagree about where the beach ends.
#
#                   forest (impassable) — trail out of it at x = 0
#          ┌────────────── treeline, y = -51 ──────────────┐
#   water  │ sandy                                   cliffs│ cliffs
#   (port  │ beach            100 x 100 land               │
#   out    │                                               │
#   west)  │             rocky beach along the south       │
#          └───────────────────────────────────────────────┘
#                               water

const LAND_MIN := Vector2i(-50, -50)
const LAND_MAX := Vector2i(49, 49)

# Where the dirt trail leaves the forest. Roads grow out from here.
const ENTRANCE := Vector2i(0, -50)
const TRAIL_X: int = 0

# The Trade Port: a two-tile-wide boardwalk runs straight off the west beach
# (it starts at the first cell of sea) out to the port, meeting the landing on
# the port's east side. The boardwalk is a fixed road: it counts as road for
# commutes and visitors, and can't be painted over, erased or moved.
const BOARDWALK_ROWS := Vector2i(11, 12)  # inclusive y range (north, south)
const BOARDWALK_X := Vector2i(-57, -51)   # inclusive x range: port landing → shore
const PORT_SIZE := Vector2i(4, 3)
const PORT_ORIGIN := Vector2i(-61, 10)

# How far the camera may look — a strip of forest, cliffs and sea around the
# land, but never past it.
# West goes well past the port (x -61) so the camera can centre on the port
# and boardwalk rather than pinning them to the screen edge under the HUD.
const VIEW_MIN := Vector2i(-80, -57)
const VIEW_MAX := Vector2i(56, 56)

enum T { GRASS, SAND, ROCKY, WATER, SHALLOW, FOREST, FOREST_EDGE, TRAIL, CLIFF, CLIFF_FACE,
		BOARDWALK, PORT }

# Beaches sit inside the land but vary in width so the coast isn't ruled.
static func west_beach_width(y: int) -> int:
	return clampi(4 + roundi(sin(y * 0.37) * 1.2 + sin(y * 0.11 + 1.3) * 0.8), 3, 6)

static func south_beach_depth(x: int) -> int:
	return clampi(4 + roundi(sin(x * 0.29 + 0.7) * 1.1 + sin(x * 0.13) * 0.7), 3, 5)

static func is_boardwalk_cell(c: Vector2i) -> bool:
	return c.x >= BOARDWALK_X.x and c.x <= BOARDWALK_X.y \
		and c.y >= BOARDWALK_ROWS.x and c.y <= BOARDWALK_ROWS.y

static func is_port_cell(c: Vector2i) -> bool:
	return c.x >= PORT_ORIGIN.x and c.x < PORT_ORIGIN.x + PORT_SIZE.x \
		and c.y >= PORT_ORIGIN.y and c.y < PORT_ORIGIN.y + PORT_SIZE.y

static func terrain(c: Vector2i) -> int:
	# the port and its approach come first: they're carved out of the sea
	if is_boardwalk_cell(c):
		return T.BOARDWALK
	if is_port_cell(c):
		return T.PORT
	if c.x > LAND_MAX.x:
		return T.CLIFF_FACE if c.x == LAND_MAX.x + 1 and c.y >= LAND_MIN.y - 1 and c.y <= LAND_MAX.y else T.CLIFF
	if c.y < LAND_MIN.y:
		if c.x == TRAIL_X:
			return T.TRAIL
		return T.FOREST_EDGE if c.y == LAND_MIN.y - 1 and c.x >= LAND_MIN.x else T.FOREST
	if c.x < LAND_MIN.x or c.y > LAND_MAX.y:
		# the first ring of sea against the shore is shallow
		var near_shore := (c.x == LAND_MIN.x - 1 and c.y <= LAND_MAX.y) \
			or (c.y == LAND_MAX.y + 1 and c.x >= LAND_MIN.x)
		return T.SHALLOW if near_shore else T.WATER
	if c.y > LAND_MAX.y - south_beach_depth(c.x):
		return T.ROCKY
	if c.x < LAND_MIN.x + west_beach_width(c.y):
		return T.SAND
	return T.GRASS

static func is_land(c: Vector2i) -> bool:
	var t := terrain(c)
	return t == T.GRASS or t == T.SAND or t == T.ROCKY

# Buildings go on grass only. Roads may also cross the beaches (to reach the port).
static func is_buildable(c: Vector2i) -> bool:
	return terrain(c) == T.GRASS

static func is_road_paintable(c: Vector2i) -> bool:
	return is_land(c)

# Ground people can walk on. The forest trail, the spit and the boardwalk are
# walkable even though they're outside the land.
static func is_walkable(c: Vector2i) -> bool:
	var t := terrain(c)
	return t == T.GRASS or t == T.SAND or t == T.ROCKY or t == T.TRAIL or t == T.BOARDWALK

# Paths that count as "on the road" for the off-road checks, without being
# player-built roads.
static func is_path_like(c: Vector2i) -> bool:
	var t := terrain(c)
	return t == T.TRAIL or t == T.BOARDWALK

# Where visitors appear and leave: deep enough in the forest to be off-screen
# at normal zoom.
static func forest_gate() -> Vector2i:
	return Vector2i(TRAIL_X, VIEW_MIN.y)
