extends KitPanel

# The Kitchen — GDD "Cooking & tavern quests". A board of meal requests from
# citizens; cooking one is a two-part minigame:
#   PREP   — add the recipe's ingredients in order from a pantry that also
#            holds a couple of decoys, against the clock.
#   SIMMER — hold "Stoke the fire" to keep the pot's heat inside the green band;
#            heat falls whenever you let go. Fill the simmer meter to finish.
# Mistakes, a slow prep, and time out of the band cost stars (0-3). The
# ingredients go in the pot as soon as cooking starts (CookingManager).

enum Phase { BOARD, PREP, SIMMER, RESULT }

# Prep
const PREP_BASE_SECONDS: float = 4.0
const PREP_SECONDS_PER_STEP: float = 1.3
const MAX_STEPS_PER_INGREDIENT: int = 2   # quantities above this are one tap each
const DECOYS: int = 2
# Simmer
const HEAT_RISE: float = 0.55             # per second while stoking
const HEAT_FALL: float = 0.25             # per second otherwise
const BAND_LOW: float = 0.55
const BAND_HIGH: float = 0.80
const SIMMER_GOAL: float = 4.0            # seconds in the band to finish
const SIMMER_LIMIT: float = 12.0          # seconds allowed

var phase: int = Phase.BOARD
var _req_id: int = -1
var _dish: Dictionary = {}
# prep state
var _steps: Array = []                    # ingredient ids, in the order to add them
var _step_idx: int = 0
var _mistakes: int = 0
var _prep_left: float = 0.0
var _prep_total: float = 0.0
var _prep_finished: bool = false
# simmer state
var _heat: float = 0.2
var _stoking: bool = false
var _in_band: float = 0.0
var _simmer_time: float = 0.0
var _sizzle_acc: float = 0.0

var _step_slots: Array = []
var _timer_bar: ProgressBar
var _timer_left: Label
var _heat_bar: Control
var _heat_mark: Control
var _simmer_bar: ProgressBar
var _hearth: KitHearth
var _hint: Label

func _ready() -> void:
	make_window("The Kitchen", Vector2(1160, 860), "red", "food")
	add_dimmer(false)
	# Tapping outside closes the orders, but never a dish that's on the stove.
	_dim.gui_input.connect(func(e: InputEvent):
		if phase == Phase.BOARD or phase == Phase.RESULT:
			UIManager.backdrop_input(e, self, close_panel))
	SignalBus.open_kitchen_panel.connect(show_panel)
	# Not resource_changed: producing buildings fire it every second, which would
	# rebuild the board (and reset its scroll) constantly. The board re-reads
	# the pantry whenever it's shown or the requests change.
	CookingManager.requests_changed.connect(func(): if phase == Phase.BOARD: refresh_if_open())

func show_panel() -> void:
	phase = Phase.BOARD
	open_panel()

func close_panel() -> void:
	if not is_open():
		return
	if phase == Phase.PREP or phase == Phase.SIMMER:
		phase = Phase.BOARD
		_stoking = false
		CookingManager.finish_cooking(_req_id, 0)   # walking away from the stove spoils the dish
		AudioManager.play("cook_fail", 0.0, 0)
	phase = Phase.BOARD
	super.close_panel()

func _refresh() -> void:
	if phase == Phase.BOARD:
		_fill_board()

func _wipe(title: String) -> VBoxContainer:
	win.set_title(title)
	UIKit.clear(win.header)
	win.header.visible = false
	UIKit.clear(win.footer)
	win.footer.visible = false
	win.scroller().scroll_vertical = 0
	UIKit.clear(win.list(12))
	return win.list()

# ── board ─────────────────────────────────────────────────────────────────────

func _show_board() -> void:
	phase = Phase.BOARD
	_fill_board()
	settle()
	UIKit.stagger(win.list())

func _fill_board() -> void:
	var list := _wipe("The Kitchen")
	if not CookingManager.has_kitchen():
		list.add_child(UIKit.empty_state("food", "No kitchen yet", "Build a Tavern and your citizens will start asking for their favourite meals.",
			UIKit.button("Build a Tavern", "green", func(): get_node("../BuildMenu").show_tab("buildings"), "", Vector2(260, 80))))
		return
	if CookingManager.requests.is_empty():
		list.add_child(UIKit.empty_state("food", "No orders just now", "Someone will be hungry by morning."))
		return
	list.add_child(UIKit.label("Cook what someone craves and the whole town enjoys a bonus. The better the meal, the longer it lasts.", "Body", null, true))
	for req in CookingManager.requests:
		list.add_child(_request_card(req))
	list.add_child(UIKit.note("Meal bonuses don't add up: only the strongest of each kind counts, and cooking the same dish again renews it.", "plain"))

