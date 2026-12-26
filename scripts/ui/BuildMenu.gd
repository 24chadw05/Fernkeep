extends Control

# The build drawer: slides up from the bottom with Buildings / Roads / Decor.
# Cards show the building, its footprint and earnings, and a price tag that goes
# red when you can't pay; locked ones say what they need. Everything comes from
# DataManager, so a building added to the data shows up here by itself (under
# "More" unless it's placed in SECTIONS).

const SECTIONS: Array = [
	{"label": "Homes",    "ids": ["house"]},
	{"label": "Commerce", "ids": ["tavern", "market", "guild_hall"]},   # the Trade Port comes with the coast
	{"label": "Industry", "ids": ["farm", "logging_camp", "mining_operation", "blacksmith"]},
	{"label": "Mystic",   "ids": ["magic_tower"]},
]
const NOT_BUILDABLE: Array = ["town_hall", "trade_port"]
const CARD := Vector2(204, 232)

const SPRITE_VARIANTS: Dictionary = {
	"house": [
		{"path": "res://assets/buildings/house_cottage_t1.png", "label": "Cottage"},
		{"path": "res://assets/buildings/house_timber_t1.png",  "label": "Timber"},
		{"path": "res://assets/buildings/house_stone_t1.png",   "label": "Stone"},
		{"path": "res://assets/buildings/house_rose_t1.png",    "label": "Rose"},
		{"path": "res://assets/buildings/house_violet_t1.png",  "label": "Violet"},
	],
	"tree": [
		{"path": "res://assets/world/trees/oak.png",     "label": "Oak"},
		{"path": "res://assets/world/trees/maple.png",   "label": "Maple"},
		{"path": "res://assets/world/trees/birch.png",   "label": "Birch"},
		{"path": "res://assets/world/trees/cherry.png",  "label": "Cherry"},
		{"path": "res://assets/world/trees/apple.png",   "label": "Apple"},
		{"path": "res://assets/world/trees/spruce.png",  "label": "Spruce"},
		{"path": "res://assets/world/trees/pine.png",    "label": "Pine"},
		{"path": "res://assets/world/trees/bush_f.png",  "label": "Bush"},
	],
}

const ROAD_TYPES: Array = [
	{"id": "dirt",  "label": "Dirt Road",  "path": "res://assets/roads/dirt.png",  "cost": ""},
	{"id": "stone", "label": "Stone Road", "path": "res://assets/roads/stone.png", "cost": "5 stone a tile"},
	{"id": "wood",  "label": "Wood Road",  "path": "res://assets/roads/wood.png",  "cost": "5 wood a tile"},
]

var _current_tab: String = "buildings"
var _sprite_panel: Control = null
# Cards needing live affordability recolour: [{"chip": PanelContainer, "cost": float}]
var _prices: Array = []

var _box: Control
var _tabs: Control
var _slots: PanelContainer
var _content: HBoxContainer
var _scroll: ScrollContainer
var _tween: Tween

func _ready() -> void:
	visible = false
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	SignalBus.open_build_menu.connect(toggle)
	SignalBus.close_all_panels.connect(func():
		if visible:
			_close()
	)
	EconomyManager.gold_changed.connect(func(_g):
		if visible:
			_recolour_costs()
	)
	BuildingManager.building_placed.connect(func(_b): if visible: _build_content(true))
	BuildingManager.building_removed.connect(func(_b): if visible: _build_content(true))
	get_viewport().size_changed.connect(_place)

	_box = Control.new()
	_box.name = "Panel"
	_box.anchor_right = 1.0
	_box.anchor_top = 1.0
	_box.anchor_bottom = 1.0
	_box.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_box)
	var frame := Panel.new()
	frame.theme_type_variation = "WindowSmall"
	frame.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_box.add_child(frame)
	var col := UIKit.vbox(6)
	var m := UIKit.margin(col, 26, 22, 26, 20)
	m.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_box.add_child(m)

	var bar := UIKit.hbox(14)
	col.add_child(bar)
	_tabs = UIKit.tabs([
		{"id": "buildings", "label": "Buildings", "icon": "house"},
		{"id": "roads", "label": "Roads", "icon": "road"},
		{"id": "decor", "label": "Decor", "icon": "tree"},
	], "buildings", _switch_tab)
	_tabs.custom_minimum_size = Vector2(640, 0)
	bar.add_child(_tabs)
	bar.add_child(UIKit.spacer())
	_slots = UIKit.chip("town", "", "plain", "Building plots used. Upgrade the Town Hall for more.")
	bar.add_child(_slots)
	bar.add_child(UIKit.spacer(58, 1))

	_scroll = UIKit.scroll(true)
	col.add_child(_scroll)
	_content = UIKit.hbox(10)
	_scroll.add_child(UIKit.margin(_content, 4, 2, 4, 2))

	var x := UIKit.close_button(_close)
	x.anchor_left = 1.0; x.anchor_right = 1.0
	x.offset_left = -74; x.offset_right = -2; x.offset_top = -4; x.offset_bottom = 68
	_box.add_child(x)

	# While you place a building or paint a road the drawer ducks out of the way
	# (the HUD shows what you're doing); it comes back when you're done.
	SignalBus.placement_changed.connect(_duck)
	SignalBus.road_mode_started.connect(func(): _duck(true))
	SignalBus.road_mode_ended.connect(func(): _duck(false))
	call_deferred("_connect_sprite_panel")
	_place()

