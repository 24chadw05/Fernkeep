extends Node

# UIManager — screen-level rules every panel follows, so no panel has to:
#
#  * One window at a time. Opening any full panel closes the others (they used
#    to pile up on top of each other). Small overlays — the build bar, the
#    building inspector's own pop-ups, confirm dialogs, the pause menu —
#    are allowed to sit over a panel.
#  * Panels fit the screen. Each panel's "Panel" box was designed for a
#    1920x1080 canvas; on a phone the usable canvas is much smaller, so the box
#    is shrunk (never grown) to leave a margin, and its contents scroll. Notches
#    and home indicators are kept clear (see safe_insets).
#  * Windows ease in and out. Panels close through close_panel(), which plays the
#    exit before hiding them; is_closing() tells a panel it's on its way out.
#  * A dimmed backdrop sits behind the open window; tapping it closes the
#    window (the phone convention for "tap outside to dismiss"). A dock button
#    showing through it still counts: one tap goes from window to window.
#  * The build bar and full windows are mutually exclusive.
#  * UI scale. Phones get a bigger UI so text and buttons are readable and
#    tappable; tablets a little bigger; desktops 1:1. Overridable in Settings.

const MARGIN := 14.0
const MARGIN_TOP := 34.0   # the ribbon title rides above the frame

# Full windows: opening one hides any other.
const EXCLUSIVE: Array = [
	"ArrivalsPanel", "CitizenPanel", "TownHallPanel", "MarketPanel", "QuestPanel",
	"TavernMenuPanel", "MagicTowerPanel", "ForagePanel", "FishingPanel", "CaravanPanel",
	"InventoryPanel", "RevenuePanel", "TradePortPanel", "GuildHallPanel", "FestivalPanel",
	"NewsPanel", "KitchenPanel", "ReassignPanel", "CharacterProfilePanel", "BuildingInspector",
	"InteriorPanel", "StallPanel", "AdventurePanel", "TripPanel",
]
# Opening these from the inspector shouldn't close the inspector behind them.
const KEEPS_INSPECTOR: Array = ["ReassignPanel", "CharacterProfilePanel", "TavernMenuPanel"]

# scale presets offered in Settings ("auto" picks by device)
const SCALE_PRESETS: Dictionary = {"small": 0.85, "normal": 1.0, "large": 1.2, "huge": 1.45}

var _design_halves: Dictionary = {}   # Control -> Vector2 (half-size it was designed at)
var _switching: bool = false
var _scrim: ColorRect = null
var _scrim_tween: Tween = null
var _closing: Dictionary = {}         # panel -> Tween
# Pretend safe-area insets (l, t, r, b in canvas units) for testing on desktop.
var debug_insets: Vector4 = Vector4.ZERO
# Panels with their own full-screen backdrop or scenery don't need the scrim.
const NO_SCRIM: Array = ["BuildingInspector", "ForagePanel", "FishingPanel", "KitchenPanel", "WelcomeBackPanel"]

# The window each dock button opens, so tapping it again just closes that window.
const DOCK_WINDOWS: Dictionary = {
	"citizens": "CitizenPanel", "town": "TownHallPanel", "ledger": "RevenuePanel", "quests": "QuestPanel",
	"kitchen": "KitchenPanel", "forage": "TripPanel", "fish": "TripPanel", "bag": "InventoryPanel", "menu": "EscapeMenu",
}
const SETTLE_MS := 250     # a double tap must not open a window and shut it again
var _opened_ms: int = -SETTLE_MS
var _scrim_top: Control = null

func _ready() -> void:
	get_tree().node_added.connect(_on_node_added)
	get_tree().root.size_changed.connect(_refit_all)
	apply_ui_scale()

# ── scale ────────────────────────────────────────────────────────────────────

