extends CanvasLayer

# The in-game HUD. It frames the town rather than covering it:
#
#   (Lv) gold · wood · stone        ◐ season dial        people · mood · fame  (news)(gates)
#   active bonuses
#
#   event tags (festival / caravan / roads)
#                     ─── dock: Build · People … Menu ───
#
# Everything is built in code from UIKit. The tutorial highlights controls by
# name — GoldChip, ArrivalsButton and the dock's <Name>Button — so those names
# are part of the contract.

const CHIP_HEIGHT := 62.0
# Dock buttons that aren't there until UnlockManager says so.
const GATED: Array = ["ledger", "quests", "kitchen", "forage", "fish"]

var top_bar: HBoxContainer
var dock: HBoxContainer
var arrivals_button: Button
var news_button: Button

var _root: Control
var _left: Control
var _right: HBoxContainer
var _dial: KitDial
var _date: Label
var _chips: Dictionary = {}          # id -> {box, label, sub, value}
var _dock_buttons: Dictionary = {}   # id -> Button
var _dock_labels: Dictionary = {}    # id -> Label
var _badges: Dictionary = {}         # id -> PanelContainer
var _dock_tray: PanelContainer
var _dock_holder: Control
var _dock_tween: Tween
var _level_ring: Control
var _events: VBoxContainer
var _buffs: HBoxContainer
var _festival_button: Button
var _caravan_button: Button
var _place_bar: PanelContainer
var _place_holder: Control
var _place_label: Label
var _place_icon: TextureRect
var _place_thumb: TextureRect
var _place_button: Button
var _toast_layer: CanvasLayer
var _toast_holder: Control
var _toast_queue: Array = []
var _toast_active: bool = false
var _build_open := false
var _side_open := false

func _ready() -> void:
	_root = Control.new()
	_root.name = "Root"
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_root)
	_build_dial()
	_build_top_bar()
	_build_right()
	_build_dock()
	_build_events()
	_build_place_bar()
	_build_toast()
	get_viewport().size_changed.connect(_layout)

	EconomyManager.gold_changed.connect(func(_g): _update_gold())
	EconomyManager.pending_revenue_changed.connect(func(_p): _update_gold())
	EconomyManager.day_settled.connect(_on_day_settled)
	BuildingManager.income_tick.connect(func(_t): _update_gold(); _update_buffs())
	ResourceManager.resource_changed.connect(_on_resource_changed)
	CitizenManager.city_happiness_updated.connect(_update_mood)
	CitizenManager.citizen_arrived.connect(func(_n): _update_people())
	CitizenManager.citizen_arrived.connect(func(_n): _ask_mood())
	CitizenManager.citizen_assigned.connect(func(_n, _b): _ask_mood())
	CitizenManager.housing_updated.connect(_ask_mood)
	CitizenManager.arrival_queue_changed.connect(_update_badges)
	CaravanManager.deals_changed.connect(_update_events)
	EconomyManager.earnings_collected.connect(func(amount): _on_day_settled(0.0, 0.0, amount))
	BuildingManager.building_placed.connect(func(_b): _update_people(); _update_dock())
	BuildingManager.building_removed.connect(func(_b): _update_people(); _update_dock())
	BuildingManager.building_upgraded.connect(func(_b): _update_people())
	ProgressionManager.level_up.connect(func(l, _u): _update_level(); UIKit.pop(_level_ring, 1.3); _announce_level(l))
	UnlockManager.feature_unlocked.connect(func(_id): refresh_dock(); _update_events())
	ProgressionManager.xp_gained.connect(func(_a, _t): _update_level())
	ReputationManager.reputation_changed.connect(func(_r): _update_fame())
	TimeManager.new_day.connect(func(_d, _s, _y): _update_day())
	TimeManager.new_season.connect(func(_s, _y): _update_events())
	ForageManager.charges_changed.connect(func(_c): _update_badges())
	FishingManager.charges_changed.connect(func(_c): _update_badges())
	CookingManager.requests_changed.connect(_update_badges)
	NewsManager.unread_count_changed.connect(func(_c): _update_badges())
	RecipeManager.effects_changed.connect(_update_buffs)
	FestivalManager.festival_state_changed.connect(_update_events)
	CaravanManager.caravan_arrived.connect(func(_n, _d): _update_events())
	CaravanManager.caravan_restored.connect(_update_events)
	CaravanManager.caravan_departed.connect(_update_events)
	SignalBus.road_mode_started.connect(_on_road_mode)
	SignalBus.road_mode_ended.connect(_on_road_mode)
	SignalBus.open_build_menu.connect(func(): _build_open = true; _slide_dock())
	SignalBus.build_menu_closed.connect(func(): _build_open = false; _slide_dock())
	SignalBus.show_notification_timed.connect(func(m, d): _on_notification(m, d, true))
	SaveManager.game_loaded.connect(_refresh_all)
	SaveManager.saved.connect(_on_game_saved)
	TutorialManager.finished.connect(func():
		if _held_level > 0 and not SaveManager.at_title:
			var l := _held_level
			_held_level = 0
			if l == ProgressionManager.player_level:
				_announce_level.call_deferred(l))
	_watch_inspector.call_deferred()
	_refresh_all()
	_layout()

# The inspector is a tall side panel; on phones the dock steps aside for it.
func _watch_inspector() -> void:
	var insp := get_parent().get_node_or_null("BuildingInspector") as Control
	if insp:
		insp.visibility_changed.connect(func(): _side_open = insp.visible; _slide_dock())

