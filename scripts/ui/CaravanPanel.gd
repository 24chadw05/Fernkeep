extends KitPanel

# The travelling caravan's one-time deals, each laid out as "you give → you get".

func _ready() -> void:
	make_window("Caravan", Vector2(1080, 840), "blue", "caravan")
	SignalBus.open_caravan_panel.connect(show_panel)
	CaravanManager.deals_changed.connect(refresh_if_open)
	CaravanManager.caravan_departed.connect(close_panel)
	EconomyManager.gold_changed.connect(refresh_if_open)

func show_panel() -> void:
	if not CaravanManager.active:
		SignalBus.show_notification_timed.emit("There's no caravan in town just now.", 1.6)
		return
	open_panel()

func _refresh() -> void:
	win.set_title(CaravanManager.caravan_name)
	UIKit.clear(win.header)
	var chips := UIKit.flow(8, 8)
	chips.add_child(UIKit.chip("clock", "Leaves in %s" % UIKit.plural(CaravanManager.days_left, "day"), "red" if CaravanManager.days_left <= 1 else "plain"))
	chips.add_child(UIKit.chip("gold", "%s in your purse" % UIKit.num(EconomyManager.gold), "gold"))
	win.header.add_child(chips)
	var list := win.list(12)
	UIKit.clear(list)
	for i in CaravanManager.deals.size():
		list.add_child(_deal(i))

func _deal(index: int) -> PanelContainer:
	var d: Dictionary = CaravanManager.deals[index]
	var give_res := "gold"
	var give := float(d["gold"])
	var get_res := "gold"
	var gets := float(d["gold"])
	var title := "A fair swap"
	var note := UIKit.chip("scales", "No gold changes hands", "blue")
	match str(d["kind"]):
		"buy":
			get_res = d["get_res"]; gets = d["get_qty"]
			title = "They're selling"
			note = UIKit.chip("scales", "30% under market price", "green")
		"sell":
			give_res = d["give_res"]; give = d["give_qty"]
			title = "They're buying"
			note = UIKit.chip("scales", "Well over the market rate", "green")
		_:
			give_res = d["give_res"]; give = d["give_qty"]
			get_res = d["get_res"]; gets = d["get_qty"]
	var have: float = EconomyManager.gold if give_res == "gold" else ResourceManager.get_amount(give_res)
	var taken: bool = d["taken"]
	var card := UIKit.card("CardOff" if taken else "")
	var row := UIKit.hbox(18)
	card.add_child(row)
	var col := UIKit.vbox(8, BoxContainer.ALIGNMENT_CENTER)
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.add_child(UIKit.label(title, "H2"))
	var f := UIKit.flow(8, 6)
	f.add_child(note)
	col.add_child(f)
	row.add_child(col)
	row.add_child(_side("You give", give_res, give, "have %s" % UIKit.num(floorf(have)), have >= give))
	row.add_child(UIKit.glyph_rect("arrow", 40, Color("a87b3c")))
	row.add_child(_side("You get", get_res, gets, "Gold" if get_res == "gold" else ResourceManager.get_item_label(get_res), true))
	var b: KitButton
	if taken:
		b = UIKit.button("Traded", "paper", Callable(), "check", Vector2(170, 80))
		b.block("You've already made this trade.")
	else:
		b = UIKit.button("Trade", "green", func(): _on_trade(index), "", Vector2(170, 80))
		b.block(UIKit.missing({give_res: give}))
	b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(b)
	return card

func _side(caption: String, res: String, amount: float, under: String, ok: bool) -> VBoxContainer:
	var col := UIKit.vbox(0, BoxContainer.ALIGNMENT_CENTER)
	col.custom_minimum_size = Vector2(142, 0)
	col.add_child(UIKit.centered(UIKit.label(caption.to_upper(), "Caption")))
	var slot := UIKit.item_slot(res, amount, 88)
	slot.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	col.add_child(slot)
	col.add_child(UIKit.centered(UIKit.label(under, "Small", UIKit.MUTED if ok else UIKit.RED)))
	return col

func _on_trade(index: int) -> void:
	var blocker = CaravanManager.accept_deal(index)
	if blocker != "":
		SignalBus.show_notification_timed.emit(blocker, 1.6)
	else:
		AudioManager.play("coin")
	_refresh()
	settle()