func auto_scale() -> float:
	if not OS.has_feature("mobile"):
		return 1.0
	var px := Vector2(DisplayServer.screen_get_size())
	var dpi := float(DisplayServer.screen_get_dpi())
	if dpi <= 0.0:
		return 1.45
	var inches := minf(px.x, px.y) / dpi
	return 1.45 if inches < 3.6 else 1.15   # phone : tablet

func apply_ui_scale() -> void:
	var choice := str(SaveManager.settings.get("ui_scale", "auto"))
	var f: float = SCALE_PRESETS.get(choice, auto_scale())
	get_tree().root.content_scale_factor = f
	call_deferred("_refit_all")

# Space to keep clear of notches, rounded corners and the home indicator, as
# (left, top, right, bottom) in canvas units.
func safe_insets() -> Vector4:
	if debug_insets != Vector4.ZERO:
		return debug_insets
	if not OS.has_feature("mobile"):
		return Vector4.ZERO
	var screen := Vector2(DisplayServer.screen_get_size())
	var safe := Rect2(DisplayServer.get_display_safe_area())
	if screen.x <= 0.0 or safe.size.x <= 0.0:
		return Vector4.ZERO
	var k := get_tree().root.get_visible_rect().size / screen
	return Vector4(maxf(0.0, safe.position.x) * k.x, maxf(0.0, safe.position.y) * k.y,
		maxf(0.0, screen.x - safe.end.x) * k.x, maxf(0.0, screen.y - safe.end.y) * k.y)

# How much of the bottom of the canvas the on-screen keyboard covers.
var debug_keyboard := 0.0
func keyboard_height() -> float:
	if debug_keyboard > 0.0 or not OS.has_feature("mobile"):
		return debug_keyboard
	var screen_h := float(DisplayServer.screen_get_size().y)
	return DisplayServer.virtual_keyboard_get_height() * get_tree().root.get_visible_rect().size.y / maxf(screen_h, 1.0)

# Short canvases (phones) get tighter layouts.
func is_compact() -> bool:
	return get_tree().root.get_visible_rect().size.y < 860.0

# ── panels ───────────────────────────────────────────────────────────────────

func is_closing(panel: Control) -> bool:
	return _closing.has(panel)

func cancel_close(panel: Control) -> void:
	if not _closing.has(panel):
		return
	(_closing[panel] as Tween).kill()
	_closing.erase(panel)
	panel.visible = false      # so opening again runs the full entrance

func close_panel(panel: Control) -> void:
	if not panel.visible or _closing.has(panel):
		return
	var box: Control = panel.get_node_or_null("Panel") as Control
	if box == null or not panel.is_inside_tree():
		panel.visible = false
		return
	var tw := box.create_tween().set_parallel(true)
	_closing[panel] = tw
	box.pivot_offset = box.size / 2.0
	tw.tween_property(box, "scale", Vector2(0.95, 0.95), 0.11).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tw.tween_property(box, "modulate:a", 0.0, 0.11)
	tw.chain().tween_callback(func():
		_closing.erase(panel)
		panel.visible = false)
	_update_scrim()

# Panels are the direct Control children of the main scene's CanvasLayer
# (Node2D/CanvasLayer). Identified by structure, because current_scene isn't
# set yet while the main scene is still entering the tree.
func _on_node_added(node: Node) -> void:
	var parent := node.get_parent()
	if node is Control and parent and parent.name == "CanvasLayer" \
			and parent.get_parent() and parent.get_parent().name == "Node2D":
		_register(node)

# For windows that live elsewhere (the title screen's): same fit and entrance.
func adopt(panel: Control) -> void:
	panel.visibility_changed.connect(func(): if panel.visible: _fit(panel); _animate_in(panel))
	panel.get_viewport().size_changed.connect(func(): if is_instance_valid(panel): _fit(panel))
	_fit(panel)

func _register(panel: Control) -> void:
	if panel.name in EXCLUSIVE or panel.name == "BuildMenu":
		panel.visibility_changed.connect(_on_panel_visibility.bind(panel))
	panel.visibility_changed.connect(func(): if panel.visible: _fit(panel); _animate_in(panel))
	panel.ready.connect(func(): _fit(panel), CONNECT_ONE_SHOT)

