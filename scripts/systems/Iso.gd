class_name Iso
extends RefCounted

# The one place that knows how grid cells become pixels. Cells are square in the
# game's logic (x = east, y = south); on screen each is a 128x64 diamond, with
# east toward the lower right and south toward the lower left.

const HALF := Vector2(64.0, 32.0)

# Grid coordinates (cells, fractional) -> world pixels.
static func to_world(g: Vector2) -> Vector2:
	return Vector2((g.x - g.y) * HALF.x, (g.x + g.y) * HALF.y)

static func to_grid(p: Vector2) -> Vector2:
	var a := p.x / HALF.x
	var b := p.y / HALF.y
	return Vector2((a + b) * 0.5, (b - a) * 0.5)

static func cell_center(c: Vector2i) -> Vector2:
	return to_world(Vector2(c) + Vector2(0.5, 0.5))

static func to_cell(p: Vector2) -> Vector2i:
	return Vector2i(to_grid(p).floor())

# The middle of a w x h footprint: where building sprites are anchored.
static func footprint_center(origin: Vector2i, size: Vector2i) -> Vector2:
	return to_world(Vector2(origin) + Vector2(size) * 0.5)

# The four corners of a footprint, for outlines and highlights.
static func diamond(origin: Vector2, size: Vector2) -> PackedVector2Array:
	return PackedVector2Array([to_world(origin), to_world(origin + Vector2(size.x, 0)),
		to_world(origin + size), to_world(origin + Vector2(0, size.y))])