func _request_card(req: Dictionary) -> Control:
	var dish := DataManager.get_dish(req.dish_id)
	var card := UIKit.card()
	var row := UIKit.hbox(18)
	card.add_child(row)
	var npc = CitizenManager.get_citizen_by_id(str(req.get("npc_id", "")))
	row.add_child(UIKit.portrait_frame(npc, 84))
	var info := UIKit.vbox(5, BoxContainer.ALIGNMENT_CENTER)
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(info)
	info.add_child(UIKit.ellipsis(UIKit.label(str(dish.get("name", req.dish_id)), "H2")))
	info.add_child(UIKit.ellipsis(UIKit.label("%s would love this" % req.npc_name, "Small")))
	var buff := CookingManager.describe_buff(req.dish_id, bool(req.get("seasonal", false)))
	if buff != "":
		var line := UIKit.hbox(8)
		line.add_child(UIKit.glyph_rect("sparkle", 22, UIKit.VIOLET))
		line.add_child(UIKit.label(UIKit.clean(buff), "Small", UIKit.VIOLET, true))
		info.add_child(line)
	var tags := UIKit.flow(8, 6)
	tags.add_child(UIKit.chip("clock", "%s left" % UIKit.plural(int(req.days_left), "day"), "red" if int(req.days_left) <= 1 else "plain"))
	if req.get("seasonal", false):
		tags.add_child(UIKit.chip(["season_spring", "season_summer", "season_autumn", "season_winter"][TimeManager.current_season_index], "In season", "green"))
	if not RecipeManager.is_dish_unlocked(req.dish_id):
		tags.add_child(UIKit.chip("star", "New recipe", "gold", "Cook it well to add it to your tavern menus"))
	if CookingManager.is_mastered(req.dish_id):
		tags.add_child(UIKit.chip("crown", "Mastered", "violet"))
	else:
		var perfect := int(CookingManager.perfect_counts.get(req.dish_id, 0))
		if perfect > 0:
			tags.add_child(UIKit.chip("star", "Perfect %d of %d" % [perfect, CookingManager.MASTERY_PERFECTS], "gold"))
	info.add_child(tags)
	row.add_child(UIKit.cost_line(dish.get("ingredients", {}), 72))
	var need := CookingManager.missing_ingredients(req)
	var cook := UIKit.button("Cook", "green", _start_cooking.bind(int(req.id)), "", Vector2(150, 84))
	cook.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	cook.block(UIKit.missing(dish.get("ingredients", {})) if not need.is_empty() else "")
	row.add_child(cook)
	return card

# ── prep ──────────────────────────────────────────────────────────────────────

func _start_cooking(req_id: int) -> void:
	var req = CookingManager.get_request(req_id)
	if req.is_empty() or not CookingManager.begin_cooking(req_id):
		AudioManager.play("error")
		return
	_req_id = req_id
	_dish = DataManager.get_dish(req.dish_id)
	_steps.clear()
	for res_id in _dish.get("ingredients", {}):
		for _i in mini(int(_dish.ingredients[res_id]), MAX_STEPS_PER_INGREDIENT):
			_steps.append(res_id)
	_step_idx = 0
	_mistakes = 0
	_prep_total = PREP_BASE_SECONDS + PREP_SECONDS_PER_STEP * _steps.size()
	_prep_left = _prep_total
	_prep_finished = false
	phase = Phase.PREP
	_build_prep_view()

func _build_prep_view() -> void:
	var list := _wipe(str(_dish.get("name", "Cooking")))
	list.add_child(UIKit.centered(UIKit.label("Tap the ingredients in this order", "H2")))
	var strip := UIKit.hbox(8, BoxContainer.ALIGNMENT_CENTER)
	_step_slots.clear()
	for i in _steps.size():
		var slot := UIKit.item_slot(_steps[i], -1, 92)
		slot.pivot_offset = Vector2(46, 46)
		strip.add_child(slot)
		if i < _steps.size() - 1:
			strip.add_child(UIKit.glyph_rect("right", 22, UIKit.MUTED))
		_step_slots.append(slot)
	list.add_child(strip)
	var time := UIKit.hbox(12)
	time.add_child(UIKit.glyph_rect("clock", 30, UIKit.MUTED))
	_timer_bar = UIKit.progress(_prep_left, _prep_total, "gold", 28)
	_timer_bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	time.add_child(_timer_bar)
	_timer_left = UIKit.label("", "Num")
	_timer_left.custom_minimum_size = Vector2(54, 0)
	time.add_child(_timer_left)
	list.add_child(time)

	# The pantry: every real ingredient once, plus decoys, shuffled.
	var pantry_ids: Array = []
	for res_id in _dish.get("ingredients", {}):
		pantry_ids.append(res_id)
	var decoy_pool: Array = ResourceManager.ITEM_INFO.keys().filter(func(r): return not pantry_ids.has(r))
	decoy_pool.shuffle()
	for i in mini(DECOYS, decoy_pool.size()):
		pantry_ids.append(decoy_pool[i])
	pantry_ids.shuffle()

	list.add_child(UIKit.section("The pantry"))
	var pantry := UIKit.flow(14, 14)
	pantry.alignment = FlowContainer.ALIGNMENT_CENTER
	for res_id in pantry_ids:
		var b := KitButton.new()
		b.theme_type_variation = "Row"
		b.custom_minimum_size = Vector2(176, 166)
		b.action_mode = BaseButton.ACTION_MODE_BUTTON_PRESS
		var col := UIKit.vbox(2, BoxContainer.ALIGNMENT_CENTER)
		col.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		col.offset_left = 8; col.offset_right = -8; col.offset_top = 8; col.offset_bottom = -14
		col.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var pic := UIKit.rect(UIKit.item_icon(res_id), 96)
		pic.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		col.add_child(pic)
		col.add_child(UIKit.ellipsis(UIKit.centered(UIKit.label(ResourceManager.get_item_label(res_id), "Small", UIKit.INK))))
		b.add_child(col)
		b.pressed.connect(_on_pantry.bind(res_id, b))
		pantry.add_child(b)
	list.add_child(pantry)
	_hint = UIKit.centered(UIKit.label(" ", "Strong", UIKit.RED))
	list.add_child(_hint)
	_mark_step()
	settle()

