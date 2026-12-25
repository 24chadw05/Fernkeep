extends Node2D

const DRAG_THRESHOLD = 8.0  # screen pixels before a press becomes a drag

var grid: Dictionary = {}

# Build-placement state
var is_build_mode: bool = false
var pending_building_id: String = ""
var pending_sprite_path: String = ""
var building_size: Vector2i = Vector2i(1, 1)
var hover_cell: Vector2i = Vector2i.ZERO

# Grid overlay (shown while build menu is open)
var grid_visible: bool = false

# True while the cursor is over UI (build menu bar etc.) — suspends the
# placement ghost and lets clicks through to the menu
var _mouse_on_ui: bool = false

# One-time toast explaining the double-click-to-place scheme

# Drag state
var drag_building: PlacedBuilding = null
var drag_original_origin: Vector2i
var drag_grab_offset: Vector2i   # cell grabbed, relative to building origin
var drag_press_screen: Vector2
var drag_confirmed: bool = false

# Placement on touch screens: there's no hover, so a tap chooses the spot and
# the HUD's Place button confirms it (desktop can still double-click).
var _touch: bool = DisplayServer.is_touchscreen_available()
var _place_press: Vector2 = Vector2.INF
var _set_down := false

# Road paint state
var is_road_mode: bool = false
var current_road_type: String = ""
var _last_road_warn: int = 0  # throttles the "not enough materials" toast while dragging

# Road erase state
var is_road_erase_mode: bool = false
var is_clear_mode: bool = false   # erase mode, but felling woodland instead

# Colours
var valid_color:   Color = Color(0.45, 0.95, 0.40, 0.38)
var invalid_color: Color = Color(0.95, 0.25, 0.20, 0.42)
# Placeable, but nothing connects it to a road yet: its workers will cross the
# grass (and be unhappy about it) until the player builds one.
var no_road_color: Color = Color(1.0,  0.76, 0.25, 0.42)
var road_preview_color: Color = Color(0.95, 0.85, 0.55, 0.45)
var road_erase_color:   Color = Color(1.0,  0.15, 0.15, 0.55)

signal building_moved(building: PlacedBuilding, old_origin: Vector2i)

func _ready() -> void:
	SignalBus.open_build_menu.connect(func():
		grid_visible = true
		queue_redraw()
	)
	SignalBus.close_all_panels.connect(func():
		grid_visible = false
		if drag_confirmed:
			_reset_drag()      # Esc in the middle of a move calls it off
		queue_redraw()
	)
	SignalBus.build_menu_closed.connect(func():
		grid_visible = false
		if drag_confirmed:
			_reset_drag()
		queue_redraw()
	)
	SignalBus.cancel_road_mode_requested.connect(func():
		if is_road_mode:
			cancel_road_mode()
		elif is_road_erase_mode:
			cancel_road_erase_mode()
	)

# ── Drawing ───────────────────────────────────────────────────────────────────
# The grid itself is drawn by the ground shader (World.show_grid); this node only
# lays the coloured footprint on the ground and stands a ghost of the building on it.

var _ghost: BuildingNode = null
var _ghost_key: String = ""

func _overlay_on() -> bool:
	return grid_visible or is_build_mode or is_road_mode or is_road_erase_mode or (drag_building != null and drag_confirmed)

func _draw() -> void:
	# Building placement preview (hidden while hovering the build menu)
	if is_build_mode and pending_building_id != "" and (_set_down or not _mouse_on_ui):
		_draw_footprint(hover_cell, building_size, _placement_tint())
	if is_road_mode and not _mouse_on_ui:
		if not grid.has(hover_cell) and MapLayout.is_road_paintable(hover_cell):
			_draw_footprint(hover_cell, Vector2i.ONE, road_preview_color if _joins_road_network(hover_cell) else invalid_color)
	if is_road_erase_mode and not _mouse_on_ui:
		if RoadManager.is_road(hover_cell) and hover_cell != MapLayout.ENTRANCE:
			_draw_footprint(hover_cell, Vector2i.ONE, road_erase_color)
	if drag_building != null and drag_confirmed and not _mouse_on_ui:
		var origin := hover_cell - drag_grab_offset
		_draw_footprint(origin, drag_building.get_size(),
			valid_color if _is_footprint_valid_for_drag(origin, drag_building.get_size(), drag_building) else invalid_color)