# ── placement on screen ──────────────────────────────────────────────────────

func _layout() -> void:
	var ins: Vector4 = UIManager.safe_insets()
	_root.offset_left = ins.x
	_root.offset_top = ins.y
	_root.offset_right = -ins.z
	_root.offset_bottom = -ins.w * 0.5     # the home indicator only needs a sliver
	_fit_top_bar.call_deferred()

# Give up detail before giving up the row: sub-lines go first on tight screens.
func _fit_top_bar() -> void:
	if top_bar == null:
		return
	var w := _root.size.x
	var half := w / 2.0 - 84.0
	for id in _chips:
		if _chips[id].sub:
			_chips[id].sub.visible = true
	_chips.fame.box.visible = true
	for step in ["gold", "people", "fame"]:
		if _left.get_combined_minimum_size().x <= half and _right.get_combined_minimum_size().x <= half:
			break
		_chips[step].sub.visible = false
	if _right.get_combined_minimum_size().x > half:
		_chips.fame.box.visible = false

# ── top left: level + stores ─────────────────────────────────────────────────

func _build_top_bar() -> void:
	_left = UIKit.hbox(-22)
	_left.position = Vector2(8, 6)
	_root.add_child(_left)
	_level_ring = _build_level()
	top_bar = UIKit.hbox(0)
	top_bar.name = "TopBar"
	var plaque := UIKit.card("Plaque")
	plaque.mouse_filter = Control.MOUSE_FILTER_STOP
	plaque.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	plaque.add_child(top_bar)
	_left.add_child(plaque)
	_left.add_child(_level_ring)
	_left.move_child(_level_ring, 0)
	_level_ring.z_index = 1
	top_bar.add_child(UIKit.spacer(14, 1))
	_add_chip(top_bar, "gold", "gold", "GoldChip", true, _tap_gold)
	_add_pin(top_bar)
	_add_chip(top_bar, "wood", "wood", "WoodChip", false, func(): SignalBus.open_inventory_panel.emit())
	_add_pin(top_bar)
	_add_chip(top_bar, "stone", "stone", "StoneChip", false, func(): SignalBus.open_inventory_panel.emit())

	_buffs = UIKit.hbox(8)
	_buffs.position = Vector2(20, 92)
	_root.add_child(_buffs)

# Round level medallion with an XP ring.
func _build_level() -> Control:
	var b := UIKit.disc_button(null, "wood", _open_town_hall, 86)
	b.name = "LevelChip"
	b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	b.get_child(0).queue_free()
	var ring := Control.new()
	ring.name = "Ring"
	ring.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	ring.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ring.draw.connect(func():
		var c := ring.size / 2.0
		var f := clampf(ProgressionManager.current_xp / maxf(ProgressionManager.xp_to_next_level, 1.0), 0.0, 1.0)
		ring.draw_arc(c, 31.5, 0, TAU, 48, Color(0, 0, 0, 0.35), 5.0, true)
		if f > 0.01:
			ring.draw_arc(c, 31.5, -PI / 2.0, -PI / 2.0 + TAU * f, 48, Color("ffcf55"), 5.0, true))
	b.add_child(ring)
	var col := UIKit.vbox(-8, BoxContainer.ALIGNMENT_CENTER)
	col.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var cap := UIKit.centered(UIKit.label("LV", "HudSub"))
	cap.add_theme_font_size_override("font_size", 15)
	col.add_child(cap)
	var n := UIKit.centered(UIKit.label("1", "HudNum"))
	n.add_theme_font_size_override("font_size", 29)
	col.add_child(n)
	b.add_child(col)
	_chips["level"] = {"box": b, "label": n, "sub": null, "value": 0.0}
	return b

# A tappable reading inside a plaque: icon, value, optional second line.
func _add_chip(parent: Control, id: String, icon: String, node_name: String, two_lines: bool, on_tap: Callable) -> void:
	var box := PanelContainer.new()
	box.name = node_name
	box.theme_type_variation = "HudCell"
	var normal := StyleBoxEmpty.new()
	normal.content_margin_left = 7
	normal.content_margin_right = 9
	var hover := StyleBoxFlat.new()
	hover.bg_color = Color(1, 0.86, 0.55, 0.12)
	hover.set_corner_radius_all(10)
	hover.content_margin_left = 7
	hover.content_margin_right = 9
	box.add_theme_stylebox_override("panel", normal)
	box.custom_minimum_size = Vector2(0, CHIP_HEIGHT - 10)
	box.mouse_filter = Control.MOUSE_FILTER_STOP
	box.mouse_entered.connect(func(): box.add_theme_stylebox_override("panel", hover))
	box.mouse_exited.connect(func(): box.add_theme_stylebox_override("panel", normal))
	box.gui_input.connect(func(e: InputEvent):
		if e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT:
			AudioManager.play("click", 0.06, 30)
			UIKit.pop(box, 0.94)
			on_tap.call()
	)
	var row := UIKit.hbox(8)
	box.add_child(row)
	row.add_child(UIKit.icon_rect(icon, 40))
	var col := UIKit.vbox(-7, BoxContainer.ALIGNMENT_CENTER)
	row.add_child(col)
	var main := UIKit.label("", "HudNum")
	col.add_child(main)
	var sub: Label = null
	if two_lines:
		sub = UIKit.label("", "HudSub")
		col.add_child(sub)
	parent.add_child(box)
	_chips[id] = {"box": box, "label": main, "sub": sub, "value": NAN, "tween": null}

