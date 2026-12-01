extends Node

# UIManager — screen-level rules every panel follows, so no panel has to:
#
#  * One window at a time. Opening any full panel closes the others (they used
#    to pile up on top of each other). Small overlays — the build bar, the
#    building inspector's own pop-ups, confirm dialogs, the pause menu —
#    are allowed to sit over a panel.
#  * Panels fit the screen. Each panel's "Panel" box was designed for a
#    1920x1080 canvas; on a phone the usable canvas is much smaller, so the box
#    is shrunk (never grown) to leave a margin, and its contents scroll.
#  * A dimmed backdrop sits behind the open window; tapping it closes the
#    window (the phone convention for "tap outside to dismiss").
#  * The build bar and full windows are mutually exclusive.
#  * UI scale. Phones get a bigger UI so text and buttons are readable and
#    tappable; tablets a little bigger; desktops 1:1. Overridable in Settings.

const MARGIN := 16.0

# Full windows: opening one hides any other.
const EXCLUSIVE: Array = [
	"ArrivalsPanel", "CitizenPanel", "TownHallPanel", "MarketPanel", "QuestPanel",
	"TavernMenuPanel", "MagicTowerPanel", "ForagePanel", "FishingPanel", "CaravanPanel",
	"InventoryPanel", "RevenuePanel", "TradePortPanel", "GuildHallPanel", "FestivalPanel",
	"NewsPanel", "KitchenPanel", "ReassignPanel", "CharacterProfilePanel", "BuildingInspector",
]
# Opening these from the inspector shouldn't close the inspector behind them.
const KEEPS_INSPECTOR: Array = ["ReassignPanel", "CharacterProfilePanel", "TavernMenuPanel"]

# scale presets offered in Settings ("auto" picks by device)
const SCALE_PRESETS: Dictionary = {"small": 0.85, "normal": 1.0, "large": 1.2, "huge": 1.45}

var _design_halves: Dictionary = {}   # Control -> Vector2 (half-size it was designed at)
var _switching: bool = false
var _scrim: ColorRect = null
# Panels with their own full-screen backdrop or scenery don't need the scrim.
const NO_SCRIM: Array = ["BuildingInspector", "ForagePanel", "FishingPanel", "KitchenPanel", "WelcomeBackPanel"]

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

# ── panels ───────────────────────────────────────────────────────────────────

# Panels are the direct Control children of the main scene's CanvasLayer
# (Node2D/CanvasLayer). Identified by structure, because current_scene isn't
# set yet while the main scene is still entering the tree.
func _on_node_added(node: Node) -> void:
	var parent := node.get_parent()
	if node is Control and parent and parent.name == "CanvasLayer" \
			and parent.get_parent() and parent.get_parent().name == "Node2D":
		_register(node)

func _register(panel: Control) -> void:
	if panel.name in EXCLUSIVE or panel.name == "BuildMenu":
		panel.visibility_changed.connect(_on_panel_visibility.bind(panel))
	panel.visibility_changed.connect(func(): if panel.visible: _fit(panel); _animate_in(panel))
	panel.ready.connect(func(): _fit(panel), CONNECT_ONE_SHOT)

func _on_panel_visibility(panel: Control) -> void:
	if panel.get_parent() == null:
		return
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
		_scrim.color = Color(0.08, 0.06, 0.04, 0.45)
		_scrim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		_scrim.gui_input.connect(_on_scrim_input)
		layer.add_child(_scrim)
	var top: Control = null
	for c in layer.get_children():
		if c is Control and c.visible and c.name in EXCLUSIVE and not (c.name in NO_SCRIM):
			top = c
	_scrim.visible = top != null
	if top:
		# Place the scrim immediately below `top`. When the scrim already sits
		# before it, removing the scrim shifts `top` down one, so aim one lower.
		var target := top.get_index()
		if _scrim.get_index() < target:
			target -= 1
		layer.move_child(_scrim, target)

func _on_scrim_input(e: InputEvent) -> void:
	if e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT:
		SignalBus.close_all_panels.emit()
		_scrim.visible = false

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
	var vp := panel.get_viewport_rect().size
	var half := Vector2(minf(want.x, vp.x / 2.0 - MARGIN), minf(want.y, vp.y / 2.0 - MARGIN))
	box.offset_left = -half.x
	box.offset_right = half.x
	box.offset_top = -half.y
	box.offset_bottom = half.y

# Windows ease in: a quick fade with a slight grow, from the middle.
func _animate_in(panel: Control) -> void:
	var box: Control = panel.get_node_or_null("Panel") as Control
	if box == null or panel.name == "BuildMenu":
		return
	box.pivot_offset = box.size / 2.0
	box.scale = Vector2(0.94, 0.94)
	box.modulate.a = 0.0
	var tw := box.create_tween().set_parallel(true)
	tw.tween_property(box, "scale", Vector2.ONE, 0.16).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(box, "modulate:a", 1.0, 0.12)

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
