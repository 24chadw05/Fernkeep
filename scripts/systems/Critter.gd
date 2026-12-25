class_name Critter
extends Walker

# An animal pottering about near a home cell: walks a little, stops, walks on.

# kind -> foot point, ground shadow, speed (cells/s), longest rest (s)
const KINDS: Dictionary = {
	"chicken": [Vector2(20, 32), Vector2(20, 10), 0.45, 5.0],
	"sheep":   [Vector2(32, 50), Vector2(42, 20), 0.28, 12.0],
	"cow":     [Vector2(48, 62), Vector2(66, 30), 0.25, 14.0],
	"cat":     [Vector2(20, 31), Vector2(22, 10), 0.8, 14.0],
	"dog":     [Vector2(24, 38), Vector2(30, 13), 1.1, 7.0],
	"deer":    [Vector2(40, 72), Vector2(44, 20), 0.55, 11.0],
}

var kind: String = "chicken"
var home: Vector2 = Vector2.ZERO
var radius: float = 2.5
var wild: bool = false               # may stand among trees (deer)
var _target: Vector2 = Vector2.ZERO
var _rest: float = 0.0

func setup(k: String, at: Vector2, r: float, is_wild: bool = false) -> void:
	kind = k
	home = at
	radius = r
	wild = is_wild

func _ready() -> void:
	var k: Array = KINDS[kind]
	make_sprite("res://assets/characters/animals/%s_walk.png" % kind, 8, true, k[0], k[1])
	place(home)
	_rest = randf() * 4.0
	stand()

func _free_at(g: Vector2) -> bool:
	var c := Vector2i(g.floor())
	var t := MapLayout.terrain(c)
	if wild and t == MapLayout.T.WOODS:
		return true
	return MapLayout.is_land(c) and MapManager.building_at(c) == null

# Something was built on top of us: stand beside it instead.
func _step_aside() -> void:
	for i in 40:
		var g := home + Vector2.from_angle(randf() * TAU) * randf_range(0.0, radius + i * 0.15)
		if _free_at(g):
			place(g)
			return

func _process(delta: float) -> void:
	if _rest > 0.0:
		_rest -= delta
		if _rest <= 0.0:
			if not _free_at(grid_pos):
				_step_aside()
			for i in 8:
				_target = home + Vector2.from_angle(randf() * TAU) * randf_range(0.4, radius)
				if _free_at(_target) and _free_at((_target + grid_pos) * 0.5):
					return
			_rest = 2.0
		return
	if not _free_at(grid_pos + (_target - grid_pos).normalized() * 0.3) or step_to(_target, KINDS[kind][2], delta, 9.0):
		stand()
		_rest = randf_range(1.0, KINDS[kind][3])
