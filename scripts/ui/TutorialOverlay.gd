extends CanvasLayer

# Draws the opening: a coach card near the top of the screen, a pulsing frame
# around the thing to touch next, and, while the player is busy in the build
# drawer, on the map or in a window, a one-line hint in place of the card, so
# the words are still there when they are needed. Everything here ignores the
# mouse except the card's own buttons: the player does each step for real.
#
# What to point at is worked out afresh several times a second from what is on
# screen (_look), never remembered, so closing the wrong thing or wandering off
# can't leave the guide pointing at nothing.

const GOLD := Color("ffd257")
const WIDTH := 700.0
const HINT_WIDTH := 1000.0

var _card: PanelContainer
var _title: Label
var _text: Label
var _pips: HBoxContainer
var _buttons: HBoxContainer
var _next_btn: Button
var _strip: PanelContainer
var _hint: Label
var _frame: Panel
var _target: Control = null
var _where := ""                # "card", "drawer", "map", "window" or "" (out of the way)
var _acc := 1.0

func _ready() -> void:
	layer = 100   # above panels, below the urgent toast (128)

	_frame = Panel.new()
	var sb := StyleBoxFlat.new()
	sb.draw_center = false
	sb.set_border_width_all(5)
	sb.border_color = GOLD
	sb.set_corner_radius_all(20)
	sb.shadow_color = Color(1.0, 0.75, 0.2, 0.55)
	sb.shadow_size = 14
	_frame.add_theme_stylebox_override("panel", sb)
	_frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_frame.visible = false
	add_child(_frame)
	var pulse := _frame.create_tween().set_loops()
	pulse.tween_property(_frame, "modulate:a", 0.35, 0.6).set_trans(Tween.TRANS_SINE)
	pulse.tween_property(_frame, "modulate:a", 1.0, 0.6).set_trans(Tween.TRANS_SINE)

	_card = UIKit.card("WindowBox")
	_card.anchor_left = 0.5
	_card.anchor_right = 0.5
	_card.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_card)
	var v := UIKit.vbox(6)
	_card.add_child(v)
	var head := UIKit.hbox(14)
	v.add_child(head)
	_title = UIKit.expand(UIKit.label("", "H1"))
	head.add_child(_title)
	_pips = UIKit.hbox(4)
	head.add_child(_pips)
	_text = UIKit.label("", "Body", null, true)
	_text.custom_minimum_size = Vector2(WIDTH, 0)
	v.add_child(_text)
	_buttons = UIKit.hbox(12)
	v.add_child(_buttons)
	_skip_btn = UIKit.button(SKIP, "ghost", _on_skip, "", Vector2(260, 64))
	_buttons.add_child(_skip_btn)
	_buttons.add_child(UIKit.spacer())
	_next_btn = UIKit.button("Next", "green", func(): TutorialManager.advance(), "", Vector2(240, 72))
	_buttons.add_child(_next_btn)

	_strip = UIKit.card("Tray")
	add_child(_strip)
	var row := UIKit.hbox(12)
	row.add_child(UIKit.glyph_rect("star", 26, UIKit.CREAM_GOLD))
	_hint = UIKit.label("", "LightBody")
	_hint.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(_hint)
	_strip.add_child(UIKit.margin(row, 4, 2))
	for box in [_card, _strip]:
		box.mouse_filter = Control.MOUSE_FILTER_IGNORE
		for c in box.find_children("*", "Control", true, false):
			if not (c is BaseButton):
				c.mouse_filter = Control.MOUSE_FILTER_IGNORE

	TutorialManager.step_changed.connect(_show_step)
	TutorialManager.finished.connect(_hide)
	SignalBus.placement_changed.connect(_suggest_spot)
	_hide()
	if TutorialManager.active and not SaveManager.at_title:
		_show_step(TutorialManager.step)

# Asks once more: on a phone a stray tap can land here.
const SKIP := "Skip the tutorial"
var _skip_btn: Button
func _on_skip() -> void:
	if _skip_btn.text != SKIP:
		TutorialManager.skip()
		return
	_skip_btn.text = "Tap again to skip"
	await get_tree().create_timer(3.0).timeout
	_skip_btn.text = SKIP

