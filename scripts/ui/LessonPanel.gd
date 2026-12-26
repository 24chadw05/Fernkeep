extends KitPanel

# One short lesson for each part of the game, given when it opens and nothing
# else is going on. Several can be owed at once: they wait their turn. The words
# and numbers come from LessonBook; which are owed is UnlockManager's business.

const CALM := 1.2          # seconds of quiet before a lesson may begin
const BETWEEN := 4.0       # and after another one

var _id := ""
var _quiet := 0.0
var _need := CALM
var _from_guide := false

func _ready() -> void:
	make_window("Lesson", Vector2(1280, 760), "green", "book")
	add_dimmer()
	TimeManager.clock_set.connect(_step_back)      # another town; its own lessons

# Never under a finger: the tap would land on the lesson instead.
const AFTER_TOUCH := 1.2
var _touching := false
func _input(event: InputEvent) -> void:
	if event is InputEventScreenTouch or event is InputEventMouseButton:
		_touching = event.pressed
		_quiet = minf(_quiet, _need - AFTER_TOUCH)

func _process(delta: float) -> void:
	if visible:
		# a story or a letter from while you were away comes first
		if is_open() and not _from_guide and _busy():
			_step_back()
		return
	if UnlockManager.next_lesson() == "" or _busy():
		_quiet = 0.0
		return
	if _touching:
		return
	_quiet += delta
	if _quiet >= _need:
		show_lesson(UnlockManager.next_lesson())

# Is anything else on screen, or about to be?
func _busy() -> bool:
	if SaveManager.at_title or not SaveManager.town_ready or TutorialManager.active or SignalBus.build_mode_active:
		return true
	for c in get_parent().get_children():
		if c != self and c is Control and c.visible and c.name != "Scrim":
			return true
	var story = get_node_or_null("../StoryPanel")
	if story and not story._queue.is_empty():
		return true
	var hud = get_node_or_null("../HUD")
	if hud and (not hud.visible or hud.announcing()):
		return true
	var grid = get_node_or_null("../../BuildGrid")
	return grid != null and (grid.is_road_mode or grid.is_road_erase_mode)

func show_lesson(id: String, from_guide: bool = false) -> void:
	_id = id
	_from_guide = from_guide
	_quiet = 0.0
	_need = BETWEEN
	move_to_front()
	open_panel()
	AudioManager.play("page", 0.0, 0)

func _unhandled_input(event: InputEvent) -> void:
	if is_open() and event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
		close_panel()
		get_viewport().set_input_as_handled()

# However it's closed, it has been given. It can be read again in the Guide.
func close_panel() -> void:
	if is_open():
		UnlockManager.mark_seen(_id)
	super.close_panel()

# Out of the way without counting as read.
func _step_back() -> void:
	if visible:
		visible = false
		_quiet = 0.0

func _go() -> void:
	var layer := get_parent()
	close_panel()
	if _from_guide:
		for n in ["GuidePanel", "EscapeMenu"]:
			layer.get_node(n).close_panel()
	if LessonBook.DOCK.has(_id):
		UnlockManager.mark_used(_id)
		layer.get_node("HUD").refresh_dock()
	LessonBook.go(_id, layer)

func _refresh() -> void:
	var p := LessonBook.page(_id)
	win.set_title(p["title"])
	win.set_icon(UIKit.icon(p["icon"]))
	(win._ribbon.get_theme_stylebox("panel") as KitBox).texture = UIKit.tex("ribbon_" + str(p["accent"]))
	var list := win.list(12)
	UIKit.clear(list)
	UIKit.clear(win.footer)

	var head := UIKit.hbox(18)
	head.add_child(_picture(p["picture"]))
	var line := UIKit.label(p["line"], "H2", null, true)
	line.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	head.add_child(line)
	list.add_child(head)

	var steps := UIKit.hbox(12)
	for s in p["steps"]:
		steps.add_child(_step(s[0], s[1]))
	list.add_child(steps)

	if not p["items"].is_empty():
		list.add_child(UIKit.section(p["gives"]))
		var row := UIKit.hbox(12)
		for i in p["items"]:
			row.add_child(_thing(i))
		list.add_child(row)

	if not _from_guide and UnlockManager.seen_count() < 3:
		var where := UIKit.label("Find this again under Menu, Guide.", "Small", null, true)
		where.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		win.footer.add_child(where)
	else:
		win.footer.add_child(UIKit.spacer())
	win.footer.add_child(UIKit.button("Back" if _from_guide else "Later", "paper", close_panel, "", Vector2(190, 80)))
	var go := UIKit.button(p["go"], "green", _go, "", Vector2(330, 80))
	if _from_guide and not UnlockManager.is_open(_id):      # a town founded anew opens it again in time
		go.block("This town hasn't reached it yet.")
	if _id == "caravan" and not CaravanManager.active or _id == "festival" and not FestivalManager.is_available():
		go.block("The caravan is on the road. It will be back." if _id == "caravan" else "No festival is on just now.")
	win.footer.add_child(go)

# Paintings fill the frame; buildings and icons stand in it.
func _picture(t: Texture2D) -> Control:
	var box := UIKit.thumb_box(t, Vector2(190, 112))
	if t and t.get_width() > t.get_height() * 1.3:
		(box.get_child(0) as TextureRect).stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	return box

func _step(icon: String, text: String) -> PanelContainer:
	var card := UIKit.card()
	UIKit.expand(card)
	var row := UIKit.hbox(12)
	card.add_child(row)
	row.add_child(UIKit.icon_rect(icon, 50))
	var l := UIKit.label(text, "Small", UIKit.INK, true)
	l.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(l)
	return card

func _thing(i: Dictionary) -> PanelContainer:
	var card := UIKit.card("Well")
	UIKit.expand(card)
	var row := UIKit.hbox(12)
	card.add_child(row)
	if i.has("item"):
		row.add_child(UIKit.item_slot(i["item"], i.get("count", -1.0), 76))
	elif i.has("building"):
		row.add_child(UIKit.rect(UIKit.building_thumb(i["building"]), 72))
	else:
		row.add_child(UIKit.icon_rect(i["icon"], 60))
	var col := UIKit.vbox(0, BoxContainer.ALIGNMENT_CENTER)
	UIKit.expand(col)
	col.add_child(UIKit.label(i["name"], "Strong", null, true))
	for t in i["text"]:
		col.add_child(UIKit.label(t, "Small", null, true))
	row.add_child(col)
	return card
