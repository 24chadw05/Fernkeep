extends KitPanel

# Where to today? Opens from the Forage and Fish buttons: the grounds or waters
# you know, what they're good for, and what it takes to reach the others.

const SCENES := {"woods": "forest", "sea": "sea", "river": "river", "lake": "lake", "meadow": "meadow", "marsh": "marsh", "ruins": "ruins"}
const GOOD_FOR := {
	"woods": ["mushroom", "herbs", "wild_honey"], "meadow": ["wild_honey", "basic_fruit", "rare_flowers"],
	"marsh": ["herbs", "rare_herbs", "mushroom"], "ruins": ["stone", "enchanted_ore", "rare_ingredients"],
	"river": ["fish", "river_fish"], "lake": ["lake_trout", "river_fish"], "sea": ["fish", "legendary_fish"],
}
var _fishing := false

func _ready() -> void:
	make_window("Where to?", Vector2(1240, 900), "green", "forage")
	SignalBus.open_forage_panel.connect(_show.bind(false))
	SignalBus.open_fishing_panel.connect(_show.bind(true))
	ForageManager.charges_changed.connect(func(_c): refresh_if_open())
	FishingManager.charges_changed.connect(func(_c): refresh_if_open())

func _show(fishing: bool) -> void:
	_fishing = fishing
	win.set_title("Where to cast?" if fishing else "Where to wander?")
	open_panel()

func _refresh() -> void:
	var list := win.list(12)
	UIKit.clear(list)
	var left: int = FishingManager.charges if _fishing else ForageManager.charges
	list.add_child(UIKit.note("%s left. One comes back each morning." % UIKit.plural(left, "trip") if left > 0 else "No trips left today. One comes back each morning.", "plain" if left > 0 else "amber", "clock"))
	var places: Dictionary = FishingManager.WATERS if _fishing else ForageManager.GROUNDS
	for id in places:
		list.add_child(_card(id, places[id], left))
	if _fishing and not FishingManager.records.is_empty():
		list.add_child(UIKit.section("Your best catches"))
		var f := UIKit.flow(8, 8)
		for r in FishingManager.records:
			f.add_child(UIKit.chip("item:" + str(r), "%s, %.1f lb" % [ResourceManager.get_item_label(r), float(FishingManager.records[r])], "blue"))
		list.add_child(f)

func _blocker(id: String, info: Dictionary) -> String:
	if _fishing:
		return FishingManager.water_blocker(id)
	return "" if ProgressionManager.player_level >= int(info["min_level"]) else "Reach level %d" % int(info["min_level"])

func _card(id: String, info: Dictionary, left: int) -> Control:
	var why := _blocker(id, info)
	var card := UIKit.card("CardOff" if why != "" else "")
	var row := UIKit.hbox(18)
	card.add_child(row)
	var path := "res://assets/ui/kit/scene_%s.jpg" % SCENES[id]
	var pic := UIKit.thumb_box(load(path) if ResourceLoader.exists(path) else UIKit.icon("fish" if _fishing else "forage"), Vector2(250, 140), why != "")
	var shown := pic.get_child(0) as TextureRect
	if shown and ResourceLoader.exists(path):
		shown.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	row.add_child(pic)
	var col := UIKit.vbox(6, BoxContainer.ALIGNMENT_CENTER)
	UIKit.expand(col)
	row.add_child(col)
	col.add_child(UIKit.label(info["name"], "H2"))
	col.add_child(UIKit.label(info["text"], "Small", null, true))
	var chips := UIKit.flow(8, 6)
	for r in GOOD_FOR[id]:
		chips.add_child(UIKit.chip("item:" + r, ResourceManager.get_item_label(r)))
	col.add_child(chips)
	if why != "":
		var c := UIKit.chip("lock", why, "amber")
		c.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(c)
	else:
		var b := UIKit.button("Go", "green", _go.bind(id), "", Vector2(150, 84))
		b.block("No trips left today. One comes back each morning." if left <= 0 else "")
		b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(b)
	return card

func _go(id: String) -> void:
	close_panel()
	if _fishing:
		SignalBus.go_fishing.emit(id)
	else:
		SignalBus.go_foraging.emit(id)
