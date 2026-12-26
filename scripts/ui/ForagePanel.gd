extends KitTrip

# A foraging trip. Some finds are in plain sight; others hide in the bushes. The
# afternoon only lasts so long: picking something takes a little of it, searching
# a bush takes twice as much. Bushes give hints: a glint means something rare, a
# rustle means something is living in there and won't be sharing.

const COLS := 8
const ROWS := 4
const PICK := 1
const SEARCH := 2
const HIDDEN := 0.45          # share of the ordinary finds tucked away
const BUSHES := ["res://assets/world/trees/bush_f.png"]
const SCENES := {"woods": "forest", "meadow": "meadow", "marsh": "marsh", "ruins": "ruins"}

var ground := "woods"
var light := 0
var _light_full := 1
var _collected: Dictionary = {}  # resource_id → count
var _left := 0                   # things still worth finding
var _over := false
var _done: Control = null
var _sun: ProgressBar
var _dusk: ColorRect

func _ready() -> void:
	build("Foraging", "forest", Color("24351f"))
	_dusk = ColorRect.new()
	_dusk.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_dusk.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_dusk)
	move_child(_dusk, stage.get_index())
	_sun = UIKit.progress(1, 1, "gold", 34, "Daylight")
	_sun.custom_minimum_size = Vector2(380, 34)
	_sun.anchor_left = 0.5; _sun.anchor_right = 0.5
	_sun.offset_left = -190; _sun.offset_right = 190; _sun.offset_top = 34; _sun.offset_bottom = 68
	add_child(_sun)
	SignalBus.go_foraging.connect(show_panel)
	SignalBus.close_all_panels.connect(leave)
	ForageManager.charges_changed.connect(set_trips)

func show_panel(where: String = "woods") -> void:
	if not ForageManager.can_forage():
		SignalBus.show_notification.emit("No foraging trips left. Rest until tomorrow.")
		return
	ground = where
	set_scene(SCENES.get(ground, "forest"))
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
	_over = false
	for child in stage.get_children():
		child.queue_free()
	_done = null
	begin()
	_sun.offset_top = UIManager.safe_insets().y + 28
	_sun.offset_bottom = _sun.offset_top + 34
	var spawns: Array = ForageManager.start_trip(ground)
	set_trips(ForageManager.charges)

	# What's in the open, and what each bush holds
	var open: Array = []
	var bushes: Array = []
	for s in spawns:
		if s.get("enchanted", false) or ForageManager.is_rare(s["id"]) or randf() < HIDDEN:
			bushes.append(s)
		else:
			open.append(s)
	for i in randi_range(2, 3):
		bushes.append({"id": "", "critter": randf() < 0.5})
	_left = spawns.size()
	# Enough for everything in sight and most of the bushes, not all of them
	_light_full = open.size() * PICK + ceili(bushes.size() * SEARCH * 0.72)
	light = _light_full
	_show_light()
	say.text = "%s: pick what you see, and search the bushes while the light lasts." % ForageManager.GROUNDS[ground]["name"]

	# Grid-jitter placement so nothing overlaps: shuffle cells, take what we need
	var area := field()
	var cell := Vector2(area.size.x / COLS, area.size.y / ROWS)
	var cells: Array = []
	for cx in range(COLS):
		for cy in range(ROWS):
			cells.append(Vector2(cx, cy))
	cells.shuffle()
	var dry: Array = _dry_spots(area, open.size() + bushes.size()) if LAND.has(ground) else []
	var i := 0
	var all: Array = open.map(func(s): return [s, false]) + bushes.map(func(s): return [s, true])
	all.shuffle()
	for e in all:
		if LAND.has(ground):
			if dry.is_empty():
				push_warning("[Forage] no room for %d finds" % (all.size() - i))
				break
			_spawn(e[0], e[1], dry.pop_back() - Vector2(56, 70), Vector2(112, 112), i)
			i += 1
			continue
		if cells.is_empty():
			break
		_spawn(e[0], e[1], area.position + cells.pop_back() * cell, cell, i)
		i += 1

