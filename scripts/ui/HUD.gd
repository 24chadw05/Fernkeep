extends CanvasLayer

# The in-game HUD, laid out for a phone held sideways (and scaling up to
# tablets and desktops):
#
#   ┌ top bar: gold · wood · stone · people · mood · fame · level · day ┐  [news][arrivals]
#   │ active bonuses (when any)                                          │
#   │                                                                    │
#   │ event chips (festival / caravan / cancel road)                     │
#   └──────── dock: Build Citizens Town Ledger Quests Kitchen … Menu ────┘
#
# Everything is built in code from a handful of helpers so it stays consistent.
# The tutorial highlights controls by path: CanvasLayer/HUD/Dock/<Name>Button
# and CanvasLayer/HUD/TopBar/GoldChip.

const INK := Color(0.227, 0.157, 0.094)
const PARCHMENT := Color(0.925, 0.858, 0.702)
const PARCHMENT_DARK := Color(0.851, 0.749, 0.545)
const GREEN := Color(0.15, 0.45, 0.12)
const RED := Color(0.72, 0.13, 0.1)
const MUTED := Color(0.42, 0.33, 0.22)
const ICONS := "res://assets/ui/icons/"

const DOCK_BUTTON := Vector2(108, 108)
const CHIP_HEIGHT := 64.0

var top_bar: HBoxContainer
var dock: HBoxContainer
var _chips: Dictionary = {}          # id -> {"label": Label, "sub": Label, "box": PanelContainer}
var _dock_buttons: Dictionary = {}   # id -> Button
var _badges: Dictionary = {}         # id -> Label (count badge on a dock button)
var _events: VBoxContainer
var _buffs_label: Label
var _festival_button: Button
var _caravan_button: Button
var _cancel_road_button: Button
var _place_bar: PanelContainer
var _place_label: Label
var _place_button: Button
var _toast_panel: PanelContainer
var _toast_label: Label
var _toast_queue: Array = []
var _toast_active: bool = false
var arrivals_button: Button
var news_button: Button

func _ready() -> void:
	_build_top_bar()
	_build_corner_buttons()
	_build_dock()
	_build_events()
	_build_toast()
	_build_place_bar()
	get_viewport().size_changed.connect(_fit_top_bar)

	EconomyManager.gold_changed.connect(func(_g): _update_gold())
	EconomyManager.pending_revenue_changed.connect(func(_p): _update_gold())
	EconomyManager.day_settled.connect(_on_day_settled)
	BuildingManager.income_tick.connect(func(_t): _update_gold(); _update_buffs())
	ResourceManager.resource_changed.connect(_on_resource_changed)
	CitizenManager.city_happiness_updated.connect(_update_mood)
	CitizenManager.citizen_arrived.connect(func(_n): _update_people())
	CitizenManager.arrival_queue_changed.connect(_update_badges)
	BuildingManager.building_placed.connect(func(_b): _update_people(); _update_dock())
	BuildingManager.building_removed.connect(func(_b): _update_people(); _update_dock())
	BuildingManager.building_upgraded.connect(func(_b): _update_people())
	ProgressionManager.level_up.connect(func(_l, _u): _update_level())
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
	CaravanManager.caravan_departed.connect(_update_events)
	SignalBus.road_mode_started.connect(_update_events)
	SignalBus.road_mode_ended.connect(_update_events)
	SignalBus.open_build_menu.connect(func(): dock.visible = false)
	SignalBus.build_menu_closed.connect(func(): dock.visible = true)
	SignalBus.show_notification_timed.connect(func(m, d): _on_notification(m, d, RED))
	SaveManager.game_loaded.connect(_refresh_all)
	SaveManager.saved.connect(_on_game_saved)
	_refresh_all()

# ── building blocks ──────────────────────────────────────────────────────────