func _draw_footprint(origin: Vector2i, size: Vector2i, tint: Color) -> void:
	var d := Iso.diamond(Vector2(origin), Vector2(size))
	draw_colored_polygon(d, tint)
	d.append(d[0])
	draw_polyline(d, Color(tint.lightened(0.45), 0.95), 4.0, true)

func _placement_tint() -> Color:
	if not is_footprint_valid(hover_cell, building_size):
		return invalid_color
	var decor: bool = DataManager.get_building(pending_building_id).get("category", "") == "decor"
	return valid_color if decor or _footprint_touches_road(hover_cell, building_size) else no_road_color

# The see-through building that follows the cursor while placing or moving one.
func _update_ghost() -> void:
	var b: PlacedBuilding = null
	var origin := Vector2i.ZERO
	var ok := false
	if is_build_mode and pending_building_id != "" and (_set_down or not _mouse_on_ui):
		b = PlacedBuilding.new()
		b.building_id = pending_building_id
		b.sprite_path = pending_sprite_path
		origin = hover_cell
		ok = is_footprint_valid(origin, building_size)
	elif drag_building != null and drag_confirmed and not _mouse_on_ui:
		b = drag_building
		origin = hover_cell - drag_grab_offset
		ok = _is_footprint_valid_for_drag(origin, b.get_size(), b)
	if b == null:
		if _ghost:
			_ghost.queue_free()
			_ghost = null
			_ghost_key = ""
		return
	var k := BuildingNode.sprite_key(b)
	if _ghost == null or _ghost_key != k:
		if _ghost:
			_ghost.queue_free()
		_ghost = preload("res://scenes/buildings/BuildingNode.tscn").instantiate()
		_ghost_key = k
		get_node("../Trees").add_child(_ghost)
		_ghost.setup(b)
	var at := Iso.footprint_center(origin, b.get_size())
	_ghost.position = at if _ghost.position == Vector2.ZERO else _ghost.position.lerp(at, 0.45)
	_ghost.modulate = Color(1, 1, 1, 0.82) if ok else Color(1.0, 0.45, 0.4, 0.62)

# ── Process ───────────────────────────────────────────────────────────────────

func _process(_delta: float) -> void:
	if is_build_mode or is_road_mode or is_road_erase_mode or (drag_building != null and drag_confirmed):
		_mouse_on_ui = _is_mouse_over_ui()
		# On touch the ghost stays where it was tapped instead of following
		# the finger around while the player pans the map.
		# With a mouse it follows until a click sets it down, so the trip to the
		# Place button doesn't drag it along.
		if not (is_build_mode and (_touch or _set_down)):
			update_hover()
		queue_redraw()
	var world := get_node_or_null("../World")
	if world:
		world.show_grid(_overlay_on())
	_update_ghost()

# ── Input ─────────────────────────────────────────────────────────────────────

# Two fingers always belong to the camera. As soon as the second one lands, drop
# whatever the first had begun, and sit out the rest until every finger is up.
var _fingers: Dictionary = {}
var _two_fingers := false

func _finger_input(event: InputEvent) -> bool:
	if event is InputEventScreenTouch:
		if event.pressed:
			_fingers[event.index] = true
			if _fingers.size() >= 2:
				_two_fingers = true
				_drop_everything()
		else:
			_fingers.erase(event.index)
			if _fingers.is_empty():
				_two_fingers = false
		return true
	return _two_fingers and event is InputEventMouse

