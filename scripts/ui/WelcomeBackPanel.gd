extends KitPanel

# GDD core loop, stage 1 — "Return & collect". When the player comes back after
# time away, this shows what the city earned: the gold counts up, each resource
# is listed with its icon, and Collect sends the coins to the purse. The gold is
# already banked by GameManager before this opens; the panel is the ceremony, so
# closing the game on it never loses anything.

const COUNT_UP_SECONDS := 1.2
var _gold_target := 0.0
var _gold: Label
var _count: Tween

func _ready() -> void:
	make_window("Welcome Back", Vector2(860, 700), "green")
	add_dimmer(false)
	# Closing in any way counts as collecting, so the panel can't strand the
	# player behind a modal they have to find the button for.
	win.closed.disconnect(close_panel)
	win.closed.connect(_collect)
	SignalBus.close_all_panels.disconnect(close_panel)
	SignalBus.close_all_panels.connect(func(): if is_open(): _collect())
	SignalBus.show_welcome_back.connect(show_summary)

func show_summary(summary: Dictionary) -> void:
	var away := float(summary.get("seconds_away", 0.0))
	var counted := float(summary.get("seconds_counted", away))
	var list := win.list(12)
	UIKit.clear(list)
	UIKit.clear(win.footer)
	list.add_child(UIKit.centered(UIKit.label("Your town kept busy for the %s you were away." % _duration(away), "Body", null, true)))
	var purse := UIKit.hbox(18, BoxContainer.ALIGNMENT_CENTER)
	purse.add_child(UIKit.icon_rect("gold", 92))
	_gold = UIKit.label("+0", "NumBig", UIKit.GOLD)
	_gold.add_theme_font_size_override("font_size", 72)
	purse.add_child(_gold)
	list.add_child(purse)
	var resources: Dictionary = summary.get("resources", {})
	if not resources.is_empty():
		list.add_child(UIKit.section("Brought to the stores"))
		var f := UIKit.flow(12, 8)
		f.alignment = FlowContainer.ALIGNMENT_CENTER
		for r in resources:
			var col := UIKit.vbox(0)
			col.custom_minimum_size = Vector2(112, 0)
			var slot := UIKit.item_slot(r, float(resources[r]), 92)
			slot.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
			col.add_child(slot)
			col.add_child(UIKit.centered(UIKit.label(ResourceManager.get_item_label(r), "Small")))
			f.add_child(col)
		list.add_child(f)
	# Say so when the idle cap cut their time short — and how to raise it.
	if away > counted + 60.0:
		list.add_child(UIKit.note("The town can only run itself for %s. Upgrade the Town Hall to stretch that, up to 24 hours." % _duration(counted), "blue"))
	win.footer.alignment = BoxContainer.ALIGNMENT_CENTER
	win.footer.add_child(UIKit.button("Collect", "green", _collect, "", Vector2(360, 92)))
	_gold_target = float(summary.get("gold", 0.0))
	open_panel()
	if _count:
		_count.kill()
	_count = UIKit.count_up(_gold, 0.0, _gold_target, COUNT_UP_SECONDS, "+%s")

func _refresh() -> void:
	pass

func _collect() -> void:
	if not is_open():
		return
	if _count:
		_count.kill()
	_gold.text = "+" + UIKit.num(_gold_target)
	close_panel()
	if _gold_target >= 1.0:
		# Reuse the HUD's payday flourish so collecting lands on the purse.
		EconomyManager.day_settled.emit(0.0, 0.0, _gold_target)

func _duration(seconds: float) -> String:
	var mins := int(seconds / 60.0)
	if mins < 60:
		return UIKit.plural(maxi(mins, 1), "minute")
	var hours := mins / 60
	if hours < 24:
		return UIKit.plural(hours, "hour") + ((" %d min" % (mins % 60)) if mins % 60 > 0 else "")
	return UIKit.plural(hours / 24, "day") + ((" " + UIKit.plural(hours % 24, "hour")) if hours % 24 > 0 else "")