func _duck(_on: bool) -> void:
	if not visible:
		return
	# Read the state after this frame: re-picking cancels and restarts in one go.
	await get_tree().process_frame
	if not visible:
		return
	var bg := _grid()
	var busy: bool = bg != null and (bg.pending_building_id != "" or bg.is_road_mode or bg.is_road_erase_mode)
	if _tween:
		_tween.kill()
	_tween = create_tween()
	_tween.tween_property(self, "position:y", 460.0 if busy else 0.0, 0.2).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN if busy else Tween.EASE_OUT)

func _place() -> void:
	var ins: Vector4 = UIManager.safe_insets()
	_box.offset_left = ins.x + 8.0
	_box.offset_right = -ins.z - 8.0
	_box.offset_bottom = -6.0 - ins.w * 0.5
	_box.offset_top = _box.offset_bottom - 384.0

# How much of the bottom of the screen the drawer covers.
func covered_height() -> float:
	return -_box.offset_top

func _connect_sprite_panel() -> void:
	_sprite_panel = get_node_or_null("../SpriteSelectPanel")
	if _sprite_panel:
		_sprite_panel.sprite_selected.connect(_on_sprite_selected)

func toggle() -> void:
	if visible:
		_close()
		return
	_build_content()
	visible = true
	_place()
	if _tween:
		_tween.kill()
	position.y = 420.0
	_tween = create_tween()
	_tween.tween_property(self, "position:y", 0.0, 0.26).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)

func _close() -> void:
	visible = false
	_cancel_build_modes()
	SignalBus.build_menu_closed.emit()
	if _sprite_panel:
		_sprite_panel._slide_out()

# Closing the menu (✕, Build toggle, Esc) also drops any active selection
func _cancel_build_modes() -> void:
	var build_grid := _grid()
	if build_grid:
		build_grid.cancel_all_modes()

func _grid() -> Node:
	return get_tree().get_root().get_node_or_null("Node2D/BuildGrid")

# Opens the drawer (if it isn't) at one of its tabs.
func show_tab(tab: String) -> void:
	if not visible:
		SignalBus.open_build_menu.emit()
	_switch_tab(tab)

func _switch_tab(tab: String) -> void:
	if _sprite_panel:
		_sprite_panel._slide_out()   # styles for a building you've moved on from
	_current_tab = tab
	UIKit.set_tab(_tabs, tab)
	_scroll.scroll_horizontal = 0
	_build_content()

# ── contents ─────────────────────────────────────────────────────────────────

func _build_content(keep: bool = false) -> void:
	UIKit.clear(_content)
	_prices.clear()
	_update_slots()
	match _current_tab:
		"buildings": _build_building_items()
		"roads":     _build_road_items()
		"decor":     _build_decor_items()
	UIKit.touch_scroll(_content)
	if not keep:
		for section in _content.get_children():
			if section.get_child_count() > 1:
				UIKit.stagger(section.get_child(1))

func _update_slots() -> void:
	var used := BuildingManager.get_non_town_hall_count()
	var most := BuildingManager.get_building_slot_limit()
	var l: Label = _slots.get_meta("label")
	l.text = "%d of %d plots used" % [used, most]
	l.add_theme_color_override("font_color", UIKit.RED if used >= most else UIKit.INK)

# A labelled group of cards.
func _section(title: String, cards: Array) -> void:
	if cards.is_empty():
		return
	var col := UIKit.vbox(2)
	col.add_child(UIKit.section(title))
	var row := UIKit.hbox(8)
	for c in cards:
		row.add_child(c)
	col.add_child(row)
	_content.add_child(col)
	_content.add_child(UIKit.spacer(8, 1))