func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_APPLICATION_PAUSED:
		_fingers.clear()
		_two_fingers = false
		_drop_everything()

func _drop_everything() -> void:
	_reset_drag()
	_painting = false
	_first_tile = false
	_place_press = Vector2.INF
	_landmark_press = null

# Laying roads, lifting them and felling woodland all paint the same way. On a
# touch screen the first tile waits until the finger moves or lifts, in case it
# turns out to be the start of a pinch.
var _painting := false
var _first_tile := false
var _paint_from: Vector2

func _road_tool(event: InputEvent, fn: Callable, cancel: Callable) -> void:
	if not (event is InputEventMouseMotion or event is InputEventMouseButton):
		return
	if _is_mouse_over_ui():
		_painting = false      # the stroke ends at the menu's edge
		_first_tile = false
		return
	if event is InputEventMouseMotion:
		update_hover()
		if _painting and not _touch and not (event.button_mask & MOUSE_BUTTON_MASK_LEFT):
			_painting = false  # the release got lost (another window, a dialog)
		if _painting and not (_first_tile and event.position.distance_to(_paint_from) < DRAG_THRESHOLD):
			_lay_first_tile(fn)
			_stroke(fn)
		get_viewport().set_input_as_handled()
	elif event.button_index == MOUSE_BUTTON_RIGHT:
		cancel.call()
		get_viewport().set_input_as_handled()
	elif event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			update_hover()
			_stroke_last = _mouse_to_cell()
			_paint_from = event.position
			_painting = true
			_first_tile = true
			if not _touch:
				_lay_first_tile(fn)
		else:
			if _painting and not event.canceled:
				_lay_first_tile(fn)
			_painting = false
			_first_tile = false
		get_viewport().set_input_as_handled()

func _lay_first_tile(fn: Callable) -> void:
	if _first_tile:
		_first_tile = false
		fn.call(_stroke_last)

# Where the finger or cursor last was, from the events themselves: on a touch
# screen there is no real cursor to ask.
var _pointer: Vector2

func _pointed_at() -> Vector2:
	return get_canvas_transform().affine_inverse() * _pointer