static func panel_style(bg: Color = PARCHMENT, radius: int = 14, border: int = 3) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = INK
	sb.set_border_width_all(border)
	sb.set_corner_radius_all(radius)
	sb.content_margin_left = 12
	sb.content_margin_right = 12
	sb.content_margin_top = 6
	sb.content_margin_bottom = 6
	sb.shadow_color = Color(0, 0, 0, 0.25)
	sb.shadow_size = 4
	sb.shadow_offset = Vector2(0, 3)
	return sb

func _label(text: String, size: int, color: Color = INK) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l

func _icon(path: String, px: float) -> TextureRect:
	var t := TextureRect.new()
	t.texture = load(path)
	t.custom_minimum_size = Vector2(px, px)
	t.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	t.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	t.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return t

# ── top bar ──────────────────────────────────────────────────────────────────

func _build_top_bar() -> void:
	top_bar = HBoxContainer.new()
	top_bar.name = "TopBar"
	top_bar.add_theme_constant_override("separation", 8)
	top_bar.position = Vector2(12, 12)
	add_child(top_bar)
	_add_chip("gold", "stat_gold", "GoldChip", true, func(): SignalBus.open_revenue_panel.emit())
	_add_chip("wood", "stat_wood", "WoodChip", false, func(): SignalBus.open_inventory_panel.emit())
	_add_chip("stone", "stat_stone", "StoneChip", false, func(): SignalBus.open_inventory_panel.emit())
	_add_chip("people", "stat_people", "PeopleChip", true, func(): SignalBus.open_citizen_panel.emit())
	_add_chip("mood", "stat_happy", "MoodChip", false, func(): SignalBus.open_citizen_panel.emit())
	_add_chip("fame", "stat_star", "FameChip", true, _open_town_hall)
	_add_chip("level", "stat_star", "LevelChip", true, _open_town_hall)
	_add_chip("day", "stat_sun", "DayChip", true, _open_town_hall)
	_chips["level"].box.get_child(0).get_child(0).visible = false   # level shows a number, not a star
	_buffs_label = _label("", 20, Color(0.35, 0.25, 0.5))
	_buffs_label.position = Vector2(16, 12 + CHIP_HEIGHT + 6)
	_buffs_label.mouse_filter = Control.MOUSE_FILTER_PASS
	add_child(_buffs_label)

# A chip: [icon] main value, with an optional small second line. Tapping it
# opens the panel that explains that number.
func _add_chip(id: String, icon: String, node_name: String, two_lines: bool, on_tap: Callable) -> void:
	var box := PanelContainer.new()
	box.name = node_name
	box.add_theme_stylebox_override("panel", panel_style(PARCHMENT, 12, 3))
	box.custom_minimum_size = Vector2(0, CHIP_HEIGHT)
	box.mouse_filter = Control.MOUSE_FILTER_STOP
	box.gui_input.connect(func(e: InputEvent):
		if e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT:
			AudioManager.play("click", 0.06, 30)
			on_tap.call()
	)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(row)
	row.add_child(_icon(ICONS + icon + ".png", 36))
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", -6)
	col.alignment = BoxContainer.ALIGNMENT_CENTER
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(col)
	var main := _label("", 26)
	col.add_child(main)
	var sub: Label = null
	if two_lines:
		sub = _label("", 16, MUTED)
		col.add_child(sub)
	top_bar.add_child(box)
	_chips[id] = {"box": box, "label": main, "sub": sub}

func _open_town_hall() -> void:
	var th := BuildingManager.get_buildings_of_type("town_hall")
	if not th.is_empty():
		SignalBus.open_town_hall_panel.emit(th[0])

