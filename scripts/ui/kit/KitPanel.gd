class_name KitPanel
extends Control

# Base for every full window. Subclasses build with make_window(), fill in
# _refresh(), and call open_panel(); closing (✕, Esc, tapping outside, another
# window opening) is all handled here and in UIManager.

var win: KitWindow

func make_window(title: String, size_: Vector2, accent: String = "red", icon_name: String = "") -> KitWindow:
	visible = false
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)     # one was a few units off in the scene, and its ✕ with it
	win = KitWindow.new()
	add_child(win)
	win.setup(title, size_ / 2.0, accent, icon_name)
	win.closed.connect(close_panel)
	SignalBus.close_all_panels.connect(close_panel)
	return win

# For windows UIManager doesn't put a backdrop behind (menus, settings): their
# own dimmer, which also closes the window when tapped.
func add_dimmer(tap_closes: bool = true) -> void:
	_dim = ColorRect.new()
	_dim.color = Color(0.07, 0.045, 0.025, 0.62)
	_dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_dim)
	move_child(_dim, 0)
	if tap_closes:
		_dim.gui_input.connect(func(e: InputEvent): UIManager.backdrop_input(e, self, close_panel))

var _dim: ColorRect = null

func open_panel() -> void:
	UIManager.cancel_close(self)
	if _dim:
		_dim.modulate.a = 0.0
		_dim.create_tween().tween_property(_dim, "modulate:a", 1.0, 0.15)
	win.hug_height = 0.0
	_refresh()
	settle()
	if not visible:
		visible = true
		if win._list:
			win.scroller().scroll_vertical = 0
			UIKit.stagger(win._list)

func close_panel() -> void:
	if visible:
		if _dim and not UIManager.is_closing(self):
			_dim.create_tween().tween_property(_dim, "modulate:a", 0.0, 0.10)
		UIManager.close_panel(self)

func toggle() -> void:
	if is_open():
		close_panel()
	else:
		open_panel()

func is_open() -> bool:
	return visible and not UIManager.is_closing(self)

# Rebuild in place, keeping the reader where they were in the list.
func refresh_if_open(_a = null, _b = null, _c = null) -> void:
	if not is_open() or _queued:
		return
	# Several managers often report the same change; one rebuild a frame is enough.
	_queued = true
	await get_tree().process_frame
	await KitButton.let_go(self)
	_queued = false
	if is_open():
		var keep := win.scroller().scroll_vertical if win._list else 0
		_refresh()
		settle()
		if keep > 0:
			await get_tree().process_frame
			win.scroller().scroll_vertical = keep

var _queued := false

# After building rows: let drags on them scroll the list.
func settle() -> void:
	UIKit.touch_scroll(win.body)
	if win._list and not _hugging:
		_hug()

# Short content gets a shorter window. Text only knows its height once it has
# been laid out, hence the wait. It grows but never shrinks while open, so the
# window doesn't jump about as you use it.
func _hug() -> void:
	_hugging = true
	await get_tree().process_frame
	await get_tree().process_frame
	_hugging = false
	var want := win.natural_height()
	if visible and want > win.hug_height:
		win.hug_height = want
		UIManager.fit(self)

var _hugging := false

# Override: fill the window from game state.
func _refresh() -> void:
	pass
