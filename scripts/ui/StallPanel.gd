extends KitPanel

# Minding the stall at the farmers' market: choose what to lay out, then haggle
# with whoever is next in the queue (StallManager has the rules).

const MOODS := {"villager": "Townsfolk", "cook": "Cook", "miser": "Penny-pincher", "traveller": "Traveller", "noble": "Noble"}
const TIPS := {
	"villager": "Pays about what things are worth.", "cook": "Needs the goods, and will pay a bit over.",
	"miser": "Never pays full price, but will haggle all day.", "traveller": "In a hurry and free with coin.",
	"noble": "Deep pockets and no patience at all.",
}

var _picked: Array = []
var _customer: Dictionary = {}
var _price: int = 0
var _phase := "pick"      # pick | haggle | after | done
var _last := ""
var _summary: Dictionary = {}
var _price_label: Label

func _ready() -> void:
	make_window("Market Stall", Vector2(1240, 900), "green", "market")
	SignalBus.open_stall_panel.connect(func():
		if _phase in ["pick", "done"]:
			_phase = "pick"
			_picked.clear()
		open_panel())

func close_panel() -> void:
	# Walking away mid-session shuts the stall properly, so nothing is lost.
	if visible and _phase in ["haggle", "after"] and not UIManager.is_closing(self):
		_summary = StallManager.close_stall()
		_phase = "done"
	super.close_panel()

func _refresh() -> void:
	UIKit.clear(win.header)
	UIKit.clear(win.footer)
	var list := win.list(14)
	UIKit.clear(list)
	match _phase:
		"pick": _pick(list)
		"done": _done(list)
		_: _haggle(list)

# ── laying out the goods ─────────────────────────────────────────────────────

func _pick(list: VBoxContainer) -> void:
	var why := StallManager.blocker()
	if why != "":
		list.add_child(UIKit.empty_state("market", "The stall is shut", why + "."))
		return
	list.add_child(UIKit.label("Choose up to four goods to lay out. Customers will ask for them by the handful.", "Body", null, true))
	var g := UIKit.flow(14, 14)
	for r in StallManager.sellable():
		var on: bool = r in _picked
		var card := UIKit.card("CardOn" if on else "")
		var col := UIKit.vbox(4, BoxContainer.ALIGNMENT_CENTER)
		card.add_child(col)
		col.add_child(UIKit.item_slot(r, floorf(ResourceManager.get_amount(r)), 100))
		col.add_child(UIKit.centered(UIKit.label(ResourceManager.get_item_label(r), "Small")))
		col.add_child(UIKit.centered(UIKit.label("worth %s" % UIKit.amount(MarketManager.get_current_value(r)), "Caption", UIKit.GOLD)))
		var b := UIKit.button("Laid out" if on else "Lay out", "gold" if on else "paper", _toggle.bind(r), "", Vector2(150, 60))
		b.block("The stall holds %d goods. Take one back first." % StallManager.GOODS if not on and _picked.size() >= StallManager.GOODS else "")
		col.add_child(b)
		g.add_child(card)
	list.add_child(g)
	if StallManager.best_day > 0.0:
		win.footer.add_child(UIKit.chip("star", "Best day: %s gold" % UIKit.num(StallManager.best_day), "gold"))
	win.footer.add_child(UIKit.spacer(10))
	var go := UIKit.button("Open the stall", "green", _open, "", Vector2(300, 84))
	go.block("Lay out something to sell first." if _picked.is_empty() else "")
	win.footer.add_child(go)

func _toggle(r: String) -> void:
	if r in _picked: _picked.erase(r)
	else: _picked.append(r)
	_refresh()
	settle()

func _open() -> void:
	if StallManager.open_stall(_picked):
		AudioManager.play("arrival")
		_next()

# ── haggling ─────────────────────────────────────────────────────────────────

func _next() -> void:
	_customer = StallManager.next_customer()
	if _customer.is_empty():
		_summary = StallManager.close_stall()
		_phase = "done"
		AudioManager.play("cook_success" if _summary["takings"] > 0 else "close")
	else:
		_phase = "haggle"
		_last = ""
		_price = int(ceilf(float(_customer["worth"])))
		AudioManager.play("page")
	_refresh()
	settle()