# Round news & arrivals buttons in the top-right corner, with count badges.
func _build_corner_buttons() -> void:
	var corner := HBoxContainer.new()
	corner.add_theme_constant_override("separation", 10)
	corner.anchor_left = 1.0
	corner.anchor_right = 1.0
	corner.offset_left = -200.0
	corner.offset_right = -12.0
	corner.offset_top = 10.0
	corner.alignment = BoxContainer.ALIGNMENT_END
	add_child(corner)
	news_button = _round_button("NewsButton", "res://assets/ui/newspaper.png", "City news",
		func(): SignalBus.open_news_panel.emit())
	arrivals_button = _round_button("ArrivalsButton", "res://assets/sprites/villager_1.png", "Arrivals at the gates",
		func(): SignalBus.open_arrivals_panel.emit())
	corner.add_child(news_button)
	corner.add_child(arrivals_button)
	_badges["news"] = _add_badge(news_button)
	_badges["arrivals"] = _add_badge(arrivals_button)

func _round_button(node_name: String, tex: String, tip: String, on_press: Callable) -> Button:
	var b := Button.new()
	b.name = node_name
	b.custom_minimum_size = Vector2(84, 84)
	b.tooltip_text = tip
	for state in ["normal", "hover", "pressed", "focus"]:
		var bg := PARCHMENT if state != "pressed" else PARCHMENT_DARK
		if state == "hover":
			bg = Color(0.965, 0.918, 0.77)
		b.add_theme_stylebox_override(state, panel_style(bg, 42, 3))
	var ic := _icon(tex, 56)
	ic.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	ic.position -= Vector2(28, 28)
	b.add_child(ic)
	b.pressed.connect(on_press)
	return b

func _add_badge(parent: Control) -> Label:
	var badge := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.72, 0.13, 0.1)
	sb.set_corner_radius_all(16)
	sb.set_border_width_all(2)
	sb.border_color = Color(0.97, 0.94, 0.85)
	sb.content_margin_left = 7
	sb.content_margin_right = 7
	badge.add_theme_stylebox_override("panel", sb)
	badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	badge.anchor_left = 1.0
	badge.anchor_right = 1.0
	badge.offset_left = -34.0
	badge.offset_top = -6.0
	var l := _label("0", 20, Color(0.97, 0.94, 0.85))
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	badge.add_child(l)
	parent.add_child(badge)
	badge.visible = false
	return l

func _set_badge(id: String, n: int) -> void:
	var l: Label = _badges.get(id)
	if l == null:
		return
	l.text = str(n) if n < 100 else "99+"
	l.get_parent().visible = n > 0

# ── dock ─────────────────────────────────────────────────────────────────────

func _build_dock() -> void:
	var holder := CenterContainer.new()
	holder.name = "DockHolder"
	holder.anchor_top = 1.0
	holder.anchor_bottom = 1.0
	holder.anchor_right = 1.0
	holder.offset_top = -(DOCK_BUTTON.y + 30.0)
	holder.offset_bottom = -10.0
	holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(holder)
	var bg := PanelContainer.new()
	bg.add_theme_stylebox_override("panel", panel_style(PARCHMENT, 20, 3))
	holder.add_child(bg)
	dock = HBoxContainer.new()
	dock.name = "Dock"
	dock.add_theme_constant_override("separation", 6)
	bg.add_child(dock)
	# dock visibility follows the build menu; hide the backdrop with it
	dock.visibility_changed.connect(func(): bg.visible = dock.visible)
	_add_dock_button("build", "BuildButton", "build", "Build", func(): SignalBus.open_build_menu.emit())
	_add_dock_button("citizens", "CitizensButton", "citizens", "People", func(): SignalBus.open_citizen_panel.emit())
	_add_dock_button("town", "TownButton", "town", "Town", _open_town_hall)
	_add_dock_button("ledger", "LedgerButton", "revenue", "Ledger", func(): SignalBus.open_revenue_panel.emit())
	_add_dock_button("quests", "QuestsButton", "quests", "Quests", func(): SignalBus.open_quest_panel.emit())
	_add_dock_button("kitchen", "KitchenButton", "../cooking_pot", "Kitchen", func(): SignalBus.open_kitchen_panel.emit())
	_add_dock_button("forage", "ForageButton", "forage", "Forage", func(): SignalBus.open_forage_panel.emit())
	_add_dock_button("fish", "FishButton", "fish", "Fish", func(): SignalBus.open_fishing_panel.emit())
	_add_dock_button("bag", "BagButton", "../../items/backpack", "Bag", func(): SignalBus.open_inventory_panel.emit())
	_add_dock_button("menu", "MenuButton", "menu", "Menu", _open_menu)
	# Dock reads: Build | People Town Ledger Quests | Kitchen Forage Fish | Bag Menu
	_badges["kitchen"] = _add_badge(_dock_buttons["kitchen"])
	_badges["forage"] = _add_badge(_dock_buttons["forage"])
	_badges["fish"] = _add_badge(_dock_buttons["fish"])
	_badges["quests"] = _add_badge(_dock_buttons["quests"])

