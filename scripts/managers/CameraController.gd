extends Camera2D

# The map camera, touch-first.
#
#   One finger / left mouse drag  -> pan, with a little momentum on release
#   Two fingers                   -> pinch to zoom around the point between them
#                                    (and pan by moving both)
#   Mouse wheel                   -> zoom toward the cursor
#   Trackpad two-finger scroll    -> pan;  trackpad pinch -> zoom
#
# Single-finger drags arrive as emulated mouse events (Godot emulates the
# mouse from the first touch). BuildGrid sees those first in _input and marks
# them handled when it owns the drag (painting roads, moving a building), so the
# camera only ever pans when nothing else wanted the drag. While two fingers are
# down the emulated mouse is ignored and the pinch drives the camera.
#
# Nothing moves while the pointer is over a window: windows own the gestures.

const MIN_ZOOM := 0.3
const MAX_ZOOM := 1.7
const WHEEL_STEP := 1.12
const FRICTION := 7.0          # momentum decay per second
const MAX_FLING := 4000.0      # px/s cap on momentum

var min_zoom := MIN_ZOOM       # kept as vars: read by other scripts
var max_zoom := MAX_ZOOM

var _dragging := false
var _velocity := Vector2.ZERO
var _last_drag_time := 0
var _touches: Dictionary = {}  # touch index -> screen position
var _pinch_dist := 0.0
var _pinch_mid := Vector2.ZERO

func _ready() -> void:
	# SaveManager finds the camera through this group when writing a save, and
	# hands the saved view back through game_loaded.
	add_to_group("save_camera")
	SaveManager.game_loaded.connect(_apply_saved_view)

func _apply_saved_view() -> void:
	var st: Dictionary = SaveManager.camera_state
	if st.is_empty():
		return
	position = Vector2(float(st.get("x", position.x)), float(st.get("y", position.y)))
	var z = clampf(float(st.get("zoom", zoom.x)), min_zoom, max_zoom)
	zoom = Vector2(z, z)

func _process(delta: float) -> void:
	if not _dragging and _touches.size() < 2 and _velocity.length_squared() > 1.0:
		position += _velocity * delta / zoom.x
		_velocity = _velocity.lerp(Vector2.ZERO, clampf(FRICTION * delta, 0.0, 1.0))
	clamp_position()

func _unhandled_input(event: InputEvent) -> void:
	# ── multi-touch (pinch) ──
	if event is InputEventScreenTouch:
		if event.pressed:
			_touches[event.index] = event.position
		else:
			_touches.erase(event.index)
		_reset_pinch()
		return
	if event is InputEventScreenDrag:
		if _touches.has(event.index):
			_touches[event.index] = event.position
		if _touches.size() >= 2:
			_pinch()
		return

	var over_ui := get_viewport().gui_get_hovered_control() != null

	# ── mouse (and the emulated mouse of a single finger) ──
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_LEFT:
			if event.pressed and not over_ui:
				_dragging = true
				_velocity = Vector2.ZERO
			elif not event.pressed:
				_dragging = false
				# no fling if the finger stopped before lifting
				if Time.get_ticks_msec() - _last_drag_time > 80:
					_velocity = Vector2.ZERO
		elif not over_ui and event.pressed:
			if event.button_index == MOUSE_BUTTON_WHEEL_UP:
				zoom_at(event.position, WHEEL_STEP)
			elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
				zoom_at(event.position, 1.0 / WHEEL_STEP)
		return
	if event is InputEventMouseMotion:
		if not _dragging:
			return
		if not (event.button_mask & MOUSE_BUTTON_MASK_LEFT):
			_dragging = false   # the release landed on a window and was eaten
			return
		if _touches.size() >= 2:
			return              # the pinch is in charge
		position -= event.relative / zoom.x
		var dt := maxf((Time.get_ticks_msec() - _last_drag_time) / 1000.0, 0.008)
		_velocity = (-event.relative / dt).limit_length(MAX_FLING) if dt < 0.1 else Vector2.ZERO
		_last_drag_time = Time.get_ticks_msec()
		return

	# ── trackpad ──
	if over_ui:
		return
	if event is InputEventMagnifyGesture:
		zoom_at(event.position, event.factor)
	elif event is InputEventPanGesture:
		position += event.delta * 24.0 / zoom.x

func _reset_pinch() -> void:
	if _touches.size() >= 2:
		var pts: Array = _touches.values()
		_pinch_dist = (pts[0] as Vector2).distance_to(pts[1])
		_pinch_mid = ((pts[0] as Vector2) + pts[1]) / 2.0
		_dragging = false
		_velocity = Vector2.ZERO

func _pinch() -> void:
	var pts: Array = _touches.values()
	var a: Vector2 = pts[0]
	var b: Vector2 = pts[1]
	var dist := a.distance_to(b)
	var mid := (a + b) / 2.0
	if _pinch_dist > 1.0:
		zoom_at(mid, dist / _pinch_dist)
	position -= (mid - _pinch_mid) / zoom.x
	_pinch_dist = dist
	_pinch_mid = mid

# Zoom by `factor` keeping the world point under `screen_pos` where it is.
func zoom_at(screen_pos: Vector2, factor: float) -> void:
	var old := zoom.x
	var z := clampf(old * factor, min_zoom, max_zoom)
	if is_equal_approx(z, old):
		return
	var centre := get_viewport_rect().size / 2.0
	var offset_px := screen_pos - centre
	position += offset_px / old - offset_px / z
	zoom = Vector2(z, z)

# Kept for callers that zoom about the screen centre.
func zoom_camera(factor: float) -> void:
	zoom_at(get_viewport_rect().size / 2.0, factor)

# Keep the view over the vale. The map is a diamond on screen, so the limits are
# in grid cells; the further out you zoom, the further the middle of the view
# stays from the northern and western edges, where the mist closes in.
func clamp_position() -> void:
	var half := get_viewport_rect().size / 2.0 / zoom.x
	var g := Iso.to_grid(position)
	var north := minf(-55.0 + half.y / 64.0, -14.0)
	g.x = clampf(g.x, north, 44.0)
	g.y = clampf(g.y, north, 50.0)
	position = Iso.to_world(g)

# Glide to a place on the map.
func glide_to(world_pos: Vector2, z: float = -1.0) -> void:
	_velocity = Vector2.ZERO
	var tw := create_tween().set_parallel(true).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)
	tw.tween_property(self, "position", world_pos, 0.9)
	if z > 0.0:
		tw.tween_property(self, "zoom", Vector2(z, z), 0.9)
