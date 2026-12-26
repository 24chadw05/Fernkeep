extends KitPanel

# Step inside a building: the room as it stands, whoever works or lives there,
# and what could be bought for it next. The room and each furnishing are separate
# pictures at the same framing (tools/blender/interiors.py), stacked by depth.

const ROOM := Vector2(1260, 950)       # the pictures' framing, in pixels
const ORIGIN := Vector2(560, 330)      # the room's back corner within it
const SPOTS := {                       # where people stand, in room units (x, y)
	"house": [Vector2(2.0, 1.6), Vector2(1.9, 3.6), Vector2(3.6, 3.85), Vector2(1.0, 1.5)],
	"tavern": [Vector2(1.5, 1.8), Vector2(4.4, 1.5), Vector2(2.1, 3.6), Vector2(2.3, 2.6)],
	"market": [Vector2(2.5, 2.45), Vector2(1.2, 1.9), Vector2(3.8, 1.6), Vector2(2.4, 3.4)],
	"guild_hall": [Vector2(2.3, 1.6), Vector2(3.9, 2.3), Vector2(1.3, 2.4)],
	"blacksmith": [Vector2(1.7, 1.9), Vector2(2.4, 3.1), Vector2(3.9, 2.4)],
	"magic_tower": [Vector2(1.8, 1.9), Vector2(3.3, 1.8), Vector2(1.9, 2.9)],
	"town_hall": [Vector2(1.5, 1.7), Vector2(3.3, 2.0), Vector2(1.7, 3.3)],
}
static var _layout: Dictionary = {}

var building: PlacedBuilding
var _stage: Control
var _canvas: Control
var _pieces: Dictionary = {}

func _ready() -> void:
	make_window("Inside", Vector2(1780, 980), "gold")
	SignalBus.open_interior.connect(func(b): building = b; open_panel())
	InteriorManager.furnished.connect(func(b, id): if b == building: _arrive(id))
	EconomyManager.gold_changed.connect(refresh_if_open)
	var row := UIKit.hbox(22)
	row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	win.body.add_child(row)
	_stage = UIKit.card("WellDark")
	UIKit.expand(_stage, 1.75)
	_stage.clip_contents = true
	row.add_child(_stage)
	_canvas = Control.new()
	_canvas.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var hold := Control.new()
	hold.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hold.add_child(_canvas)
	_stage.add_child(hold)
	hold.resized.connect(func():
		var k := minf(hold.size.x / ROOM.x, hold.size.y / ROOM.y)
		_canvas.scale = Vector2(k, k)
		_canvas.position = (hold.size - ROOM * k) / 2.0)
	_side = UIKit.vbox(10)
	UIKit.expand(_side, 1.0)
	_side.custom_minimum_size.x = 520
	row.add_child(_side)
	_facts = UIKit.flow(8, 8)
	_side.add_child(_facts)
	_cards = UIKit.scroll_list(_side, 10)

var _side: VBoxContainer
var _facts: HFlowContainer
var _cards: VBoxContainer

func _refresh() -> void:
	if building == null:
		return
	var room := InteriorManager.get_room(building)
	win.set_title("%s — %s" % [building.get_display_name(), room.get("name", "Inside")])
	_build_room()
	UIKit.clear(_facts)
	var items := InteriorManager.get_items(building)
	_facts.add_child(UIKit.chip("home", "%d of %d furnished" % [building.furnishings.size(), items.size()], "gold"))
	var inc := InteriorManager.local_effect(building, "income")
	if inc > 0: _facts.add_child(UIKit.chip("gold", "+%d%% takings" % roundi(inc * 100.0), "green"))
	var com := InteriorManager.local_effect(building, "comfort")
	if com > 0: _facts.add_child(UIKit.chip("heart", "+%d happiness" % int(com), "green"))
	UIKit.clear(_cards)
	for i in items:
		_cards.add_child(_card(i))