func _add_dock_button(id: String, node_name: String, icon: String, text: String, on_press: Callable) -> void:
	var b := Button.new()
	b.name = node_name
	b.custom_minimum_size = DOCK_BUTTON
	b.tooltip_text = text
	b.add_theme_stylebox_override("normal", StyleBoxEmpty.new())
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	var hover := panel_style(Color(0.965, 0.918, 0.77), 14, 0)
	hover.shadow_size = 0
	b.add_theme_stylebox_override("hover", hover)
	var pressed := panel_style(PARCHMENT_DARK, 14, 0)
	pressed.shadow_size = 0
	b.add_theme_stylebox_override("pressed", pressed)
	var col := VBoxContainer.new()
	col.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	col.alignment = BoxContainer.ALIGNMENT_CENTER
	col.add_theme_constant_override("separation", 0)
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(col)
	var ic := _icon(ICONS + icon + ".png", 64)
	ic.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	col.add_child(ic)
	var l := _label(text, 20)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(l)
	b.pressed.connect(on_press)
	b.pressed.connect(func():
		var tw := ic.create_tween()
		tw.tween_property(ic, "scale", Vector2(0.86, 0.86), 0.05)
		tw.tween_property(ic, "scale", Vector2.ONE, 0.18).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	)
	b.mouse_entered.connect(func(): ic.scale = Vector2(1.08, 1.08))
	b.mouse_exited.connect(func(): ic.scale = Vector2.ONE)
	ic.pivot_offset = Vector2(32, 32)
	dock.add_child(b)
	_dock_buttons[id] = b

func _open_menu() -> void:
	var menu = get_parent().get_node_or_null("EscapeMenu")
	if menu and menu.has_method("_open"):
		menu._open()

# ── event chips (above the dock, left) ──────────────────────────────────────

func _build_events() -> void:
	_events = VBoxContainer.new()
	_events.anchor_top = 1.0
	_events.anchor_bottom = 1.0
	_events.offset_left = 12.0
	_events.offset_bottom = -(DOCK_BUTTON.y + 40.0)
	_events.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_events.add_theme_constant_override("separation", 8)
	add_child(_events)
	_festival_button = _event_button(func(): SignalBus.open_festival_panel.emit())
	_caravan_button = _event_button(func(): SignalBus.open_caravan_panel.emit())
	_cancel_road_button = _event_button(func(): SignalBus.cancel_road_mode_requested.emit())
	_cancel_road_button.text = "✕  Stop building roads"
	_cancel_road_button.add_theme_color_override("font_color", RED)

func _event_button(on_press: Callable) -> Button:
	var b := Button.new()
	b.custom_minimum_size = Vector2(0, 72)
	b.add_theme_font_size_override("font_size", 24)
	b.add_theme_stylebox_override("normal", panel_style(PARCHMENT, 14, 3))
	b.add_theme_stylebox_override("hover", panel_style(Color(0.965, 0.918, 0.77), 14, 3))
	b.add_theme_stylebox_override("pressed", panel_style(PARCHMENT_DARK, 14, 3))
	b.pressed.connect(on_press)
	b.visible = false
	_events.add_child(b)
	return b

