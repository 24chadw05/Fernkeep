extends Node2D

# A citizen on the map.
#
# Citizens with a home AND a job commute: they walk from home to work along the
# best path MapManager finds (roads strongly preferred), go inside for a while,
# then walk back. Every off-road step wears the grass (MapManager.add_wear). A
# commute that left the roads marks the citizen unhappy (NPC.offroad_commute,
# -10 happiness) until they manage one that stays on roads the whole way — the
# player's cue to build a road along the worn path.
#
# Citizens without a home or a job stroll the road network instead.

const TILE_SIZE: int = 64

var speed: float = 55.0
var npc_data: NPC = null
var arriving: bool = false   # set by GameManager for a newcomer: walk in from the forest
var _walking_in: bool = false # on that first walk home (job or not)

enum Mode { WANDER, AT_HOME, TO_WORK, AT_WORK, TO_HOME }
var mode: int = Mode.WANDER
var _path: Array = []              # remaining cells to walk through
var _dwell: float = 0.0            # time left inside a building / pausing
var _went_off_road: bool = false   # this leg has touched grass
var _last_cell: Vector2i = Vector2i(-99999, -99999)
var _wander_target: Vector2 = Vector2.ZERO
var _anim_t: float = 0.0
const WALK_FPS := 8.0
enum Facing { DOWN, UP, SIDE }    # rows of the walk sheet

@onready var name_label: Label = $NameLabel
@onready var sprite: Sprite2D = $Sprite

func _ready() -> void:
	if npc_data and name_label:
		name_label.text = npc_data.first_name
	_apply_variant()
	_begin()

func setup(npc: NPC) -> void:
	npc_data = npc
	if name_label:
		name_label.text = npc.first_name
	_apply_variant()

# Each citizen gets a stable villager look derived from their id. The walk
# sheet is 4 frames across; rows are walking down, up and sideways (right,
# mirrored for left).
func _apply_variant() -> void:
	if npc_data == null or sprite == null:
		return
	var tex: Texture2D = load("res://assets/sprites/walk/villager_%d.png" % npc_data.look_index())
	if tex:
		sprite.texture = tex
		sprite.hframes = 4
		sprite.vframes = 3
		sprite.frame = 0

# ── the routine ───────────────────────────────────────────────────────────────

func _home() -> PlacedBuilding:
	return BuildingManager.get_building_by_id(npc_data.house_building_id) if npc_data else null

func _work() -> PlacedBuilding:
	return BuildingManager.get_building_by_id(npc_data.job_building_id) if npc_data and npc_data.is_employed else null

func _commutes() -> bool:
	return _home() != null and _work() != null

func _begin() -> void:
	if arriving:
		arriving = false
		position = _cell_center(MapLayout.forest_gate())
		var home := _home()
		if home:
			_start_leg(home, Mode.TO_HOME)
			if mode == Mode.TO_HOME:
				_walking_in = true
				return
		# No home yet: just walk into town and look around.
		mode = Mode.WANDER
		_wander_target = _cell_center(MapLayout.ENTRANCE + Vector2i(0, 4))
		return
	if _commutes():
		# Start the day at home, staggered so the whole town doesn't leave at once.
		position = _cell_center(MapManager.door_cell(_home()))
		_enter(Mode.AT_HOME, randf_range(1.0, 12.0))
	else:
		_snap_to_road()
		mode = Mode.WANDER
		_wander_target = position

func _enter(new_mode: int, dwell: float) -> void:
	_settle()
	mode = new_mode
	_dwell = dwell
	_set_indoors(new_mode == Mode.AT_HOME or new_mode == Mode.AT_WORK)

func _set_indoors(inside: bool) -> void:
	visible = not inside

func _process(delta: float) -> void:
	if npc_data == null:
		return
	# The citizen's life can change under us (hired, fired, moved house).
	if mode == Mode.WANDER and _commutes():
		_begin()
		return
	if mode != Mode.WANDER and not _commutes() and not _walking_in:
		_set_indoors(false)
		_path.clear()
		mode = Mode.WANDER
		_snap_to_road()
		_wander_target = position
		return

	match mode:
		Mode.AT_HOME:
			_dwell -= delta
			if _dwell <= 0.0:
				_start_leg(_work(), Mode.TO_WORK)
		Mode.AT_WORK:
			_dwell -= delta
			if _dwell <= 0.0:
				_start_leg(_home(), Mode.TO_HOME)
		Mode.TO_WORK, Mode.TO_HOME:
			_walk_path(delta)
		Mode.WANDER:
			_wander(delta)

