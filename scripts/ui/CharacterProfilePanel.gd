extends KitPanel

# A read-only page about one person, opened from the ⓘ beside their name.

var _npc: NPC = null

func _ready() -> void:
	make_window("", Vector2(900, 880), "blue")
	SignalBus.open_character_profile.connect(show_npc)
	TimeManager.new_day.connect(func(_d, _s, _y): refresh_if_open(), CONNECT_DEFERRED)

func show_npc(npc: NPC) -> void:
	if npc == null:
		return
	_npc = npc
	open_panel()
	move_to_front()

func _refresh() -> void:
	var npc := _npc
	npc.calculate_happiness()
	win.set_title(npc.get_full_name())
	var list := win.list(12)
	UIKit.clear(list)

	var head := UIKit.hbox(20)
	head.add_child(UIKit.portrait_frame(npc, 140))
	var col := UIKit.vbox(8, BoxContainer.ALIGNMENT_CENTER)
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.add_child(UIKit.label(KitPeople.subtitle(npc), "H2"))
	col.add_child(KitPeople.skill_chips(npc))
	var good := DataManager.get_citizen_skill(npc.good_skill)
	if good.has("description"):
		col.add_child(UIKit.label(str(good["description"]), "Small", null, true))
	head.add_child(col)
	list.add_child(head)

	var tiles := UIKit.hbox(12)
	tiles.add_child(UIKit.stat(UIKit.mood(npc.happiness), "%d%%" % roundi(npc.happiness), "Happiness", UIKit.score_color(npc.happiness)))
	tiles.add_child(UIKit.stat("gold", UIKit.num(npc.savings), "Savings", UIKit.GOLD))
	tiles.add_child(UIKit.stat("clock", str(npc.days_in_town), "Days in town"))
	list.add_child(tiles)

	list.add_child(UIKit.section("Home and work"))
	var home := UIKit.card()
	var hv := UIKit.vbox(6)
	home.add_child(hv)
	hv.add_child(UIKit.stat_row(KitPeople.job_name(npc), "a cut of each deal" if npc.assigned_job == "guild_hall" else (("earns %s a day" % UIKit.amount(npc.daily_wage)) if npc.is_employed else ""), UIKit.INK, "job"))
	hv.add_child(UIKit.stat_row(KitPeople.home_name(npc), "" if npc.house_building_id == "" else "%s %s a day" % [KitPeople.pay_word(npc).to_lower(), UIKit.amount(npc.daily_payment)], UIKit.INK, "house"))
	var hobby := DataManager.get_hobby(npc.hobby)
	if not hobby.is_empty():
		hv.add_child(UIKit.stat_row(str(hobby.get("label", npc.hobby)), "%s a day" % UIKit.amount(float(hobby.get("daily_cost", 0))), UIKit.INK, "heart"))
	if npc.kids > 0:
		hv.add_child(UIKit.stat_row("Children", str(npc.kids), UIKit.INK, "people"))
	list.add_child(home)

	list.add_child(UIKit.section("What shapes their mood"))
	var mood := UIKit.card()
	var mv := UIKit.vbox(4)
	mood.add_child(mv)
	for p in KitPeople.mood_parts(npc):
		mv.add_child(UIKit.stat_row(p[0], UIKit.signed_amount(p[1]), UIKit.GREEN if p[1] >= 0.0 else UIKit.RED))
	list.add_child(mood)

	list.add_child(UIKit.section("Yesterday's purse"))
	var purse := UIKit.card()
	var pv := UIKit.vbox(4)
	purse.add_child(pv)
	KitPeople.ledger(npc, pv)
	list.add_child(purse)
