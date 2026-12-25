@tool
class_name KitBox
extends StyleBox

# A nine-patch that draws 2x artwork at 1x size. StyleBoxTexture maps one
# texture pixel to one canvas unit, so HD art would come out double-sized; this
# scales the borders itself. All numbers below are in canvas units.
#
#   margin  the border slices, measured from the edge of the image
#   expand  how far the image reaches past the control (shadows, glows)
#   tile    an optional grain texture repeated over the inside (never stretched)

@export var texture: Texture2D
@export var margin := Vector4(20, 20, 20, 20)
@export var expand := Vector4.ZERO
@export var art_scale := 0.5
@export var modulate := Color.WHITE
@export var tile: Texture2D
@export var tile_inset := 0.0

func _draw(to_canvas_item: RID, rect: Rect2) -> void:
	if texture == null or rect.size.x <= 0.0 or rect.size.y <= 0.0:
		return
	var r := Rect2(rect.position - Vector2(expand.x, expand.y),
		rect.size + Vector2(expand.x + expand.z, expand.y + expand.w))
	var art := texture.get_size()
	# Controls smaller than their corners shrink the corners evenly, so a short
	# pill stays a pill instead of folding over itself.
	var k := minf(1.0, minf(r.size.x / maxf(margin.x + margin.z, 0.01), r.size.y / maxf(margin.y + margin.w, 0.01)))
	var sx := [0.0, margin.x / art_scale, art.x - margin.z / art_scale, art.x]
	var sy := [0.0, margin.y / art_scale, art.y - margin.w / art_scale, art.y]
	var dx := [r.position.x, r.position.x + margin.x * k, r.end.x - margin.z * k, r.end.x]
	var dy := [r.position.y, r.position.y + margin.y * k, r.end.y - margin.w * k, r.end.y]
	var rid := texture.get_rid()
	for j in 3:
		var h: float = dy[j + 1] - dy[j]
		if h <= 0.01:
			continue
		for i in 3:
			var w: float = dx[i + 1] - dx[i]
			if w <= 0.01:
				continue
			RenderingServer.canvas_item_add_texture_rect_region(to_canvas_item,
				Rect2(dx[i], dy[j], w, h), rid,
				Rect2(sx[i], sy[j], sx[i + 1] - sx[i], sy[j + 1] - sy[j]), modulate, false, false)
	if tile:
		var t := rect.grow(-tile_inset)
		if t.size.x > 4.0 and t.size.y > 4.0:
			RenderingServer.canvas_item_add_texture_rect(to_canvas_item, t, tile.get_rid(), true)

func _get_draw_rect(rect: Rect2) -> Rect2:
	return Rect2(rect.position - Vector2(expand.x, expand.y),
		rect.size + Vector2(expand.x + expand.z, expand.y + expand.w))

func _get_minimum_size() -> Vector2:
	return Vector2.ZERO   # content margins alone decide it