# The purse opens the Ledger, once there is one.
func _tap_gold() -> void:
	if UnlockManager.is_open("ledger"):
		UnlockManager.mark_used("ledger")
		refresh_dock()
		SignalBus.open_revenue_panel.emit()
	elif not _toast_active:
		SignalBus.show_notification_timed.emit("%s gold is held until payday. The Ledger opens at level %d." % [
			UIKit.num(EconomyManager.pending_revenue), int(UnlockManager.FEATURES["ledger"]["level"])], 2.4)

func _add_pin(parent: Control) -> Control:
	var line := ColorRect.new()
	line.color = Color(0.85, 0.65, 0.35, 0.35)
	line.custom_minimum_size = Vector2(2, 34)
	line.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(line)
	return line

func _open_town_hall() -> void:
	var th := BuildingManager.get_buildings_of_type("town_hall")
	if not th.is_empty():
		SignalBus.open_town_hall_panel.emit(th[0])

# ── top centre: the season dial ──────────────────────────────────────────────

func _build_dial() -> void:
	var holder := Control.new()
	holder.name = "DayChip"
	holder.anchor_left = 0.5
	holder.anchor_right = 0.5
	holder.offset_left = -78
	holder.offset_right = 78
	holder.offset_top = 6
	holder.offset_bottom = 132
	holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(holder)
	_dial = KitDial.new().setup(100)
	_dial.position = Vector2(28, 0)
	_dial.tooltip_text = "The season, day by day"
	_dial.gui_input.connect(func(e: InputEvent):
		if e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT:
			_open_town_hall())
	holder.add_child(_dial)
	var tag := UIKit.card("Plaque")
	tag.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tag.anchor_left = 0.5
	tag.anchor_right = 0.5
	tag.grow_horizontal = Control.GROW_DIRECTION_BOTH
	tag.offset_top = 90
	holder.add_child(tag)
	_date = UIKit.centered(UIKit.label("", "HudLabel"))
	_date.add_theme_font_size_override("font_size", 18)
	tag.add_child(_date)

# ── top right: the people, then news and the gates ───────────────────────────

func _build_right() -> void:
	_right = UIKit.hbox(8)
	_right.anchor_left = 1.0
	_right.anchor_right = 1.0
	_right.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_right.offset_right = -10
	_right.offset_top = 6
	_root.add_child(_right)
	var plaque := UIKit.card("Plaque")
	plaque.mouse_filter = Control.MOUSE_FILTER_STOP
	plaque.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_right.add_child(plaque)
	var row := UIKit.hbox(0)
	plaque.add_child(row)
	_add_chip(row, "people", "people", "PeopleChip", true, func(): SignalBus.open_citizen_panel.emit())
	_add_pin(row)
	_add_chip(row, "mood", "mood", "MoodChip", false, func(): SignalBus.open_citizen_panel.emit())
	var pin := _add_pin(row)
	_add_chip(row, "fame", "reputation", "FameChip", true, _open_town_hall)
	var fame: Control = _chips.fame.box          # hidden when there's no room, and its divider with it
	fame.visibility_changed.connect(func(): pin.visible = fame.visible)
	news_button = UIKit.disc_button(UIKit.icon("news"), "paper", func(): SignalBus.open_news_panel.emit(), 86)
	news_button.name = "NewsButton"
	news_button.tooltip_text = "Town news"
	arrivals_button = UIKit.disc_button(UIKit.portrait_by_index(1), "paper", func(): SignalBus.open_arrivals_panel.emit(), 86, 0.68)
	arrivals_button.name = "ArrivalsButton"
	arrivals_button.tooltip_text = "Travellers at the gates"
	_right.add_child(news_button)
	_right.add_child(arrivals_button)
	_badges["news"] = UIKit.attach_badge(news_button, Vector2(2, -2))
	_badges["arrivals"] = UIKit.attach_badge(arrivals_button, Vector2(2, -2))

# ── dock ─────────────────────────────────────────────────────────────────────

func _build_dock() -> void:
	_dock_holder = Control.new()
	_dock_holder.name = "DockHolder"
	_dock_holder.anchor_left = 0.5
	_dock_holder.anchor_right = 0.5
	_dock_holder.anchor_top = 1.0
	_dock_holder.anchor_bottom = 1.0
	_dock_holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_dock_holder)
	_dock_tray = UIKit.card("Tray")
	_dock_tray.mouse_filter = Control.MOUSE_FILTER_STOP
	_dock_tray.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_dock_tray.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_dock_tray.offset_bottom = -8
	_dock_tray.offset_top = -8
	_dock_holder.add_child(_dock_tray)
	dock = UIKit.hbox(2)
	dock.name = "Dock"
	_dock_tray.add_child(dock)
	_add_build_button()
	_add_dock_button("citizens", "CitizensButton", "citizens", "Citizens", func(): SignalBus.open_citizen_panel.emit())
	_add_dock_button("town", "TownButton", "town", "Town", _open_town_hall)
	_add_dock_button("ledger", "LedgerButton", "ledger", "Ledger", func(): SignalBus.open_revenue_panel.emit())
	_add_dock_button("quests", "QuestsButton", "quests", "Quests", func(): SignalBus.open_quest_panel.emit())
	_add_dock_button("kitchen", "KitchenButton", "kitchen", "Kitchen", func(): SignalBus.open_kitchen_panel.emit())
	_add_dock_button("forage", "ForageButton", "forage", "Forage", func(): SignalBus.open_forage_panel.emit())
	_add_dock_button("fish", "FishButton", "../icons/fish", "Fish", func(): SignalBus.open_fishing_panel.emit())
	_add_dock_button("bag", "BagButton", "bag", "Stores", func(): SignalBus.open_inventory_panel.emit())
	_add_dock_button("menu", "MenuButton", "settings", "Menu", _open_menu)
	for id in ["kitchen", "forage", "fish", "quests"]:
		_badges[id] = UIKit.attach_badge(_dock_buttons[id], Vector2(-2, -4))
	for id in GATED:
		_dock_buttons[id].visible = false
		_dock_buttons[id].pressed.connect(func(): UnlockManager.mark_used(id); _show_new(id, false))

