extends KitPanel

# Tavern quests: the notices on the wall, choosing companions, and the outing
# itself, told an encounter at a time (AdventureManager has the rules).

const PLACES := {"forest": "The Greenwood", "river": "Along the Fern", "coast": "The Coast", "hills": "The High Hills", "ruins": "The Old Ruins"}

var _phase := "board"     # board | party | road | outcome | end
var _pick := ""
var _party: Array = []
var _out: Dictionary = {}
var _end: Dictionary = {}

func _ready() -> void:
	make_window("Tavern Quests", Vector2(1320, 940), "red", "quests")
	SignalBus.open_adventure_panel.connect(func():
		if AdventureManager.run.is_empty():
			_phase = "board"
			_party.clear()
		elif AdventureManager.encounter().is_empty() or int(AdventureManager.run["hearts"]) <= 0:
			_wrap_up()              # the last encounter was behind them already
		elif _phase in ["board", "party", "end"]:
			_phase = "road"         # picked up again after a load
		open_panel())
	AdventureManager.board_changed.connect(func(): if _phase == "board": refresh_if_open())

func _refresh() -> void:
	UIKit.clear(win.header)
	UIKit.clear(win.footer)
	var list := win.list(14)
	UIKit.clear(list)
	match _phase:
		"board": _board(list)
		"party": _choose_party(list)
		"road": _road(list)
		"outcome": _outcome(list)
		"end": _finish(list)

func _go(phase: String) -> void:
	_phase = phase
	win.scroller().scroll_vertical = 0
	_refresh()
	settle()

# On a phone the picture gives way to the choices beneath it.
func _tall() -> float:
	return 230.0 if get_viewport_rect().size.y > 900.0 else 110.0

func _banner(place: String, tall: float) -> Control:
	var path := "res://assets/ui/kit/scene_%s.jpg" % place
	var box := UIKit.card("WellDark")
	box.custom_minimum_size.y = tall
	box.clip_contents = true
	if ResourceLoader.exists(path):
		var t := TextureRect.new()
		t.texture = load(path)
		t.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		t.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		t.mouse_filter = Control.MOUSE_FILTER_IGNORE
		t.custom_minimum_size.y = tall
		box.add_child(t)
	return box

# ── the notice board ─────────────────────────────────────────────────────────

func _board(list: VBoxContainer) -> void:
	var why := AdventureManager.blocker()
	if not BuildingManager.has_building_type("tavern"):
		list.add_child(UIKit.empty_state("quests", "No notices yet", "Travellers pin their troubles to the tavern wall. Build a tavern, and they'll come."))
		return
	if why != "":
		list.add_child(UIKit.note(why + ".", "plain", "clock"))
	for id in AdventureManager.get_board():
		var p := AdventureManager.posting(id)
		var card := UIKit.card()
		var row := UIKit.hbox(18)
		card.add_child(row)
		var pic := _banner(p["place"], 170)
		pic.custom_minimum_size.x = 260
		row.add_child(pic)
		var col := UIKit.vbox(6)
		UIKit.expand(col)
		row.add_child(col)
		col.add_child(UIKit.label(p["title"], "H1", null, true))
		col.add_child(UIKit.label("“%s”" % p["text"], "Body", null, true))
		col.add_child(UIKit.label("— " + p["giver"], "Small", UIKit.MUTED))
		var f := UIKit.flow(8, 8)
		f.add_child(UIKit.chip("", PLACES[p["place"]], "blue"))
		f.add_child(UIKit.chip("", ["Gentle", "Lively", "Risky", "Perilous"][clampi(int(p["danger"]), 0, 3)], ["green", "gold", "red", "red"][clampi(int(p["danger"]), 0, 3)]))
		f.add_child(UIKit.price(roundf(float(p["gold"]) * (1.0 + 0.08 * (ProgressionManager.player_level - 1)))))
		f.add_child(UIKit.chip("reputation", "%d reputation" % int(p["reputation"]), "violet"))
		if not (id in AdventureManager.tales):
			f.add_child(UIKit.chip("star", "New tale", "gold"))
		col.add_child(f)
		var b := UIKit.button("Take it", "green", func(): _pick = id; _go("party"), "", Vector2(150, 84))
		b.block(why + "." if why != "" else "")
		b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(b)
		list.add_child(card)
	win.footer.add_child(UIKit.chip("quests", "%s told" % UIKit.plural(AdventureManager.completed, "tale"), "gold"))

# ── companions ───────────────────────────────────────────────────────────────