func _build_building_items() -> void:
	var seen: Array = NOT_BUILDABLE.duplicate()
	for section in SECTIONS:
		var cards: Array = []
		for id in section["ids"]:
			seen.append(id)
			var card = _make_building_card(id)
			if card:
				cards.append(card)
		_section(section["label"], cards)
	var more: Array = []
	for id in DataManager.get_all_building_ids():
		if not (id in seen) and DataManager.get_building(id).get("category", "") != "decor":
			more.append(_make_building_card(id))
	_section("More", more)

func _build_decor_items() -> void:
	var cards: Array = []
	for id in DataManager.get_all_building_ids():
		if DataManager.get_building(id).get("category", "") == "decor":
			cards.append(_make_building_card(id))
	_section("Prettier streets, happier people. Uses no building plots", cards)

func _build_road_items() -> void:
	var cards: Array = []
	for road in ROAD_TYPES:
		var id: String = road["id"]
		cards.append(_make_card(road["label"], load(road["path"]) if ResourceLoader.exists(road["path"]) else null,
			[UIKit.chip(id, road["cost"]) if road["cost"] != "" else UIKit.chip("check", "Free", "green")], "", func(): _start_road_mode(id)))
	cards.append(_make_card("Remove Road", UIKit.icon("broom") if ResourceLoader.exists("res://assets/ui/icons/broom.png") else UIKit.glyph("cross"),
		[UIKit.chip("check", "Free", "green")], "", _start_erase))
	var axe := _make_card("Clear Woodland", load("res://assets/world/trees/oak.png"), [UIKit.price(float(MapManager.CLEAR_GOLD))], "", _start_clear, "+%d wood a patch" % int(MapManager.CLEAR_WOOD))
	axe.tooltip_text = "Fell the trees inside the vale to make room to build"
	cards.append(axe)
	_section("Pick one, then drag across the map to paint", cards)

# ── cards ────────────────────────────────────────────────────────────────────

func _make_building_card(id: String) -> KitButton:
	var data: Dictionary = DataManager.get_building(id)
	if data.is_empty():
		return null
	var cost := float(DataManager.get_building_level_data(id, 1, 1).get("gold_cost", 0)) * QuestManager.get_cost_multiplier()
	var unlock = data.get("unlock", "default")
	var open: bool = ProgressionManager.check_unlock_condition(unlock, id)
	var variants: Array = SPRITE_VARIANTS.get(id, [])
	var thumb := UIKit.building_thumb(id, variants[0]["path"] if not variants.is_empty() else "")
	var bits: Array = []
	var why := ""
	if open:
		var price := UIKit.price(cost, EconomyManager.can_afford(cost))
		_prices.append({"chip": price, "cost": cost})
		var res: Dictionary = DataManager.get_building_level_data(id, 1, 1).get("resource_cost", {})
		if res.is_empty():
			bits.append(price)
		else:
			var row := UIKit.hbox(6)
			row.add_child(price)
			for r in res:
				var chip := UIKit.chip("item:" + str(r), str(int(res[r])), "plain")
				_prices.append({"chip": chip, "res": r, "need": float(res[r])})
				row.add_child(chip)
			bits.append(row)
	else:
		why = _describe_unlock(unlock, id)
	var size: Array = data.get("size", [1, 1])
	var income := DataManager.get_base_income_per_minute(id, 1, 1)
	var facts := "%d×%d" % [int(size[0]), int(size[1])]
	if income > 0.0:
		facts += " · earns %s a day" % UIKit.amount(income)
	var card := _make_card(str(data.get("name", id)), thumb, bits, why, Callable(), facts)
	if open:
		card.pressed.connect(func(): _on_building_selected(id, card))
	card.tooltip_text = str(data.get("description", ""))
	return card

