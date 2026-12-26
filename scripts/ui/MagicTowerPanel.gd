extends KitPanel

# The Magic Tower — one potion on the brew at a time. Potions are passing boons
# or lasting blessings.

var current_building: PlacedBuilding = null
var _bar: ProgressBar = null
var _left: Label = null

func _ready() -> void:
	make_window("Magic Tower", Vector2(1160, 900), "violet", "potion")
	SignalBus.open_magic_tower_panel.connect(show_panel)
	RecipeManager.recipes_updated.connect(refresh_if_open)
	RecipeManager.potion_crafted.connect(refresh_if_open)
	RecipeManager.effects_changed.connect(refresh_if_open)

func _process(_delta: float) -> void:
	if visible and _bar and is_instance_valid(_bar) and RecipeManager.is_crafting():
		_bar.value = RecipeManager.get_craft_progress() * 100.0
		_left.text = UIKit.clock(RecipeManager.craft_time_remaining)

func show_panel(building: PlacedBuilding) -> void:
	current_building = building
	open_panel()

func _refresh() -> void:
	var b := current_building
	if b == null:
		return
	_bar = null
	UIKit.clear(win.header)
	var head := UIKit.hbox(14)
	head.add_child(KitBuilding.pips(b))
	head.add_child(UIKit.spacer())
	head.add_child(KitBuilding.manage_button(b))
	win.header.add_child(head)
	if RecipeManager.is_crafting():
		win.header.add_child(_brew_card())

	var list := win.list(10)
	UIKit.clear(list)
	if not RecipeManager.active_effects.is_empty() or RecipeManager.permanent_happiness_bonus > 0.0:
		list.add_child(UIKit.section("At work on the town"))
		for e in RecipeManager.active_effects:
			var row := UIKit.stat_row(str(e.get("name", "Boon")), UIKit.clock(float(e["remaining"])), UIKit.VIOLET, "sparkle", "Strong")
			var what := RecipeManager.describe_effect(e["effect"])
			list.add_child(row)
			if what != "":
				list.add_child(UIKit.margin(UIKit.label(what, "Small", null, true), 38, 0, 0, 2))
		if RecipeManager.permanent_happiness_bonus > 0.0:
			list.add_child(UIKit.stat_row("Lasting blessings", "+%s happiness" % UIKit.amount(RecipeManager.permanent_happiness_bonus), UIKit.GREEN, "heart", "Strong"))
	list.add_child(UIKit.section("Potions you can brew"))
	if RecipeManager.unlocked_potions.is_empty():
		list.add_child(UIKit.note("No recipes yet. Quests and new ingredients will teach you some.", "plain"))
	for id in RecipeManager.unlocked_potions:
		list.add_child(_potion(id))
	preload("res://scripts/ui/TavernMenuPanel.gd").list_locked(list, "potions", RecipeManager.is_potion_unlocked)

func _brew_card() -> PanelContainer:
	var card := UIKit.card("CardOn")
	var row := UIKit.hbox(16)
	card.add_child(row)
	row.add_child(UIKit.icon_rect("potion", 52))
	var col := UIKit.vbox(6, BoxContainer.ALIGNMENT_CENTER)
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.add_child(UIKit.label("Brewing: %s" % DataManager.get_potion(RecipeManager.crafting_potion_id).get("name", "…"), "H2"))
	_bar = UIKit.progress(RecipeManager.get_craft_progress() * 100.0, 100.0, "violet", 26)
	col.add_child(_bar)
	row.add_child(col)
	_left = UIKit.label(UIKit.clock(RecipeManager.craft_time_remaining), "NumBig", UIKit.VIOLET)
	row.add_child(_left)
	return card

func _potion(potion_id: String) -> PanelContainer:
	var potion := DataManager.get_potion(potion_id)
	var card := UIKit.card()
	var row := UIKit.hbox(16)
	card.add_child(row)
	var col := UIKit.vbox(5, BoxContainer.ALIGNMENT_CENTER)
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.add_child(UIKit.ellipsis(UIKit.label(str(potion.get("name", potion_id)), "H2")))
	col.add_child(UIKit.label(UIKit.clean(str(potion.get("description", ""))), "Small", null, true))
	var chips := UIKit.flow(8, 6)
	chips.add_child(UIKit.chip("clock", UIKit.clock(float(potion.get("craft_time_seconds", 30))), "plain", "Time to brew"))
	if str(potion.get("effect_type", "")) == "permanent":
		chips.add_child(UIKit.chip("star", "Lasts for ever", "gold"))
	elif potion.has("duration_minutes"):
		chips.add_child(UIKit.chip("sparkle", "Lasts %s min" % UIKit.amount(float(potion["duration_minutes"])), "violet"))
	var blocker := RecipeManager.get_craft_blocker(potion_id)
	col.add_child(chips)
	if blocker != "" and blocker != "Missing ingredients.":
		col.add_child(UIKit.label(UIKit.clean(blocker), "Small", UIKit.AMBER, true))
	row.add_child(col)
	row.add_child(UIKit.cost_line(potion.get("ingredients", {}), 68))
	var btn := UIKit.button("Brew", "violet", func(): if RecipeManager.start_craft(potion_id): _refresh(); settle(), "", Vector2(140, 70))
	btn.block(UIKit.missing(potion.get("ingredients", {})) if blocker == "Missing ingredients." else blocker)
	btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(btn)
	return card
