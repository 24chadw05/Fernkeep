extends KitPanel

# The Trade Port: five barter offers off the ships. Pick one, choose how many
# and what to pay with; it's all goods for goods, at a discount.

var current_building: PlacedBuilding = null
var _selected := -1
var _qty := 1
var _pay_id := ""

var _clock: Label
var _offers: HBoxContainer
var _trade: PanelContainer
var _get_slot: Control
var _pay_slot: Control
var _pay_name: Label
var _pay_have: Label
var _btn: Button

func _ready() -> void:
	make_window("Trade Port", Vector2(1340, 920), "blue", "port")
	SignalBus.open_trade_port_panel.connect(show_panel)
	TradePortManager.offers_rerolled.connect(func():
		_selected = -1
		refresh_if_open())
	var bar := UIKit.hbox(10)
	win.header.add_child(bar)
	bar.add_child(UIKit.chip("scales", "Goods for goods, no gold needed", "plain"))
	var c := UIKit.chip("clock", "", "blue")
	_clock = c.get_meta("label")
	bar.add_child(c)
	bar.add_child(UIKit.spacer())
	var manage := UIKit.button("Staff and upgrades", "paper", func(): if current_building: SignalBus.open_building_inspector.emit(current_building), "job", Vector2(0, 66))
	bar.add_child(manage)
	var list := win.list(12)
	_offers = UIKit.hbox(10)
	list.add_child(_offers)
	_trade = UIKit.card("Well")
	_trade.size_flags_vertical = Control.SIZE_EXPAND_FILL
	list.add_child(_trade)

func _process(_delta: float) -> void:
	if visible:
		_clock.text = "New ships in %s" % UIKit.clock(TradePortManager.time_left)

func show_panel(building: PlacedBuilding) -> void:
	current_building = building
	_selected = -1
	for i in TradePortManager.offers.size():
		if int(TradePortManager.offers[i].stock) > 0:
			_selected = i
			break
	_qty = 1
	_pay_id = ""
	open_panel()

func _refresh() -> void:
	UIKit.clear(_offers)
	for i in TradePortManager.offers.size():
		_offers.add_child(_card(i))
	for c in _trade.get_children():
		_trade.remove_child(c)
		c.queue_free()
	if _selected >= 0 and _selected < TradePortManager.offers.size() and int(TradePortManager.offers[_selected].stock) > 0:
		_build_trade()
	else:
		_trade.add_child(UIKit.empty_state("port", "Pick a cargo above", "Choose something off the ships, then decide what to give for it."))

func _card(i: int) -> Button:
	var o: Dictionary = TradePortManager.offers[i]
	var rid := str(o.resource_id)
	var sold := int(o.stock) <= 0
	var b := KitButton.new()
	b.theme_type_variation = "RowOn" if i == _selected else "Row"
	b.custom_minimum_size = Vector2(190, 176 if UIManager.is_compact() else 252)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.block("Sold out." if sold else "")
	b.pressed.connect(func(): _selected = i; _qty = 1; _pay_id = ""; _refresh(); settle())
	var col := UIKit.vbox(5, BoxContainer.ALIGNMENT_CENTER)
	col.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	col.offset_left = 8; col.offset_right = -8; col.offset_top = 6; col.offset_bottom = -10
	b.add_child(col)
	var slot := UIKit.item_slot(rid, -1.0 if sold else float(o.stock), 78 if UIManager.is_compact() else 104)
	slot.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	if sold:
		slot.modulate = Color(1, 1, 1, 0.45)
	col.add_child(slot)
	col.add_child(UIKit.ellipsis(UIKit.centered(UIKit.label(ResourceManager.get_item_label(rid), "Strong"))))
	var chip := UIKit.chip("", "Sold out", "red") if sold else UIKit.chip("", "%d%% off" % roundi(float(o.discount) * 100.0), "green")
	chip.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	col.add_child(chip)
	if not sold and not UIManager.is_compact():
		col.add_child(UIKit.centered(UIKit.label("worth %s each" % UIKit.amount(TradePortManager.unit_value(rid)), "Small")))
	return b