func _update_events() -> void:
	_festival_button.visible = FestivalManager.is_available()
	if _festival_button.visible:
		_festival_button.text = "🎉  %s" % FestivalManager.current_festival_name()
	_caravan_button.visible = CaravanManager.active
	if CaravanManager.active:
		_caravan_button.text = "🐫  Caravan in town (%dd)" % CaravanManager.days_left
	var road_mode := false
	var bg = get_tree().get_root().get_node_or_null("Node2D/BuildGrid")
	if bg:
		road_mode = bg.is_road_mode or bg.is_road_erase_mode
	_cancel_road_button.visible = road_mode

# ── placement bar: "tap to choose a spot" + Place / Cancel ──────────────────

func _build_place_bar() -> void:
	var holder := CenterContainer.new()
	holder.anchor_right = 1.0
	holder.offset_top = 12.0 + CHIP_HEIGHT + 12.0
	holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(holder)
	_place_bar = PanelContainer.new()
	_place_bar.add_theme_stylebox_override("panel", panel_style(PARCHMENT, 16, 3))
	_place_bar.visible = false
	holder.add_child(_place_bar)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 14)
	_place_bar.add_child(row)
	_place_label = _label("", 24)
	_place_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(_place_label)
	var cancel := Button.new()
	cancel.text = "✕"
	cancel.custom_minimum_size = Vector2(84, 76)
	cancel.add_theme_font_size_override("font_size", 30)
	cancel.pressed.connect(func():
		var bg = _build_grid()
		if bg:
			bg.cancel_placement()
	)
	row.add_child(cancel)
	_place_button = Button.new()
	_place_button.text = "✓  Place"
	_place_button.custom_minimum_size = Vector2(200, 76)
	_place_button.add_theme_font_size_override("font_size", 30)
	_place_button.add_theme_color_override("font_color", GREEN)
	_place_button.pressed.connect(func():
		var bg = _build_grid()
		if bg:
			bg.confirm_placement()
	)
	row.add_child(_place_button)
	SignalBus.placement_changed.connect(_on_placement_changed)

func _build_grid() -> Node:
	return get_tree().get_root().get_node_or_null("Node2D/BuildGrid")

func _on_placement_changed(active: bool) -> void:
	_place_bar.visible = active
	if not active:
		return
	var bg = _build_grid()
	var id: String = bg.pending_building_id if bg else ""
	_place_name = str(DataManager.get_building(id).get("name", id))
	_place_decor = DataManager.get_building(id).get("category", "") == "decor"
	_update_place_hint()

var _place_name := ""
var _place_decor := false
var _place_hint_acc := 0.0

func _process(delta: float) -> void:
	if _place_bar == null or not _place_bar.visible:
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
	if not ok:
		_place_label.text = "The %s doesn't fit here" % _place_name
		_place_label.add_theme_color_override("font_color", RED)
	elif not road:
		_place_label.text = "No road here yet: workers will cross the grass (unhappy) and wear a path"
		_place_label.add_theme_color_override("font_color", Color(0.62, 0.38, 0.08))
	else:
		_place_label.text = "Tap the map to place the %s" % _place_name
		_place_label.add_theme_color_override("font_color", INK)

# ── toast (urgent messages only; everything else goes to the news) ──────────

func _build_toast() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 128
	add_child(layer)
	var holder := CenterContainer.new()
	holder.anchor_top = 1.0
	holder.anchor_bottom = 1.0
	holder.anchor_right = 1.0
	holder.offset_top = -(DOCK_BUTTON.y + 140.0)
	holder.offset_bottom = -(DOCK_BUTTON.y + 40.0)
	holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(holder)
	_toast_panel = PanelContainer.new()
	_toast_panel.add_theme_stylebox_override("panel", panel_style(PARCHMENT, 16, 3))
	_toast_panel.custom_minimum_size = Vector2(500, 0)
	_toast_panel.visible = false
	_toast_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	holder.add_child(_toast_panel)
	_toast_label = _label("", 24)
	_toast_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_toast_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_toast_label.custom_minimum_size = Vector2(500, 0)
	_toast_panel.add_child(_toast_label)