# Build is the one thing a founder does most, so it stands proud of the tray.
func _add_build_button() -> void:
	var b := UIKit.disc_button(UIKit.icon("build"), "gold", func(): SignalBus.open_build_menu.emit(), 118, 0.58)
	b.name = "BuildButton"
	b.tooltip_text = "Build"
	var slot := Control.new()
	slot.custom_minimum_size = Vector2(122, 88)
	slot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.position = Vector2(0, -32)
	b.size = Vector2(118, 118)
	slot.add_child(b)
	var tag := UIKit.centered(UIKit.label("Build", "HudLabel"))
	tag.add_theme_font_size_override("font_size", 19)
	tag.add_theme_color_override("font_outline_color", Color("2a170a"))
	tag.add_theme_constant_override("outline_size", 9)
	tag.position = Vector2(0, 62)
	tag.size = Vector2(118, 26)
	slot.add_child(tag)
	dock.add_child(slot)
	_dock_buttons["build"] = b

func _add_dock_button(id: String, node_name: String, icon: String, text: String, on_press: Callable) -> void:
	var b := KitButton.new()
	b.name = node_name
	b.theme_type_variation = "Ghost"
	b.custom_minimum_size = Vector2(92, 88)
	b.tooltip_text = text
	b.squash = 0.88
	var col := UIKit.vbox(-1, BoxContainer.ALIGNMENT_CENTER)
	col.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	b.add_child(col)
	col.add_child(UIKit.icon_rect(icon, 58))
	var l := UIKit.centered(UIKit.label(text, "HudLabel"))
	col.add_child(l)
	b.pressed.connect(on_press)
	b.mouse_entered.connect(func(): if not b.button_pressed: b.scale = Vector2(1.05, 1.05))
	b.mouse_exited.connect(func(): b.scale = Vector2.ONE)
	dock.add_child(b)
	_dock_buttons[id] = b
	_dock_labels[id] = l

# The dock drops out of the way while the build drawer or (on small screens)
# the inspector is open.
func _slide_dock() -> void:
	var away := _build_open or (_side_open and _root.size.x < 1750.0)
	if _dock_tween:
		_dock_tween.kill()
	if not away:
		dock.visible = true
		_dock_tray.visible = true
	_dock_tween = create_tween().set_parallel(true)
	_dock_tween.tween_property(_dock_holder, "position:y", _root.size.y + (190.0 if away else 0.0), 0.22) \
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN if away else Tween.EASE_OUT)
	# With room to spare it just moves over, to the middle of what's left.
	_dock_tween.tween_property(_dock_holder, "position:x", _root.size.x / 2.0 - (275.0 if _side_open and not away else 0.0), 0.22) \
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_dock_tween.tween_property(_events, "modulate:a", 0.0 if _build_open else 1.0, 0.15)
	# Faded isn't gone: a hidden tag must not catch taps meant for the drawer.
	_events.visible = true
	if _build_open:
		_dock_tween.tween_callback(func(): _events.visible = false).set_delay(0.15)
	for b: Button in [_festival_button, _caravan_button]:
		b.mouse_filter = Control.MOUSE_FILTER_IGNORE if _build_open else Control.MOUSE_FILTER_STOP
	if away:
		_dock_tween.chain().tween_callback(func(): dock.visible = false; _dock_tray.visible = false)

func _open_menu() -> void:
	var menu = get_parent().get_node_or_null("EscapeMenu")
	if menu and menu.has_method("_open"):
		menu._open()

# ── event tags (above the dock, left) ───────────────────────────────────────

func _build_events() -> void:
	_events = UIKit.vbox(8)
	_events.anchor_top = 1.0
	_events.anchor_bottom = 1.0
	_events.offset_left = 12.0
	_events.offset_bottom = -140.0
	_events.offset_top = -140.0
	_events.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_root.add_child(_events)
	_festival_button = _event_button("violet", "festival", func(): SignalBus.open_festival_panel.emit())
	_caravan_button = _event_button("blue", "caravan", func(): SignalBus.open_caravan_panel.emit())

func _event_button(role: String, icon: String, on_press: Callable) -> Button:
	var b := UIKit.button("", role, on_press, icon, Vector2(0, 74))
	b.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	b.add_theme_constant_override("icon_max_width", 42)
	b.add_theme_font_size_override("font_size", 21)
	b.visible = false
	_events.add_child(b)
	return b