func _show_step(index: int) -> void:
	var s: Dictionary = TutorialManager.STEPS[index]
	_title.text = str(s.get("title", ""))
	UIKit.clear(_pips)
	for i in TutorialManager.STEPS.size():
		_pips.add_child(UIKit.rect(UIKit.tex("diamond"), 18, Color.WHITE if i <= index else Color(0.45, 0.36, 0.25, 0.35)))
	_skip_btn.visible = s.id != "done"
	_next_btn.visible = s.get("next", false)
	_next_btn.text = str(s.get("button", "Next"))
	_update()
	for box in [_card, _strip]:
		if box.visible:
			UIKit.pop(box, 1.05)    # so the player notices it changed
	AudioManager.play("notify", 0.0, 0)

func _hide() -> void:
	_card.visible = false
	_strip.visible = false
	_frame.visible = false
	_target = null
	_where = ""

func _process(delta: float) -> void:
	visible = not SaveManager.at_title
	if not TutorialManager.active or SaveManager.at_title:
		return
	_acc += delta
	if _acc >= 0.1:
		_acc = 0.0
		_update()
	_follow()

# ── words and where they go ───────────────────────────────────────────────────

func _update() -> void:
	if TutorialManager.current().is_empty():
		return
	var now := _look()
	_where = now.where
	var to: Control = now.get("at")
	if to != _target:
		_target = to
		_reveal = 0.4
	_card.visible = _where == "card"
	_strip.visible = _where in ["drawer", "map", "window"]
	if _card.visible:
		var words := TutorialManager.text_of("text")
		if TutorialManager.blocker() != "":
			words = _stuck()
		if _text.text != words:
			_text.text = words
			_card.reset_size()
		_card.offset_top = UIManager.safe_insets().y + 158.0
		_card.offset_bottom = _card.offset_top
	if _strip.visible:
		_say(str(now.get("say", "")))

# The hint sits by whatever the player is using and never on it: over the
# drawer's right half (the style picker takes the left), over the placement bar,
# or along the bottom edge of a window.
func _say(words: String) -> void:
	var vp := _card.get_viewport_rect().size
	var ins := UIManager.safe_insets()
	var left := ins.x + 10.0
	var right := vp.x - ins.z - 10.0
	var bottom := vp.y - 6.0
	match _where:
		"drawer":
			bottom = vp.y - _drawer().covered_height() - 12.0
			var picker := _picker()
			if picker:
				left = picker._box.global_position.x + picker._box.size.x + 14.0
		"map":
			var bar: Control = _hud()._place_bar
			bottom = (bar.global_position.y if bar.visible else vp.y - 130.0) - 12.0
	var room := minf(right - left, HINT_WIDTH) - 86.0     # less the star and the margins
	var natural := _hint.get_theme_font("font").get_string_size(words, HORIZONTAL_ALIGNMENT_LEFT, -1, _hint.get_theme_font_size("font_size")).x + 4.0
	var wrap := natural > room
	if _hint.text != words or (_hint.autowrap_mode != TextServer.AUTOWRAP_OFF) != wrap or (wrap and _hint.custom_minimum_size.x != room):
		_hint.text = words
		_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART if wrap else TextServer.AUTOWRAP_OFF
		_hint.custom_minimum_size.x = room if wrap else 0.0
	_strip.reset_size()
	_strip.position = Vector2(right - _strip.size.x if _where == "drawer" else (left + right - _strip.size.x) / 2.0, bottom - _strip.size.y)

# ── the frame ─────────────────────────────────────────────────────────────────

# For a moment after pointing at something new, scroll it into view; after that
# the player may scroll where they like.
var _reveal := 0.0

func _follow() -> void:
	if _where == "" or _target == null or not is_instance_valid(_target) or not _target.is_visible_in_tree():
		_frame.visible = false
		return
	var r := _target.get_global_rect()
	var p := _target.get_parent()
	while p is Control:
		if p is ScrollContainer:
			if _reveal > 0.0:
				_reveal -= get_process_delta_time()
				p.ensure_control_visible(_target)
			if not p.get_global_rect().grow(30.0).encloses(r):
				_frame.visible = false       # scrolled away
				return
		p = p.get_parent()
	r = r.grow(6.0)
	_frame.position = r.position
	_frame.size = r.size
	_frame.visible = true

# ── what's on screen, and what to do about it ─────────────────────────────────

func _layer() -> Node: return get_node("/root/Node2D/CanvasLayer")
func _hud() -> Node: return _layer().get_node("HUD")
func _drawer() -> Control: return _layer().get_node("BuildMenu")
func _grid() -> Node: return get_node("/root/Node2D/BuildGrid")
func _hud_button(n: String) -> Control: return _hud().find_child(n, true, false) as Control

