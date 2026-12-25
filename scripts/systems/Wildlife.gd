extends Node2D

# Keeps the vale lived-in: hens, sheep and cows at the farms (more as they grow),
# cats around the houses, a dog or two with the townsfolk, deer at the forest's
# edge, gulls over the bay and butterflies over the meadow.

var _acc := 100.0
var _groups: Dictionary = {}      # key -> [Critter]
var _gulls: Array = []
var _flutter: Array = []

func _ready() -> void:
	if not ResourceLoader.exists("res://assets/characters/animals/chicken_walk.png"):
		set_process(false)
		return
	for i in 5:
		_gulls.append(_flyer("res://assets/characters/animals/gull_fly.png", 6, 36))
	for i in 7:
		_flutter.append(_flyer("res://assets/characters/animals/butterfly.png", 4, 30))

func _pens() -> Node:
	return get_node("../NPCs")

func _keep(key: String, kind: String, count: int, at: Vector2, radius: float, wild: bool = false) -> void:
	var have: Array = _groups.get(key, []).filter(func(c): return is_instance_valid(c) and not c.is_queued_for_deletion())
	while have.size() > count:
		have.pop_back().queue_free()
	while have.size() < count:
		var c := Critter.new()
		c.setup(kind, at, radius, wild)
		_pens().add_child(c)
		have.append(c)
	for c in have:
		c.home = at
	_groups[key] = have

func _census() -> void:
	var live: Dictionary = {}
	var houses := 0
	for b in BuildingManager.placed_buildings:
		var o := Vector2(b.grid_origin)
		var s := Vector2(b.get_size())
		if b.building_id == "farm":
			var yard := o + Vector2(s.x * 0.5, s.y + 1.4)
			_keep(b.id + "hen", "chicken", 2 + b.tier, yard, 2.4)
			_keep(b.id + "sheep", "sheep", (b.tier - 1) * 2, o + Vector2(-1.6, s.y * 0.5), 2.4)
			_keep(b.id + "cow", "cow", 1 if b.tier == 3 else 0, o + Vector2(s.x + 1.6, s.y * 0.5), 2.0)
			for k in ["hen", "sheep", "cow"]:
				live[b.id + k] = true
		elif b.building_id == "house":
			houses += 1
			if houses % 4 == 1:
				_keep(b.id + "cat", "cat", 1, o + Vector2(s.x + 0.6, s.y + 0.6), 2.6)
				live[b.id + "cat"] = true
		elif b.building_id == "tavern":
			_keep(b.id + "dog", "dog", 1, o + Vector2(s.x * 0.5, s.y + 0.8), 3.6)
			live[b.id + "dog"] = true
	for i in 3:
		var herd: Vector2 = [Vector2(-41, -22), Vector2(26, 8), Vector2(-38, 26)][i]
		_keep("deer%d" % i, "deer", 3, herd, 4.5, true)
		live["deer%d" % i] = true
	for key in _groups:
		if not live.has(key):
			_keep(key, "chicken", 0, Vector2.ZERO, 1.0)

func _flyer(path: String, frames: int, z: int) -> Dictionary:
	var s := Sprite2D.new()
	s.texture = load(path)
	s.hframes = frames
	s.z_index = z
	add_child(s)
	return {"s": s, "t": randf() * 100.0, "home": Vector2.ZERO, "r": 1.0, "n": frames}

func _process(delta: float) -> void:
	_acc += delta
	if _acc > 3.0:
		_acc = 0.0
		_census()
	var cam := get_viewport().get_camera_2d()
	if cam == null:
		return
	var eye := cam.get_screen_center_position()
	for i in _gulls.size():
		var g: Dictionary = _gulls[i]
		g.t += delta
		var c: Vector2 = Iso.to_world([Vector2(12, 40), Vector2(34, -8), Vector2(-20, 40), Vector2(36, 20), Vector2(14, 46)][i])
		var a: float = g.t * (0.16 + i * 0.02) + i * 1.3
		var p := c + Vector2(cos(a) * (420 + i * 60), sin(a) * (190 + i * 30) - 160 + sin(g.t * 0.7) * 30)
		g.s.flip_h = p.x < g.s.position.x
		g.s.position = p
		# mostly glide, now and then a few beats
		g.s.frame = int(g.t * 10.0) % 6 if fmod(g.t + i, 6.0) < 2.2 else 2
	var season := TimeManager.current_season_index
	var fair: bool = season < 2 and BuildingNode.night < 0.4
	for i in _flutter.size():
		var b: Dictionary = _flutter[i]
		b.t += delta
		if (b.home as Vector2).distance_to(eye) > 1500.0 or b.home == Vector2.ZERO:
			b.home = eye + Vector2(randf_range(-900, 900), randf_range(-500, 500))
			b.s.modulate = [Color(1, 0.8, 0.35), Color(0.75, 0.85, 1), Color(1, 0.7, 0.8), Color.WHITE][randi() % 4]
		var ok: bool = fair and MapLayout.is_land(Iso.to_cell(b.home))
		b.s.visible = ok
		if ok:
			var t: float = b.t
			b.s.position = b.home + Vector2(sin(t * 0.5) * 90 + sin(t * 2.1) * 22, cos(t * 0.37) * 50 + sin(t * 3.3) * 14 - 24)
			b.s.flip_h = cos(t * 0.5) < 0.0
			b.s.frame = int(t * 12.0) % int(b.n)