func _update_events() -> void:
	_festival_button.visible = FestivalManager.is_available() and UnlockManager.is_open("festival")
	if _festival_button.visible:
		_festival_button.text = UIKit.clean(FestivalManager.current_festival_name())
	_caravan_button.visible = CaravanManager.active
	if CaravanManager.active:
		_caravan_button.text = "Caravan · %s left" % UIKit.plural(CaravanManager.days_left, "day")

# ── placement bar: what you're placing + Cancel / Place ─────────────────────

func _build_place_bar() -> void:
	_place_holder = Control.new()
	_place_holder.anchor_left = 0.5
	_place_holder.anchor_right = 0.5
	_place_holder.anchor_top = 1.0
	_place_holder.anchor_bottom = 1.0
	_place_holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_place_holder)
	_place_bar = UIKit.card("Tray")
	_place_bar.mouse_filter = Control.MOUSE_FILTER_STOP
	_place_bar.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_place_bar.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_place_bar.offset_top = -10
	_place_bar.offset_bottom = -10
	_place_bar.visible = false
	_place_holder.add_child(_place_bar)
	var row := UIKit.hbox(14)
	_place_bar.add_child(row)
	_place_thumb = UIKit.rect(null, 84)
	row.add_child(_place_thumb)
	var col := UIKit.vbox(0, BoxContainer.ALIGNMENT_CENTER)
	col.custom_minimum_size = Vector2(400, 0)
	_place_title = UIKit.label("", "LightTitle")
	_place_title.add_theme_font_size_override("font_size", 30)
	col.add_child(_place_title)
	var hint := UIKit.hbox(8)
	_place_icon = UIKit.glyph_rect("check", 20)
	hint.add_child(_place_icon)
	_place_label = UIKit.label("", "HudLabel", null, true)
	hint.add_child(_place_label)
	col.add_child(hint)
	row.add_child(col)
	_place_cancel = UIKit.button("Cancel", "wood", func():
		var bg = _build_grid()
		if bg:
			bg.cancel_placement()
	, "", Vector2(130, 84))
	row.add_child(_place_cancel)
	_place_button = UIKit.button("Place", "green", func():
		var bg = _build_grid()
		if bg and (bg.is_road_mode or bg.is_road_erase_mode):
			SignalBus.cancel_road_mode_requested.emit()
		elif bg:
			bg.confirm_placement()
	, "check", Vector2(190, 84))
	_place_button.add_theme_font_size_override("font_size", 27)
	row.add_child(_place_button)
	SignalBus.placement_changed.connect(_on_placement_changed)

func _build_grid() -> Node:
	return get_tree().get_root().get_node_or_null("Node2D/BuildGrid")

# Painting or removing roads uses the same bar, with a single Done button.
func _on_road_mode() -> void:
	var bg = _build_grid()
	var on: bool = bg != null and (bg.is_road_mode or bg.is_road_erase_mode)
	_road_mode = on
	if not on:
		_show_place_bar(false)
		return
	_place_title.text = "Clearing woodland" if bg.is_clear_mode else "Removing roads" if bg.is_road_erase_mode else "Laying roads"
	_place_thumb.visible = false
	_place_cancel.visible = false
	_place_button.text = "Done"
	(_place_button as KitButton).block("")
	_place_label.text = "Drag across the map. Use two fingers to move the view." if OS.has_feature("mobile") else "Drag across the map. Right-click to finish."
	_place_label.add_theme_color_override("font_color", UIKit.CREAM)
	_place_icon.texture = UIKit.glyph("info")
	_place_icon.modulate = UIKit.CREAM_GOLD
	_show_place_bar(true)

func _show_place_bar(on: bool) -> void:
	var was := _place_bar.visible
	_place_bar.visible = on
	if on and not was:
		_place_bar.modulate.a = 0.0
		_place_holder.position.y = _root.size.y + 120.0
		var tw := create_tween().set_parallel(true)
		tw.tween_property(_place_holder, "position:y", _root.size.y, 0.24).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		tw.tween_property(_place_bar, "modulate:a", 1.0, 0.12)

func _on_placement_changed(active: bool) -> void:
	if not active:
		_show_place_bar(false)
		return
	_road_mode = false
	_place_thumb.visible = true
	_place_cancel.visible = true
	_place_button.text = "Place"
	var bg = _build_grid()
	var id: String = bg.pending_building_id if bg else ""
	var data := DataManager.get_building(id)
	_place_decor = data.get("category", "") == "decor"
	_place_title.text = str(data.get("name", id))
	_place_thumb.texture = UIKit.building_thumb(id, bg.pending_sprite_path if bg else "")
	_update_place_hint()
	_show_place_bar(true)

var _place_title: Label
var _place_cancel: Button
var _road_mode := false
var _place_decor := false
var _place_hint_acc := 0.0

func _process(delta: float) -> void:
	if _place_bar == null or not _place_bar.visible or _road_mode:
		return
	_place_hint_acc += delta
	if _place_hint_acc >= 0.15:
		_place_hint_acc = 0.0
		_update_place_hint()

# The ghost is tinted amber when it isn't touching a road; say what that means.
func _update_place_hint() -> void:
	var bg = _build_grid()
	if bg == null:
		return
	var ok: bool = bg.can_place_here()
	var road: bool = _place_decor or bg._footprint_touches_road(bg.hover_cell, bg.building_size)
	var text := "A fine spot. Tap the map to move it."
	var col := UIKit.CREAM_GREEN
	var g := "check"
	if not ok:
		text = "It doesn't fit here. Tap open ground."
		col = UIKit.CREAM_RED
		g = "cross"
	elif not road:
		text = "No road here: workers will cross the grass, unhappily."
		col = UIKit.CREAM_GOLD
		g = "warn"
	_place_label.text = text
	_place_label.add_theme_color_override("font_color", col)
	_place_icon.texture = UIKit.glyph(g)
	_place_icon.modulate = col
	(_place_button as KitButton).block("" if ok else text)

