class_name Walker
extends Node2D

# Anyone who walks the map: citizens, travellers and animals. Moves in grid
# space (so roads run straight) and shows a sheet with two rows, walking to the
# lower right (+x) and to the upper right (-y); the other two ways are mirrored.

var grid_pos: Vector2 = Vector2.ZERO
var lane: Vector2 = Vector2.ZERO        # a little to one side, so people don't overlap
var sprite: Sprite2D
var _shade: Sprite2D
var _t: float = randf() * 8.0
var _row: int = 0
var _frames: int = 8
var _has_idle: bool = false

func make_sprite(path: String, frames: int, idle: bool, foot: Vector2, shadow: Vector2) -> void:
	if not ResourceLoader.exists(path):
		push_warning("[Walker] missing sheet %s" % path)
		return
	_shade = Sprite2D.new()
	_shade.texture = load("res://assets/fx/blob_shadow.png")
	_shade.scale = shadow / _shade.texture.get_size()
	_shade.z_as_relative = false
	_shade.z_index = -5
	add_child(_shade)
	sprite = Sprite2D.new()
	sprite.texture = load(path)
	sprite.hframes = frames + (1 if idle else 0)
	sprite.vframes = 2
	sprite.centered = false
	_frames = frames
	_has_idle = idle
	var w := sprite.texture.get_width() / float(sprite.hframes)
	sprite.set_meta("off", -foot)
	sprite.set_meta("off_flip", Vector2(foot.x - w, -foot.y))
	sprite.offset = -foot
	add_child(sprite)

func place(g: Vector2) -> void:
	grid_pos = g
	position = Iso.to_world(g + lane)

func place_cell(c: Vector2i) -> void:
	place(Vector2(c) + Vector2(0.5, 0.5))

func cell() -> Vector2i:
	return Vector2i(grid_pos.floor())

# Step toward a grid point; true on arrival. Speed is in cells a second.
func step_to(target: Vector2, speed: float, delta: float, fps: float = 11.0) -> bool:
	var dir := target - grid_pos
	var d := speed * delta
	face(dir)
	_t += delta * fps
	if sprite:
		sprite.frame = _row * sprite.hframes + int(_t) % _frames
	if dir.length() <= d:
		place(target)
		return true
	place(grid_pos + dir.normalized() * d)
	return false

func face(dir: Vector2) -> void:
	if sprite == null or dir.length_squared() < 0.00001:
		return
	var along_x := absf(dir.x) >= absf(dir.y)
	var flip := false
	if along_x:
		_row = 0 if dir.x > 0 else 1
		flip = dir.x < 0
	else:
		_row = 1 if dir.y < 0 else 0
		flip = dir.y > 0
	sprite.flip_h = flip
	sprite.offset = sprite.get_meta("off_flip") if flip else sprite.get_meta("off")

func stand() -> void:
	if sprite:
		sprite.frame = _row * sprite.hframes + (_frames if _has_idle else 0)
