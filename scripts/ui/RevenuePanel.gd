extends KitPanel

# The town's books: what today has brought in, and what a day like today is
# worth, business by business. Opened from the purse in the HUD or the Ledger.

var _today: Dictionary = {}
var _busy := false     # the projection emits city_happiness_updated

func _ready() -> void:
	make_window("The Ledger", Vector2(1180, 900), "gold", "ledger")
	SignalBus.open_revenue_panel.connect(open_panel)
	# Live totals every income tick; full rebuild only when the city changes
	BuildingManager.income_tick.connect(func(_t): if visible: _update_today())
	TimeManager.new_day.connect(func(_d, _s, _y): refresh_if_open())
	CitizenManager.citizen_assigned.connect(refresh_if_open)
	CitizenManager.housing_updated.connect(refresh_if_open)
	BuildingManager.building_placed.connect(refresh_if_open)
	BuildingManager.building_removed.connect(refresh_if_open)
	BuildingManager.building_upgraded.connect(refresh_if_open)
	var tiles := UIKit.hbox(12)
	win.header.add_child(tiles)
	for t in [["earned", "arrow_up", "Earned today"], ["spent", "gold", "Spent today"], ["held", "clock", "Held till payday"], ["profit", "ledger", "Profit a day"]]:
		_today[t[0]] = UIKit.stat(t[1], "", t[2])
		tiles.add_child(_today[t[0]])

func _update_today() -> void:
	UIKit.set_stat(_today.earned, UIKit.signed(EconomyManager.daily_income), "", UIKit.GREEN)
	UIKit.set_stat(_today.spent, UIKit.signed(-EconomyManager.daily_expenses), "", UIKit.RED if EconomyManager.daily_expenses >= 1.0 else UIKit.INK)
	UIKit.set_stat(_today.held, UIKit.num(EconomyManager.pending_revenue), "", UIKit.GOLD)

func _refresh() -> void:
	if _busy:
		return
	_busy = true
	var p := KitLedger.projection()
	_busy = false
	_update_today()
	var profit: float = p.income - p.wages
	UIKit.set_stat(_today.profit, UIKit.signed(profit), "", UIKit.GREEN if profit >= 0.0 else UIKit.RED)
	var list := win.list(8)
	UIKit.clear(list)

	# Where the money comes from, as one bar
	list.add_child(UIKit.section("Where a day's gold comes from", "+%s a day" % UIKit.num(p.income)))
	list.add_child(_split([["Business", p.revenue, "gold"], ["Rent and tax", p.rent, "green"], ["Town income", p.baseline, "blue"], ["Groceries", p.groceries, "violet"]], p.income))

	list.add_child(UIKit.section("Businesses", "wages %s a day" % UIKit.signed(-p.wages)))
	if p.businesses.is_empty():
		list.add_child(UIKit.note("No businesses yet. A tavern, a farm or a shop will change that.", "plain"))
	p.businesses.sort_custom(func(x, y): return x.revenue - x.wages > y.revenue - y.wages)
	for e in p.businesses:
		list.add_child(_line(e.b, "%s in · %s in wages" % [UIKit.amount(e.revenue), UIKit.amount(e.wages)] if e.wages > 0.0 else ("No staff" if e.b.assigned_staff.is_empty() else ""), e.revenue - e.wages))

	list.add_child(UIKit.section("Homes"))
	if p.houses.is_empty():
		list.add_child(UIKit.note("No houses yet.", "plain"))
	for e in p.houses:
		list.add_child(_line(e.b, UIKit.plural(e.b.assigned_residents.size(), "resident"), e.rent))
	if p.homeless > 0:
		list.add_child(UIKit.note("%s no home and %s nothing. Build more houses." % ["1 citizen has" if p.homeless == 1 else "%d citizens have" % p.homeless, "pays" if p.homeless == 1 else "pay"], "red", "warn"))
	if not BuildingManager.has_building_type("market"):
		list.add_child(UIKit.note("Without a market your citizens buy food from elsewhere, and you see none of that money.", "amber", "info"))
	list.add_child(UIKit.section("How payday works"))
	list.add_child(UIKit.label("Business and town income is held until the day ends. Wages come out of it first and the rest lands in your purse. Rent, quests, trades and building work move gold right away.", "Small", null, true))

func _split(parts: Array, total: float) -> Control:
	var card := UIKit.card()
	var col := UIKit.vbox(10)
	card.add_child(col)
	var bar := UIKit.hbox(3)
	bar.custom_minimum_size = Vector2(0, 28)
	col.add_child(bar)
	var key := UIKit.flow(22, 4)
	col.add_child(key)
	for e in parts:
		if e[1] <= 0.0 or total <= 0.0:
			continue
		var seg := UIKit.progress(1, 1, e[2], 28)
		seg.size_flags_stretch_ratio = e[1] / total
		seg.custom_minimum_size.x = 26
		seg.tooltip_text = e[0]
		bar.add_child(seg)
		var k := UIKit.hbox(8)
		var dot := UIKit.glyph_rect("dot", 20, {"gold": Color("d99a22"), "green": Color("5d9b34"), "blue": Color("4486b4"), "violet": Color("8a5fbd")}[e[2]])
		k.add_child(dot)
		k.add_child(UIKit.label(e[0], "Small"))
		k.add_child(UIKit.label("+" + UIKit.amount(e[1]), "NumSmall"))
		key.add_child(k)
	return card

func _line(b: PlacedBuilding, detail: String, net: float) -> Button:
	var btn := KitButton.new()
	btn.theme_type_variation = "Row"
	btn.squash = 0.98
	btn.custom_minimum_size = Vector2(0, 80)
	btn.pressed.connect(func(): SignalBus.open_building_inspector.emit(b))
	var row := UIKit.hbox(14)
	row.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	row.offset_left = 14; row.offset_right = -18; row.offset_top = 5; row.offset_bottom = -9
	btn.add_child(row)
	row.add_child(UIKit.rect(UIKit.building_thumb(b.building_id, b.sprite_path), 60))
	var col := UIKit.vbox(-3, BoxContainer.ALIGNMENT_CENTER)
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.add_child(UIKit.ellipsis(UIKit.label(b.get_display_name(), "Strong")))
	if detail != "":
		col.add_child(UIKit.ellipsis(UIKit.label(detail, "Small")))
	row.add_child(col)
	row.add_child(UIKit.label(("0" if absf(net) < 0.05 else ("+" if net >= 0.0 else "−") + UIKit.amount(absf(net))), "Num", UIKit.GREEN if net >= 0.0 else UIKit.RED))
	row.add_child(UIKit.glyph_rect("right", 18, Color("a87b3c")))
	return btn
