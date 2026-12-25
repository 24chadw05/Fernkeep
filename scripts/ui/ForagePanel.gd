extends KitTrip

# Foraging trip — a forest clearing scattered with seasonal gatherables. Tap
# everything you can find, then head home. Trips cost ForageManager charges.

const COLS := 8
const ROWS := 4

var _remaining := 0
var _collected: Dictionary = {}  # resource_id → count
var _done: Control = null

func _ready() -> void:
	build("Foraging", "forest", Color("24351f"))
	SignalBus.open_forage_panel.connect(show_panel)
	SignalBus.close_all_panels.connect(leave)
	ForageManager.charges_changed.connect(set_trips)

func show_panel() -> void:
	if not ForageManager.can_forage():
		SignalBus.show_notification.emit("No foraging trips left. Rest until tomorrow.")
		return
	_start_trip()

func leave() -> void:
	if not visible or UIManager.is_closing(self):
		return
	UIManager.close_panel(self)
	if not _collected.is_empty():
		var parts: Array = []
		for res_id in _collected:
			parts.append("%d %s" % [_collected[res_id], ResourceManager.get_item_label(res_id)])
		SignalBus.show_notification.emit("Foraging haul: " + ", ".join(PackedStringArray(parts)))
	_collected.clear()

func _start_trip() -> void:
	_collected.clear()
	for child in stage.get_children():
		child.queue_free()
	_done = null
	begin()
	say.text = "Tap whatever you can find among the leaves."
	var spawns: Array = ForageManager.start_trip()
	set_trips(ForageManager.charges)
	_remaining = spawns.size()

	# Grid-jitter placement so nothing overlaps: shuffle cells, take what we need
	var area := field()
	var cell := Vector2(area.size.x / COLS, area.size.y / ROWS)
	var cells: Array = []
	for cx in range(COLS):
		for cy in range(ROWS):
			cells.append(Vector2(cx, cy))
	cells.shuffle()
	var i := 0
	for spawn in spawns:
		if cells.is_empty():
			break
		_spawn_item(spawn, area.position + cells.pop_back() * cell, cell, i)
		i += 1

func _spawn_item(spawn: Dictionary, origin: Vector2, cell: Vector2, order: int) -> void:
	var id: String = spawn["id"]
	var enchanted: bool = spawn.get("enchanted", false)
	var side := minf(118.0 if enchanted else 100.0, minf(cell.x, cell.y))
	var b := KitButton.new()
	b.theme_type_variation = "Ghost"
	b.custom_minimum_size = Vector2(side, side)
	b.size = Vector2(side, side)
	b.tooltip_text = ResourceManager.get_item_label(id)
	b.position = origin + Vector2(randf_range(0, maxf(cell.x - side, 0)), randf_range(0, maxf(cell.y - side, 0)))
	stage.add_child(b)
	if enchanted:
		var glow := UIKit.rect(UIKit.tex("glow"), 0, Color(0.80, 0.58, 1.0, 0.9))
		glow.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		glow.offset_left = -26; glow.offset_top = -26; glow.offset_right = 26; glow.offset_bottom = 26
		glow.mouse_filter = Control.MOUSE_FILTER_IGNORE
		b.add_child(glow)
		var pulse := glow.create_tween().set_loops()
		pulse.tween_property(glow, "modulate:a", 0.35, 0.8).set_trans(Tween.TRANS_SINE)
		pulse.tween_property(glow, "modulate:a", 0.95, 0.8).set_trans(Tween.TRANS_SINE)
	var shade := UIKit.rect(UIKit.tex("glow"), 0, Color(0.02, 0.05, 0.02, 0.75))
	shade.stretch_mode = TextureRect.STRETCH_SCALE
	shade.position = Vector2(side * 0.12, side * 0.66)
	shade.size = Vector2(side * 0.76, side * 0.3)
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(shade)
	var pic := UIKit.rect(UIKit.item_icon(id), 0)
	pic.size = Vector2(side, side) * 0.8
	pic.position = Vector2(side, side) * 0.1
	pic.pivot_offset = pic.size * Vector2(0.5, 1.0)
	pic.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(pic)
	# Springs up, then sways a little
	pic.scale = Vector2.ZERO
	var tw := pic.create_tween()
	tw.tween_property(pic, "scale", Vector2.ONE, 0.35).set_delay(0.12 + 0.025 * order).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_callback(func():
		var sway := pic.create_tween().set_loops()
		var t := randf_range(0.9, 1.5)
		sway.tween_property(pic, "rotation", 0.05, t).set_trans(Tween.TRANS_SINE)
		sway.tween_property(pic, "rotation", -0.05, t).set_trans(Tween.TRANS_SINE))
	b.pressed.connect(func(): _on_item_clicked(b, id, enchanted))

func _on_item_clicked(b: Button, id: String, enchanted: bool) -> void:
	if b.disabled:
		return
	b.disabled = true
	ForageManager.collect(id)
	AudioManager.play("pop", 0.1, 0)
	_collected[id] = int(_collected.get(id, 0)) + 1
	_remaining -= 1
	collect(id, _collected[id], b.get_global_rect().get_center())
	var tw := b.create_tween().set_parallel(true)
	tw.tween_property(b, "scale", Vector2(1.3, 1.3), 0.14)
	tw.tween_property(b, "modulate:a", 0.0, 0.14)
	tw.chain().tween_callback(b.queue_free)
	var pretty: String = ResourceManager.get_item_label(id)
	say.text = ("A rare find: %s! %d left." if enchanted else "%s gathered. %d left to find.") % [pretty, _remaining]
	if _remaining <= 0:
		say.text = "Picked clean! Time to head home."
		_show_done()

func _show_done() -> void:
	await get_tree().create_timer(0.7).timeout
	if not visible or UIManager.is_closing(self) or _remaining > 0:
		return
	AudioManager.play("cook_success", 0.0, 0)
	_done = haul_card("A fine basket", _collected)
	show_card(_done)
