extends KitPanel

# The Guild Hall's contract board: notices asking for goods, each with its
# reward. Deliver the goods and the reward is yours, less the Taskmaster's cut.

var current_building: PlacedBuilding = null
var _timer: Label
var _row: HBoxContainer
var _scroll: ScrollContainer
var _popup: ConfirmPopup

func _ready() -> void:
	make_window("Guild Hall", Vector2(1480, 900), "blue", "guild")
	SignalBus.open_guild_hall_panel.connect(show_panel)
	GuildHallManager.board_changed.connect(refresh_if_open)
	_scroll = UIKit.scroll(true)
	win.body.add_child(_scroll)
	_row = UIKit.hbox(14)
	_row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var m := UIKit.margin(_row, 5, 4, 5, 10)
	m.size_flags_vertical = Control.SIZE_EXPAND_FILL
	m.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_scroll.add_child(m)
	_popup = ConfirmPopup.new()
	add_child(_popup)

func _process(_delta: float) -> void:
	if visible and _timer and is_instance_valid(_timer):
		_timer.text = "New contracts in %s" % UIKit.clock(GuildHallManager.time_left)
	# Goods trickle in every second. Redraw only when a notice would look different,
	# and never under a finger that's already pressing a button.
	if visible and not Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT) and _stock() != _stock_shown:
		refresh_if_open()

var _stock_shown := ""

func _stock() -> String:
	var s := ""
	for q in GuildHallManager.board:
		for r in q["requests"]:
			s += "%d," % mini(int(ResourceManager.get_amount(r["res"])), int(r["qty"]))
	return s

func show_panel(building: PlacedBuilding = null) -> void:
	if building != null:
		current_building = building
	open_panel()

func _refresh() -> void:
	_stock_shown = _stock()
	var hall = current_building if current_building else GuildHallManager.get_guild_hall()
	UIKit.clear(win.header)
	var head := UIKit.hbox(14)
	win.header.add_child(head)
	var tm = GuildHallManager.get_taskmaster()
	var card := UIKit.card()
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var row := UIKit.hbox(14)
	card.add_child(row)
	row.add_child(UIKit.portrait_frame(tm, 72))
	var col := UIKit.vbox(4, BoxContainer.ALIGNMENT_CENTER)
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(col)
	var chips := UIKit.flow(8, 6)
	var clock := UIKit.chip("clock", "New contracts in %s" % UIKit.clock(GuildHallManager.time_left), "blue")
	_timer = clock.get_meta("label")
	if tm:
		col.add_child(UIKit.ellipsis(UIKit.label("Taskmaster %s" % tm.get_full_name(), "Strong")))
		chips.add_child(clock)
		chips.add_child(UIKit.chip("gold", "Keeps %d%%" % roundi(GuildHallManager.get_cut() * 100.0), "gold", "Their share of every reward"))
		col.add_child(chips)
		if GuildHallManager.get_cut() < GuildHallManager.CUT_MAX - 0.0001:
			var next := roundi((GuildHallManager.get_cut() + GuildHallManager.CUT_STEP) * 100.0)
			var b := UIKit.button("Promote", "gold", func(): _ask_promote(tm, next), "", Vector2(140, 66))
			b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			row.add_child(b)
	else:
		col.add_child(UIKit.label("No Taskmaster", "Strong"))
		chips.add_child(clock)
		col.add_child(chips)
		col.add_child(UIKit.label("Give someone the job and contracts come round twice as fast.", "Small", null, true))
	head.add_child(card)
	if hall:
		var side := UIKit.vbox(6, BoxContainer.ALIGNMENT_CENTER)
		side.add_child(KitBuilding.manage_button(hall))
		var pips := KitBuilding.pips(hall)
		pips.alignment = BoxContainer.ALIGNMENT_CENTER
		side.add_child(pips)
		head.add_child(side)

	var first := _row.get_child_count() == 0
	UIKit.clear(_row)
	if GuildHallManager.board.is_empty():
		_row.add_child(UIKit.empty_state("guild", "The board is bare", "New contracts are posted before long."))
	for i in GuildHallManager.board.size():
		_row.add_child(_contract(i))
	UIKit.touch_scroll(_scroll)
	if first:
		UIKit.stagger(_row, 0.05)

func _ask_promote(tm: NPC, next: int) -> void:
	_popup.open("Promote %s?" % tm.get_full_name(), [
		{"type": "row", "label": "Their share of rewards", "old": "%d%%" % (next - 1), "new": "%d%%" % next, "highlight": -1},
		{"type": "unlock", "text": "New contracts come round sooner."},
	], "Promote", func():
		if GuildHallManager.promote_taskmaster():
			SignalBus.show_notification.emit("%s promoted!" % tm.get_full_name()), "gold")

func _contract(index: int) -> Control:
	var q: Dictionary = GuildHallManager.board[index]
	var claimed: bool = q.get("claimed", false)
	var able: bool = not claimed and GuildHallManager.can_claim(index)
	var card := UIKit.card("CardOff" if claimed else ("CardOn" if able else ""))
	card.custom_minimum_size = Vector2(336, 0)
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var box := UIKit.vbox(8)
	card.add_child(box)
	var title := UIKit.centered(UIKit.label(UIKit.clean(str(q.get("title", "Contract"))), "H2", null, true))
	title.max_lines_visible = 2
	box.add_child(title)
	var s := UIKit.scroll()
	box.add_child(s)
	var inner := UIKit.vbox(6)
	inner.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	s.add_child(UIKit.expand(UIKit.margin(inner, 0, 0, 16, 0)))
	inner.add_child(UIKit.section("Wanted"))
	for r in q["requests"]:
		var res := str(r["res"])
		var need := int(r["qty"])
		var have := int(ResourceManager.get_amount(res))
		inner.add_child(_line(res, "%s/%d" % [UIKit.num(have), need] if not claimed else str(need), UIKit.GREEN if have >= need else UIKit.RED))
	inner.add_child(UIKit.section("Reward"))
	for w in q["rewards"]:
		inner.add_child(_line(str(w["res"]), "+%s" % UIKit.num(int(w["qty"])), UIKit.GOLD))
	var btn: KitButton
	if claimed:
		btn = UIKit.button("Delivered", "paper", Callable(), "check", Vector2(0, 74))
	elif able:
		btn = UIKit.button("Deliver", "green", func(): _on_deliver(index), "", Vector2(0, 74))
	else:
		btn = UIKit.button("Not enough goods", "paper", Callable(), "", Vector2(0, 74))
	var wanted := {}
	for r in q["requests"]:
		wanted[r["res"]] = float(wanted.get(r["res"], 0.0)) + float(r["qty"])
	btn.block("" if able else ("This one is done. New contracts are posted before long." if claimed else UIKit.missing(wanted)))
	box.add_child(btn)
	return card

func _line(res_id: String, amount: String, color: Color) -> HBoxContainer:
	var row := UIKit.hbox(12)
	row.add_child(UIKit.item_slot(res_id, -1, 56))
	row.add_child(UIKit.ellipsis(UIKit.label("Gold" if res_id == "gold" else ResourceManager.get_item_label(res_id), "Strong")))
	row.add_child(UIKit.label(amount, "Num", color))
	return row

func _on_deliver(index: int) -> void:
	var err = GuildHallManager.claim(index)
	if err == "":
		AudioManager.play("coin")
		SignalBus.show_notification.emit("Contract delivered, reward collected!")
		_refresh()
	else:
		SignalBus.show_notification_timed.emit(err, 1.6)