func _input(event: InputEvent) -> void:
	if event is InputEventMouse:
		_pointer = event.position
	if _finger_input(event):
		return

	if is_road_erase_mode:
		_road_tool(event, _erase_road_at, cancel_road_erase_mode)
		return
	if is_road_mode:
		_road_tool(event, _paint_road_at, cancel_road_mode)
		return

	# Track mouse movement to confirm a drag once threshold is exceeded
	if event is InputEventMouseMotion:
		if drag_building != null and not drag_confirmed:
			if grid_visible and drag_building.building_id != "trade_port" \
					and (event.position as Vector2).distance_to(drag_press_screen) > DRAG_THRESHOLD:
				drag_confirmed = true
				_set_drag_node_opacity(0.35)
				get_viewport().set_input_as_handled()
		if drag_building != null and drag_confirmed:
			get_viewport().set_input_as_handled()  # block camera pan during drag
		return

	if not (event is InputEventMouseButton):
		return

	# ── Button released ──────────────────────────────────────────────────────
	if not event.pressed:
		if event.canceled:         # the system took the touch away (a call, a swipe from the edge)
			_drop_everything()
			return
		# A tap (not a pan) during placement moves the ghost to the tapped spot
		if event.button_index == MOUSE_BUTTON_LEFT and is_build_mode and _place_press != Vector2.INF:
			if (event.position as Vector2).distance_to(_place_press) <= DRAG_THRESHOLD * 2.0:
				hover_cell = _origin_under_mouse()
				_set_down = true
				SignalBus.placement_changed.emit(true)
				queue_redraw()
			_place_press = Vector2.INF
			return
		if event.button_index == MOUSE_BUTTON_LEFT and drag_building != null:
			if drag_confirmed:
				_commit_drag()
				get_viewport().set_input_as_handled()
			elif (event.position as Vector2).distance_to(drag_press_screen) > DRAG_THRESHOLD * 2.0:
				# The press landed on a building but turned into a camera pan:
				# don't open the building's panel when the finger lifts.
				_reset_drag()
			else:
				# Short click — route to the right panel
				var tapped_node = get_parent().get_node_or_null("Buildings/" + drag_building.id)
				if tapped_node and tapped_node.has_method("play_tapped"):
					tapped_node.play_tapped()
					AudioManager.play("tap_" + drag_building.building_id, 0.05)
				if drag_building.building_id == "town_hall":
					SignalBus.open_town_hall_panel.emit(drag_building)
				elif drag_building.building_id == "market":
					SignalBus.open_market_panel.emit(drag_building)
				elif drag_building.building_id == "magic_tower":
					SignalBus.open_magic_tower_panel.emit(drag_building)
				elif drag_building.building_id == "trade_port" and not drag_building.is_broken():
					SignalBus.open_trade_port_panel.emit(drag_building)
				elif drag_building.building_id == "guild_hall":
					SignalBus.open_guild_hall_panel.emit(drag_building)
				else:
					SignalBus.open_building_inspector.emit(drag_building)
				_reset_drag()
				# Don't consume — let camera receive the release to exit its drag state
		elif event.button_index == MOUSE_BUTTON_LEFT and _landmark_press != null:
			if (event.position as Vector2).distance_to(_landmark_from) <= DRAG_THRESHOLD * 2.0:
				_landmark_press.activate()
			_landmark_press = null
		return

	# ── Button pressed ───────────────────────────────────────────────────────
	if event.button_index == MOUSE_BUTTON_RIGHT:
		if drag_building != null:
			_reset_drag()
			get_viewport().set_input_as_handled()
		elif is_build_mode:
			cancel_placement()
			get_viewport().set_input_as_handled()
		return

	if event.button_index != MOUSE_BUTTON_LEFT:
		return

	if is_build_mode and pending_building_id != "":
		# Over the build menu the selection is suspended: the click falls
		# through so you can pick another card, switch tabs, or hit ✕
		if _is_mouse_over_ui():
			return
		# Double-click places (desktop); a single tap picks the spot (see the
		# release handler) and the press itself falls through to the camera so
		# hold-and-drag still pans the map.
		if event.double_click and not _touch and is_footprint_valid(hover_cell, building_size):
			_commit_placement()
			get_viewport().set_input_as_handled()
			return
		_place_press = event.position
		return

	if not is_build_mode and drag_building == null:
		if _is_mouse_over_ui():
			return
		var cell = _mouse_to_cell()
		var b := building_under_mouse()
		if b:
			if b:
				drag_building        = b
				drag_original_origin = b.grid_origin
				drag_grab_offset     = cell - b.grid_origin
				drag_press_screen    = event.position
				drag_confirmed       = false
				# Don't consume yet — wait to distinguish click from drag
		else:
			_landmark_press = (get_node("../Trees") as Scenery).landmark_under(_pointed_at())
			_landmark_from = event.position
			# Clicking empty ground dismisses any open panel (click-outside-to-close)
			SignalBus.close_all_panels.emit()

# ── Road mode ─────────────────────────────────────────────────────────────────

func start_road_mode(road_type: String) -> void:
	is_road_mode       = true
	current_road_type  = road_type
	_painting          = false
	SignalBus.build_mode_active = true
	SignalBus.road_mode_started.emit()
	queue_redraw()
	SignalBus.show_notification.emit("Drag to paint roads" if _touch else "Drag to paint roads  •  Right-click to stop")

func cancel_road_mode() -> void:
	is_road_mode       = false
	current_road_type  = ""
	_painting          = false
	SignalBus.build_mode_active = false
	SignalBus.road_mode_ended.emit()
	queue_redraw()

