class_name FX
extends RefCounted

# Small, self-cleaning world effects: one-shot particle bursts and floating
# icons. Everything is added to a parent Node2D in world space and frees itself.

const COIN := "res://assets/ui/icons/stat_gold.png"
const DUST := "res://assets/fx/dust.png"
const SPARKLE := "res://assets/fx/sparkle.png"

static func burst(parent: Node, at: Vector2, texture_path: String, amount: int = 12,
		speed: float = 90.0, gravity: float = 160.0, lifetime: float = 0.9,
		scale: float = 1.0, tint: Color = Color.WHITE) -> void:
	if parent == null or not parent.is_inside_tree():
		return
	var p := CPUParticles2D.new()
	p.texture = load(texture_path)
	p.one_shot = true
	p.explosiveness = 0.9
	p.amount = amount
	p.lifetime = lifetime
	p.position = at
	p.z_index = 30
	p.direction = Vector2(0, -1)
	p.spread = 70.0
	p.initial_velocity_min = speed * 0.6
	p.initial_velocity_max = speed
	p.gravity = Vector2(0, gravity)
	p.scale_amount_min = scale * 0.7
	p.scale_amount_max = scale
	p.color = tint
	var fade := Gradient.new()
	fade.set_color(0, Color(1, 1, 1, 1))
	fade.add_point(0.7, Color(1, 1, 1, 1))
	fade.set_color(fade.get_point_count() - 1, Color(1, 1, 1, 0))
	p.color_ramp = fade
	parent.add_child(p)
	p.emitting = true
	p.finished.connect(p.queue_free)

# An icon that rises and fades — "this building just made something".
static func float_icon(parent: Node, at: Vector2, texture_path: String, px: float = 40.0,
		text: String = "") -> void:
	if parent == null or not parent.is_inside_tree() or not ResourceLoader.exists(texture_path):
		return
	var root := Node2D.new()
	root.position = at
	root.z_index = 31
	var s := Sprite2D.new()
	s.texture = load(texture_path)
	s.scale = Vector2.ONE * px / float(s.texture.get_width())
	root.add_child(s)
	if text != "":
		var l := Label.new()
		l.text = text
		l.add_theme_font_size_override("font_size", 26)
		l.add_theme_color_override("font_color", Color(0.97, 0.94, 0.85))
		l.add_theme_color_override("font_outline_color", Color(0.227, 0.157, 0.094))
		l.add_theme_constant_override("outline_size", 8)
		l.position = Vector2(px * 0.55, -18)
		root.add_child(l)
	parent.add_child(root)
	root.modulate.a = 0.0
	var tw := root.create_tween().set_parallel(true)
	tw.tween_property(root, "modulate:a", 1.0, 0.2)
	tw.tween_property(root, "position:y", at.y - 70.0, 1.6).set_trans(Tween.TRANS_QUART).set_ease(Tween.EASE_OUT)
	tw.tween_property(root, "modulate:a", 0.0, 0.5).set_delay(1.1)
	tw.chain().tween_callback(root.queue_free)