# ── toast (urgent messages only; everything else goes to the news) ──────────

func _build_toast() -> void:
	_toast_layer = CanvasLayer.new()
	_toast_layer.layer = 128
	add_child(_toast_layer)
	_toast_holder = Control.new()
	_toast_holder.anchor_left = 0.5
	_toast_holder.anchor_right = 0.5
	_toast_holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_toast_layer.add_child(_toast_holder)

var _toast_msg := ""         # what is showing now
func _on_notification(message: String, duration: float, urgent: bool) -> void:
	if (_toast_active and message == _toast_msg) or _toast_queue.any(func(e): return e.get("msg", "") == message):
		return
	_toast_queue.append({"msg": message, "dur": duration, "urgent": urgent})
	if not _toast_active:
		_show_next_toast()

func _show_next_toast() -> void:
	if _toast_queue.is_empty():
		_toast_active = false
		return
	_toast_active = true
	var item: Dictionary = _toast_queue.pop_front()
	_toast_msg = str(item.get("msg", ""))
	var box := UIKit.card("Tray")
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.grow_horizontal = Control.GROW_DIRECTION_BOTH
	if item.has("level"):
		await _run_toast(box, _level_banner(int(item.level)), 4.5)
		_show_next_toast()
		return
	var row := UIKit.hbox(14)
	row.add_child(UIKit.glyph_rect("warn" if item.urgent else "info", 34, UIKit.CREAM_GOLD))
	var text := UIKit.label(UIKit.clean(str(item.msg)), "LightBody")
	# Wrap only when it's long; short toasts hug their text.
	var w: float = text.get_theme_font("font", "Label").get_string_size(text.text, HORIZONTAL_ALIGNMENT_LEFT, -1, 22).x
	var most := 1000.0 if UIManager.window_open() else 620.0
	if w > most:
		text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		text.custom_minimum_size = Vector2(most, 0)
	row.add_child(text)
	await _run_toast(box, row, float(item.dur))
	_show_next_toast()

func _run_toast(box: Control, content: Control, seconds: float) -> void:
	var over_window := UIManager.window_open()     # then it must not hide what's being read
	box.add_child(UIKit.margin(content, 6, 4))
	_toast_holder.add_child(box)
	box.modulate.a = 0.0
	var y0 := (6.0 if over_window else 150.0) + UIManager.safe_insets().y
	# Out of the way of whatever opens while it's up: at the top edge over a
	# window, just under the header on a trip
	var follow := func():
		var want := 96.0 if UIManager.window_open(true) else (6.0 if over_window or UIManager.window_open() else maxf(150.0, _coach_bottom()))
		_toast_holder.position.y = want - (6.0 if over_window else 150.0)
	follow.call()
	get_tree().process_frame.connect(follow)
	box.position.y = y0 - 46.0
	var tw := box.create_tween()
	tw.tween_property(box, "position:y", y0, 0.26).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.parallel().tween_property(box, "modulate:a", 1.0, 0.14)
	tw.tween_interval(seconds)
	tw.tween_property(box, "modulate:a", 0.0, 0.18)
	tw.parallel().tween_property(box, "position:y", y0 - 24.0, 0.18)
	await tw.finished
	get_tree().process_frame.disconnect(follow)
	box.queue_free()

# Messages sit under the opening's coach card, never on top of it.
func _coach_bottom() -> float:
	var coach := get_node_or_null("../../TutorialOverlay")
	if coach == null or not TutorialManager.active or not coach._card.is_visible_in_tree():
		return 0.0
	return coach._card.get_global_rect().end.y - UIManager.safe_insets().y + 10.0

# ── a new level: what has just opened ────────────────────────────────────────

# Lessons wait until every message on screen has been read.
func announcing() -> bool:
	return _toast_active

# During the opening the coach card is speaking; the news waits for it to finish.
var _held_level := 0
func _announce_level(level: int) -> void:
	if TutorialManager.active:
		_held_level = level
		return
	_toast_queue.push_front({"level": level})
	if not _toast_active:
		_show_next_toast()

# Two levels at once share one banner.
func _level_banner(level: int) -> Control:
	var from := level
	for t in _toast_queue.filter(func(e): return e.has("level")):
		from = mini(from, int(t.level))
		level = maxi(level, int(t.level))
	_toast_queue = _toast_queue.filter(func(e): return not e.has("level"))
	var col := UIKit.vbox(6)
	var top := UIKit.hbox(12, BoxContainer.ALIGNMENT_CENTER)
	top.add_child(UIKit.icon_rect("level", 40))
	top.add_child(UIKit.label("Level %d" % level, "LightTitle"))
	col.add_child(top)
	var news: Array = []
	for l in range(from, level + 1):
		news.append_array(ProgressionManager.unlocks_at(l))
	if news.is_empty():
		col.add_child(UIKit.centered(UIKit.label("Your town is growing.", "HudLabel")))
		return col
	var row := UIKit.hbox(20, BoxContainer.ALIGNMENT_CENTER)
	for u in news.slice(0, 4):
		var one := UIKit.hbox(8)
		one.add_child(UIKit.rect(UIKit.building_thumb(u["building"]) if u.has("building") else UIKit.icon(u["icon"]), 44))
		one.add_child(UIKit.label(u["name"] if u.get("needs", "") == "" else "%s, with a %s" % [u["name"], u["needs"]], "HudLabel"))
		row.add_child(one)
	if news.size() > 4:
		row.add_child(UIKit.label("and %d more" % (news.size() - 4), "HudSub"))
	col.add_child(row)
	return col