func start_road_erase_mode() -> void:
	is_road_erase_mode          = true
	_painting                   = false
	SignalBus.build_mode_active = true
	SignalBus.road_mode_started.emit()
	queue_redraw()
	if not is_clear_mode:
		SignalBus.show_notification.emit("Drag to lift roads" if _touch else "Drag to lift roads  •  Right-click to stop")

func start_clear_mode() -> void:
	is_clear_mode = true
	start_road_erase_mode()

func cancel_road_erase_mode() -> void:
	is_road_erase_mode          = false
	is_clear_mode               = false
	_painting                   = false
	SignalBus.build_mode_active = false
	SignalBus.road_mode_ended.emit()
	queue_redraw()

# A quick swipe jumps several cells between two events: visit every cell on the
# way, one side-step at a time, so roads never come out with gaps in them.
var _stroke_last: Vector2i

func _stroke(fn: Callable) -> void:
	var to := _mouse_to_cell()
	while _stroke_last != to:
		var d := to - _stroke_last
		if absi(d.x) >= absi(d.y):
			_stroke_last.x += signi(d.x)
		else:
			_stroke_last.y += signi(d.y)
		fn.call(_stroke_last)

func _erase_road_at(cell: Vector2i) -> void:
	if is_clear_mode:
		if MapManager.can_clear(cell) and not MapManager.clear_grove(cell) and Time.get_ticks_msec() - _last_road_warn > 1200:
			_last_road_warn = Time.get_ticks_msec()
			SignalBus.show_notification_timed.emit("Felling a patch of wood costs %d gold." % int(MapManager.CLEAR_GOLD), 1.5)
		return
	if cell == MapLayout.ENTRANCE:
		return   # the town's road network is rooted at the entrance — keep it
	if RoadManager and RoadManager.is_road(cell):
		RoadManager.erase(cell)

func _paint_road_at(cell: Vector2i) -> void:
	if not MapLayout.is_road_paintable(cell):
		return   # land, or the river (as a bridge) — not the sea or the forest
	if grid.has(cell):
		return  # don't paint over buildings
	if RoadManager.get_road_type_at(cell) == current_road_type:
		return  # already this exact road — no double charge
	# Roads grow out from the entrance: a new tile has to join the network.
	# (Re-surfacing an existing road tile is always fine.)
	if not _joins_road_network(cell):
		var now_ms := Time.get_ticks_msec()
		if now_ms - _last_road_warn > 1200:
			_last_road_warn = now_ms
			SignalBus.show_notification_timed.emit(
				"Roads have to connect to an existing road — the forest entrance, your streets, or the port boardwalk.", 1.8)
		return
	# Paved roads cost materials per tile; skip (with a throttled toast) if broke
	var cost: Dictionary = RoadManager.get_road_cost(current_road_type, cell)
	if not cost.is_empty():
		if not ResourceManager.can_afford_cost(cost):
			var now := Time.get_ticks_msec()
			if now - _last_road_warn > 1200:
				_last_road_warn = now
				var parts: Array = []
				for r in cost:
					parts.append("%d %s" % [int(cost[r]), ResourceManager.get_item_label(r)])
				SignalBus.show_notification_timed.emit(
					"Not enough materials — %s needs %s per tile" % [
						"a bridge" if MapLayout.needs_bridge(cell) else current_road_type + " road", ", ".join(PackedStringArray(parts))
					], 1.5)
			return
		ResourceManager.spend_cost(cost, "%s road" % current_road_type)
	RoadManager.paint(cell, current_road_type)

# ── Drag helpers ──────────────────────────────────────────────────────────────

func _commit_drag() -> void:
	if _is_mouse_over_ui():
		_reset_drag()      # let go over the build drawer: leave it where it was
		return
	update_hover()         # a quick flick can end before the next frame notices
	var bsize      = drag_building.get_size()
	var new_origin = hover_cell - drag_grab_offset

	if _is_footprint_valid_for_drag(new_origin, bsize, drag_building):
		free_cells(drag_original_origin, bsize)
		occupy_cells(new_origin, bsize, drag_building.id)
		var old_origin          = drag_original_origin
		drag_building.grid_origin = new_origin
		emit_signal("building_moved", drag_building, old_origin)
		print("[BuildGrid] Moved %s to %s" % [drag_building.building_id, new_origin])
	else:
		print("[BuildGrid] Invalid drop — snapping back")

	_reset_drag()