func _on_panel_visibility(panel: Control) -> void:
	if panel.get_parent() == null:
		return
	if not panel.visible and _closing.has(panel):   # hidden outright mid-exit
		(_closing[panel] as Tween).kill()
		_closing.erase(panel)
	if _switching or not panel.visible:
		call_deferred("_update_scrim")
		return
	_switching = true
	for other in panel.get_parent().get_children():
		if other == panel or not (other is Control) or not other.visible:
			continue
		if other.name == "BuildMenu" and panel.name != "BuildingInspector":
			if other.has_method("_close"):
				other._close()     # also cancels placement / road painting
			continue
		if not (other.name in EXCLUSIVE):
			continue
		if other.name == "BuildingInspector" and panel.name in KEEPS_INSPECTOR:
			continue
		if panel.name == "BuildMenu" and other.name == "BuildingInspector":
			continue
		other.visible = false
	_switching = false
	call_deferred("_update_scrim")

# The backdrop goes directly beneath the topmost open window.
func _update_scrim() -> void:
	var scene := get_tree().current_scene
	var layer := scene.get_node_or_null("CanvasLayer") if scene else null
	if layer == null:
		return
	if _scrim == null or not is_instance_valid(_scrim):
		_scrim = ColorRect.new()
		_scrim.name = "Scrim"
		_scrim.color = Color(0.07, 0.045, 0.025, 0.58)
		_scrim.modulate.a = 0.0
		_scrim.visible = false
		_scrim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		_scrim.gui_input.connect(_on_scrim_input)
		layer.add_child(_scrim)
	var top: Control = null
	for c in layer.get_children():
		if c is Control and c.visible and c.name in EXCLUSIVE and not (c.name in NO_SCRIM) and not _closing.has(c):
			top = c
	if _scrim_tween:
		_scrim_tween.kill()
	_scrim_tween = _scrim.create_tween()
	_scrim_top = top
	if top == null:
		_scrim.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_scrim_tween.tween_property(_scrim, "modulate:a", 0.0, 0.14)
		_scrim_tween.tween_callback(func(): _scrim.visible = false)
	else:
		_scrim.mouse_filter = Control.MOUSE_FILTER_STOP
		_scrim.visible = true
		_scrim_tween.tween_property(_scrim, "modulate:a", 1.0, 0.16)
	if top:
		# Place the scrim immediately below `top`. When the scrim already sits
		# before it, removing the scrim shifts `top` down one, so aim one lower.
		var target := top.get_index()
		if _scrim.get_index() < target:
			target -= 1
		layer.move_child(_scrim, target)

func _on_scrim_input(e: InputEvent) -> void:
	backdrop_input(e, _scrim_top, SignalBus.close_all_panels.emit)

# A tap on the dimmed screen behind `panel`: closes it, and if there was a dock
# button under the finger, presses that too. It counts when the finger lifts:
# closing on the way down would hand the rest of the tap to whatever is behind.
var _backdrop_from := Vector2.INF
func backdrop_input(e: InputEvent, panel: Control, close: Callable) -> void:
	if not (e is InputEventScreenTouch or (e is InputEventMouseButton and e.button_index == MOUSE_BUTTON_LEFT)):
		return
	if e.pressed:
		_backdrop_from = e.position if Time.get_ticks_msec() - _opened_ms >= SETTLE_MS else Vector2.INF
		return
	var tapped: bool = _backdrop_from.distance_to(e.position) <= KitButton.ROLL and not e.canceled
	_backdrop_from = Vector2.INF       # the same finger reports twice, as a mouse and as a touch
	if not tapped:
		return
	var id := ""
	if is_instance_valid(panel) and (panel.name in EXCLUSIVE or panel.name in DOCK_WINDOWS.values()):
		id = _dock_button_at(e.position)
		if DOCK_WINDOWS.get(id, "") == str(panel.name) and (panel.name != "TripPanel" or panel._fishing == (id == "fish")):
			id = ""        # its own button: closing is all that was wanted
	close.call()
	if id == "":
		return
	var b: BaseButton = _hud()._dock_buttons[id]
	if b.disabled and b is KitButton:
		b.refuse(b.why)
	else:
		b.pressed.emit()