func _on_notification(message: String, duration: float, color: Color) -> void:
	_toast_queue.append({"msg": message, "dur": duration, "color": color})
	if not _toast_active:
		_show_next_toast()

func _show_next_toast() -> void:
	if _toast_queue.is_empty():
		_toast_active = false
		return
	_toast_active = true
	var item: Dictionary = _toast_queue.pop_front()
	_toast_label.text = str(item["msg"])
	_toast_label.add_theme_color_override("font_color", item.get("color", INK))
	_toast_panel.visible = true
	_toast_panel.modulate.a = 0.0
	create_tween().tween_property(_toast_panel, "modulate:a", 1.0, 0.15)
	await get_tree().create_timer(float(item["dur"])).timeout
	var tw := create_tween()
	tw.tween_property(_toast_panel, "modulate:a", 0.0, 0.2)
	await tw.finished
	_toast_panel.visible = false
	_show_next_toast()

# ── values ───────────────────────────────────────────────────────────────────

const _DROP_ORDER: Array = ["level", "fame", "day"]
func _fit_top_bar() -> void:
	if top_bar == null:
		return
	for id in _DROP_ORDER:
		_chips[id].box.visible = true
	var avail := get_viewport().get_visible_rect().size.x - 12.0 - 200.0
	for id in _DROP_ORDER:
		if top_bar.get_combined_minimum_size().x <= avail:
			break
		_chips[id].box.visible = false

func _refresh_all() -> void:
	_update_gold()
	_on_resource_changed("wood", ResourceManager.get_amount("wood"))
	_on_resource_changed("stone", ResourceManager.get_amount("stone"))
	_update_people()
	_update_mood(CitizenManager.calculate_city_happiness())
	_update_fame()
	_update_level()
	_update_day()
	_update_badges()
	_update_buffs()
	_update_dock()
	_update_events()
	call_deferred("_fit_top_bar")

static func short_number(v: float) -> String:
	var a := absf(v)
	if a >= 1000000.0:
		return "%.1fM" % (v / 1000000.0)
	if a >= 10000.0:
		return "%.0fk" % (v / 1000.0)
	if a >= 1000.0:
		return "%.1fk" % (v / 1000.0)
	return "%d" % int(v)

func _update_gold() -> void:
	_chips["gold"].label.text = short_number(EconomyManager.gold)
	var ipm := 0.0
	for b in BuildingManager.placed_buildings:
		if b.is_active:
			ipm += BuildingManager.get_live_income_per_minute(b)
	ipm *= RecipeManager.get_income_multiplier() * TimeManager.get_income_multiplier() * PrestigeManager.get_income_multiplier()
	_chips["gold"].sub.text = "+%s/day · %s held" % [short_number(ipm), short_number(EconomyManager.pending_revenue)]
	_chips["gold"].box.tooltip_text = "Gold. Business income is held during the day and paid out at payday, after wages."

func _on_resource_changed(resource_id: String, amount: float) -> void:
	if _chips.has(resource_id):
		_chips[resource_id].label.text = short_number(amount)

func _update_people() -> void:
	_chips["people"].label.text = "%d/%d" % [CitizenManager.get_citizen_count(), BuildingManager.get_total_citizen_cap()]
	var homes := BuildingManager.get_available_housing_count()
	_chips["people"].sub.text = ("%d bed%s free" % [homes, "" if homes == 1 else "s"]) if homes > 0 else "no free beds"

# Fed by CitizenManager.city_happiness_updated — never recalculate in here:
# recalculating emits that signal, which would call straight back in.
func _update_mood(h: float) -> void:
	_chips["mood"].label.text = "%d%%" % roundi(h)
	_chips["mood"].label.add_theme_color_override("font_color", GREEN if h >= 70 else (INK if h >= 40 else RED))
	_chips["mood"].box.tooltip_text = "City happiness — drives how hard everyone works."