func _picker() -> Control:
	var p := _layer().get_node("SpriteSelectPanel") as Control
	return p if p.visible and p.position.x > 0.0 else null

func _look() -> Dictionary:
	if get_node_or_null("/root/Node2D/BuildGrid") == null:
		return {"where": ""}
	var bg := _grid()
	if bg.is_build_mode:
		return _placing(bg)
	if bg.is_road_mode or bg.is_road_erase_mode:
		return _paving(bg)
	var window: Control = null
	for c in _layer().get_children():
		if not (c is Control) or not c.visible or UIManager.is_closing(c):
			continue
		if c is ConfirmPopup or c is KitTrip or c.name == "StoryPanel" or (c is KitPanel and not (c.name in UIManager.EXCLUSIVE)):
			return {"where": ""}       # menus, questions and trips have the floor
		if c.name in UIManager.EXCLUSIVE:
			window = c
	if window:
		return _in_window(window)
	if _drawer().visible:
		return _in_drawer()
	return _in_town()

func _in_town() -> Dictionary:
	var button := ""
	match TutorialManager.id():
		"open_build", "house", "camp", "road", "tavern":
			button = "TownButton" if TutorialManager.needs_town_hall() else "BuildButton"
		"arrival": button = "ArrivalsButton"
		"work": button = "CitizensButton"
		"payday": button = "GoldChip"
	return {"where": "card", "at": _hud_button(button) if button != "" else null}

func _in_drawer() -> Dictionary:
	var menu := _drawer()
	var step := TutorialManager.current()
	var tab := "buildings" if step.has("build") else ("roads" if step.id == "road" else "")
	var at := {"where": "drawer", "say": TutorialManager.text_of("hint")}
	if tab == "":
		at["at"] = _close_button(menu)
		match step.id:
			"arrival": at["say"] = "Someone is at the gates. Close this and go to meet them."
			"work": at["say"] = "Close this, then open Citizens to give %s a job." % TutorialManager.facts()["name"]
			"paid", "done": at["say"] += " Close this to go on."
		return at
	if TutorialManager.blocker() != "":
		at["say"] = _stuck()
		if TutorialManager.needs_town_hall():
			at["at"] = _close_button(menu)
			return at
	if menu._current_tab != tab:
		at["at"] = menu._tabs.get_meta("tabs").get(tab)
		if tab == "roads":
			at["say"] = "Roads have a tab of their own here."
	elif tab == "roads":
		at["at"] = _drawer_card(menu, "Dirt Road")
		at["say"] = "Pick the Dirt Road. It's free, and people are happier with a road to work."
	else:
		var picker := _picker()
		if picker and picker._building_id == step["build"]:
			at["at"] = picker._row
			at["say"] = "Pick a look you like. It's the same House inside: %s." % TutorialManager.facts()["cost"]
		else:
			at["at"] = _drawer_card(menu, str(DataManager.get_building(step["build"]).get("name", "")))
	return at

func _placing(bg: Node) -> Dictionary:
	var step := TutorialManager.current()
	if step.get("build", "") != bg.pending_building_id:
		return {"where": "map", "say": "Place this or cancel it. After that: the %s." % DataManager.get_building(step["build"]).get("name", "")} if step.has("build") \
			else {"where": "map", "say": "Place this or cancel it, whichever you like."}
	if not bg.can_place_here():
		return {"where": "map", "say": "Tap open grass to move it. Beside the road is best."}
	if TutorialManager.blocker() != "":
		return {"where": "map", "say": _stuck()}
	return {"where": "map", "at": _hud()._place_button, "say": "Tap the map to move it. Beside the road is best. Then tap Place."}

func _paving(bg: Node) -> Dictionary:
	if TutorialManager.id() == "road" and bg.is_road_mode:
		return {"where": "map", "say": TutorialManager.text_of("hint")}
	return {"where": "map", "at": _hud()._place_button, "say": "That joins them up. Tap Done." if TutorialManager.id() == "arrival" and bg.is_road_mode else "Tap Done when you've finished."}

