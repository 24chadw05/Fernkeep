extends KitTrip

# Fishing trip — cast, wait for the bite, then stop the sweeping marker inside
# the green catch zone. Rarer fish have smaller zones and faster markers, and big
# ones fight: each time you hold them they run again, harder. The nearer the
# middle you stop it, the heavier the fish.

enum State { IDLE, WAITING, BITE, DONE }

const BAR := Vector2(820, 60)

var state: int = State.IDLE
var casts_left: int = 0
var _caught: Dictionary = {}          # resource_id → count
var _wait_timer := 0.0
var _bite_timer := 0.0                # escapes when it runs out
var _sweep_t := 0.0
var _current_fish: Dictionary = {}
var _zone_start := 0.0                # 0..1 along the bar

var _status: Label
var _bar: Control
var _zone: Panel
var _marker: Control
var _escape: ProgressBar
var _action: Button
var _casts: HBoxContainer
var _float: KitFloat
var _panel: PanelContainer
var _haul: Control = null

func _ready() -> void:
	build("Fishing", "river", Color("1d4350"))
	SignalBus.go_fishing.connect(show_panel)
	SignalBus.close_all_panels.connect(leave)
	FishingManager.charges_changed.connect(set_trips)

	_float = KitFloat.new()
	_float.anchor_left = 0.5; _float.anchor_right = 0.5; _float.anchor_top = 0.34; _float.anchor_bottom = 0.34
	_float.offset_left = -60; _float.offset_right = 60; _float.offset_top = -60; _float.offset_bottom = 60
	_float.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stage.add_child(_float)

	_panel = UIKit.card("WindowBox")
	_panel.anchor_left = 0.5; _panel.anchor_right = 0.5; _panel.anchor_top = 1.0; _panel.anchor_bottom = 1.0
	_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
	stage.add_child(_panel)
	var col := UIKit.vbox(12)
	_panel.add_child(col)
	_status = UIKit.centered(UIKit.label("", "H2"))
	_status.custom_minimum_size = Vector2(BAR.x, 0)
	col.add_child(_status)
	_bar = Control.new()
	_bar.custom_minimum_size = BAR
	col.add_child(_bar)
	var track := UIKit.progress(0, 1, "gold", BAR.y)
	track.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_bar.add_child(track)
	_zone = Panel.new()
	var g := StyleBoxFlat.new()
	g.bg_color = Color("6fae3a")
	g.border_color = Color("c9ec8b")
	g.set_border_width_all(3)
	g.set_corner_radius_all(10)
	g.shadow_color = Color(0.7, 0.95, 0.35, 0.45)
	g.shadow_size = 8
	_zone.add_theme_stylebox_override("panel", g)
	_bar.add_child(_zone)
	_marker = Panel.new()
	var m := StyleBoxFlat.new()
	m.bg_color = Color("fff3d0")
	m.border_color = Color("5a3513")
	m.set_border_width_all(4)
	m.set_corner_radius_all(8)
	_marker.add_theme_stylebox_override("panel", m)
	_marker.size = Vector2(22, BAR.y + 20)
	_marker.position.y = -10
	_bar.add_child(_marker)
	_escape = UIKit.progress(1, 1, "red", 14)
	col.add_child(_escape)
	var row := UIKit.hbox(18, BoxContainer.ALIGNMENT_CENTER)
	col.add_child(row)
	_casts = UIKit.hbox(6)
	row.add_child(_casts)
	_action = UIKit.button("Cast", "green", _on_action, "", Vector2(360, 92))
	_action.add_theme_font_size_override("font_size", 30)
	_action.action_mode = BaseButton.ACTION_MODE_BUTTON_PRESS     # the catch counts from the press, not the release
	row.add_child(_action)
	var pad := Control.new()          # as wide as the chip, so the button sits in the middle
	_casts.resized.connect(func(): pad.custom_minimum_size.x = _casts.size.x)
	row.add_child(pad)

const SCENES := {"river": "river", "lake": "lake", "sea": "sea"}
var _holds := 0              # times the fish on the line has been held so far
var _clean := 0.0            # how well, summed

func show_panel(where: String = "river") -> void:
	if not FishingManager.can_fish():
		SignalBus.show_notification.emit("No fishing trips left. The fish need a rest too.")
		return
	if FishingManager.water_blocker(where) != "":
		where = "river"
	set_scene(SCENES.get(where, "river"))
	casts_left = FishingManager.start_trip(where)
	_caught.clear()
	if _haul:
		_haul.queue_free()
		_haul = null
	_panel.visible = true
	_float.out = false
	begin()
	set_trips(FishingManager.charges)
	var bottom := -(126.0 + UIManager.safe_insets().w * 0.5)
	_panel.offset_bottom = bottom
	_panel.offset_top = bottom
	say.text = "Nothing caught yet."
	_set_state(State.IDLE)

func leave() -> void:
	if not visible or UIManager.is_closing(self):
		return
	state = State.IDLE
	UIManager.close_panel(self)
	if not _caught.is_empty():
		var parts: Array = []
		for res_id in _caught:
			parts.append("%d %s" % [_caught[res_id], ResourceManager.get_item_label(res_id)])
		SignalBus.show_notification.emit("Fishing haul: " + ", ".join(PackedStringArray(parts)))
	_caught.clear()

