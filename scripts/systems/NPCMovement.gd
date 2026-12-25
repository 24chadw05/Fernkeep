extends Walker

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

const SHEET := "res://assets/characters/villager_%d_walk.png"

var speed: float = 0.72            # cells a second
const STRIDE_FPS := 22.0           # frames a second for each cell a second, so feet don't slide
var npc_data: NPC = null
var arriving: bool = false         # set by GameManager for a newcomer: walk in from the forest
var _walking_in: bool = false      # on that first walk home (job or not)

enum Mode { WANDER, AT_HOME, TO_WORK, AT_WORK, TO_HOME }
var mode: int = Mode.WANDER
var _path: Array = []              # remaining cells to walk through
var _dwell: float = 0.0            # time left inside a building / pausing
var _went_off_road: bool = false   # this leg has touched grass
var _last_cell: Vector2i = Vector2i(-99999, -99999)
var _wander_target: Vector2 = Vector2.ZERO
var name_label: Label

func setup(npc: NPC) -> void:
	npc_data = npc

func _ready() -> void:
	if npc_data == null:
		return
	var h := absi(npc_data.id.hash())
	lane = Vector2(((h % 100) / 100.0 - 0.5) * 0.36, ((h / 100 % 100) / 100.0 - 0.5) * 0.36)
	speed *= 0.92 + (h % 17) * 0.01
	make_sprite(SHEET % npc_data.look_index(), 8, true, Vector2(32, 70), Vector2(34, 17))
	name_label = Label.new()
	name_label.text = npc_data.first_name
	name_label.add_theme_font_size_override("font_size", 15)
	name_label.add_theme_color_override("font_color", Color(1.0, 0.97, 0.9))
	name_label.add_theme_color_override("font_outline_color", Color(0.16, 0.1, 0.07, 0.85))
	name_label.add_theme_constant_override("outline_size", 6)
	name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	name_label.position = Vector2(-60, -90)
	name_label.size = Vector2(120, 20)
	name_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(name_label)
	add_to_group("citizen_node")
	_begin()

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
		place_cell(MapLayout.forest_gate())
		var home := _home()
		if home and _start_leg(home, Mode.TO_HOME):
			_walking_in = true
			return
		if MapManager.find_path(cell(), MapManager.nearest_open(MapLayout.ENTRANCE + Vector2i(0, 4))).is_empty():
			# The trail is blocked: don't leave them standing in the forest.
			_set_indoors(false)
			place_cell(MapManager.door_cell(home) if home else MapManager.nearest_open(MapLayout.ENTRANCE + Vector2i(0, 4)))
			mode = Mode.WANDER
			_wander_target = grid_pos
			return
		# No home yet: just walk into town and look around.
		mode = Mode.WANDER
		_wander_target = Vector2(MapLayout.ENTRANCE) + Vector2(0.5, 4.5)
		return
	if _commutes():
		# Start the day at home, staggered so the whole town doesn't leave at once.
		place_cell(MapManager.door_cell(_home()))
		_enter(Mode.AT_HOME, randf_range(1.0, 12.0))
	else:
		_snap_to_road()
		mode = Mode.WANDER
		_wander_target = grid_pos

func _enter(new_mode: int, dwell: float) -> void:
	stand()
	mode = new_mode
	_dwell = dwell
	_set_indoors(new_mode == Mode.AT_HOME or new_mode == Mode.AT_WORK)

var _indoors := false
var _fade: Tween

func _set_indoors(inside: bool) -> void:
	if not is_inside_tree() or _indoors == inside:
		return
	_indoors = inside
	if _fade:
		_fade.kill()      # or a half-done fade-out would hide them later, out on the street
	_fade = create_tween()
	if inside:
		_fade.tween_property(self, "modulate:a", 0.0, 0.25)
		_fade.tween_callback(func(): visible = false)
	else:
		visible = true
		_fade.tween_property(self, "modulate:a", 1.0, 0.25)