func _haggle(list: VBoxContainer) -> void:
	var top := UIKit.flow(10, 8)
	win.header.add_child(top)
	top.add_child(UIKit.chip("gold", "Takings %s" % UIKit.num(StallManager.takings), "gold"))
	top.add_child(UIKit.chip("people", UIKit.plural(StallManager.queue.size(), "customer waiting", "customers waiting"), "blue"))
	if StallManager.streak > 0:
		top.add_child(UIKit.chip("star", "Fair dealing ×%d: +%d%% tips" % [StallManager.streak, roundi(minf(StallManager.streak * StallManager.STREAK_TIP, StallManager.MAX_TIP) * 100)], "green"))
	var card := UIKit.card()
	var row := UIKit.hbox(24)
	card.add_child(row)
	row.add_child(UIKit.portrait_box(UIKit.portrait_by_index(int(_customer["face"]) + 1), 220))
	var col := UIKit.vbox(8)
	UIKit.expand(col)
	row.add_child(col)
	var who := UIKit.hbox(10)
	who.add_child(UIKit.label(MOODS[_customer["kind"]], "H1"))
	for i in int(_customer["patience"]):
		who.add_child(UIKit.icon_rect("heart", 30))
	col.add_child(who)
	col.add_child(UIKit.label(TIPS[_customer["kind"]], "Small", UIKit.MUTED, true))
	col.add_child(UIKit.label("“%s”" % _customer["line"], "H2", UIKit.BLUE, true))
	row.add_child(UIKit.item_slot(_customer["resource"], float(_customer["quantity"]), 130))
	list.add_child(card)
	if _phase == "after":
		list.add_child(UIKit.note(_last, "green" if _customer.get("sold", false) else "red", "check" if _customer.get("sold", false) else "info"))
		win.footer.add_child(UIKit.button("Next, please", "green", _next, "", Vector2(280, 84)))
		return
	var deal := UIKit.card("Well")
	var d := UIKit.vbox(12)
	deal.add_child(d)
	d.add_child(UIKit.stat_row("They're offering", "%s gold" % UIKit.num(_customer["offer"]), UIKit.INK, "gold", "Strong"))
	d.add_child(UIKit.stat_row("Market value of %d %s" % [_customer["quantity"], ResourceManager.get_item_label(_customer["resource"])], UIKit.amount(_customer["worth"]), UIKit.MUTED))
	var lo := int(_customer["offer"])
	var hi := maxi(lo + 4, int(ceilf(float(_customer["worth"]) * 2.4)))
	_price = clampi(_price, lo, hi)
	var ask := UIKit.hbox(16)
	_price_label = UIKit.label("Ask %d" % _price, "NumBig", UIKit.GOLD)
	_price_label.custom_minimum_size.x = 220
	var s := HSlider.new()
	s.min_value = lo; s.max_value = hi; s.step = 1; s.value = _price
	s.custom_minimum_size = Vector2(300, 64)
	UIKit.expand(s)
	s.value_changed.connect(func(v): _price = int(v); _price_label.text = "Ask %d" % _price)
	ask.add_child(_price_label)
	ask.add_child(s)
	d.add_child(ask)
	list.add_child(deal)
	win.footer.add_child(UIKit.button("Take their offer", "paper", _ask.bind(true), "", Vector2(260, 84)))
	win.footer.add_child(UIKit.button("Name my price", "gold", _ask.bind(false), "", Vector2(280, 84)))

func _ask(accept: bool) -> void:
	var price := float(_customer["offer"]) if accept else float(_price)
	match StallManager.ask(_customer, price):
		"sold":
			_customer["sold"] = true
			_customer["line"] = "Lovely. Thank you kindly!" if _customer["fair"] else "Hm. If I must."
			_last = "Sold for %s gold" % UIKit.num(price)
			if float(_customer["tip"]) > 0.0: _last += ", and %s more as a tip" % UIKit.num(_customer["tip"])
			_last += "." if not _customer["fair"] else ". They'll tell their friends."
			_phase = "after"
			AudioManager.play("coin")
		"left":
			_last = "Your %s ran out before you could sell it." % ResourceManager.get_item_label(_customer["resource"]).to_lower() if _customer.get("short", false) \
				else "They've gone. They would have paid %s." % UIKit.num(floorf(float(_customer["limit"])))
			_phase = "after"
			AudioManager.play("error")
		_:
			AudioManager.play("click")
	_refresh()
	settle()

func _done(list: VBoxContainer) -> void:
	var t := float(_summary.get("takings", 0.0))
	list.add_child(UIKit.spacer(0, 10))
	list.add_child(UIKit.centered(UIKit.label("A new record!" if _summary.get("record", false) else ("A good day's trade" if t > 0 else "A quiet day"), "Display")))
	var row := UIKit.hbox(16, BoxContainer.ALIGNMENT_CENTER)
	row.add_child(UIKit.stat("gold", UIKit.num(t), "takings", UIKit.GOLD))
	row.add_child(UIKit.stat("people", str(_summary.get("served", 0)), "customers served"))
	row.add_child(UIKit.stat("reputation", "+%d" % int(_summary.get("reputation", 0)), "reputation", UIKit.VIOLET))
	list.add_child(row)
	win.footer.add_child(UIKit.button("Pack up", "green", close_panel, "", Vector2(260, 84)))
