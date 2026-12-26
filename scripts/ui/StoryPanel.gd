extends Control

# Conversations. When a citizen's story begins, moves on or needs an answer, they
# say so in person: portrait, name, words that type themselves out, and choices.
# Scenes wait their turn, and never interrupt a window or a building placement.

const CPS := 55.0        # letters a second

var _queue: Array = []   # {"quest", "part": "start" | "complete" | "reply", "text"}
var _now: Dictionary = {}
var _box: PanelContainer
var _face: Control
var _name: Label
var _text: Label
var _choices: VBoxContainer
var _dim: ColorRect
var _typing: Tween
var _wait := 0.0

func _ready() -> void:
	visible = false
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	_dim = ColorRect.new()
	_dim.color = Color(0.05, 0.03, 0.02, 0.45)
	_dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_dim)
	_box = UIKit.card()
	_box.anchor_left = 0.5; _box.anchor_right = 0.5; _box.anchor_top = 1.0; _box.anchor_bottom = 1.0
	_box.offset_left = -660; _box.offset_right = 660; _box.offset_bottom = -48; _box.offset_top = -330
	_box.grow_vertical = Control.GROW_DIRECTION_BEGIN
	add_child(_box)
	var row := UIKit.hbox(26)
	_box.add_child(UIKit.margin(row, 22, 18, 26, 18))
	_face = UIKit.vbox(0)
	row.add_child(_face)
	var col := UIKit.vbox(10)
	UIKit.expand(col)
	row.add_child(col)
	_name = UIKit.label("", "H1", UIKit.GOLD)
	col.add_child(_name)
	_text = UIKit.label("", "Body", UIKit.INK, true)
	_text.add_theme_font_size_override("font_size", 30)
	_text.custom_minimum_size.y = 118
	col.add_child(_text)
	_choices = UIKit.vbox(10)
	col.add_child(_choices)
	# Leaving never loses anything: a question left open waits among the quests.
	var x := UIKit.close_button(_done)
	x.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	row.add_child(x)
	QuestManager.quest_started.connect(func(q): _add(q, "start"))
	QuestManager.quest_completed.connect(func(q): _add(q, "complete"))
	TimeManager.clock_set.connect(func(): _queue.clear())   # another town, other people
	SignalBus.open_story.connect(func(id): _add(DataManager.get_quest(id), "complete"))

func _add(q: Dictionary, part: String) -> void:
	if str(q.get("type", "")) != "npc_story" or str(q.get("dialogue", {}).get(part, "")) == "":
		return
	if _now.get("quest", {}) == q and _now.get("part") == part:
		return
	for waiting in _queue:
		if waiting["quest"] == q and waiting["part"] == part:
			return
	_queue.append({"quest": q, "part": part, "text": str(q["dialogue"][part])})

func _process(delta: float) -> void:
	if visible or _queue.is_empty():
		return
	_wait = 0.0 if _busy() else _wait + delta
	if _wait > 0.8:
		_wait = 0.0
		_show(_queue.pop_front())

func _busy() -> bool:
	if SignalBus.build_mode_active or TutorialManager.active:
		return true
	for c in get_parent().get_children():
		if c != self and c is Control and c.visible and (c.name in UIManager.EXCLUSIVE or c.name in ["BuildMenu", "TitleScreen", "WelcomeBackPanel", "EscapeMenu", "SettingsPanel", "SaveSlotsPanel", "LessonPanel", "GuidePanel"]):
			return true
	return false

# Keep clear of notches and rounded corners on narrow screens.
func _fit() -> void:
	var safe := UIManager.safe_insets()
	var half := minf(660.0, (get_viewport_rect().size.x - safe.x - safe.z) / 2.0 - 20.0)
	var mid := (safe.x - safe.z) / 2.0
	_box.offset_left = mid - half
	_box.offset_right = mid + half
	_box.offset_bottom = -maxf(48.0, safe.w + 12.0)

func _show(entry: Dictionary) -> void:
	_now = entry
	var q: Dictionary = entry["quest"]
	var npc := QuestManager.get_speaker(q)
	_fit()
	UIKit.clear(_face)
	_face.add_child(UIKit.portrait_frame(npc, 210))
	_name.text = ("%s, %s" % [npc.get_full_name(), RecipeManager.pretty_name(npc.good_skill)]) if npc else str(q["name"])
	_text.text = "“%s”" % UIKit.clean(entry["text"])
	_text.visible_ratio = 0.0
	UIKit.clear(_choices)
	if not visible:
		visible = true
		AudioManager.play("page")
		_box.modulate.a = 0.0
		_dim.modulate.a = 0.0
		var tw := create_tween().set_parallel(true)
		tw.tween_property(_box, "modulate:a", 1.0, 0.2)
		tw.tween_property(_dim, "modulate:a", 1.0, 0.2)
	if _typing:
		_typing.kill()
	_typing = create_tween()
	_typing.tween_property(_text, "visible_ratio", 1.0, _text.text.length() / CPS)
	_typing.tween_callback(_offer)

func _offer() -> void:
	if _choices.get_child_count() > 0:
		return
	var q: Dictionary = _now["quest"]
	var id := str(q.get("id", ""))
	if _now["part"] == "complete" and id in QuestManager.pending_choices:
		var list: Array = q["choices"]
		for i in list.size():
			var b := UIKit.button(str(list[i]["text"]), "gold" if i == 0 else "blue", _answer.bind(i))
			_choices.add_child(b)
	else:
		var row := UIKit.hbox(12, BoxContainer.ALIGNMENT_END)
		if _now["part"] == "start":
			row.add_child(UIKit.button("See the quest", "paper", func(): _done(); SignalBus.open_quest_panel.emit()))
		row.add_child(UIKit.button("Leave it with me" if _now["part"] == "start" else "Farewell", "green", _done, "", Vector2(240, 72)))
		_choices.add_child(row)

func _answer(i: int) -> void:
	if _now.is_empty():
		return               # already on the way out
	var c := QuestManager.choose(str(_now["quest"]["id"]), i)
	AudioManager.play("star")
	_show({"quest": _now["quest"], "part": "reply", "text": str(c.get("reply", "So be it."))})

func _done() -> void:
	if _now.is_empty():
		return
	_now = {}
	if _typing:
		_typing.kill()
	var tw := create_tween().set_parallel(true)
	tw.tween_property(_box, "modulate:a", 0.0, 0.15)
	tw.tween_property(_dim, "modulate:a", 0.0, 0.15)
	tw.chain().tween_callback(func(): visible = false)

# A tap hurries the words along.
func _gui_input(e: InputEvent) -> void:
	if e is InputEventMouseButton and e.pressed and _typing and _typing.is_running():
		_typing.kill()
		_text.visible_ratio = 1.0
		_offer()