func _process(delta: float) -> void:
	if npc_data == null:
		return
	if name_label:
		var cam := get_viewport().get_camera_2d()
		name_label.visible = cam != null and cam.zoom.x > 0.85
	# The citizen's life can change under us (hired, fired, moved house).
	if mode == Mode.WANDER and _commutes():
		place_cell(MapManager.nearest_open(cell())) if not MapManager.is_open(cell()) else null
		_start_leg(_work(), Mode.TO_WORK)      # off to the new job from where they stand
		return
	if mode != Mode.WANDER and not _commutes() and not _walking_in:
		if not MapManager.is_open(cell()):
			place_cell(MapManager.nearest_open(cell()))
		_set_indoors(false)
		_path.clear()
		mode = Mode.WANDER
		_wander_target = grid_pos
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

# Set off for a building. False if there is no way there.
func _start_leg(dest: PlacedBuilding, leg_mode: int) -> bool:
	# Step out of the door as it is now: the building may have moved, or
	# something may stand where they went in.
	if mode == Mode.AT_HOME and _home():
		place_cell(MapManager.door_cell(_home()))
	elif mode == Mode.AT_WORK and _work():
		place_cell(MapManager.door_cell(_work()))
	_aim(dest)
	_went_off_road = false
	_last_cell = Vector2i(-99999, -99999)
	if _path.is_empty():
		# Walled in by buildings: no way there at all, never mind by road.
		_finish_leg(true)
		_enter(Mode.AT_HOME if leg_mode == Mode.TO_WORK else Mode.AT_WORK, 15.0)
		return false
	mode = leg_mode
	_set_indoors(false)
	return true

var _dest: PlacedBuilding = null
var _map_version := -1

func _aim(dest: PlacedBuilding) -> void:
	_dest = dest
	_map_version = MapManager.version
	_path = MapManager.find_path(cell(), MapManager.door_cell(dest))

# The town changed around someone on their way: find a new way there, or give
# up and slip indoors if there is none.
func _look_again() -> bool:
	var dest := _work() if mode == Mode.TO_WORK else _home()
	if dest == _dest and _map_version == MapManager.version:
		return true
	if dest == null:
		_walking_in = false
		return false
	if not MapManager.is_open(cell()):
		place_cell(MapManager.nearest_open(cell()))
	_aim(dest)
	if _path.size() > 1:
		_path.pop_front()     # already standing on the first
	if not _path.is_empty():
		return true
	_finish_leg(true)
	if _walking_in and not _commutes():
		_walking_in = false
	else:
		_enter(Mode.AT_HOME, 15.0)
	return false

func _walk_path(delta: float) -> void:
	if not _look_again():
		return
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
	if step_to(Vector2(next_cell) + Vector2(0.5, 0.5), speed, delta, speed * STRIDE_FPS):
		_path.pop_front()

# Record how this commute went; the happiness hit follows the flag.
func _finish_leg(off_road: bool) -> void:
	if npc_data.offroad_commute != off_road:
		npc_data.offroad_commute = off_road
		npc_data.calculate_happiness()

# ── wandering (no home or no job) — roads only ────────────────────────────────

func _wander(delta: float) -> void:
	if _dwell > 0.0:
		_dwell -= delta
		return
	if step_to(_wander_target, speed * 0.6, delta, speed * 0.6 * STRIDE_FPS):
		if randf() < 0.3:
			stand()
			_dwell = randf_range(2.0, 6.0)
		_pick_wander_target()

var _prev_cell := Vector2i(-99999, -99999)
func _pick_wander_target() -> void:
	var cur := cell()
	if not RoadManager.is_road(cur):
		# find the way back to a road, a cell at a time and round any buildings
		var near = RoadManager.nearest_road_cell(cur)
		var way: Array = [] if near == null else MapManager.find_path(MapManager.nearest_open(cur), near)
		_wander_target = Vector2(way[1] if way.size() > 1 else way[0]) + Vector2(0.5, 0.5) if not way.is_empty() else grid_pos
		return
	# keep going the same way rather than shuffling back and forth
	var ways: Array = RoadManager.road_neighbours(cur).filter(MapManager.is_open)
	if ways.size() > 1:
		ways.erase(_prev_cell)
	_prev_cell = cur
	_wander_target = grid_pos if ways.is_empty() else Vector2(ways[randi() % ways.size()]) + Vector2(0.5, 0.5)

func _snap_to_road() -> void:
	var near = RoadManager.nearest_road_cell(cell())
	if near != null and grid_pos == Vector2.ZERO:
		near = RoadManager.random_road_cell()
	if near != null:
		place_cell(near)