func _card(item: Dictionary) -> Control:
	var owned := InteriorManager.is_owned(building, item["id"])
	var why := InteriorManager.blocker(building, item["id"])
	var locked := why.begins_with("Needs")
	var card := UIKit.card("CardOn" if owned else ("CardOff" if locked else ""))
	var row := UIKit.hbox(14)
	card.add_child(row)
	var pic := "res://assets/interiors/%s/%s.png" % [building.building_id, item["id"]]
	row.add_child(UIKit.thumb_box(load(pic) if ResourceLoader.exists(pic) else null, Vector2(118, 104), locked))
	var col := UIKit.vbox(4)
	UIKit.expand(col)
	row.add_child(col)
	col.add_child(UIKit.label(item["name"], "H2", null, true))
	col.add_child(UIKit.label(item["blurb"], "Small", UIKit.MUTED, true))
	col.add_child(UIKit.label(InteriorManager.describe(item["effect"]), "Strong", UIKit.GREEN, true))
	if owned:
		var done := UIKit.chip("check", "In place", "green")
		done.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		col.add_child(done)
	elif locked:
		var shut := UIKit.chip("lock", why, "plain")
		shut.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		col.add_child(shut)
	else:
		var buy := UIKit.hbox(8)
		var f := UIKit.flow(6, 6)
		UIKit.expand(f)
		f.add_child(UIKit.price(float(item["gold"]), EconomyManager.can_afford(float(item["gold"]))))
		for r in item["resources"]:
			var need := float(item["resources"][r])
			f.add_child(UIKit.chip(r, UIKit.num(need), "plain" if ResourceManager.can_afford(r, need) else "red", ResourceManager.get_item_label(r)))
		buy.add_child(f)
		var b := UIKit.button("Buy", "green", func(): InteriorManager.buy(building, item["id"]), "", Vector2(120, 68))
		b.block(UIKit.missing({"gold": item["gold"]}.merged(item["resources"])) if why != "" else "")
		b.tooltip_text = why
		buy.add_child(b)
		col.add_child(buy)
	return card

func _place(tex: Texture2D, at: Vector2, z: float) -> TextureRect:
	var t := TextureRect.new()
	t.texture = tex
	t.position = at
	t.mouse_filter = Control.MOUSE_FILTER_IGNORE
	t.set_meta("z", z)
	return t

func _build_room() -> void:
	if _layout.is_empty():
		var f := FileAccess.open("res://data/interior_layout.json", FileAccess.READ)
		if f:
			_layout = JSON.parse_string(f.get_as_text())
	UIKit.clear(_canvas)
	_pieces.clear()
	var room: Dictionary = _layout.get(building.building_id, {})
	var layers: Array = []
	for id in ["room"] + building.furnishings:
		var path := "res://assets/interiors/%s/%s.png" % [building.building_id, id]
		if room.has(id) and ResourceLoader.exists(path):
			var t := _place(load(path), Vector2(room[id]["x"], room[id]["y"]), float(room[id]["z"]) - (1.0 if id == "room" else 0.0))
			_pieces[id] = t
			layers.append(t)
	var folk: Array = building.assigned_staff + building.assigned_residents
	var spots: Array = SPOTS.get(building.building_id, [])
	for i in mini(folk.size(), spots.size()):
		var npc := CitizenManager.get_citizen_by_id(folk[i])
		if npc == null:
			continue
		var path := "res://assets/characters/villager_%d_stand.png" % npc.look_index()
		if not ResourceLoader.exists(path):
			continue
		var s: Vector2 = spots[i]
		var foot := ORIGIN + Vector2((s.x - s.y) * 128.0, (s.x + s.y) * 64.0)
		var shade := _place(load("res://assets/fx/blob_shadow.png"), foot - Vector2(40, 20), foot.y - 0.5)
		shade.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		shade.size = Vector2(80, 40)
		var t := _place(load(path), foot - Vector2(64, 140), foot.y)
		t.flip_h = i % 2 == 1
		t.pivot_offset = Vector2(64, 140)
		var tw := t.create_tween().set_loops()       # breathing
		tw.tween_property(t, "scale", Vector2(1.0, 1.012), 1.1 + 0.13 * i).set_trans(Tween.TRANS_SINE)
		tw.tween_property(t, "scale", Vector2.ONE, 1.1 + 0.13 * i).set_trans(Tween.TRANS_SINE)
		layers.append(shade)
		layers.append(t)
	layers.sort_custom(func(a, b): return a.get_meta("z") < b.get_meta("z"))
	for l in layers:
		_canvas.add_child(l)

# Something new has been carried in: it drops into place with a bounce.
func _arrive(id: String) -> void:
	if not is_open():
		return
	AudioManager.play("build")
	_refresh()
	settle()
	var t: TextureRect = _pieces.get(id)
	if t == null:
		return
	t.pivot_offset = t.size / 2.0
	var home := t.position
	t.position = home - Vector2(0, 70)
	t.modulate.a = 0.0
	var tw := t.create_tween().set_parallel(true)
	tw.tween_property(t, "position", home, 0.5).set_trans(Tween.TRANS_BOUNCE).set_ease(Tween.EASE_OUT)
	tw.tween_property(t, "modulate:a", 1.0, 0.15)
