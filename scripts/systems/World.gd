extends Node2D

# The land itself. One big quad runs assets/shaders/ground.gdshader, which reads
# the painted terrain (tools/world/make_map.py) and a small per-cell texture this
# script keeps up to date: roads, trodden grass and where you can build.
# Bridges and the port boardwalk are sprites laid on top.

const LAYERS := ["grass", "meadow", "forest", "dirt", "sand", "rock", "cobble", "planks", "snow"]
const KIND := {"dirt": 1, "stone": 2, "wood": 3}
const TRAIL := 4
const N: int = MapLayout.SIZE

# spring, summer, autumn, winter
const GRASS_TINTS := [Vector3(1.16, 1.20, 0.98), Vector3(1.18, 1.14, 0.86), Vector3(1.62, 1.12, 0.60), Vector3(0.95, 1.0, 1.05)]

var _mat := ShaderMaterial.new()
var _img: Image
var _tex: ImageTexture
var _bytes := PackedByteArray()
var _worn: Dictionary = {}
var _tex_dirty := false
var _all_dirty := true
var _bridges: Dictionary = {}
var _boards: Array = []
var _grid_on := false
var _season_tween: Tween

@onready var scenery: Node = get_node_or_null("../Trees")

static var _ground_array: Texture2DArray

func _ready() -> void:
	z_index = -20
	_bytes.resize(N * N * 4)
	_img = Image.create_from_data(N, N, false, Image.FORMAT_RGBA8, _bytes)
	_tex = ImageTexture.create_from_image(_img)
	_mat.shader = load("res://assets/shaders/ground.gdshader")
	_mat.set_shader_parameter("ground", _layers())
	_mat.set_shader_parameter("terrain", load("res://assets/world/terrain.png"))
	_mat.set_shader_parameter("noise", load("res://assets/world/noise.png"))
	_mat.set_shader_parameter("cells", _tex)
	var quad := Polygon2D.new()
	quad.polygon = PackedVector2Array([Vector2(-16000, -11000), Vector2(16000, -11000), Vector2(16000, 12000), Vector2(-16000, 12000)])
	quad.material = _mat
	add_child(quad)
	set_port_repaired(false)
	RoadManager.road_painted.connect(func(c, _t): _touch(c))
	RoadManager.road_erased.connect(_touch)
	RoadManager.roads_loaded.connect(refresh_all)
	MapManager.wear_changed.connect(_refresh_wear)
	refresh_all()

static func _layers() -> Texture2DArray:
	if _ground_array == null:
		var imgs: Array[Image] = []
		for l in LAYERS:
			var im: Image = (load("res://assets/world/ground/g_%s.png" % l) as Texture2D).get_image()
			if im.is_compressed():
				im.decompress()
			im.convert(Image.FORMAT_RGB8)
			im.generate_mipmaps()
			imgs.append(im)
		_ground_array = Texture2DArray.new()
		_ground_array.create_from_images(imgs)
	return _ground_array

func _process(_delta: float) -> void:
	if _all_dirty:
		_all_dirty = false
		for y in N:
			for x in N:
				_write(Vector2i(x, y) + MapLayout.VIEW_MIN)
		for c in _bridges.keys():
			if not RoadManager.is_road(c):
				_bridge(c)
		for c in RoadManager.road_cells:
			if MapLayout.needs_bridge(c):
				_bridge(c)
		_tex_dirty = true
	if _tex_dirty:
		_tex_dirty = false
		_img.set_data(N, N, false, Image.FORMAT_RGBA8, _bytes)
		_tex.update(_img)

# ── the cell texture ──────────────────────────────────────────────────────────

func refresh_all() -> void:
	_all_dirty = true

func _kind(c: Vector2i) -> int:
	if RoadManager.is_road(c):
		return KIND.get(RoadManager.get_road_type_at(c), 1)
	match MapLayout.terrain(c):
		MapLayout.T.TRAIL: return TRAIL
		MapLayout.T.BOARDWALK: return 3
	return 0

func _write(c: Vector2i) -> void:
	var p := c - MapLayout.VIEW_MIN
	if p.x < 0 or p.y < 0 or p.x >= N or p.y >= N:
		return
	var i := (p.y * N + p.x) * 4
	var near := false
	for dy in [-1, 0, 1]:
		for dx in [-1, 0, 1]:
			var q := c + Vector2i(dx, dy)
			if _kind(q) > 0 or MapManager.wear.has(q):
				near = true
	_bytes[i] = _kind(c)
	_bytes[i + 1] = int(MapManager.wear_alpha(c) * 255.0)
	_bytes[i + 2] = _build_flag(c)
	_bytes[i + 3] = 255 if near else 0