func _reset_drag() -> void:
	if drag_building:
		_set_drag_node_opacity(1.0)
	drag_building  = null
	drag_confirmed = false
	queue_redraw()

func _set_drag_node_opacity(alpha: float) -> void:
	if not drag_building:
		return
	var node = get_parent().get_node_or_null("Buildings/" + drag_building.id)
	if node:
		node.modulate.a = alpha

func _is_footprint_valid_for_drag(origin: Vector2i, size: Vector2i, except: PlacedBuilding) -> bool:
	for dx in range(size.x):
		for dy in range(size.y):
			var cell = origin + Vector2i(dx, dy)
			if not is_buildable(cell.x, cell.y) or _keeps_clear(cell):
				return false
			if grid.has(cell) and grid[cell] != except.id:
				return false
	return true

func _mouse_to_cell() -> Vector2i:
	return Iso.to_cell(_pointed_at())

# The building someone is pointing at: whichever picture is in front there (you
# can tap a roof), or else the footprint under the cursor.
var _landmark_press: Landmark = null
var _landmark_from: Vector2

func building_under_mouse() -> PlacedBuilding:
	var at := _pointed_at()
	var best: BuildingNode = null
	for n in get_node("../Buildings").get_children():
		if n is BuildingNode and not n.is_queued_for_deletion() and (best == null or n.position.y > best.position.y) and n.covers(at):
			best = n
	if best:
		return best.placed_building
	var c := _mouse_to_cell()
	return BuildingManager.get_building_by_id(grid[c]) if grid.has(c) else null

func _origin_under_mouse() -> Vector2i:
	return Vector2i((Iso.to_grid(_pointed_at()) - Vector2(building_size) * 0.5).round())

# ── Placement ─────────────────────────────────────────────────────────────────

func start_placement(building_id: String, sprite_path: String = "") -> void:
	pending_building_id  = building_id
	pending_sprite_path  = sprite_path
	is_build_mode        = true
	SignalBus.build_mode_active = true
	var bdata    = DataManager.get_building(building_id)
	var size     = bdata.get("size", [1, 1])
	building_size = Vector2i(int(size[0]), int(size[1]))
	# Start the ghost in the middle of the screen so there's something to see
	var cam := get_viewport().get_camera_2d()
	if cam:
		var c := cam.get_screen_center_position()
		hover_cell = Iso.to_cell(c) - building_size / 2
	_place_press = Vector2.INF
	_set_down = false
	SignalBus.placement_changed.emit(true)
	queue_redraw()
	print("[BuildGrid] Placement started: %s (%dx%d)" % [building_id, building_size.x, building_size.y])

func cancel_placement() -> void:
	pending_building_id  = ""
	pending_sprite_path  = ""
	is_build_mode        = false
	SignalBus.build_mode_active = false
	SignalBus.placement_changed.emit(false)
	queue_redraw()
	print("[BuildGrid] Placement cancelled.")

func cancel_all_modes() -> void:
	if is_build_mode:
		cancel_placement()
	if is_road_mode:
		cancel_road_mode()
	if is_road_erase_mode:
		cancel_road_erase_mode()

func toggle_build_mode() -> void:
	is_build_mode = not is_build_mode
	if not is_build_mode:
		pending_building_id = ""
	SignalBus.build_mode_active = is_build_mode
	queue_redraw()

