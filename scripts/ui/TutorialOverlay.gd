extends CanvasLayer

# Draws the tutorial: a coach card near the top of the screen and a pulsing
# frame around the control the current step is about. Everything here ignores
# the mouse except the card's own buttons, so the game stays fully playable
# underneath — the player does each step for real.

const GOLD := Color("ffd257")
const WIDTH := 700.0

var _card: PanelContainer
var _title: Label
var _text: Label
var _pips: HBoxContainer
var _buttons: HBoxContainer
var _next_btn: Button
var _frame: Panel
var _target: Control = null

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
	for c in _card.find_children("*", "Control", true, false):
		if not (c is BaseButton):
			c.mouse_filter = Control.MOUSE_FILTER_IGNORE

	TutorialManager.step_changed.connect(_show_step)
	TutorialManager.finished.connect(_hide)
	if TutorialManager.active:
		_show_step(TutorialManager.step)
	else:
		_hide()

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

# With a building or a road in hand the map has to be clear. On a small screen the
# build drawer needs the room as well.
func _building() -> bool:
	var grid := get_node_or_null("/root/Node2D/BuildGrid")
	if grid and (grid.is_build_mode or grid.is_road_mode or grid.is_road_erase_mode):
		return true
	var drawer := get_node_or_null("/root/Node2D/CanvasLayer/BuildMenu") as Control
	return drawer != null and drawer.visible and get_viewport().get_visible_rect().size.y <= 900.0

func _show_step(index: int) -> void:
	var s: Dictionary = TutorialManager.STEPS[index]
	_title.text = UIKit.clean(str(s.get("title", "")))
	_text.text = UIKit.clean(str(s.get("text", "")))
	UIKit.clear(_pips)
	for i in TutorialManager.STEPS.size():
		var done: bool = i <= index
		_pips.add_child(UIKit.rect(UIKit.tex("diamond"), 20, Color.WHITE if done else Color(0.45, 0.36, 0.25, 0.35)))
	_next_btn.visible = s.get("next", false)
	_next_btn.text = str(s.get("button", "Next"))
	var path := str(s.get("target", ""))
	_target = null
	if path.begins_with("HUD:"):
		# HUD controls are found by name: the HUD builds its layout in code.
		var hud = get_tree().current_scene.get_node_or_null("CanvasLayer/HUD") if get_tree().current_scene else null
		if hud:
			_target = hud.find_child(path.trim_prefix("HUD:"), true, false) as Control
	elif path != "" and get_tree().current_scene:
		_target = get_tree().current_scene.get_node_or_null(path) as Control
	_card.visible = true
	_card.reset_size()
	UIKit.pop(_card, 1.05)    # so the player notices the card changed
	AudioManager.play("notify", 0.0, 0)

func _hide() -> void:
	_card.visible = false
	_frame.visible = false
	_target = null

func _process(_delta: float) -> void:
	visible = not SaveManager.at_title
	if _card.visible:
		# With a window open only the heading stays, tucked into the top corner,
		# so the coach never covers what the step asks you to use.
		var window := UIManager.window_open()
		var busy := window or _building()
		if _text.visible == busy:
			_text.visible = not busy
			_buttons.visible = not busy
			_card.reset_size()
		_card.offset_top = UIManager.safe_insets().y + (4.0 if window else (112.0 if busy else 158.0))
		_card.offset_bottom = _card.offset_top
		var side := 0.0 if busy else 0.5       # top left then, clear of the window's title
		if _card.anchor_left != side:
			_card.anchor_left = side
			_card.anchor_right = side
			_card.grow_horizontal = Control.GROW_DIRECTION_END if busy else Control.GROW_DIRECTION_BOTH
		_card.offset_left = UIManager.safe_insets().x + 6.0 if busy else 0.0
		_card.offset_right = _card.offset_left
	# Follow the target every frame: panels open, the HUD reflows, etc.
	if _target == null or not is_instance_valid(_target) or not _target.is_visible_in_tree() or UIManager.window_open():
		_frame.visible = false
		return
	var r := _target.get_global_rect().grow(8.0)
	_frame.position = r.position
	_frame.size = r.size
	_frame.visible = true