func _choose_party(list: VBoxContainer) -> void:
	var p := AdventureManager.posting(_pick)
	list.add_child(UIKit.label(p["title"], "H1"))
	list.add_child(UIKit.label("Take up to two townsfolk with you. When a problem suits someone's trade, your chances are far better.", "Body", null, true))
	var g := UIKit.flow(14, 14)
	for npc in CitizenManager.citizens:
		var on: bool = npc in _party
		var card := UIKit.card("CardOn" if on else "")
		var col := UIKit.vbox(6, BoxContainer.ALIGNMENT_CENTER)
		card.add_child(col)
		col.add_child(UIKit.portrait_frame(npc, 120))
		col.add_child(UIKit.centered(UIKit.label(npc.first_name, "Strong")))
		col.add_child(UIKit.chip("", RecipeManager.pretty_name(npc.good_skill), "blue"))
		var b := UIKit.button("Coming" if on else "Ask along", "gold" if on else "paper", func():
			if npc in _party: _party.erase(npc)
			else: _party.append(npc)
			_refresh()
			settle(), "", Vector2(170, 60))
		b.block("Only %d can come along. Ask someone to stay home first." % AdventureManager.MAX_PARTY if not on and _party.size() >= AdventureManager.MAX_PARTY else "")
		col.add_child(b)
		g.add_child(card)
	list.add_child(g)
	win.footer.add_child(UIKit.button("Back", "paper", _go.bind("board"), "", Vector2(180, 84)))
	win.footer.add_child(UIKit.button("Set out" if not _party.is_empty() else "Set out alone", "green", func():
		if AdventureManager.start(_pick, _party):
			AudioManager.play("whoosh")
			_go("road")
		else:
			SignalBus.show_notification.emit(AdventureManager.blocker() + ".")
			_go("board"), "", Vector2(280, 84)))

# ── on the road ──────────────────────────────────────────────────────────────

func _status(list: VBoxContainer) -> void:
	var run := AdventureManager.run
	var p := AdventureManager.posting(run["posting"])
	list.add_child(_banner(p["place"], _tall()))
	var f := UIKit.flow(10, 8)
	for i in AdventureManager.HEARTS:
		f.add_child(UIKit.icon_rect("heart", 40, Color.WHITE if i < int(run["hearts"]) else Color(0.25, 0.2, 0.18, 0.4)))
	f.add_child(UIKit.chip("", "%d of %d" % [mini(int(run["at"]) + 1, run["steps"].size()), run["steps"].size()], "blue", "Encounters"))
	for r in run["satchel"]:
		f.add_child(UIKit.chip(r, str(run["satchel"][r]), "green", ResourceManager.get_item_label(r)))
	if float(run["gold"]) > 0: f.add_child(UIKit.price(float(run["gold"])))
	list.add_child(f)

func _road(list: VBoxContainer) -> void:
	var e := AdventureManager.encounter()
	_status(list)
	list.add_child(UIKit.label(e["title"], "Display"))
	var words := UIKit.label(e["text"], "Body", UIKit.INK, true)
	words.add_theme_font_size_override("font_size", 30)
	list.add_child(words)
	for i in e["choices"].size():
		var c: Dictionary = e["choices"][i]
		var who := AdventureManager.helper(c)
		var o := AdventureManager.odds(c)
		var row := UIKit.hbox(14)
		var b := UIKit.button(c["text"], "gold" if who else "paper", _choose.bind(i))
		UIKit.expand(b)
		row.add_child(b)
		if who:
			row.add_child(UIKit.portrait_frame(who, 72))
		row.add_child(UIKit.chip("", "Almost sure" if o > 0.85 else "Likely" if o > 0.65 else "Even odds" if o > 0.45 else "A long shot", "green" if o > 0.65 else "gold" if o > 0.45 else "red", "%d%%" % roundi(o * 100)))
		list.add_child(row)
	if int(AdventureManager.run["at"]) > 0:
		win.footer.add_child(UIKit.button("Turn back with what we have", "paper", _wrap_up, "", Vector2(400, 76)))

func _choose(i: int) -> void:
	_out = AdventureManager.choose(i)
	AudioManager.play("star" if _out["success"] else "cook_fail")
	_go("outcome")

func _outcome(list: VBoxContainer) -> void:
	_status(list)
	list.add_child(UIKit.label("Well done!" if _out["success"] else "Oh dear.", "Display", UIKit.GREEN if _out["success"] else UIKit.RED))
	var words := UIKit.label(_out["text"], "Body", UIKit.INK, true)
	words.add_theme_font_size_override("font_size", 30)
	list.add_child(words)
	win.footer.add_child(UIKit.button("Onward" if not _out["over"] else "Head home", "green", func():
		if _out["over"]: _wrap_up()
		else: _go("road"), "", Vector2(260, 84)))

func _wrap_up() -> void:
	_end = AdventureManager.finish()
	AudioManager.play("level_up" if _end["done"] else "close")
	_go("end")

func _finish(list: VBoxContainer) -> void:
	list.add_child(_banner(AdventureManager.posting(_end["posting"])["place"], _tall()))
	list.add_child(UIKit.centered(UIKit.label("Quest complete" if _end["done"] else ("Limping home" if _end["beaten"] else "Home for supper"), "Display")))
	var t: String = _end["text"] if _end["done"] else ("Half of what you found is somewhere on the road behind you. The stories, at least, are all yours." if _end["beaten"] else "You kept everything you found. The notice will find somebody else.")
	var words := UIKit.label(t, "Body", UIKit.INK, true)
	words.add_theme_font_size_override("font_size", 30)
	list.add_child(words)
	var f := UIKit.flow(12, 12)
	if _end["gold"] > 0: f.add_child(UIKit.price(_end["gold"]))
	if _end["reputation"] > 0: f.add_child(UIKit.chip("reputation", "+%d reputation" % int(_end["reputation"]), "violet"))
	for r in _end["loot"]: f.add_child(UIKit.item_slot(r, float(_end["loot"][r]), 96))
	list.add_child(f)
	win.footer.add_child(UIKit.button("Back to the tavern", "green", _go.bind("board"), "", Vector2(320, 84)))
