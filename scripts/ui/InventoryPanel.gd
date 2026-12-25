extends KitPanel

# Everything in the town's stores as a shelf of item slots. Tapping one shows
# what it is, what it's worth, and what it's used for.

const KINDS := {
	"all": "Everything", "build": "Materials", "food": "Food", "wild": "Wild finds",
}
const BUILD := ["wood", "stone", "enchanted_ore"]
const FOOD := ["grain", "vegetables", "seasonal_crops", "basic_fruit", "better_fruit", "premium_fruit", "fish", "river_fish", "lake_trout", "water", "boar_meat"]
const CELL := 118.0

var _kind := "all"
var _picked := ""
var _grid: HFlowContainer
var _info: PanelContainer
var _summary: HBoxContainer

func _ready() -> void:
	make_window("Town Stores", Vector2(1220, 860), "gold", "chest")
	SignalBus.open_inventory_panel.connect(open_panel)
	ResourceManager.resource_changed.connect(func(_r, _a): _stale = true)
	var entries: Array = []
	for k in KINDS:
		entries.append({"id": k, "label": KINDS[k]})
	win.header.add_child(UIKit.tabs(entries, "all", func(id): _kind = id; _refresh(); settle(); UIKit.stagger(_grid, 0.015, 24)))
	_summary = UIKit.hbox(8)
	win.header.add_child(_summary)
	var row := UIKit.hbox(16)
	row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	win.body.add_child(row)
	var holder := UIKit.vbox(0)
	holder.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(holder)
	var list := UIKit.scroll_list(holder)
	_grid = UIKit.flow(8, 8)
	_grid.size_flags_vertical = Control.SIZE_EXPAND_FILL
	list.add_child(_grid)
	_info = UIKit.card("Well")
	_info.custom_minimum_size = Vector2(350, 0)
	row.add_child(_info)

# Goods trickle in all the time; never redraw under a finger that's pressing.
var _stale := false
func _process(_delta: float) -> void:
	if _stale and visible and not Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
		_stale = false
		refresh_if_open()

func _in_kind(res_id: String) -> bool:
	match _kind:
		"build": return res_id in BUILD
		"food": return res_id in FOOD
		"wild": return not (res_id in BUILD) and not (res_id in FOOD)
	return true

func _refresh() -> void:
	var shown: Array = []
	var total := 0
	var worth := 0.0
	for res_id in ResourceManager.ITEM_INFO:
		var n := int(ResourceManager.get_amount(res_id))
		if n <= 0:
			continue
		total += n
		worth += n * MarketManager.get_current_value(res_id)
		if _in_kind(res_id):
			shown.append(res_id)
	UIKit.clear(_summary)
	_summary.add_child(UIKit.chip("chest", "%s stored" % UIKit.plural(total, "item")))
	_summary.add_child(UIKit.chip("gold", "Worth about %s" % UIKit.num(worth), "gold"))
	UIKit.clear(_grid)
	if not (_picked in shown):
		_picked = shown[0] if not shown.is_empty() else ""
	if shown.is_empty():
		_grid.add_child(UIKit.margin(UIKit.empty_state("chest", "Nothing here yet" if total > 0 else "Empty shelves", "Farm, forage, fish or trade to fill them."), 40, 60))
	for res_id in shown:
		_grid.add_child(_cell(res_id))
	_fill_info()

func _cell(res_id: String) -> Button:
	var b := KitButton.new()
	b.theme_type_variation = "Ghost"
	b.custom_minimum_size = Vector2(CELL, CELL)
	b.tooltip_text = ResourceManager.get_item_label(res_id)
	var slot := UIKit.item_slot(res_id, ResourceManager.get_amount(res_id), CELL - 6)
	slot.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	slot.offset_left = 3; slot.offset_top = 3; slot.offset_right = -3; slot.offset_bottom = -3
	slot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(slot)
	if res_id == _picked:
		var glow := Panel.new()
		glow.add_theme_stylebox_override("panel", b.get_theme_stylebox("focus", "Button"))
		glow.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		glow.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var ring := StyleBoxFlat.new()
		ring.draw_center = false
		ring.border_color = Color("c8841c")
		ring.set_border_width_all(4)
		ring.set_corner_radius_all(16)
		glow.add_theme_stylebox_override("panel", ring)
		b.add_child(glow)
	b.pressed.connect(func(): _picked = res_id; _refresh(); settle())
	return b

func _fill_info() -> void:
	for c in _info.get_children():
		_info.remove_child(c)
		c.queue_free()
	if _picked == "":
		return
	var col := UIKit.vbox(10)
	_info.add_child(col)
	var slot := UIKit.item_slot(_picked, -1, 92 if UIManager.is_compact() else 150)
	slot.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	col.add_child(slot)
	col.add_child(UIKit.centered(UIKit.label(ResourceManager.get_item_label(_picked), "H1", null, true)))
	var rare := UIKit.rarity(_picked)
	if rare != "common":
		var chip := UIKit.chip("sparkle", rare.capitalize(), {"fine": "green", "rare": "blue", "enchanted": "violet", "legendary": "gold"}.get(rare, "plain"))
		chip.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		col.add_child(chip)
	col.add_child(UIKit.stat_row("In store", UIKit.num(floorf(ResourceManager.get_amount(_picked)))))
	col.add_child(UIKit.stat_row("Worth each", UIKit.amount(MarketManager.get_current_value(_picked)), UIKit.GOLD))
	var uses := _uses(_picked)
	if not uses.is_empty():
		col.add_child(UIKit.section("Used in"))
		var s := UIKit.scroll()
		var f := UIKit.flow(6, 6)
		f.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		s.add_child(f)
		col.add_child(s)
		for u in uses:
			f.add_child(UIKit.chip("", u))
	if BuildingManager.has_building_type("market"):
		var b := UIKit.button("Take to market", "gold", func(): SignalBus.open_market_panel.emit(BuildingManager.get_buildings_of_type("market")[0]), "", Vector2(0, 68))
		b.size_flags_vertical = Control.SIZE_SHRINK_END | Control.SIZE_EXPAND
		col.add_child(b)

func _uses(res_id: String) -> Array:
	var out: Array = []
	for id in RecipeManager.unlocked_dishes:
		if DataManager.get_dish(id).get("ingredients", {}).has(res_id):
			out.append(str(DataManager.get_dish(id).get("name", id)))
	for id in RecipeManager.unlocked_potions:
		if DataManager.get_potion(id).get("ingredients", {}).has(res_id):
			out.append(str(DataManager.get_potion(id).get("name", id)))
	if res_id in BUILD:
		out.append("Upgrading buildings")
	return out

func show_panel() -> void:
	open_panel()