func _show_casts() -> void:
	UIKit.clear(_casts)
	_casts.add_child(UIKit.chip("fish", UIKit.plural(casts_left, "cast") + " left", "blue"))

func _set_action(text: String, role: String, on: bool) -> void:
	_action.text = text
	UIKit.set_role(_action, role)
	_action.block("" if on else ("Nothing on the line yet." if state == State.WAITING else "That was your last cast."))

func _set_state(new_state: int) -> void:
	state = new_state
	_show_casts()
	_bar.visible = state == State.BITE
	_escape.visible = state == State.BITE
	match state:
		State.IDLE:
			_status.text = "Throw your line."
			_set_action("Cast", "green", true)
		State.WAITING:
			_status.text = "Waiting for a bite…"
			_set_action("Wait…", "green", false)
			_wait_timer = randf_range(1.0, 2.8)
		State.BITE:
			_status.text = "A bite! Stop the marker in the green."
			_set_action("Catch!", "gold", true)
			_float.biting = true
			AudioManager.play("splash", 0.1, 0)
			_holds = 0
			_clean = 0.0
			# A copy: roll_bite hands back the constant catch-table entry, and the
			# zone is widened here by any fishing buff (capped so it's still a game)
			_current_fish = FishingManager.roll_bite().duplicate()
			_current_fish["zone"] = minf(float(_current_fish["zone"]) * RecipeManager.get_fishing_zone_multiplier(), 0.6)
			_new_zone()
		State.DONE:
			_panel.visible = false
			_haul = haul_card("A fine day on the water" if not _caught.is_empty() else "They weren't biting", _caught)
			show_card(_haul)

# A fresh spot to stop the marker; tighter and quicker each time a fish runs.
func _new_zone() -> void:
	_sweep_t = randf_range(0.0, TAU)
	_bite_timer = 4.0
	var w := float(_current_fish["zone"]) * pow(0.86, _holds)
	_zone_start = randf_range(0.05, 0.95 - w)
	_zone.position = Vector2(_zone_start * BAR.x, 5)
	_zone.size = Vector2(w * BAR.x, BAR.y - 10)

func _process(delta: float) -> void:
	if not visible:
		return
	match state:
		State.WAITING:
			_wait_timer -= delta
			if _wait_timer <= 0.0:
				_set_state(State.BITE)
		State.BITE:
			_bite_timer -= delta
			_sweep_t += delta * float(_current_fish["speed"]) * (1.0 + 0.12 * _holds)
			_marker.position.x = (0.5 + 0.5 * sin(_sweep_t)) * (BAR.x - _marker.size.x)
			_escape.value = maxf(_bite_timer / 4.0, 0.0)
			if _bite_timer <= 0.0:
				_finish_cast("It got away…")

func _on_action() -> void:
	match state:
		State.IDLE:
			AudioManager.play("splash")      # the cast hits the water
			_float.cast_line()
			_set_state(State.WAITING)
		State.BITE:
			_resolve_catch()

func _resolve_catch() -> void:
	var at := (_marker.position.x + _marker.size.x * 0.5) / BAR.x
	var fish_id: String = _current_fish["id"]
	var half := _zone.size.x / BAR.x * 0.5
	var off := absf(at - _zone_start - half) / half
	if off > 1.0:
		AudioManager.play("cook_fail", 0.0)
		UIKit.shake(_action)
		_finish_cast("It slipped off the hook." if _holds == 0 else "It broke the line. That was a big one.")
		return
	_holds += 1
	_clean += 1.0 - off
	if _holds < int(_current_fish.get("fight", 1)):
		AudioManager.play("splash", 0.15, 0)
		_float.ring(1.6)
		UIKit.pop(_bar, 1.05)
		_status.text = "It's running! Hold it again." if _holds == 1 else "One more. Steady now…"
		_new_zone()
		return
	var got: Dictionary = FishingManager.land_catch(fish_id, _clean / _holds)
	AudioManager.play("star" if got["record"] else "catch")
	_caught[fish_id] = int(_caught.get(fish_id, 0)) + 1
	collect(fish_id, _caught[fish_id], _float.get_global_rect().get_center())
	say.text = "Your heaviest yet!" if got["record"] else ("Cleanly caught." if off < 0.35 else "In the basket.")
	var pretty := ResourceManager.get_item_label(fish_id)
	_finish_cast("%s, %.1f lb%s" % ["A legendary fish!" if fish_id == "legendary_fish" else pretty, got["weight"], ", a new record!" if got["record"] else "."])

func _finish_cast(message: String) -> void:
	casts_left -= 1
	_float.reel_in()
	state = State.IDLE
	if casts_left <= 0:
		_bar.visible = false
		_escape.visible = false
		_show_casts()
		_status.text = message
		_set_action("Cast", "green", false)
		await get_tree().create_timer(1.1).timeout
		if visible and not UIManager.is_closing(self) and casts_left <= 0 and state == State.IDLE:
			_set_state(State.DONE)
	else:
		_set_state(State.IDLE)
		_status.text = message      # keep the news of the last cast up