func _make_card(title: String, thumb: Texture2D, bits: Array, lock_reason: String, on_press: Callable, facts: String = "") -> KitButton:
	var b := KitButton.new()
	b.theme_type_variation = "Row"
	b.custom_minimum_size = CARD
	b.squash = 0.96
	var locked := lock_reason != ""
	b.block(("Needs " if lock_reason.begins_with("Town Hall") else "") + lock_reason + "." if locked else "")
	if on_press.is_valid() and not locked:
		b.pressed.connect(on_press)
	var col := UIKit.vbox(2, BoxContainer.ALIGNMENT_CENTER)
	col.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	col.offset_left = 10; col.offset_right = -10; col.offset_top = 8; col.offset_bottom = -12
	b.add_child(col)
	var pic := UIKit.rect(thumb, 0)
	pic.custom_minimum_size = Vector2(0, 100)
	pic.size_flags_horizontal = Control.SIZE_FILL
	pic.size_flags_vertical = Control.SIZE_EXPAND_FILL
	if locked:
		pic.modulate = Color(0.30, 0.25, 0.22, 0.55)
		var badge := UIKit.glyph_rect("lock", 38, Color("fff0cd"))
		UIKit.center_in(pic, badge)
		badge.self_modulate = Color(3, 3, 3)
	elif thumb == UIKit.glyph("cross"):
		pic.modulate = UIKit.RED
	col.add_child(pic)
	var n := UIKit.centered(UIKit.label(title, "Strong"))
	n.add_theme_font_size_override("font_size", 21)
	col.add_child(UIKit.ellipsis(n))
	if locked:
		var why := UIKit.centered(UIKit.label(lock_reason, "Small", UIKit.AMBER, true))
		why.add_theme_font_size_override("font_size", 18)
		why.max_lines_visible = 3
		col.add_child(why)
		return b
	if facts != "":
		var f := UIKit.centered(UIKit.label(facts, "Small"))
		f.add_theme_font_size_override("font_size", 17)
		col.add_child(f)
	for bit: Control in bits:
		bit.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		bit.mouse_filter = Control.MOUSE_FILTER_IGNORE
		col.add_child(bit)
	return b

func _recolour_costs() -> void:
	for e in _prices:
		var chip: PanelContainer = e["chip"]
		if is_instance_valid(chip):
			var tone: Array
			if e.has("res"):
				tone = UIKit.TONES["plain" if ResourceManager.get_amount(e["res"]) >= float(e["need"]) else "red"]
			else:
				tone = UIKit.TONES["gold" if EconomyManager.can_afford(float(e["cost"])) else "red"]
			chip.self_modulate = tone[0]
			(chip.get_meta("label") as Label).add_theme_color_override("font_color", tone[1])

# Human-readable unlock requirement for locked cards
func _describe_unlock(condition, building_id: String) -> String:
	if not (condition is Dictionary):
		return "Locked"
	var parts: Array = []
	if condition.has("player_level"):
		if condition.has("count_per_5_levels"):
			var base = int(condition.get("player_level", 1))
			var allowed = 1 + int((ProgressionManager.player_level - base) / 5.0)
			if ProgressionManager.player_level < base:
				parts.append("Reach level %d" % base)
			else:
				parts.append("One more at level %d" % (base + allowed * 5))
		else:
			parts.append("Reach level %d" % int(condition["player_level"]))
	if condition.has("town_hall_level"):
		parts.append("Town Hall level %d" % int(condition["town_hall_level"]))
	if condition.has("town_hall_tier"):
		parts.append("Town Hall tier %d" % int(condition["town_hall_tier"]))
	if condition.has("special_npc_skill"):
		parts.append("Needs a %s citizen" % str(condition["special_npc_skill"]))
	if parts.is_empty():
		return "Locked"
	return ", ".join(PackedStringArray(parts))

# ── choosing ─────────────────────────────────────────────────────────────────

func _on_building_selected(building_id: String, card: KitButton = null) -> void:
	# Say what's missing now, not after they've found a spot for it.
	var short := BuildingManager.get_build_blocker(building_id)
	if short != "" and card:
		card.refuse(short)
		return
	var variants: Array = SPRITE_VARIANTS.get(building_id, [])
	if variants.size() <= 1 or not _sprite_panel:
		var path: String = variants[0]["path"] if not variants.is_empty() else ""
		_start_placement(building_id, path)
		return
	_sprite_panel.show_for_building(building_id, variants)

func _on_sprite_selected(building_id: String, sprite_path: String) -> void:
	_start_placement(building_id, sprite_path)

func _start_placement(building_id: String, sprite_path: String) -> void:
	if _sprite_panel:
		_sprite_panel._slide_out()
	var build_grid := _grid()
	if build_grid:
		build_grid.cancel_all_modes()
		build_grid.start_placement(building_id, sprite_path)

func _start_road_mode(road_type: String) -> void:
	var build_grid := _grid()
	if build_grid:
		build_grid.cancel_all_modes()
		build_grid.start_road_mode(road_type)

func _start_clear() -> void:
	var build_grid := _grid()
	if build_grid:
		build_grid.cancel_all_modes()
		build_grid.start_clear_mode()

func _start_erase() -> void:
	var build_grid := _grid()
	if build_grid:
		build_grid.cancel_all_modes()
		build_grid.start_road_erase_mode()