# A road (or the natural paths) touching any side of this footprint?
func _footprint_touches_road(origin: Vector2i, size: Vector2i) -> bool:
	for x in range(origin.x - 1, origin.x + size.x + 1):
		for y in range(origin.y - 1, origin.y + size.y + 1):
			var inside = x >= origin.x and x < origin.x + size.x and y >= origin.y and y < origin.y + size.y
			var corner = (x == origin.x - 1 or x == origin.x + size.x) and (y == origin.y - 1 or y == origin.y + size.y)
			if not inside and not corner and MapManager.is_road_like(Vector2i(x, y)):
				return true
	return false

# A new road tile has to touch an existing road — a player-built one, the
# entrance, or the port boardwalk, which is a fixed road of its own.
func _joins_road_network(cell: Vector2i) -> bool:
	if RoadManager.is_road(cell) or cell == MapLayout.ENTRANCE:
		return true
	if not RoadManager.road_neighbours(cell).is_empty():
		return true
	for d in [Vector2i.RIGHT, Vector2i.LEFT, Vector2i.DOWN, Vector2i.UP]:
		if MapLayout.is_boardwalk_cell(cell + d):
			return true
	return false

# Buildings can go on any grass. Road access isn't required — but without a
# road their workers walk over the grass and are unhappy about it (NPCMovement).
func _commit_placement() -> void:
	var why: String = BuildingManager.get_build_blocker(pending_building_id)
	if why != "":
		AudioManager.play("error")
		SignalBus.show_notification_timed.emit(why, 2.5)
		return             # keep the ghost up: they may sell something and try again
	var placed = BuildingManager.place_building(pending_building_id, hover_cell, pending_sprite_path)
	if placed:
		occupy_cells(hover_cell, building_size, placed.id)
		get_node("../World")._mark(hover_cell, building_size)   # the build grid shows it as taken
		print("[BuildGrid] Committed %s (%s) at %s" % [pending_building_id, placed.id, hover_cell])
	pending_building_id         = ""
	pending_sprite_path         = ""
	is_build_mode               = false
	SignalBus.build_mode_active = false
	SignalBus.placement_changed.emit(false)
	queue_redraw()

# The HUD's "Place" button.
func confirm_placement() -> void:
	if not is_build_mode or pending_building_id == "":
		return
	if not is_footprint_valid(hover_cell, building_size):
		SignalBus.show_notification_timed.emit("Can't build there — tap a clear patch of grass.", 1.6)
		return
	_commit_placement()

func can_place_here() -> bool:
	return is_build_mode and is_footprint_valid(hover_cell, building_size)

func update_hover() -> void:
	hover_cell = _origin_under_mouse() if is_build_mode else _mouse_to_cell()

# ── Grid data ─────────────────────────────────────────────────────────────────

func is_buildable(x: int, y: int) -> bool:
	return MapLayout.is_buildable(Vector2i(x, y))

# Roads stay open, and so does the way in from the forest.
func _keeps_clear(cell: Vector2i) -> bool:
	return RoadManager.is_road(cell) or cell == MapLayout.ENTRANCE

func is_footprint_valid(origin: Vector2i, size: Vector2i) -> bool:
	for dx in range(size.x):
		for dy in range(size.y):
			var cell = origin + Vector2i(dx, dy)
			if not is_buildable(cell.x, cell.y) or _keeps_clear(cell):
				return false
			if grid.has(cell):
				return false
	return true

func occupy_cells(origin: Vector2i, size: Vector2i, instance_id: String) -> void:
	for dx in range(size.x):
		for dy in range(size.y):
			grid[origin + Vector2i(dx, dy)] = instance_id

func free_cells(origin: Vector2i, size: Vector2i) -> void:
	for dx in range(size.x):
		for dy in range(size.y):
			grid.erase(origin + Vector2i(dx, dy))

func _is_mouse_over_ui() -> bool:
	var ctrl = get_viewport().gui_get_hovered_control()
	if ctrl == null:
		return false
	var node: Node = ctrl.get_parent()
	while node:
		if node is CanvasLayer:
			return true
		node = node.get_parent()
	return false