# Done steps are ticked, the next one stands out, the rest wait.
func _mark_step() -> void:
	for i in _step_slots.size():
		var s: Control = _step_slots[i]
		s.modulate.a = 1.0 if i <= _step_idx else 0.45
		if i == _step_idx:
			UIKit.pop(s, 1.14)
		if i == _step_idx - 1 and not s.has_meta("ticked"):
			s.set_meta("ticked", true)
			var tick := UIKit.glyph_rect("check", 44, Color("5d9b34"))
			tick.position = Vector2(56, 52)
			tick.size = Vector2(44, 44)
			s.add_child(tick)

func _on_pantry(res_id: String, button: Button) -> void:
	if phase != Phase.PREP:
		return
	if _step_idx < _steps.size() and _steps[_step_idx] == res_id:
		_step_idx += 1
		_mark_step()
		_hint.text = " "
		AudioManager.play("chop", 0.08, 0)
		if _step_idx >= _steps.size():
			_prep_finished = true
			_begin_simmer()
	else:
		_mistakes += 1
		AudioManager.play("error", 0.0, 0)
		_hint.text = "Not that one! %s so far." % UIKit.plural(_mistakes, "mistake")
		UIKit.shake(button)

# ── simmer ────────────────────────────────────────────────────────────────────

const GAUGE := Vector2(72, 300)

func _begin_simmer(late: bool = false) -> void:
	phase = Phase.SIMMER
	_heat = 0.2
	_stoking = false
	_in_band = 0.0
	_simmer_time = 0.0
	var list := _wipe(str(_dish.get("name", "Cooking")))
	list.add_child(UIKit.centered(UIKit.label("Hold the button to feed the fire. Keep it in the green.", "H2")))
	if late:
		list.add_child(UIKit.note("Out of time! The rest went in any old how.", "amber", "clock"))
	var row := UIKit.hbox(44, BoxContainer.ALIGNMENT_CENTER)
	list.add_child(row)
	_hearth = KitHearth.new()
	row.add_child(_hearth)

	# Heat gauge: a tall well with the good band painted on, and a marker riding it
	_heat_bar = UIKit.card("WellDark")
	_heat_bar.custom_minimum_size = GAUGE
	_heat_bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var inner := Control.new()
	_heat_bar.add_child(inner)
	row.add_child(_heat_bar)
	for e in [[0.0, BAND_LOW, Color("4f7f9c")], [BAND_LOW, BAND_HIGH, Color("6fae3a")], [BAND_HIGH, 1.0, Color("c23b2c")]]:
		var z := Panel.new()
		var sb := StyleBoxFlat.new()
		sb.bg_color = e[2] if e[0] == BAND_LOW else Color(e[2], 0.55)
		sb.set_corner_radius_all(5)
		z.add_theme_stylebox_override("panel", sb)
		z.anchor_right = 1.0
		z.anchor_top = 1.0 - e[1]
		z.anchor_bottom = 1.0 - e[0]
		z.offset_top = 1; z.offset_bottom = -1
		inner.add_child(z)
	_heat_mark = Panel.new()
	var ms := StyleBoxFlat.new()
	ms.bg_color = Color("fff3d0")
	ms.border_color = Color("3a2210")
	ms.set_border_width_all(3)
	ms.set_corner_radius_all(8)
	_heat_mark.add_theme_stylebox_override("panel", ms)
	_heat_mark.anchor_right = 1.0
	_heat_mark.offset_left = -16; _heat_mark.offset_right = 16
	inner.add_child(_heat_mark)

	_simmer_bar = UIKit.progress(0, SIMMER_GOAL, "green", 34, "Simmering")
	list.add_child(_simmer_bar)
	var stoke := UIKit.button("Hold to stoke the fire", "gold", Callable(), "", Vector2(460, 100))
	stoke.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	stoke.button_down.connect(func(): _stoking = true)
	stoke.button_up.connect(func(): _stoking = false)
	win.footer.alignment = BoxContainer.ALIGNMENT_CENTER
	win.footer.add_child(stoke)
	_update_simmer_visuals()
	settle()