func _in_window(w: Control) -> Dictionary:
	var at := {"where": "window", "say": TutorialManager.text_of("hint")}
	var id := TutorialManager.id()
	match [id, str(w.name)]:
		["arrival", "ArrivalsPanel"]:
			at["at"] = _button(w, "Welcome")
			if CitizenManager.get_pending_count() == 0:
				at["say"] = "No matter. Another traveller will be along in a moment."
			return at
		["work", "CitizenPanel"], ["work", "ReassignPanel"]:
			at["at"] = _job_button(w)
			return at
		["work", "BuildingInspector"]:
			if w.current_building and w.current_building.building_id == "logging_camp":
				at["at"] = _button(w, "Hire", true)
				return at
		["payday", _]:
			return at              # nothing to do but wait: look around
	if TutorialManager.needs_town_hall() and w.name == "TownHallPanel":
		at["at"] = _button(w, "Upgrade")
		if at["at"] == null:
			at["at"] = _button(w, "The hall")      # it's on another tab
		at["say"] = _stuck()
		return at
	at["at"] = _close_button(w)
	match id:
		"arrival": at["say"] = "Close this, then see who is at the gates."
		"work": at["say"] = "%s needs a job. Close this, then open Citizens." % TutorialManager.facts()["name"]
		"welcome", "paid", "done": at["say"] = "Close this when you're ready to go on."
		"road": at["say"] = "The %s needs a road. Close this, then open Build." % TutorialManager.facts()["loose"]
		_: at["say"] = "Close this, then open Build."
	return at

# Something stands between them and this step's building: say what, and the way
# out of it.
func _stuck() -> String:
	var why := TutorialManager.blocker()
	if TutorialManager.needs_town_hall():
		return why
	return "%s Payday will bring some, or sell something you built." % why

# ── finding things ────────────────────────────────────────────────────────────

func _close_button(w: Control) -> Control:
	for b in w.find_children("CloseButton*", "BaseButton", true, false):
		if b.is_visible_in_tree():
			return b
	return null

func _button(root: Node, words: String, starts := false) -> Control:
	for b in root.find_children("*", "Button", true, false):
		if b.is_visible_in_tree() and not b.disabled and (b.text == words or (starts and b.text.begins_with(words))):
			return b
	return null

# The Assign button in the Logging Camp's row; failing that, whatever opens the
# list of jobs, or someone who could take it.
func _job_button(w: Control) -> Control:
	var camp := str(DataManager.get_building("logging_camp").get("name", ""))
	for b in w.find_children("*", "Button", true, false):
		if b.text == "Assign" and b.is_visible_in_tree() and _says(b.get_parent(), camp):
			return b
	for words in ["Find work", "Change"]:
		var b := _button(w, words)
		if b:
			return b
	return null

func _drawer_card(menu: Control, title: String) -> Control:
	for b in menu._content.find_children("*", "Button", true, false):
		if _says(b, title):
			return b
	return null

func _says(root: Node, words: String) -> bool:
	return root.find_children("*", "Label", true, false).any(func(l): return l.text == words)

# ── a first spot ──────────────────────────────────────────────────────────────

# A building starts in the middle of the view (or under the mouse, which drags it
# along on the way to the Place button), and on the first street that is nearly
# always the road or the Town Hall. Start it on the nearest free ground beside a
# road instead, where nothing hides it and it hides nothing; a tap still moves it
# anywhere.
func _suggest_spot(on: bool) -> void:
	if not on or not TutorialManager.active:
		return
	var bg := _grid()
	if bg._set_down or bg.pending_building_id != TutorialManager.current().get("build", ""):
		return
	var size: Vector2i = bg.building_size
	var view := _card.get_viewport_rect()
	var ins := UIManager.safe_insets()
	var clear := Rect2(ins.x + 140.0, 190.0, view.size.x - ins.x - ins.z - 280.0, view.size.y - 190.0 - 230.0)
	var to_screen: Transform2D = bg.get_canvas_transform()
	var best := Vector2i.ZERO
	var best_d := INF
	var from: Vector2i = bg.hover_cell
	for y in range(from.y - 14, from.y + 15):
		for x in range(from.x - 14, from.x + 15):
			var c := Vector2i(x, y)
			var at: Vector2 = to_screen * Iso.footprint_center(c, size)
			var d := at.distance_to(clear.get_center()) + _crowding(Iso.footprint_center(c, size))
			if d < best_d and clear.has_point(at) and bg._footprint_touches_road(c, size) and bg.is_footprint_valid(c, size):
				best = c
				best_d = d
	if best_d < INF:
		bg.hover_cell = best
		bg._set_down = true

func _crowding(at: Vector2) -> float:
	var cost := 0.0
	for b in BuildingManager.placed_buildings:
		if b.get_data().get("category", "") == "decor":
			continue
		var away: Vector2 = (Iso.footprint_center(b.grid_origin, b.get_size()) - at).abs()
		if away.x < 200.0 and away.y < 260.0:
			cost += 2000.0
	return cost