func _start_leg(dest: PlacedBuilding, leg_mode: int) -> void:
	var from := _world_to_cell(position)
	var to := MapManager.door_cell(dest)
	_path = MapManager.find_path(from, to)
	_went_off_road = false
	_last_cell = Vector2i(-99999, -99999)
	if _path.is_empty():
		# Walled in by buildings: no way there at all, never mind by road.
		_finish_leg(true)
		_enter(Mode.AT_HOME if leg_mode == Mode.TO_WORK else Mode.AT_WORK, 15.0)
		return
	mode = leg_mode
	_set_indoors(false)

func _walk_path(delta: float) -> void:
	if _path.is_empty():
		_walking_in = false
		_finish_leg(_went_off_road)
		if mode == Mode.TO_WORK:
			_enter(Mode.AT_WORK, randf_range(12.0, 24.0))
		else:
			_enter(Mode.AT_HOME, randf_range(8.0, 18.0))
		return
	var next_cell: Vector2i = _path[0]
	if next_cell != _last_cell:
		_last_cell = next_cell
		if not MapManager.is_road_like(next_cell):
			_went_off_road = true
			MapManager.add_wear(next_cell)
	var target := _cell_center(next_cell)
	var dir := target - position
	var step := speed * delta
	_animate(delta, dir)
	if dir.length() <= step:
		position = target
		_path.pop_front()
	else:
		position += dir.normalized() * step

# Record how this commute went; the happiness hit follows the flag.
func _finish_leg(off_road: bool) -> void:
	if npc_data.offroad_commute != off_road:
		npc_data.offroad_commute = off_road
		npc_data.calculate_happiness()

# ── wandering (no home or no job) — roads only, as before ─────────────────────

func _wander(delta: float) -> void:
	if _dwell > 0.0:
		_dwell -= delta
		return
	var dir := _wander_target - position
	if dir.length() < 4.0:
		_settle()
		_dwell = randf_range(2.0, 5.0)
		_pick_wander_target()
		return
	position += dir.normalized() * speed * 0.6 * delta
	_animate(delta, dir, 0.6)

# Face the way we're going and step through the walk cycle.
func _animate(delta: float, dir: Vector2, pace: float = 1.0) -> void:
	if sprite == null or sprite.hframes < 4:
		return
	var row: int = Facing.SIDE
	if absf(dir.y) > absf(dir.x):
		row = Facing.DOWN if dir.y > 0 else Facing.UP
	sprite.flip_h = row == Facing.SIDE and dir.x < 0
	_anim_t += delta * WALK_FPS * pace
	sprite.frame = row * 4 + int(_anim_t) % 4

# Standing still: the first frame of whichever way we were facing.
func _settle() -> void:
	if sprite and sprite.hframes >= 4:
		sprite.frame = (sprite.frame / 4) * 4
	_anim_t = 0.0

func _pick_wander_target() -> void:
	var cur := _world_to_cell(position)
	if not RoadManager.is_road(cur):
		var near = RoadManager.nearest_road_cell(cur)
		_wander_target = position if near == null else _cell_center(near)
		return
	var neighbours: Array = RoadManager.road_neighbours(cur)
	_wander_target = position if neighbours.is_empty() else _cell_center(neighbours[randi() % neighbours.size()])

func _snap_to_road() -> void:
	var near = RoadManager.nearest_road_cell(_world_to_cell(position))
	if near != null:
		position = _cell_center(near)

func _world_to_cell(p: Vector2) -> Vector2i:
	return Vector2i(int(floor(p.x / TILE_SIZE)), int(floor(p.y / TILE_SIZE)))

func _cell_center(c: Vector2i) -> Vector2:
	return Vector2(c.x * TILE_SIZE + TILE_SIZE / 2.0, c.y * TILE_SIZE + TILE_SIZE / 2.0)