func _build_flag(c: Vector2i) -> int:
	var bg := get_node_or_null("../BuildGrid")
	if bg and bg.grid.has(c):
		return 0
	if MapLayout.is_buildable(c):
		return 255
	return 128 if MapLayout.is_path_like(c) or MapLayout.is_road_paintable(c) else 0

# A cell changed: its neighbours' pieces may join up differently.
func _touch(c: Vector2i) -> void:
	for dy in [-1, 0, 1]:
		for dx in [-1, 0, 1]:
			_write(c + Vector2i(dx, dy))
	for d in [Vector2i.ZERO, Vector2i.UP, Vector2i.DOWN, Vector2i.LEFT, Vector2i.RIGHT]:
		if MapLayout.needs_bridge(c + d):
			_bridge(c + d)
	_tex_dirty = true

func _refresh_wear() -> void:
	var now: Dictionary = {}
	for c in MapManager.wear:
		now[c] = true
		_touch(c)
	for c in _worn:
		if not now.has(c):
			_touch(c)
	_worn = now
	_tex_dirty = true

# ── bridges and the boardwalk ─────────────────────────────────────────────────

func _deck(key: String, origin: Vector2i, size: Vector2i, flip: bool = false) -> Sprite2D:
	var s := Sprite2D.new()
	s.centered = false
	s.z_as_relative = false
	s.z_index = -4
	s.texture = SpriteDB.tex(key)
	s.position = Iso.footprint_center(origin, size)
	s.offset = -SpriteDB.anchor(key)
	if flip:
		s.scale.x = -1.0
	add_child(s)
	return s

func _bridge(c: Vector2i) -> void:
	if _bridges.has(c):
		_bridges[c].queue_free()
		_bridges.erase(c)
	if not RoadManager.is_road(c):
		return
	var ns := MapManager.is_road_like(c + Vector2i.UP) or MapManager.is_road_like(c + Vector2i.DOWN)
	var ew := MapManager.is_road_like(c + Vector2i.LEFT) or MapManager.is_road_like(c + Vector2i.RIGHT)
	var key := "bridge_stone" if RoadManager.get_road_type_at(c) == "stone" else "bridge_wood"
	_bridges[c] = _deck(key, c, Vector2i.ONE, ew and not ns)

# The boardwalk out to the port is rotten until the port is repaired.
func set_port_repaired(repaired: bool) -> void:
	for s in _boards:
		s.queue_free()
	_boards.clear()
	MapLayout.terrain(Vector2i.ZERO)   # make sure the map is loaded
	var r: Array = MapLayout.data["boardwalk"]
	for y in range(int(r[1]), int(r[3]) + 1):
		_boards.append(_deck("boardwalk" if repaired else "boardwalk_broken", Vector2i(int(r[0]), y), Vector2i(2, 1)))

# ── plants under buildings and roads ──────────────────────────────────────────

func clear_details_rect(origin: Vector2i, size: Vector2i) -> void:
	_mark(origin, size)
	if scenery:
		scenery.cover(origin, size, true)

func restore_details_rect(origin: Vector2i, size: Vector2i) -> void:
	_mark(origin, size)
	if scenery:
		scenery.cover(origin, size, false)

func clear_detail(c: Vector2i) -> void:
	clear_details_rect(c, Vector2i.ONE)

func restore_detail(c: Vector2i) -> void:
	restore_details_rect(c, Vector2i.ONE)

func _mark(origin: Vector2i, size: Vector2i) -> void:
	for y in size.y:
		for x in size.x:
			_write(origin + Vector2i(x, y))
	_tex_dirty = true

# ── seasons, weather, the build grid ──────────────────────────────────────────

func set_season(index: int, animate: bool) -> void:
	var tint: Vector3 = GRASS_TINTS[index]
	var snow := 1.0 if index == 3 else 0.0
	var leaves := 1.0 if index == 2 else 0.0
	if _season_tween:
		_season_tween.kill()
	if not animate:
		_mat.set_shader_parameter("grass_tint", tint)
		_mat.set_shader_parameter("snow", snow)
		_mat.set_shader_parameter("leaves", leaves)
		return
	_season_tween = create_tween().set_parallel(true)
	for p in [["grass_tint", tint], ["snow", snow], ["leaves", leaves]]:
		_season_tween.tween_property(_mat, "shader_parameter/" + p[0], p[1], 5.0)

func set_wet(v: float) -> void:
	_mat.set_shader_parameter("wet", v)

func show_grid(on: bool) -> void:
	if on == _grid_on:
		return
	_grid_on = on
	if on:
		refresh_all()
	var from = _mat.get_shader_parameter("grid")
	create_tween().tween_method(func(v): _mat.set_shader_parameter("grid", v), float(from if from != null else 0.0), 1.0 if on else 0.0, 0.25)