# ── values ───────────────────────────────────────────────────────────────────

func _refresh_all() -> void:
	_update_mood(CitizenManager.calculate_city_happiness())
	_update_gold()
	_on_resource_changed("wood", ResourceManager.get_amount("wood"))
	_on_resource_changed("stone", ResourceManager.get_amount("stone"))
	_update_people()
	_update_fame()
	_update_level()
	_update_day()
	_update_badges()
	_update_buffs()
	_update_dock(true)
	_update_events()
	call_deferred("_fit_top_bar")

static func short_number(v: float) -> String:
	return UIKit.num(v)

# Rolls a counter to its new value; small ticks just set it.
func _set_value(id: String, v: float) -> void:
	var c: Dictionary = _chips[id]
	var old: float = c.value
	c.value = v
	if c.get("tween"):
		c.tween.kill()
		c.tween = null
	if is_nan(old) or absf(v - old) < 3.0 or not is_inside_tree():
		c.label.text = UIKit.num(v)
		return
	c.tween = UIKit.count_up(c.label, old, v, 0.5)

func _update_gold() -> void:
	_set_value("gold", floorf(EconomyManager.gold))
	var p := KitLedger.projection(_happiness)      # the Ledger's "Profit a day"
	_chips["gold"].sub.text = "%s a day" % UIKit.signed(p.income - p.wages)
	_chips["gold"].box.tooltip_text = "%s held until payday, when wages are paid and the rest is yours." % UIKit.num(EconomyManager.pending_revenue)

# Someone moved in, found work or lost it: ask how the town feels, once per frame.
var _asking := false
func _ask_mood() -> void:
	if _asking:
		return
	_asking = true
	await get_tree().process_frame
	_asking = false
	CitizenManager.calculate_city_happiness()
	_update_gold()

func _on_resource_changed(resource_id: String, amount: float) -> void:
	if _chips.has(resource_id):
		_set_value(resource_id, floorf(amount))

func _update_people() -> void:
	_chips["people"].label.text = "%d/%d" % [CitizenManager.get_citizen_count(), BuildingManager.get_total_citizen_cap()]
	var homes := BuildingManager.get_available_housing_count()
	_chips["people"].sub.text = ("%s free" % UIKit.plural(homes, "bed")) if homes > 0 else "no free beds"
	_chips["people"].box.tooltip_text = "Citizens, out of the most your Town Hall can govern"

# Fed by CitizenManager.city_happiness_updated — never recalculate in here:
# recalculating emits that signal, which would call straight back in.
var _happiness := 100.0
func _update_mood(h: float) -> void:
	_happiness = h
	_chips["mood"].label.text = "%d%%" % roundi(h)
	(_chips["mood"].box.get_child(0).get_child(0) as TextureRect).texture = UIKit.icon(UIKit.mood(h))
	_chips["mood"].label.add_theme_color_override("font_color", UIKit.CREAM_GREEN if h >= 70 else (UIKit.CREAM_GOLD if h >= 40 else UIKit.CREAM_RED))
	_chips["mood"].box.tooltip_text = "City happiness: happy people work harder"

func _update_fame() -> void:
	_chips["fame"].label.text = UIKit.num(ReputationManager.reputation)
	_chips["fame"].sub.text = ReputationManager.get_title()
	_chips["fame"].box.tooltip_text = "Reputation: %s\nDemand to live here: %d / 100" % [ReputationManager.get_title(), roundi(CitizenManager.demand_score)]
	call_deferred("_fit_top_bar")

func _update_level() -> void:
	_chips["level"].label.text = str(ProgressionManager.player_level)
	_chips["level"].box.tooltip_text = "Level %d: %d / %d XP" % [ProgressionManager.player_level, int(ProgressionManager.current_xp), int(ProgressionManager.xp_to_next_level)]
	(_level_ring.get_node("Ring") as Control).queue_redraw()

func _update_day() -> void:
	_date.text = "%s %d · Year %d" % [TimeManager.get_season_name(), TimeManager.get_day_in_season(), TimeManager.current_year]

func _update_badges() -> void:
	_set_badge("news", NewsManager.get_unread_count())
	_set_badge("arrivals", CitizenManager.get_pending_count())
	if CitizenManager.get_pending_count() > 0:
		(arrivals_button.get_child(0) as TextureRect).texture = UIKit.portrait(CitizenManager.pending_arrivals[0])
	_set_badge("kitchen", CookingManager.requests.size())
	_set_badge("forage", ForageManager.charges)
	_set_badge("fish", FishingManager.charges)
	_set_badge("quests", QuestManager.active_quests.size())

func _set_badge(id: String, n: int) -> void:
	if id in GATED and _dock_buttons[id].has_node("NewTag"):
		n = 0          # one tag at a time
	UIKit.set_badge(_badges[id], n)