# Grounds with water in them: the islands, as ellipses in parts of the picture.
const LAND := {"marsh": [[0.50, 0.50, 0.235, 0.19], [0.13, 0.34, 0.13, 0.09], [0.85, 0.33, 0.13, 0.09], [0.10, 0.78, 0.11, 0.09], [0.92, 0.78, 0.09, 0.12], [0.50, 0.14, 0.40, 0.045]]}

func _dry_spots(area: Rect2, need: int) -> Array:
	var view := get_viewport_rect().size
	var pic := Vector2(1920, 1080) * maxf(view.x / 1920.0, view.y / 1080.0)   # it covers the screen, centred
	var spots: Array = []
	var gap := 104.0
	for t in 2400:
		if spots.size() >= need:
			break
		if t % 400 == 399:
			gap *= 0.86          # a small screen: let them stand closer
		var p := Vector2(randf_range(area.position.x + 56, area.end.x - 56), randf_range(area.position.y + 56, area.end.y - 30))
		var f := (p - view / 2.0) / pic + Vector2(0.5, 0.5)
		var land := false
		for e in LAND[ground]:
			land = land or Vector2((f.x - e[0]) / e[2], (f.y - e[1]) / e[3]).length() < 1.0
		if land and spots.all(func(q): return p.distance_to(q) > gap):
			spots.append(p)
	return spots

func _spawn(what: Dictionary, bush: bool, origin: Vector2, cell: Vector2, order: int) -> void:
	var side := minf(138.0 if bush else 100.0, minf(cell.x, cell.y))
	var b := KitButton.new()
	b.theme_type_variation = "Ghost"
	b.custom_minimum_size = Vector2(side, side)
	b.size = Vector2(side, side)
	b.tooltip_text = "Search the bush" if bush else ResourceManager.get_item_label(what["id"])
	b.position = origin + Vector2(randf_range(0, maxf(cell.x - side, 0)), randf_range(0, maxf(cell.y - side, 0)))
	stage.add_child(b)
	var shade := UIKit.rect(UIKit.tex("glow"), 0, Color(0.02, 0.05, 0.02, 0.75))
	shade.stretch_mode = TextureRect.STRETCH_SCALE
	shade.position = Vector2(side * 0.12, side * 0.66)
	shade.size = Vector2(side * 0.76, side * 0.3)
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(shade)
	var pic := UIKit.rect(load(BUSHES[order % BUSHES.size()]) if bush else UIKit.item_icon(what["id"]), 0)
	pic.size = Vector2(side, side) * (1.0 if bush else 0.8)
	pic.position = Vector2(side, side) * (0.0 if bush else 0.1)
	pic.pivot_offset = pic.size * Vector2(0.5, 0.9)
	pic.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pic.flip_h = randf() < 0.5
	b.add_child(pic)
	pic.scale = Vector2.ZERO
	var tw := pic.create_tween()
	tw.tween_property(pic, "scale", Vector2.ONE, 0.35).set_delay(0.12 + 0.025 * order).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	if bush and what.get("critter", false):
		tw.tween_callback(_rustle.bind(pic))
	elif not bush:
		tw.tween_callback(func():
			var sway := pic.create_tween().set_loops()
			var t := randf_range(0.9, 1.5)
			sway.tween_property(pic, "rotation", 0.05, t).set_trans(Tween.TRANS_SINE)
			sway.tween_property(pic, "rotation", -0.05, t).set_trans(Tween.TRANS_SINE))
	if bush and what["id"] != "" and (what.get("enchanted", false) or ForageManager.is_rare(what["id"])):
		_glint(b, side, what.get("enchanted", false))
	b.pressed.connect(func(): _search(b, pic, what) if bush else _pick(b, what))

