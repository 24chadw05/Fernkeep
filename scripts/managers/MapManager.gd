extends Node

# MapManager — how people get around the new map.
#
# Pathfinding: one AStarGrid2D over the whole walkable map. Road cells (and the
# natural paths: the forest trail, the port boardwalk) cost 1 per
# step; grass and beach cost OFF_ROAD_COST, so people take the roads when there
# are any, and cut across the grass when there aren't. Buildings are solid.
#
# Worn paths: every step a person takes off-road wears the grass there. Worn
# cells show as bare earth (World's ground shader) and grow back when unused — a hint
# to the player where a road is wanted. They are only ever a hint; nothing
# counts as a road until the player builds one.

const OFF_ROAD_COST: float = 4.0
const WEAR_PER_STEP: float = 1.0
const WEAR_MAX: float = 12.0
const WEAR_VISIBLE: float = 2.0         # below this, the grass looks untouched
const WEAR_DECAY_PER_SEC: float = 0.02  # an unused path is gone in ~10 game days
const DECAY_TICK: float = 5.0

# Visitors who had to leave the roads, and merchants who can't reach the market
# by road, cost the city reputation ("popularity").
const VISITOR_OFFROAD_REPUTATION: float = 1.0
const MERCHANT_NO_ROAD_REPUTATION: float = 5.0
const COMPLAINT_COOLDOWN_MS: int = 180000   # at most one grumble per 3 minutes

var _astar: AStarGrid2D
var version: int = 0               # goes up whenever a building or bridge changes, so walkers can look again
var _dirty: bool = true:           # buildings changed; solids need recomputing
	set(v):
		_dirty = v
		if v:
			version += 1
var wear: Dictionary = {}          # Vector2i → float
var _decay_acc: float = 0.0
var _last_visitor_complaint: int = -1000000

signal wear_changed()

func _ready() -> void:
	_astar = AStarGrid2D.new()
	_astar.region = Rect2i(MapLayout.VIEW_MIN, MapLayout.VIEW_MAX - MapLayout.VIEW_MIN + Vector2i.ONE)
	_astar.cell_size = Vector2.ONE
	_astar.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_NEVER
	_astar.default_compute_heuristic = AStarGrid2D.HEURISTIC_MANHATTAN
	_astar.default_estimate_heuristic = AStarGrid2D.HEURISTIC_MANHATTAN
	_astar.update()
	_rebuild_all()
	RoadManager.road_painted.connect(_on_road_painted)
	RoadManager.road_erased.connect(_on_road_erased)
	RoadManager.roads_loaded.connect(_rebuild_all)
	BuildingManager.building_placed.connect(func(_b): _dirty = true)
	BuildingManager.building_removed.connect(func(_b): _dirty = true)
	CaravanManager.caravan_arrived.connect(_on_caravan_arrived)

func _process(delta: float) -> void:
	_decay_acc += delta
	if _decay_acc < DECAY_TICK or wear.is_empty():
		return
	var amount := WEAR_DECAY_PER_SEC * _decay_acc
	_decay_acc = 0.0
	for c in wear.keys():
		wear[c] = float(wear[c]) - amount
		if wear[c] <= 0.0:
			wear.erase(c)
	emit_signal("wear_changed")

func _on_road_painted(c: Vector2i, _road_type: String) -> void:
	_refresh_cell(c)
	_clear_wear(c)   # a road over a worn patch replaces it
	if MapLayout.needs_bridge(c):
		_dirty = true   # a bridge makes the river walkable there

func _on_road_erased(c: Vector2i) -> void:
	_refresh_cell(c)
	if MapLayout.needs_bridge(c):
		_dirty = true

# Buildings moved in BuildGrid (GameManager tells us); cheap to just mark dirty.
func buildings_changed() -> void:
	_dirty = true

# The building standing on a cell, or null.
func building_at(c: Vector2i) -> PlacedBuilding:
	for b in BuildingManager.placed_buildings:
		if Rect2i(b.grid_origin, b.get_size()).has_point(c):
			return b
	return null

# ── queries ───────────────────────────────────────────────────────────────────

func is_road_like(c: Vector2i) -> bool:
	return RoadManager.is_road(c) or MapLayout.is_path_like(c)

