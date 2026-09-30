extends Node2D

# Draws the worn grass MapManager tracks: bare-earth patches wherever people
# keep walking off-road, stronger the more they're used, fading as the grass
# grows back. Sits between the ground and the roads in Main.tscn's draw order.

const TILE_SIZE: int = 64
const TEX_PATH := "res://assets/roads/footpath.png"

var _tex: Texture2D
var _pending: bool = false

func _ready() -> void:
	_tex = load(TEX_PATH)
	MapManager.wear_changed.connect(_request_redraw)

# Wear changes every few seconds; coalesce into at most one redraw per frame.
func _request_redraw() -> void:
	if not _pending:
		_pending = true
		call_deferred("_do_redraw")

func _do_redraw() -> void:
	_pending = false
	queue_redraw()

func _draw() -> void:
	if _tex == null:
		return
	for c in MapManager.wear:
		var a := MapManager.wear_alpha(c)
		if a <= 0.0:
			continue
		draw_texture_rect(_tex, Rect2(Vector2(c.x * TILE_SIZE, c.y * TILE_SIZE), Vector2(TILE_SIZE, TILE_SIZE)),
			false, Color(1, 1, 1, a))
