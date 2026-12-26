extends KitPanel

# The market: one line per good with a single quantity for both buying and
# selling. Rows come straight from MarketManager.goods; they're built once and
# updated in place, so prices can move while a finger is on a button.

var current_building: PlacedBuilding = null
var _rows: Dictionary = {}     # resource_id → controls
var _qty_tabs: Control
var _info: HFlowContainer
var _only_owned := false

func _ready() -> void:
	make_window("Market", Vector2(1320, 920), "gold", "scales")
	SignalBus.open_market_panel.connect(show_panel)
	MarketManager.prices_updated.connect(func(): if visible: _refresh_all())
	ResourceManager.resource_changed.connect(func(id, _a): if visible and _rows.has(id): _update_row(id))
	EconomyManager.gold_changed.connect(func(_g): if visible: _refresh_all())
	MarketManager.orders_changed.connect(func(): if visible: _update_info())
	_info = UIKit.flow(8, 8)
	win.header.add_child(_info)
	var bar := UIKit.hbox(12)
	var filter := UIKit.tabs([{"id": "all", "label": "All goods"}, {"id": "own", "label": "In your stores"}], "all",
		func(id): _only_owned = id == "own"; _refresh_all())
	bar.add_child(UIKit.expand(filter))
	_qty_tabs = UIKit.tabs([{"id": "1", "label": "×1"}, {"id": "10", "label": "×10"}, {"id": "50", "label": "×50"}, {"id": "all", "label": "All I have"}], "1", _set_all)
	bar.add_child(UIKit.expand(_qty_tabs))
	win.header.add_child(bar)
	for res_id in MarketManager.goods:
		win.list(8).add_child(_build_row(res_id))
	settle()

func show_panel(building: PlacedBuilding) -> void:
	current_building = building
	open_panel()

func _refresh() -> void:
	_update_info()
	_refresh_all()

func _update_info() -> void:
	UIKit.clear(_info)
	_info.add_child(UIKit.chip("caravan", "Special orders take %s" % MarketManager.eta_text(MarketManager.get_delivery_seconds()), "plain", "Goods marked Order are sent for rather than sold off the stall"))
	if MarketManager.get_bulk_discount(25) > 0.0:
		_info.add_child(UIKit.chip("scales", "10% off 25 or more, 20% off 50", "green"))
	for o in MarketManager.orders:
		_info.add_child(UIKit.chip("item:" + str(o.resource_id), "%d on the way · %s" % [int(o.qty), MarketManager.eta_text(float(o.seconds_left))], "blue", ResourceManager.get_item_label(o.resource_id)))
	if current_building:
		_info.add_child(UIKit.button("Set out a stall", "green", func(): SignalBus.open_stall_panel.emit(), "scales", Vector2(0, 66)))
		if InteriorManager.can_enter(current_building):
			_info.add_child(UIKit.button("Step inside", "gold", func(): SignalBus.open_interior.emit(current_building), "home", Vector2(0, 66)))
		_info.add_child(KitBuilding.manage_button(current_building))

func _set_all(id: String) -> void:
	for res_id in _rows:
		var n := maxi(1, int(ResourceManager.get_amount(res_id))) if id == "all" else int(id)
		(_rows[res_id].qty as KitStepper).set_value(n)

func _build_row(res_id: String) -> PanelContainer:
	var card := UIKit.card()
	var row := UIKit.hbox(16)
	card.add_child(row)
	var slot := UIKit.item_slot(res_id, 0, 84)
	row.add_child(slot)
	var col := UIKit.vbox(4, BoxContainer.ALIGNMENT_CENTER)
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.add_child(UIKit.ellipsis(UIKit.label(ResourceManager.get_item_label(res_id), "H2")))
	var line := UIKit.hbox(8)
	var price := UIKit.label("", "Small")
	line.add_child(price)
	var trend := UIKit.chip("arrow_up", "", "green")
	line.add_child(trend)
	col.add_child(line)
	row.add_child(col)
	var qty := UIKit.stepper(1, 1, 9999, func(_v): _update_row(res_id), 84)
	row.add_child(qty)
	var buy := UIKit.button("", "gold", func(): MarketManager.buy(res_id, qty.value), "", Vector2(178, 76))
	var sell := UIKit.button("", "green", func(): MarketManager.sell(res_id, qty.value), "", Vector2(178, 76))
	for b: Button in [buy, sell]:
		b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		b.add_theme_font_size_override("font_size", 21)
		row.add_child(b)
	_rows[res_id] = {"card": card, "slot": slot, "price": price, "trend": trend, "qty": qty, "buy": buy, "sell": sell}
	return card

func _refresh_all() -> void:
	for res_id in _rows:
		_update_row(res_id)

func _update_row(res_id: String) -> void:
	if not _rows.has(res_id):
		return
	var r: Dictionary = _rows[res_id]
	var have := int(ResourceManager.get_amount(res_id))
	r.card.visible = have > 0 or not _only_owned
	(r.slot.get_meta("label") as Label).text = UIKit.num(have)
	var n: int = r.qty.value
	var cost := MarketManager.get_buy_price(res_id, n)
	var gain := MarketManager.get_sell_price(res_id, n)
	r.price.text = "Buy at %s, sell at %s" % [UIKit.amount(MarketManager.get_unit_buy_price(res_id)), UIKit.amount(MarketManager.get_unit_sell_price(res_id))]
	r.buy.text = "%s · %s" % ["Order" if MarketManager.is_ordered_good(res_id) else "Buy", UIKit.amount(cost)]
	r.sell.text = "Sell · %s" % UIKit.amount(gain)
	r.buy.block(UIKit.missing({"gold": cost}))
	r.sell.block("" if ResourceManager.can_afford(res_id, float(n)) else ("You have none to sell." if have <= 0 else "You only have %s." % UIKit.commas(have)))
	# How today's price compares with the usual one
	var base := MarketManager.get_base_value(res_id)
	var swing := MarketManager.get_current_value(res_id) / maxf(base, 0.01) - 1.0
	r.trend.visible = absf(swing) >= 0.03
	var tone: Array = UIKit.TONES["green" if swing > 0.0 else "red"]
	r.trend.self_modulate = tone[0]
	var l: Label = r.trend.get_meta("label")
	l.text = "%s%d%%" % ["+" if swing > 0.0 else "−", absi(roundi(swing * 100.0))]
	l.add_theme_color_override("font_color", tone[1])
	r.trend.tooltip_text = "Dearer than usual: a good time to sell" if swing > 0.0 else "Cheaper than usual: a good time to buy"
	var arrow: TextureRect = l.get_parent().get_child(0)
	arrow.texture = UIKit.glyph("up" if swing > 0.0 else "down")
	arrow.modulate = tone[1]