func _update_fame() -> void:
	_chips["fame"].label.text = short_number(ReputationManager.reputation)
	_chips["fame"].sub.text = ReputationManager.get_title()
	_chips["fame"].box.tooltip_text = "Reputation. Demand: %d / 100" % roundi(CitizenManager.demand_score)

func _update_level() -> void:
	_chips["level"].label.text = "Lv %d" % ProgressionManager.player_level
	_chips["level"].sub.text = "%d / %d XP" % [int(ProgressionManager.current_xp), int(ProgressionManager.xp_to_next_level)]

func _update_day() -> void:
	_chips["day"].label.text = "%s %d" % [TimeManager.get_season_name(), TimeManager.get_day_in_season()]
	_chips["day"].sub.text = "Year %d" % TimeManager.current_year

func _update_badges() -> void:
	_set_badge("news", NewsManager.get_unread_count())
	_set_badge("arrivals", CitizenManager.get_pending_count())
	_set_badge("kitchen", CookingManager.requests.size())
	_set_badge("forage", ForageManager.charges)
	_set_badge("fish", FishingManager.charges)
	_set_badge("quests", QuestManager.active_quests.size())

func _update_dock() -> void:
	_dock_buttons["kitchen"].visible = CookingManager.has_kitchen()

func _update_buffs() -> void:
	var parts: Array = []
	var tips: Array = []
	for e in RecipeManager.active_effects:
		var days = float(e["remaining"]) / TimeManager.DAY_LENGTH_SECONDS
		parts.append("✦ %s %s" % [e.get("name", "Bonus"), ("%.1fd" % days) if days >= 0.1 else ("%ds" % int(e["remaining"]))])
		tips.append("%s: %s" % [e.get("name", "Bonus"), RecipeManager.describe_effect(e["effect"])])
	_buffs_label.text = "   ".join(PackedStringArray(parts))
	_buffs_label.tooltip_text = "\n".join(PackedStringArray(tips))
	_buffs_label.visible = not parts.is_empty()

# Payday: float the banked lump up off the gold chip.
func _on_day_settled(_revenue: float, _wages: float, payout: float) -> void:
	if payout < 1.0:
		return
	var box: Control = _chips["gold"].box
	var pop := _label("+%s" % short_number(payout), 30, GREEN)
	pop.add_theme_color_override("font_outline_color", Color(0.97, 0.94, 0.85))
	pop.add_theme_constant_override("outline_size", 8)
	add_child(pop)
	pop.global_position = box.global_position + Vector2(box.size.x * 0.4, box.size.y)
	var tw := create_tween().set_parallel(true)
	tw.tween_property(pop, "position:y", pop.position.y + 44.0, 1.4).set_trans(Tween.TRANS_QUART).set_ease(Tween.EASE_OUT)
	tw.tween_property(pop, "modulate:a", 0.0, 0.8).set_delay(0.8)
	tw.chain().tween_callback(pop.queue_free)
	# a little bounce on the chip itself
	box.pivot_offset = box.size / 2.0
	var bt := create_tween()
	bt.tween_property(box, "scale", Vector2(1.08, 1.08), 0.08)
	bt.tween_property(box, "scale", Vector2.ONE, 0.18).set_trans(Tween.TRANS_BACK)

# Saves (manual, auto, background) flash the Menu button's label.
var _save_flash_id: int = 0
func _on_game_saved(_slot: int, is_autosave: bool) -> void:
	_save_flash_id += 1
	var my_id := _save_flash_id
	var l: Label = _dock_buttons["menu"].get_child(0).get_child(1)
	l.text = "Saved"
	l.add_theme_color_override("font_color", GREEN)
	await get_tree().create_timer(1.2 if is_autosave else 1.8).timeout
	if my_id == _save_flash_id:
		l.text = "Menu"
		l.add_theme_color_override("font_color", INK)