# Something small lives here: the bush shivers every so often.
func _rustle(pic: Control) -> void:
	var tw := pic.create_tween().set_loops()
	tw.tween_interval(randf_range(1.0, 2.4))
	for a in [0.07, -0.07, 0.05, -0.03, 0.0]:
		tw.tween_property(pic, "rotation", a, 0.06)

func _glint(b: Control, side: float, enchanted: bool) -> void:
	var g := UIKit.rect(load("res://assets/fx/sparkle.png"), 0, Color(0.85, 0.65, 1.0) if enchanted else Color(1.0, 0.95, 0.7))
	g.size = Vector2(34, 34)
	g.pivot_offset = g.size / 2.0
	g.position = Vector2(randf_range(0.25, 0.6), randf_range(0.25, 0.5)) * side
	g.modulate.a = 0.0
	g.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(g)
	var tw := g.create_tween().set_loops()
	tw.tween_interval(randf_range(0.8, 1.8))
	tw.tween_property(g, "modulate:a", 1.0, 0.18)
	tw.parallel().tween_property(g, "rotation", 0.8, 0.45)
	tw.tween_property(g, "modulate:a", 0.0, 0.27)
	tw.tween_property(g, "rotation", 0.0, 0.0)

func _pick(b: Button, what: Dictionary) -> void:
	if b.disabled or _over:
		return
	b.disabled = true
	_gather(what, b.get_global_rect().get_center())
	_fade(b)
	_spend(PICK)

func _search(b: KitButton, pic: Control, what: Dictionary) -> void:
	if b.disabled or _over:
		return
	b.block("You've searched here.")
	AudioManager.play("chop", 0.2, 0)
	for c in b.get_children():
		if c != pic:
			c.queue_free()
	var tw := pic.create_tween()
	for a in [0.16, -0.16, 0.1, -0.05, 0.0]:
		tw.tween_property(pic, "rotation", a, 0.05)
	tw.tween_property(pic, "modulate", Color(0.62, 0.62, 0.6, 0.8), 0.2)
	if what["id"] != "":
		_gather(what, b.get_global_rect().get_center())
	else:
		say.text = "Something small bolts for the trees. Nothing here for you." if what.get("critter", false) else "Only leaves."
	_spend(SEARCH)

func _gather(what: Dictionary, from: Vector2) -> void:
	var id: String = what["id"]
	ForageManager.collect(id)
	var rare: bool = what.get("enchanted", false) or ForageManager.is_rare(id)
	AudioManager.play("sparkle" if rare else "pop", 0.1, 0)
	_collected[id] = int(_collected.get(id, 0)) + 1
	_left -= 1
	collect(id, _collected[id], from)
	say.text = ("A rare find: %s!" if rare else "%s gathered.") % ResourceManager.get_item_label(id)

func _fade(b: Control) -> void:
	var tw := b.create_tween().set_parallel(true)
	tw.tween_property(b, "scale", Vector2(1.3, 1.3), 0.14)
	tw.tween_property(b, "modulate:a", 0.0, 0.14)
	tw.chain().tween_callback(b.queue_free)

func _spend(n: int) -> void:
	light = maxi(light - n, 0)
	_show_light()
	if light <= 0 or _left <= 0:
		_over = true
		say.text = "The light is going. Time to head home." if _left > 0 else "Picked clean! Time to head home."
		_show_done()

func _show_light() -> void:
	var f := float(light) / float(_light_full)
	_sun.create_tween().tween_property(_sun, "value", f, 0.25)
	_dusk.create_tween().tween_property(_dusk, "color", Color(0.32, 0.12, 0.20, 0.42 * pow(1.0 - f, 1.6)), 0.4)

func _show_done() -> void:
	await get_tree().create_timer(0.8).timeout
	if not visible or UIManager.is_closing(self) or not _over or _done:
		return
	AudioManager.play("cook_success", 0.0, 0)
	_done = haul_card("Picked clean" if _left <= 0 else ("A fine basket" if _collected.size() > 1 else "Home before dark"), _collected)
	show_card(_done)