func _build_trade() -> void:
	var o: Dictionary = TradePortManager.offers[_selected]
	var rid := str(o.resource_id)
	var stock := int(o.stock)
	_qty = clampi(_qty, 1, stock)
	var goods: Array = []
	for pid in MarketManager.goods.keys():
		if pid != rid and int(ResourceManager.get_amount(pid)) > 0:
			goods.append(pid)
	goods.sort_custom(func(x, y): return ResourceManager.get_amount(x) > ResourceManager.get_amount(y))
	if not (_pay_id in goods):
		_pay_id = goods[0] if not goods.is_empty() else ""

	var row := UIKit.hbox(22)
	_trade.add_child(row)
	# what you pay with
	var left := UIKit.vbox(8)
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(left)
	left.add_child(UIKit.section("Pay with"))
	if goods.is_empty():
		left.add_child(UIKit.note("Your stores are empty, so there's nothing the sailors would take.", "red", "warn"))
	var f := UIKit.flow(8, 8)
	left.add_child(f)
	for pid in goods:
		var b := KitButton.new()
		b.theme_type_variation = "RowOn" if pid == _pay_id else "Row"
		b.custom_minimum_size = Vector2(92, 92)
		b.tooltip_text = ResourceManager.get_item_label(pid)
		var s := UIKit.item_slot(pid, ResourceManager.get_amount(pid), 74)
		s.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		s.offset_left = 9; s.offset_right = -9; s.offset_top = 7; s.offset_bottom = -11
		s.mouse_filter = Control.MOUSE_FILTER_IGNORE
		b.add_child(s)
		b.pressed.connect(func(): _pay_id = pid; _refresh(); settle())
		f.add_child(b)
	# the bargain
	var right := UIKit.vbox(6 if UIManager.is_compact() else 12, BoxContainer.ALIGNMENT_CENTER)
	right.custom_minimum_size = Vector2(520, 0)
	row.add_child(right)
	var deal := UIKit.hbox(20, BoxContainer.ALIGNMENT_CENTER)
	right.add_child(deal)
	var give := UIKit.vbox(2)
	give.custom_minimum_size = Vector2(170, 0)
	give.add_child(UIKit.centered(UIKit.label("YOU GIVE", "Caption")))
	_pay_slot = UIKit.item_slot(_pay_id if _pay_id != "" else "wood", 0, 74 if UIManager.is_compact() else 104)
	_pay_slot.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	give.add_child(_pay_slot)
	_pay_name = UIKit.centered(UIKit.label(ResourceManager.get_item_label(_pay_id) if _pay_id != "" else "Nothing", "Strong"))
	give.add_child(_pay_name)
	_pay_have = UIKit.centered(UIKit.label("", "Small"))
	give.add_child(_pay_have)
	deal.add_child(give)
	deal.add_child(UIKit.glyph_rect("arrow", 46, Color("a87b3c")))
	var gets := UIKit.vbox(2)
	gets.custom_minimum_size = Vector2(170, 0)
	gets.add_child(UIKit.centered(UIKit.label("YOU GET", "Caption")))
	_get_slot = UIKit.item_slot(rid, _qty, 74 if UIManager.is_compact() else 104)
	_get_slot.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	gets.add_child(_get_slot)
	gets.add_child(UIKit.centered(UIKit.label(ResourceManager.get_item_label(rid), "Strong")))
	gets.add_child(UIKit.centered(UIKit.label("%d aboard" % stock, "Small")))
	deal.add_child(gets)
	var act := UIKit.hbox(16, BoxContainer.ALIGNMENT_CENTER)
	right.add_child(act)
	act.add_child(UIKit.stepper(_qty, 1, stock, func(v): _qty = v; _update()))
	_btn = UIKit.button("Trade", "green", _on_trade, "", Vector2(200, 80))
	act.add_child(_btn)
	_update()

func _update() -> void:
	(_get_slot.get_meta("label") as Label).text = str(_qty)
	if _pay_id == "":
		_btn.block("Your stores are empty, so there's nothing to give.")
		(_pay_slot.get_meta("label") as Label).text = ""
		return
	var pay: int = TradePortManager.get_pay_qty(_selected, _qty, _pay_id)
	var have := int(ResourceManager.get_amount(_pay_id))
	var l: Label = _pay_slot.get_meta("label")
	l.text = str(pay)
	l.add_theme_color_override("font_color", UIKit.CREAM if have >= pay else UIKit.CREAM_RED)
	_pay_have.text = "have %d" % have
	_pay_have.add_theme_color_override("font_color", UIKit.MUTED if have >= pay else UIKit.RED)
	_btn.block(UIKit.missing({_pay_id: pay}))

func _on_trade() -> void:
	if _pay_id == "":
		return
	var err = TradePortManager.execute_trade(_selected, _qty, _pay_id)
	if err == "":
		AudioManager.play("coin")
		SignalBus.show_notification.emit("Trade complete!")
		_qty = 1
		_refresh()
		settle()
	else:
		SignalBus.show_notification_timed.emit(err, 1.6)