# Something with a backdrop has just come up: the tap that opened it may be half
# of a double tap.
func just_opened() -> void:
	_opened_ms = Time.get_ticks_msec()

func _hud() -> Node:
	var scene := get_tree().current_scene
	return scene.get_node_or_null("CanvasLayer/HUD") if scene else null

func _dock_button_at(p: Vector2) -> String:
	var hud := _hud()
	if hud == null or SaveManager.at_title:
		return ""
	for id in hud._dock_buttons:
		var b: Control = hud._dock_buttons[id]
		if b.is_visible_in_tree() and Rect2(Vector2.ZERO, b.size).has_point(b.get_global_transform_with_canvas().affine_inverse() * p):
			return id
	return ""

func fit(panel: Control) -> void:
	_fit(panel)

# Is a full window (or a trip) up, hiding the town?
func window_open(trips_only := false) -> bool:
	var scene := get_tree().current_scene
	var layer := scene.get_node_or_null("CanvasLayer") if scene else null
	if layer:
		for c in layer.get_children():
			if ((c is KitPanel and not trips_only) or c is KitTrip) and c.visible and not _closing.has(c):
				return true
	return false

# Shrinks a panel's centred "Panel" box (or the panel itself, for side panels
# like the inspector) so it fits the visible canvas.
func _fit(panel: Control) -> void:
	var box: Control = panel.get_node_or_null("Panel") as Control
	if box == null:
		return
	if not is_equal_approx(box.anchor_left, 0.5) or not is_equal_approx(box.anchor_top, 0.5):
		return   # not a centred box (side panels size themselves by anchors)
	if not _design_halves.has(box):
		_design_halves[box] = Vector2((box.offset_right - box.offset_left) / 2.0, (box.offset_bottom - box.offset_top) / 2.0)
	var want: Vector2 = _design_halves[box]
	if box is KitWindow and box.hug_height > 0.0:
		want.y = clampf(box.hug_height / 2.0, want.y * 0.5, want.y)
	var vp := panel.get_viewport_rect().size
	var ins := safe_insets()
	var room := Rect2(ins.x + MARGIN, maxf(ins.y, 0.0) + MARGIN_TOP,
		vp.x - ins.x - ins.z - MARGIN * 2.0, vp.y - ins.y - ins.w - MARGIN_TOP - MARGIN)
	var half := Vector2(minf(want.x, room.size.x / 2.0), minf(want.y, room.size.y / 2.0))
	var shift := room.get_center() - vp / 2.0
	box.offset_left = shift.x - half.x
	box.offset_right = shift.x + half.x
	box.offset_top = shift.y - half.y
	box.offset_bottom = shift.y + half.y

# Windows ease in: a quick fade with a slight overshoot, from the middle.
func _animate_in(panel: Control) -> void:
	just_opened()
	var box: Control = panel.get_node_or_null("Panel") as Control
	if box == null or panel.name in ["BuildMenu", "BuildingInspector"]:
		return   # those slide in by themselves
	box.pivot_offset = box.size / 2.0
	box.scale = Vector2(0.92, 0.92)
	box.modulate.a = 0.0
	var tw := box.create_tween().set_parallel(true)
	tw.tween_property(box, "scale", Vector2.ONE, 0.24).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(box, "modulate:a", 1.0, 0.13)

func _refit_all() -> void:
	var scene := get_tree().current_scene
	if scene == null:
		return
	var layer := scene.get_node_or_null("CanvasLayer")
	if layer == null:
		return
	for c in layer.get_children():
		if c is Control:
			_fit(c)
