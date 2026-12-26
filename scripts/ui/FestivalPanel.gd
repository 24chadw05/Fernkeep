extends KitPanel

# The season's festival: what it needs, what it brings, and a big button.

func _ready() -> void:
	make_window("Festival", Vector2(980, 820), "violet", "festival")
	SignalBus.open_festival_panel.connect(toggle)
	FestivalManager.festival_state_changed.connect(refresh_if_open)

func _refresh() -> void:
	var list := win.list(12)
	UIKit.clear(list)
	UIKit.clear(win.footer)
	win.footer.visible = false
	var f: Dictionary = FestivalManager.current_festival()
	if f.is_empty():
		win.set_title("Festival")
		list.add_child(UIKit.empty_state("festival", "No festival this season", "The next season will bring one."))
		return
	win.set_title(str(f.get("name", "Festival")))
	var head := UIKit.hbox(18)
	head.add_child(UIKit.rect(UIKit.season_icon(TimeManager.current_season_index), 96))
	head.add_child(UIKit.label(UIKit.clean(str(f.get("blurb", ""))), "Body", null, true))
	list.add_child(head)
	list.add_child(UIKit.section("You'll need"))
	list.add_child(UIKit.cost_row(f.get("cost", {}), 96))
	list.add_child(UIKit.section("It will bring"))
	var tiles := UIKit.hbox(12)
	tiles.add_child(UIKit.stat("gold", "+" + UIKit.num(float(f.get("reward_gold", 0.0))), "Gold", UIKit.GOLD))
	tiles.add_child(UIKit.stat("reputation", "+" + UIKit.num(float(f.get("reward_reputation", 0.0))), "Reputation", UIKit.VIOLET))
	tiles.add_child(UIKit.stat("clock", UIKit.plural(int(FestivalManager.BUFF_DAYS), "day"), "Of celebration"))
	list.add_child(tiles)
	list.add_child(UIKit.note("%s: %s" % [f.get("buff_name", "Festive cheer"), f.get("buff_desc", "")], "violet", "sparkle"))
	var blocker := FestivalManager.host_blocker()
	var b := UIKit.button("Host the festival" if blocker == "" else blocker, "violet" if blocker == "" else "paper", _on_host, "", Vector2(0, 88))
	var short := UIKit.missing(f.get("cost", {}))
	b.block(short if blocker != "" and not FestivalManager.hosted and short != "" else blocker)
	win.footer.add_child(UIKit.expand(b))

func _on_host() -> void:
	var at := win.footer.get_global_rect().get_center()
	if FestivalManager.host_festival():
		AudioManager.play("level_up")
		UIKit.fly(self, at, Vector2(120, 40), "gold", 10)
		_refresh()
