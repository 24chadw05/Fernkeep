extends Walker

# A passing traveller from far-off lands — a horse-drawn carriage, a horse
# rider, or someone leading a horse on a leash. They are NOT citizens: they come
# in along the forest trail, visit one of the town's public buildings, and leave
# the way they came. Spawned by GameManager in numbers that scale with
# reputation. A visitor who has to leave the roads to reach their destination
# costs the town a little reputation (MapManager.visitor_went_off_road).

# type -> sheet, foot point, ground shadow, speed in cells a second
const KINDS: Dictionary = {
	"carriage": ["carriage_walk", Vector2(112, 130), Vector2(150, 74), 0.95],
	"rider":    ["rider_walk", Vector2(64, 104), Vector2(80, 38), 1.15],
	"leash":    ["leash_walk", Vector2(80, 100), Vector2(100, 46), 0.8],
}
const TYPES: Array = ["carriage", "rider", "leash"]
const PUBLIC_BUILDINGS: Array = ["tavern", "market", "town_hall", "guild_hall", "magic_tower", "trade_port"]

enum Leg { ARRIVING, VISITING, LEAVING }

var traveller_type: String = ""
var leg: int = Leg.ARRIVING
var speed: float = 0.9
var _path: Array = []
var _dwell: float = 0.0
var _went_off_road: bool = false
var _last_cell: Vector2i = Vector2i(-99999, -99999)
var _destination_name: String = "town"
var _dest: PlacedBuilding = null
var _map_version := -1

func setup(type: String = "") -> void:
	traveller_type = type

func _ready() -> void:
	if traveller_type not in TYPES:
		traveller_type = TYPES[randi() % TYPES.size()]
	var k: Array = KINDS[traveller_type]
	make_sprite("res://assets/characters/%s.png" % k[0], 8, false, k[1], k[2])
	speed = k[3]
	place_cell(MapLayout.forest_gate())
	_plan_arrival()

func _plan_arrival() -> void:
	var dest_cell := MapLayout.ENTRANCE + Vector2i(0, 3)   # nowhere to visit: just come in a little way
	var options: Array = BuildingManager.placed_buildings.filter(func(b):
		return b.building_id in PUBLIC_BUILDINGS and b.level >= 1
	)
	if not options.is_empty():
		_dest = options[randi() % options.size()]
		dest_cell = MapManager.door_cell(_dest)
		_destination_name = _dest.get_display_name()
	_map_version = MapManager.version
	_path = MapManager.find_path(MapLayout.forest_gate(), dest_cell)
	if _path.is_empty():
		queue_free()   # can't get anywhere — don't strand a carriage in the woods
		return
	leg = Leg.ARRIVING

func _process(delta: float) -> void:
	match leg:
		Leg.ARRIVING:
			if _walk(delta):
				# Having to leave the roads to get here reflects on the town.
				if _went_off_road:
					MapManager.visitor_went_off_road(_destination_name)
				leg = Leg.VISITING
				_dwell = randf_range(6.0, 16.0)
				if traveller_type == "carriage":
					stand()                # the carriage waits at the door
				else:
					create_tween().tween_property(self, "modulate:a", 0.0, 0.3)
		Leg.VISITING:
			_dwell -= delta
			if _dwell <= 0.0:
				create_tween().tween_property(self, "modulate:a", 1.0, 0.3)
				_head_home()
		Leg.LEAVING:
			if _walk(delta):
				queue_free()               # back into the woods

func _head_home() -> void:
	leg = Leg.LEAVING
	_went_off_road = false
	_map_version = MapManager.version
	_path = MapManager.find_path(MapManager.nearest_open(cell()), MapLayout.forest_gate())
	if _path.is_empty():
		queue_free()

# The town changed around them: go round it, or turn for home if the place they
# came to see is gone or out of reach.
func _look_again() -> void:
	_map_version = MapManager.version
	if not MapManager.is_open(cell()):
		place_cell(MapManager.nearest_open(cell()))
	if leg == Leg.ARRIVING and _dest and BuildingManager.get_building_by_id(_dest.id) != null:
		_path = MapManager.find_path(cell(), MapManager.door_cell(_dest))
		if not _path.is_empty():
			return
	_head_home()

# Steps along _path; true once it's been walked to the end.
func _walk(delta: float) -> bool:
	if _map_version != MapManager.version:
		_look_again()
		return false
	if _path.is_empty():
		return true
	var next_cell: Vector2i = _path[0]
	if next_cell != _last_cell:
		_last_cell = next_cell
		if not MapManager.is_road_like(next_cell):
			_went_off_road = true
			MapManager.add_wear(next_cell)
	if step_to(Vector2(next_cell) + Vector2(0.5, 0.5), speed, delta):
		_path.pop_front()
	return false