func refresh_dock() -> void:
	_update_dock()

# Shows what has opened. quiet: a town just loaded has nothing new to slide in.
func _update_dock(quiet: bool = false) -> void:
	for id in GATED:
		var b: Button = _dock_buttons[id]
		var on := UnlockManager.is_open(id)
		if on and not b.visible:
			b.visible = true
			if not quiet and is_inside_tree():
				_slide_in(b)
		elif not on:
			b.visible = false
		_show_new(id, on and UnlockManager.is_new(id))

# The dock makes room, and the newcomer rises into it.
func _slide_in(b: Button) -> void:
	b.custom_minimum_size.x = 0.0
	b.clip_contents = true
	b.modulate.a = 0.0
	var tw := b.create_tween()
	tw.tween_interval(0.25)
	tw.tween_property(b, "custom_minimum_size:x", 92.0, 0.35).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.tween_callback(func(): b.clip_contents = false)
	tw.tween_property(b, "modulate:a", 1.0, 0.2)
	tw.parallel().tween_callback(func(): UIKit.pop(b, 1.18); AudioManager.play("sparkle", 0.0, 0))

# A soft glow and a "New" tag until it has been opened once.
func _show_new(id: String, on: bool) -> void:
	var b: Button = _dock_buttons[id]
	var tag: Control = b.get_node_or_null("NewTag")
	if on == (tag != null):
		return
	if not on:
		for n in ["NewTag", "NewGlow"]:
			var c := b.get_node(n)
			b.remove_child(c)
			c.queue_free()
		_update_badges()
		return
	var glow := UIKit.rect(UIKit.tex("glow"), 0, Color(1.0, 0.82, 0.38, 0.55))
	glow.name = "NewGlow"
	glow.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	glow.offset_left = -14; glow.offset_right = 14; glow.offset_top = -20; glow.offset_bottom = 6
	glow.show_behind_parent = true
	b.add_child(glow)
	var tw := glow.create_tween().set_loops()
	tw.tween_property(glow, "modulate:a", 0.95, 0.9).set_trans(Tween.TRANS_SINE)
	tw.tween_property(glow, "modulate:a", 0.45, 0.9).set_trans(Tween.TRANS_SINE)
	var plate := UIKit.badge("New")
	plate.name = "NewTag"
	plate.anchor_left = 0.5; plate.anchor_right = 0.5
	plate.grow_horizontal = Control.GROW_DIRECTION_BOTH
	plate.offset_top = -14
	b.add_child(plate)
	_update_badges()

# Active bonuses as small tags with the days they have left.
var _buff_key := ""
func _update_buffs() -> void:
	var parts: Array = []
	for e in RecipeManager.active_effects:
		var days = float(e["remaining"]) / TimeManager.DAY_LENGTH_SECONDS
		parts.append([str(e.get("name", "Bonus")), ("%.1fd" % days) if days >= 0.1 else ("%ds" % int(e["remaining"])), RecipeManager.describe_effect(e["effect"])])
	var key := str(parts)
	if key == _buff_key:
		return
	_buff_key = key
	UIKit.clear(_buffs)
	for i in mini(parts.size(), 3):
		var c := UIKit.chip("sparkle", "%s · %s" % [parts[i][0], parts[i][1]], "violet", parts[i][2])
		_buffs.add_child(c)
	if parts.size() > 3:
		_buffs.add_child(UIKit.chip("", "+%d" % (parts.size() - 3), "violet"))

# Payday: the day's coins stream up out of the town into the purse.
func _on_day_settled(_revenue: float, _wages: float, payout: float) -> void:
	if payout < 1.0:
		return
	var box: Control = _chips["gold"].box
	var to := box.global_position + Vector2(27, box.size.y / 2.0)
	var from := _root.size * Vector2(0.5, 0.55)
	UIKit.fly(_root, from, to, "gold", clampi(4 + int(payout / 60.0), 5, 12), func(): UIKit.pop(box, 1.10))
	var pop := UIKit.label("+%s" % UIKit.num(payout), "HudNum", UIKit.CREAM_GOLD)
	pop.add_theme_font_size_override("font_size", 34)
	pop.add_theme_color_override("font_outline_color", Color("2a170a"))
	pop.add_theme_constant_override("outline_size", 12)
	_root.add_child(pop)
	pop.global_position = box.global_position + Vector2(20, box.size.y + 8)
	pop.modulate.a = 0.0
	var tw := pop.create_tween()
	tw.tween_interval(0.6)
	tw.tween_property(pop, "modulate:a", 1.0, 0.12)
	tw.parallel().tween_property(pop, "position:y", pop.position.y + 26.0, 0.9).set_trans(Tween.TRANS_QUART).set_ease(Tween.EASE_OUT)
	tw.tween_property(pop, "modulate:a", 0.0, 0.5)
	tw.tween_callback(pop.queue_free)

# Saves (manual, auto, background) flash the Menu button's label.
var _save_flash_id: int = 0
func _on_game_saved(_slot: int, is_autosave: bool) -> void:
	_save_flash_id += 1
	var my_id := _save_flash_id
	var l: Label = _dock_labels["menu"]
	l.text = "Saved"
	l.add_theme_color_override("font_color", UIKit.CREAM_GREEN)
	await get_tree().create_timer(1.2 if is_autosave else 1.8).timeout
	if my_id == _save_flash_id:
		l.text = "Menu"
		l.remove_theme_color_override("font_color")