func _update_simmer_visuals() -> void:
	_simmer_bar.value = _in_band
	var ok := _heat >= BAND_LOW and _heat <= BAND_HIGH
	_hearth.heat = _heat
	_hearth.simmering = ok
	_heat_mark.anchor_top = 1.0 - _heat
	_heat_mark.anchor_bottom = 1.0 - _heat
	_heat_mark.offset_top = -9
	_heat_mark.offset_bottom = 9

func _process(delta: float) -> void:
	if not is_open():
		return
	match phase:
		Phase.PREP:
			_prep_left -= delta
			_timer_bar.value = maxf(_prep_left, 0.0)
			_timer_left.text = "%d" % ceili(maxf(_prep_left, 0.0))
			_timer_left.add_theme_color_override("font_color", UIKit.RED if _prep_left < 2.5 else UIKit.INK)
			if _prep_left <= 0.0:
				_begin_simmer(true)
		Phase.SIMMER:
			_heat = clampf(_heat + (HEAT_RISE if _stoking else -HEAT_FALL) * delta, 0.0, 1.0)
			_simmer_time += delta
			if _heat >= BAND_LOW and _heat <= BAND_HIGH:
				_in_band += delta
				_sizzle_acc -= delta
				if _sizzle_acc <= 0.0:
					AudioManager.play("sizzle", 0.05, 0)
					_sizzle_acc = 0.9
			_update_simmer_visuals()
			if _in_band >= SIMMER_GOAL or _simmer_time >= SIMMER_LIMIT:
				_finish(_score())

# prep: 1.5 for a clean, finished prep, -0.5 per mistake; nothing if time ran out.
# simmer: up to 1.5 for how much of the goal was reached. Round to stars.
func _score() -> int:
	var prep := 0.0 if not _prep_finished else maxf(0.0, 1.5 - 0.5 * _mistakes)
	var simmer := 1.5 * clampf(_in_band / SIMMER_GOAL, 0.0, 1.0)
	return clampi(int(floor(prep + simmer + 0.26)), 0, 3)

# ── result ────────────────────────────────────────────────────────────────────

func _finish(stars: int) -> void:
	phase = Phase.RESULT      # before finish_cooking: that reports a changed board
	var result := CookingManager.finish_cooking(_req_id, stars)
	_stoking = false
	AudioManager.play("cook_success" if stars > 0 else "cook_fail", 0.0, 0)
	var list := _wipe(str(_dish.get("name", "Served")))
	list.add_child(UIKit.spacer(0, 14))
	var row := UIKit.stars(stars, 104)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	list.add_child(row)
	for i in row.get_child_count():      # they land one after another
		var s: Control = row.get_child(i)
		s.pivot_offset = Vector2(52, 52)
		s.scale = Vector2.ZERO
		s.create_tween().tween_property(s, "scale", Vector2.ONE, 0.36).set_delay(0.15 + 0.2 * i).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	list.add_child(UIKit.centered(UIKit.label(["Ruined!", "Edible", "Delicious!", "Perfect!"][stars], "Display", UIKit.GREEN if stars > 0 else UIKit.RED)))
	if stars == 0:
		list.add_child(UIKit.centered(UIKit.label("The ingredients are lost, but they're still hungry. Try again.", "Body", null, true)))
	elif not result.is_empty():
		if result.buff_name != "":
			list.add_child(UIKit.note(UIKit.clean("%s for %s: %s" % [result.buff_name, CookingManager.days_text(result.buff_days), result.buff_text]), "violet", "sparkle"))
		list.add_child(UIKit.note("+%s reputation" % String.num(result.reputation, 1), "gold", "star"))
		if result.unlocked:
			list.add_child(UIKit.note("You've learned %s! Put it on a tavern menu." % result.dish, "green", "check"))
		if result.mastered:
			list.add_child(UIKit.note("%s mastered! Taverns earn 25%% more serving it." % result.dish, "green", "star"))
	win.footer.alignment = BoxContainer.ALIGNMENT_CENTER
	win.footer.add_child(UIKit.button("Back to the orders", "green", _show_board, "", Vector2(340, 88)))
	settle()
