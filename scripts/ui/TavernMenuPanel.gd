extends KitPanel

# A tavern's menu. Dishes on it are cooked and served every day while there are
# staff to do it and ingredients in the stores.

var current_building: PlacedBuilding = null

func _ready() -> void:
	make_window("", Vector2(1160, 900), "red", "food")
	SignalBus.open_tavern_menu.connect(show_panel)
	RecipeManager.recipes_updated.connect(refresh_if_open)

func show_panel(building: PlacedBuilding) -> void:
	current_building = building
	open_panel()

func _refresh() -> void:
	var b := current_building
	if b == null:
		return
	win.set_title("%s Menu" % b.get_display_name())
	UIKit.clear(win.header)
	var chips := UIKit.flow(8, 8)
	chips.add_child(UIKit.chip("food", "%d of %d dishes" % [b.menu.size(), b.get_menu_slots()], "gold"))
	chips.add_child(UIKit.chip("people", "%d serving" % b.assigned_staff.size(), "plain" if not b.assigned_staff.is_empty() else "red"))
	var cuisine := str(b.get_spec_info().get("cuisine", ""))
	if cuisine != "":
		chips.add_child(UIKit.chip("star", "%s dishes earn 25%% more" % cuisine.capitalize(), "violet", "…and double reputation"))
	win.header.add_child(chips)
	if b.assigned_staff.is_empty():
		win.header.add_child(UIKit.note("No one works here, so nothing will be served.", "red", "warn"))

	var list := win.list(10)
	UIKit.clear(list)
	list.add_child(UIKit.section("On the menu"))
	for id in b.menu:
		list.add_child(_dish(id, true))
	for i in maxi(0, b.get_menu_slots() - b.menu.size()):
		var empty := UIKit.card("Well")
		empty.add_child(UIKit.centered(UIKit.label("Free space: add a dish from below", "Small")))
		list.add_child(empty)

	var known: Array = []
	for id in RecipeManager.unlocked_dishes:
		if not (id in b.menu):
			known.append(id)
	list.add_child(UIKit.section("Recipes you know"))
	if known.is_empty():
		list.add_child(UIKit.note("Everything you know is on the menu. Quests, seasons and new ingredients teach you more.", "plain"))
	for id in known:
		list.add_child(_dish(id, false))
	list_locked(list, "dishes", RecipeManager.is_dish_unlocked)

# Still to be discovered: name and how. Shared with the Magic Tower.
static func list_locked(list: VBoxContainer, kind: String, known: Callable) -> void:
	var g := UIKit.grid(2, 10, 8)
	var all: Dictionary = DataManager.recipes.get(kind, {})
	for id in all:
		if not (all[id] is Dictionary) or known.call(id):
			continue
		var card := UIKit.card("CardOff")
		card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var row := UIKit.hbox(12)
		card.add_child(row)
		row.add_child(UIKit.glyph_rect("lock", 28))
		var col := UIKit.vbox(-2)
		col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		col.add_child(UIKit.ellipsis(UIKit.label(str(all[id].get("name", id)), "Strong")))
		col.add_child(UIKit.label(UIKit.clean(RecipeManager.describe_unlock(all[id].get("unlock", {}))), "Small", null, true))
		row.add_child(col)
		g.add_child(card)
	if g.get_child_count() == 0:
		g.free()
		return
	list.add_child(UIKit.section("Still to discover", str(g.get_child_count())))
	list.add_child(g)

func _dish(dish_id: String, on_menu: bool) -> PanelContainer:
	var b := current_building
	var dish := DataManager.get_dish(dish_id)
	var special := str(b.get_spec_info().get("cuisine", "")) != "" and str(dish.get("cuisine", "")) == str(b.get_spec_info().get("cuisine", ""))
	var card := UIKit.card("CardOn" if on_menu else "")
	var row := UIKit.hbox(16)
	card.add_child(row)
	var col := UIKit.vbox(6, BoxContainer.ALIGNMENT_CENTER)
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.add_child(UIKit.ellipsis(UIKit.label(str(dish.get("name", dish_id)), "H2")))
	var chips := UIKit.flow(8, 6)
	chips.add_child(UIKit.price(float(dish.get("gold_per_serve", 0)), true, ""))
	chips.add_child(UIKit.chip("reputation", "+%d" % int(dish.get("reputation_gain", 0)), "plain", "Reputation"))
	chips.add_child(UIKit.chip("mood", "+%d" % int(dish.get("happiness_bonus", 0)), "plain", "Happiness"))
	if special:
		chips.add_child(UIKit.chip("star", "House speciality", "violet"))
	col.add_child(chips)
	var tier := int(dish.get("tavern_tier_required", 1))
	if b.tier < tier:
		col.add_child(UIKit.label("Needs a Tier %s tavern" % KitBuilding.TIER_NAMES[clampi(tier, 0, 3)], "Small", UIKit.AMBER))
	row.add_child(col)
	row.add_child(UIKit.cost_line(dish.get("ingredients", {}), 68))
	var btn: KitButton
	if on_menu:
		btn = UIKit.button("Remove", "paper", func(): b.remove_menu_dish(dish_id); _refresh(); settle(), "", Vector2(140, 70))
	else:
		btn = UIKit.button("Add", "green", func(): if b.add_menu_dish(dish_id): _refresh(); settle(), "", Vector2(140, 70))
		btn.block("Needs a Tier %s tavern." % KitBuilding.TIER_NAMES[clampi(tier, 0, 3)] if b.tier < tier
			else ("The menu is full. Remove a dish first." if not b.can_add_menu_dish() else ""))
	btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(btn)
	return card
