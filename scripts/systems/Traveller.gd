extends Node2D

# A passing traveller from far-off lands — a horse-drawn carriage, a horse
# rider, or someone leading a horse on a leash. They are NOT citizens: they come
# in along the forest trail, visit one of the town's public buildings, and leave
# the way they came. Spawned by GameManager in numbers that scale with
# reputation. A visitor who has to leave the roads to reach their destination
# costs the town a little reputation (MapManager.visitor_went_off_road).

const TILE_SIZE: int = 64

# type → its walk sheet: 2 frames across; rows are walking toward the viewer,
# away, and sideways (right, mirrored for left), like the citizens' sheets.
const TYPE_SHEETS: Dictionary = {
	"carriage": "res://assets/sprites/travellers/carriage_walk.png",
	"rider":    "res://assets/sprites/travellers/rider_walk.png",
	"leash":    "res://assets/sprites/travellers/leash_walk.png",
}
const TYPES: Array = ["carriage", "rider", "leash"]

var speed: float = 60.0
var traveller_type: String = "rider"
var _frame_idx: int = 0
var _frame_timer: float = 0.0
var _row: int = 2
const FRAME_TIME: float = 0.35

# A visit: in from the forest trail to one of the town's public buildings,
# a stop there, then back out along the trail and away.
const PUBLIC_BUILDINGS: Array = ["tavern", "market", "town_hall", "guild_hall", "magic_tower", "trade_port"]
enum Leg { ARRIVING, VISITING, LEAVING }
var leg: int = Leg.ARRIVING
var _path: Array = []
var _dwell: float = 0.0
var _went_off_road: bool = false
var _last_cell: Vector2i = Vector2i(-99999, -99999)
var _destination_name: String = "town"

@onready var sprite: Sprite2D = $Sprite

func setup(type: String = "") -> void:
	traveller_type = type if type in TYPES else TYPES[randi() % TYPES.size()]

func _ready() -> void:
	if traveller_type not in TYPES:
		traveller_type = TYPES[randi() % TYPES.size()]
	var tex: Texture2D = load(TYPE_SHEETS[traveller_type])
	if sprite and tex:
		sprite.texture = tex
		sprite.hframes = 2
		sprite.vframes = 3
		sprite.frame = _row * 2
	position = _cell_center(MapLayout.forest_gate())
	_plan_arrival()

func _plan_arrival() -> void:
	var dest_cell := MapLayout.ENTRANCE + Vector2i(0, 3)   # nowhere to visit: just come in a little way
	var options: Array = BuildingManager.placed_buildings.filter(func(b):
		return b.building_id in PUBLIC_BUILDINGS and b.level >= 1
	)
	if not options.is_empty():
		var b: PlacedBuilding = options[randi() % options.size()]
		dest_cell = MapManager.door_cell(b)
		_destination_name = b.get_display_name()
	_path = MapManager.find_path(MapLayout.forest_gate(), dest_cell)
	if _path.is_empty():
		queue_free()   # can't get anywhere — don't strand a carriage in the woods
		return
	leg = Leg.ARRIVING

func _process(delta: float) -> void:
	# Frame animation (rotates between the type's pictures)
	if sprite and visible:
		_frame_timer += delta
		if _frame_timer >= FRAME_TIME:
			_frame_timer = 0.0
			_frame_idx = (_frame_idx + 1) % 2
		sprite.frame = _row * 2 + _frame_idx

	match leg:
		Leg.ARRIVING:
			if _walk(delta):
				# Having to leave the roads to get here reflects on the town.
				if _went_off_road:
					MapManager.visitor_went_off_road(_destination_name)
				leg = Leg.VISITING
				_dwell = randf_range(6.0, 16.0)
				visible = false            # inside, trading or having a pint
		Leg.VISITING:
			_dwell -= delta
			if _dwell <= 0.0:
				visible = true
				_path = MapManager.find_path(_world_to_cell(position), MapLayout.forest_gate())
				_went_off_road = false
				leg = Leg.LEAVING
				if _path.is_empty():
					queue_free()
		Leg.LEAVING:
			if _walk(delta):
				queue_free()               # back into the woods

# Steps along _path; true once it's been walked to the end.
func _walk(delta: float) -> bool:
	if _path.is_empty():
		return true
	var next_cell: Vector2i = _path[0]
	if next_cell != _last_cell:
		_last_cell = next_cell
		if not MapManager.is_road_like(next_cell):
			_went_off_road = true
			MapManager.add_wear(next_cell)
	var target := _cell_center(next_cell)
	var dir := target - position
	var step := speed * delta
	if dir.length() <= step:
		position = target
		_path.pop_front()
	else:
		position += dir.normalized() * step
	# face the way we're heading: toward the viewer, away, or sideways
	if dir.length() > 0.5:
		if absf(dir.y) > absf(dir.x):
			_row = 0 if dir.y > 0 else 1
			if sprite:
				sprite.flip_h = false
		else:
			_row = 2
			if sprite:
				sprite.flip_h = dir.x < 0
	return false

func _world_to_cell(p: Vector2) -> Vector2i:
	return Vector2i(int(floor(p.x / TILE_SIZE)), int(floor(p.y / TILE_SIZE)))

func _cell_center(c: Vector2i) -> Vector2:
	return Vector2(c.x * TILE_SIZE + TILE_SIZE / 2.0, c.y * TILE_SIZE + TILE_SIZE / 2.0)