# A 4-connected path from a to b (both inclusive), or [] if there isn't one.
func find_path(a: Vector2i, b: Vector2i) -> Array:
	_ensure_solids()
	if not _astar.is_in_boundsv(a) or not _astar.is_in_boundsv(b):
		return []
	if _astar.is_point_solid(a) or _astar.is_point_solid(b):
		return []
	return Array(_astar.get_id_path(a, b))

func footprint(b: PlacedBuilding) -> Array:
	var out: Array = []
	var s := b.get_size()
	for y in s.y:
		for x in s.x:
			out.append(b.grid_origin + Vector2i(x, y))
	return out

# Can someone stand here?
func is_open(c: Vector2i) -> bool:
	_ensure_solids()
	return _astar.is_in_boundsv(c) and not _astar.is_point_solid(c)

# This cell, or the closest one to it that someone can stand on.
func nearest_open(c: Vector2i) -> Vector2i:
	if is_open(c):
		return c
	for r in range(1, 14):
		var best := c
		var best_d := INF
		for x in range(-r, r + 1):
			for y in ([-r, r] if absi(x) < r else range(-r, r + 1)):
				var d := Vector2(x, y).length_squared()
				if d < best_d and is_open(c + Vector2i(x, y)):
					best = c + Vector2i(x, y)
					best_d = d
		if best != c:
			return best
	return c

# The cell someone steps onto to enter a building: a free cell touching its
# footprint, preferring one on a road, then the middle of the front (south) side.
func door_cell(b: PlacedBuilding) -> Vector2i:
	_ensure_solids()
	var o := b.grid_origin
	var size := b.get_size()
	var front := Vector2i(o.x + size.x / 2, o.y + size.y)
	var best := Vector2i(-99999, -99999)
	var best_score := -1
	for c in _ring(o, size):
		if not MapLayout.is_walkable(c) or _astar.is_point_solid(c):
			continue
		var score := 1
		if c == front:
			score += 1
		if is_road_like(c):
			score += 10
		if score > best_score:
			best_score = score
			best = c
	return best if best_score >= 0 else front

# Does this building have a road (or path) touching it?
func has_road_access(b: PlacedBuilding) -> bool:
	for c in _ring(b.grid_origin, b.get_size()):
		if is_road_like(c):
			return true
	return false

# Can you get from the town entrance to this cell using only roads and paths?
func is_road_connected_to_entrance(target: Vector2i) -> bool:
	if not is_road_like(target):
		return false
	var seen := {MapLayout.ENTRANCE: true}
	var frontier: Array = [MapLayout.ENTRANCE]
	if not is_road_like(MapLayout.ENTRANCE):
		return false
	while not frontier.is_empty():
		var c: Vector2i = frontier.pop_back()
		if c == target:
			return true
		for d in [Vector2i.RIGHT, Vector2i.LEFT, Vector2i.DOWN, Vector2i.UP]:
			var n: Vector2i = c + d
			# Stay on the map: the forest trail is road-like all the way north,
			# and without this bound the search would follow it forever.
			if not _astar.is_in_boundsv(n):
				continue
			if not seen.has(n) and is_road_like(n):
				seen[n] = true
				frontier.append(n)
	return false

# ── groves ────────────────────────────────────────────────────────────────────
# The vale's groves can be felled, a cell at a time, for building land and timber.

const CLEAR_GOLD: float = 15.0
const CLEAR_WOOD: float = 4.0

signal grove_cleared(cell: Vector2i)

func can_clear(c: Vector2i) -> bool:
	return MapLayout.terrain(c) == MapLayout.T.WOODS

func clear_grove(c: Vector2i) -> bool:
	if not can_clear(c) or not EconomyManager.spend_gold(CLEAR_GOLD, "Cleared woodland"):
		return false
	MapLayout.cleared[c] = true
	ResourceManager.add("wood", CLEAR_WOOD, "Felled a grove")
	_dirty = true
	emit_signal("grove_cleared", c)
	return true

# ── worn paths ────────────────────────────────────────────────────────────────

# Called by walkers for every off-road cell they step onto.
func add_wear(c: Vector2i) -> void:
	if is_road_like(c) or not MapLayout.is_land(c):
		return
	var before := float(wear.get(c, 0.0))
	wear[c] = minf(before + WEAR_PER_STEP, WEAR_MAX)
	if before < WEAR_VISIBLE and wear[c] >= WEAR_VISIBLE:
		emit_signal("wear_changed")   # a new patch appeared

func wear_alpha(c: Vector2i) -> float:
	var w := float(wear.get(c, 0.0))
	if w < WEAR_VISIBLE:
		return 0.0
	return clampf((w - WEAR_VISIBLE) / (WEAR_MAX * 0.6), 0.4, 0.9)

func _clear_wear(c: Vector2i) -> void:
	if wear.erase(c):
		emit_signal("wear_changed")

# ── popularity ────────────────────────────────────────────────────────────────

# A visitor finished a walk that left the roads.
func visitor_went_off_road(destination_name: String) -> void:
	ReputationManager.add_reputation(-VISITOR_OFFROAD_REPUTATION, "Visitor crossed the grass")
	var now := Time.get_ticks_msec()
	if now - _last_visitor_complaint > COMPLAINT_COOLDOWN_MS:
		_last_visitor_complaint = now
		SignalBus.show_notification.emit(
			"Visitors grumble about trudging over the grass to the %s — roads from the entrance would help." % destination_name)

func _on_caravan_arrived(_caravan_name: String, _days: int) -> void:
	var markets := BuildingManager.get_buildings_of_type("market")
	if markets.is_empty():
		return
	for m in markets:
		if is_road_connected_to_entrance(door_cell(m)):
			return
	ReputationManager.add_reputation(-MERCHANT_NO_ROAD_REPUTATION, "Merchants found no road to market")
	SignalBus.show_notification_timed.emit(
		"The caravan's wagons struggled to reach your market — connect it to the entrance with a road.", 4.0)

# ── internals ─────────────────────────────────────────────────────────────────

func _ring(o: Vector2i, size: Vector2i) -> Array:
	var out: Array = []
	for x in range(o.x, o.x + size.x):
		out.append(Vector2i(x, o.y - 1))
		out.append(Vector2i(x, o.y + size.y))
	for y in range(o.y, o.y + size.y):
		out.append(Vector2i(o.x - 1, y))
		out.append(Vector2i(o.x + size.x, y))
	return out

func _refresh_cell(c: Vector2i) -> void:
	if not _astar.is_in_boundsv(c):
		return
	_astar.set_point_weight_scale(c, 1.0 if is_road_like(c) else OFF_ROAD_COST)

func _rebuild_all() -> void:
	var r := _astar.region
	for y in range(r.position.y, r.end.y):
		for x in range(r.position.x, r.end.x):
			var c := Vector2i(x, y)
			_astar.set_point_solid(c, not MapLayout.is_walkable(c))
			_refresh_cell(c)
	_dirty = true

# Buildings are solid. Recomputed lazily: walkable ground first, then footprints.
func _ensure_solids() -> void:
	if not _dirty:
		return
	_dirty = false
	var r := _astar.region
	for y in range(r.position.y, r.end.y):
		for x in range(r.position.x, r.end.x):
			var c := Vector2i(x, y)
			_astar.set_point_solid(c, not MapLayout.is_walkable(c))
	for b in BuildingManager.placed_buildings:
		var o: Vector2i = b.grid_origin
		var s: Vector2i = b.get_size()
		for x in range(o.x, o.x + s.x):
			for y in range(o.y, o.y + s.y):
				var c := Vector2i(x, y)
				if _astar.is_in_boundsv(c):
					_astar.set_point_solid(c, true)

# ── save / load / reset ───────────────────────────────────────────────────────

func reset() -> void:
	wear.clear()
	MapLayout.cleared.clear()
	_dirty = true
	emit_signal("wear_changed")

func to_dict() -> Dictionary:
	var out := {}
	for c in wear:
		if float(wear[c]) >= 0.5:
			out["%d,%d" % [c.x, c.y]] = snappedf(float(wear[c]), 0.1)
	return {"wear": out, "cleared": MapLayout.cleared.keys().map(func(c): return [c.x, c.y])}

func from_dict(data: Dictionary) -> void:
	wear.clear()
	MapLayout.cleared.clear()
	for c in data.get("cleared", []):
		MapLayout.cleared[Vector2i(int(c[0]), int(c[1]))] = true
	var w: Dictionary = data.get("wear", {})
	for key in w:
		var parts: PackedStringArray = str(key).split(",")
		if parts.size() == 2:
			wear[Vector2i(int(parts[0]), int(parts[1]))] = float(w[key])
	_dirty = true
	emit_signal("wear_changed")
