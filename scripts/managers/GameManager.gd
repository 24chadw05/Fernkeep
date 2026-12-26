extends Node2D

var city_happiness: float = 100.0
var _tick_acc: float = 0.0
var _autosave_acc: float = 0.0
const AUTOSAVE_INTERVAL: float = 300.0  # every 5 minutes

# Travellers: passers-through whose numbers scale with reputation
const TRAVELLER_SCENE: String = "res://scenes/npcs/Traveller.tscn"
const MAX_TRAVELLERS: int = 8
const TRAVELLER_CHECK_INTERVAL: float = 4.0  # how often we top up the road
var _traveller_acc: float = 0.0

# Unix time the app was backgrounded, so the elapsed time can be credited as
# offline earnings when it comes back (0 = not currently backgrounded).
var _paused_at: int = 0

# Every way a session can end has to save. On desktop that's the close button
# (and ESC > Quit). On iOS/Android the OS rarely sends a close request — it
# backgrounds the app and later kills it silently — so pausing/losing focus is
# the last reliable moment to write the save.
func _notification(what: int) -> void:
	match what:
		NOTIFICATION_WM_CLOSE_REQUEST, NOTIFICATION_WM_GO_BACK_REQUEST:
			SaveManager.save()
			get_tree().quit()
		NOTIFICATION_APPLICATION_PAUSED:
			SaveManager.save()
			# On the title the town hasn't started yet; Continue credits the
			# whole time away in one go.
			if not SaveManager.at_title:
				_paused_at = int(Time.get_unix_time_from_system())
		NOTIFICATION_APPLICATION_FOCUS_OUT:
			# A phone may never give another chance; a desktop will, on closing.
			if SaveManager.settings.get("autosave", true) or OS.has_feature("mobile"):
				SaveManager.save(-1, true)
		NOTIFICATION_APPLICATION_RESUMED:
			# A suspended app runs no ticks, so without this a player who puts the
			# phone down for an hour and comes back (without the OS killing the
			# app) would earn nothing — the GDD's "your city keeps earning".
			if _paused_at > 0 and not SaveManager.at_title:
				_calculate_offline_earnings(_paused_at)
			_paused_at = 0

func _ready() -> void:
	get_tree().set_auto_accept_quit(false)  # intercept quit so we can auto-save first
	AudioManager.hush(1.5)  # no volley of build thumps while the city is laid out

	print("[GameManager] Fernkeep starting...")
	TimeManager.connect("new_day", _on_new_day)
	BuildingManager.connect("building_placed", _on_building_placed)
	BuildingManager.connect("building_removed", _on_building_removed)
	BuildingManager.connect("building_upgraded", _on_building_upgraded)
	TimeManager.new_season.connect(_on_new_season)
	CitizenManager.connect("citizen_arrived", _on_citizen_arrived)
	CitizenManager.connect("city_happiness_updated", func(h): city_happiness = h)
	RoadManager.connect("road_painted", _on_road_painted)
	RoadManager.connect("road_erased", _on_road_erased)
	MapManager.grove_cleared.connect(_on_grove_cleared)

	var build_grid = get_node_or_null("BuildGrid")
	if build_grid:
		build_grid.building_moved.connect(_on_building_moved)

	SignalBus.prestige_requested.connect(_on_prestige_requested)

	if SaveManager.pending_new_game:
		SaveManager.pending_new_game = false
		PrestigeManager.reset()   # a true new game wipes Renown too
		_reset_managers()
		_start_fresh()
		TutorialManager.start()   # only a true new game — not prestige, not a load
		return

	if SaveManager.has_save():
		if SaveManager.load_game():
			_rebuild_visuals_from_save()
			# Baseline income scales with happiness — start from the loaded
			# city's real value instead of 100% until the next day tick
			city_happiness = CitizenManager.calculate_city_happiness()
			_enter(func(): _calculate_offline_earnings(SaveManager.last_save_timestamp))
			return

	# No usable save: a first-ever launch, or a slot from before the current map.
	# Either way it's a true new game — and the managers may still hold another
	# slot's state if we got here by switching slots, so wipe them first.
	PrestigeManager.reset()
	_reset_managers()
	_start_fresh()
	var from_old_map: bool = SaveManager.rejected_old_save
	SaveManager.rejected_old_save = false
	var unreadable: bool = SaveManager.unreadable_save
	SaveManager.unreadable_save = false
	_enter(func():
		if unreadable:
			SignalBus.show_notification_timed.emit(
				"This town's save could not be read, so a new town has been founded. (The damaged files were kept.)", 6.0)
			await get_tree().create_timer(6.5).timeout
		if from_old_map:
			SignalBus.show_notification_timed.emit(
				"That city was built on the old map, which no longer exists — a new town has been founded. (Your old save was kept as a backup.)", 6.0)
			await get_tree().create_timer(6.5).timeout   # the game has changed a lot: show them round too
		TutorialManager.start(), true)

# The first scene of a launch opens on the title screen, over the living town.
# begin runs once the player steps in; unfounded means the town behind it is a
# blank one that only becomes theirs if they found it.
func _enter(begin: Callable, unfounded: bool = false) -> void:
	var title := get_node_or_null("CanvasLayer/TitleScreen")
	if SaveManager.title_seen or title == null:
		begin.call()
		return
	SaveManager.title_seen = true
	SaveManager.at_title = true
	_run_town(false)
	var hud := get_node("CanvasLayer/HUD") as CanvasLayer   # its own layer, not a Control
	hud.visible = false
	var step_in := func():
		if title._leaving:
			return              # a double-click: already on the way in
		title.dismiss()
		await title.closed
		SaveManager.at_title = false
		_run_town(true)
		hud.visible = true
		begin.call()
	title.continue_pressed.connect(step_in)
	title.load_pressed.connect(func(slot: int):
		if slot == SaveManager.active_slot:
			step_in.call()
		else:
			_go_to_slot(slot, false))
	title.new_game_pressed.connect(func(slot: int):
		if unfounded and slot == SaveManager.active_slot:
			step_in.call()
		else:
			_go_to_slot(slot, true))
	title.open.call_deferred()

# Everything in the town that runs on a clock: days, brews and potions,
# deliveries, arrivals, trade offers. All of it waits behind the title screen.
func _run_town(on: bool) -> void:
	for m in [TimeManager, RecipeManager, MarketManager, CitizenManager,
			TradePortManager, GuildHallManager, MapManager]:
		m.set_process(on)

func _go_to_slot(slot: int, new_town: bool) -> void:
	var tree := get_tree()
	UIKit.fade_through(func():
		SaveManager.go_to_slot(slot, new_town)
		SaveManager.at_title = false
		_run_town(true)
		tree.reload_current_scene(), 0.3, "To the road…")

func _reset_managers() -> void:
	EconomyManager.gold          = 0.0
	EconomyManager.total_earned  = 0.0
	EconomyManager.total_spent   = 0.0
	EconomyManager.daily_income  = 0.0
	EconomyManager.daily_expenses = 0.0
	EconomyManager.pending_revenue = 0.0
	ProgressionManager.player_level     = 1
	ProgressionManager.current_xp       = 0.0
	ProgressionManager.xp_to_next_level = 100.0
	ProgressionManager.total_xp_earned  = 0.0
	ProgressionManager.town_hall_level  = 1
	BuildingManager.from_array([])
	CitizenManager.from_array([])
	CitizenManager.state_from_dict({})
	ResourceManager.reset()
	RoadManager.reset()
	MarketManager.reset()
	TimeManager.from_dict({})
	ReputationManager.reset()
	QuestManager.reset()
	RecipeManager.reset()
	ForageManager.reset()
	FishingManager.reset()
	CaravanManager.reset()
	TradePortManager.reset()
	GuildHallManager.reset()
	FestivalManager.reset()
	NewsManager.reset()
	CookingManager.reset()
	TutorialManager.reset()
	StallManager.reset()
	AdventureManager.reset()
	MapManager.reset()
	UnlockManager.reset()

# The starting town sits just south of the forest, where the trail comes out:
# newcomers and travellers are seen walking in, and the town grows south toward
# the bay and the Trade Port. A short dirt road runs from the entrance to a main
# street. The Town Hall and each scenario's buildings stand on its north side,
# with their doors on the street; the south side is left for the player.
const _STREET_Y: int = -35
const _STREET_X := Vector2i(-14, 14)
const _TOWN_HALL_ORIGIN := Vector2i(1, -39)
# A little life from the first minute: [decor, origin]
const _START_DECOR: Array = [
	["well", Vector2i(2, -33)], ["lamp", Vector2i(-1, -36)], ["lamp", Vector2i(5, -36)],
	["bench", Vector2i(5, -34)], ["flower_bed", Vector2i(-1, -34)], ["flower_bed", Vector2i(1, -34)],
]
# Where the camera looks on a fresh start: the street, with the trail above it.
const _START_VIEW_CELL := Vector2i(-1, -37)

func _place_start(building_id: String, origin: Vector2i, level: int = 1) -> bool:
	var bg = get_node_or_null("BuildGrid")
	if building_id != "trade_port" and bg and not bg.is_footprint_valid(origin, _building_footprint(building_id)):
		return false
	var b = BuildingManager.place_building_free(building_id, origin, "", level)
	if b and bg:
		bg.occupy_cells(b.grid_origin, b.get_size(), b.id)
	return b != null

func _start_fresh() -> void:
	var hud := get_node_or_null("CanvasLayer/HUD")
	if hud:
		hud._refresh_all.call_deferred()   # it may still show the town before this one
	var scenario = PrestigeManager.get_scenario(PrestigeManager.start_scenario)
	if PrestigeManager.prestige_count == 0:
		scenario = _bare_start(scenario)
		TutorialManager.prepare()

	# Starting purse and stores for this scenario
	EconomyManager.add_gold(float(scenario.get("gold", 500.0)), "Starting gold")
	for res_id in scenario.get("resources", {}):
		ResourceManager.add(res_id, float(scenario["resources"][res_id]), "Starting stores")

	# The road out of the forest, and the main street it meets
	for y in range(MapLayout.ENTRANCE.y, _STREET_Y):
		RoadManager.paint(Vector2i(MapLayout.ENTRANCE.x, y), "dirt")
	for x in range(_STREET_X.x, _STREET_X.y + 1):
		RoadManager.paint(Vector2i(x, _STREET_Y), "dirt")

	_place_start("town_hall", _TOWN_HALL_ORIGIN)
	# The Trade Port comes with the coast: broken until the player repairs it
	_place_start("trade_port", MapLayout.PORT_ORIGIN, 0)
	_sync_port_visuals()

	# Signature buildings for the chosen start: west of the forest road first,
	# then past the Town Hall.
	var west := -2       # rightmost free column west of the road
	var east := 7
	for building_id in scenario.get("buildings", []):
		var size := _building_footprint(building_id)
		if west - size.x + 1 >= _STREET_X.x and _place_start(building_id, Vector2i(west - size.x + 1, _STREET_Y - size.y)):
			west -= size.x + 1
		elif _place_start(building_id, Vector2i(east, _STREET_Y - size.y)):
			east += size.x + 1
	for d in _START_DECOR:
		_place_start(d[0], d[1])

	var cam = get_tree().get_first_node_in_group("save_camera")
	if cam:
		cam.position = Iso.cell_center(_START_VIEW_CELL)
		cam.zoom = Vector2(0.72, 0.72)
		if cam.has_method("clamp_position"):
			cam.clamp_position()

	if PrestigeManager.prestige_count > 0:
		SignalBus.show_notification.emit("Founded anew: %s  (Renown %.0f, +%.0f%% income)" % [
			scenario.get("name", "New City"), PrestigeManager.renown,
			(PrestigeManager.get_income_multiplier() - 1.0) * 100.0
		])
	print("[GameManager] New game started (%s)." % PrestigeManager.start_scenario)
	SaveManager.town_ready = true

# A first town starts empty: the player puts up its buildings themself, guided by
# the tutorial, and gets what the scenario's own ones would have cost.
func _bare_start(scenario: Dictionary) -> Dictionary:
	var bare := scenario.duplicate(true)
	for building_id in scenario.get("buildings", []):
		var data := DataManager.get_building_level_data(building_id, 1, 1)
		bare["gold"] += float(data.get("gold_cost", 0))
		for r in data.get("resource_cost", {}):
			bare["resources"][r] = float(bare["resources"].get(r, 0.0)) + float(data["resource_cost"][r])
	bare["buildings"] = []
	return bare

func _building_footprint(building_id: String) -> Vector2i:
	var s: Array = DataManager.get_building(building_id).get("size", [1, 1])
	return Vector2i(int(s[0]), int(s[1]))

# Prestige: wipe the city but KEEP prestige data (Renown/count already banked),
# then rebuild from the chosen scenario.
func _on_prestige_requested() -> void:
	AudioManager.hush(1.5)
	SignalBus.close_all_panels.emit()
	_clear_world_for_prestige()
	_reset_managers()
	if _trees():
		_trees().resync()          # felled woodland stands again
	if _world():
		_world().refresh_all()
	_start_fresh()
	city_happiness = CitizenManager.calculate_city_happiness()
	SaveManager.save()

# Tear down every visual node and grid/road occupancy from the old city so the
# fresh start doesn't collide with or leave behind the previous run.
func _clear_world_for_prestige() -> void:
	for container_name in ["Buildings", "NPCs", "Travellers"]:
		var container = get_node_or_null(container_name)
		if container:
			for child in container.get_children():
				# Detach immediately so the fresh city can reuse node names
				# (building nodes are named by id, which resets to b_0)
				container.remove_child(child)
				child.queue_free()
	var build_grid = get_node_or_null("BuildGrid")
	if build_grid:
		build_grid.grid.clear()
	if _trees():
		_trees().uncover_all()
	# Road data itself is cleared by _reset_managers() right after this.


func _process(delta: float) -> void:
	if SaveManager.at_title:
		return
	_tick_acc += delta
	while _tick_acc >= 1.0:
		_tick_acc -= 1.0
		_income_tick()

	_autosave_acc += delta
	if SaveManager.settings.get("autosave", true) and _autosave_acc >= AUTOSAVE_INTERVAL:
		_autosave_acc = 0.0
		# No notification: every 5 minutes it filled the news log with noise.
		# The HUD's save button flashes instead (SaveManager.saved).
		SaveManager.save(-1, true)

	_traveller_acc += delta
	if _traveller_acc >= TRAVELLER_CHECK_INTERVAL:
		_traveller_acc = 0.0
		_update_travellers()

func _income_tick() -> void:
	var happiness_mult = city_happiness / 100.0
	var season_mult = TimeManager.get_income_multiplier()
	# Town income joins the same pot as business revenue and settles with it.
	EconomyManager.accrue_revenue(
		EconomyManager.BASELINE_GOLD_PER_SECOND * happiness_mult * season_mult
		* RecipeManager.get_income_multiplier() * PrestigeManager.get_income_multiplier()
	)
	BuildingManager.collect_income_tick(1.0)
	BuildingManager.collect_resource_tick(1.0)

func _on_new_season(_season: String, _year: int) -> void:
	ProgressionManager.reward_xp("season_completed")

func _on_new_day(day: int, season: String, year: int) -> void:
	city_happiness = CitizenManager.calculate_city_happiness()
	CitizenManager.update_demand_score()

	# Payday. The day's takings move into the purse, CitizenManager's ledger pays
	# every wage out of it, and whatever survives is banked as one lump sum.
	# EconomyManager.on_new_day() has to come last so the daily summary it prints
	# includes the wages and rent that were settled in between.
	EconomyManager.begin_day_settlement()
	CitizenManager.on_new_day()
	var books := EconomyManager.finish_day_settlement()
	_announce_payout(books)
	_show_day_on_map(books)

	EconomyManager.on_new_day()
	ProgressionManager.reward_xp("day_survived")
	print("[GameManager] Day %d — %s — Year %d  |  Happiness: %.1f%%  Demand: %.1f" % [
		day, season, year, city_happiness, CitizenManager.demand_score
	])

# A routine payday is shown on the HUD (it pops the banked amount beside the gold
# counter via EconomyManager.day_settled) rather than logged: one entry per game
# day would be 60 news items an hour. Only a day the treasury had to prop up is
# worth a news entry and a toast.
func _announce_payout(books: Dictionary) -> void:
	var revenue: float = books.get("revenue", 0.0)
	var wages: float = books.get("wages", 0.0)
	if wages > revenue + 0.5:
		SignalBus.show_notification_timed.emit(
			"Payday: %.0f earned, %.0f in wages — the treasury covered the %.0f shortfall." % [
				revenue, wages, wages - revenue
			], 3.0
		)

# Make the day's economy visible on the map: coins hop out of the businesses
# that earned, and each staffed producer floats up what it made.
func _show_day_on_map(books: Dictionary) -> void:
	var paid := float(books.get("payout", 0.0)) >= 1.0
	for b in BuildingManager.placed_buildings:
		var n = building_node(b)
		if n == null:
			continue
		if paid and BuildingManager.get_live_income_per_minute(b) > 0.5:
			n.play_payday()
		var production: Dictionary = b.get_level_data().get("resource_production", {})
		if production.is_empty() or b.assigned_staff.is_empty():
			continue
		var res_id: String = production.keys()[0]
		var made: float = float(production[res_id]) * b.assigned_staff.size() * BuildingManager.get_yield_multiplier(b)
		FX.float_icon(n, n.top(), ResourceManager.get_item_icon_path(res_id), 44.0,
			"+%s" % (str(int(made)) if made >= 1.0 else "%.1f" % made))

func _on_building_removed(building: PlacedBuilding) -> void:
	var container = get_node_or_null("Buildings")
	if container:
		var node = container.get_node_or_null(building.id)
		if node:
			node.queue_free()
	var build_grid = get_node_or_null("BuildGrid")
	if build_grid:
		build_grid.free_cells(building.grid_origin, building.get_size())
	var w = _world()
	if w:
		w.restore_details_rect(building.grid_origin, building.get_size())

func _world() -> Node:
	return get_node_or_null("World")

func _trees() -> Node:
	return get_node_or_null("Trees")

func _on_building_moved(building: PlacedBuilding, old_origin: Vector2i) -> void:
	_refresh_road_markers()
	MapManager.buildings_changed()   # paths route around the new footprint
	TutorialManager.check()
	var w = _world()
	if w:
		w.restore_details_rect(old_origin, building.get_size())
		w.clear_details_rect(building.grid_origin, building.get_size())
	var container = get_node_or_null("Buildings")
	if container:
		var node = container.get_node_or_null(building.id)
		if node:
			node.position = Iso.footprint_center(building.grid_origin, building.get_size())

func building_node(building: PlacedBuilding) -> Node:
	var container = get_node_or_null("Buildings")
	return container.get_node_or_null(NodePath(building.id)) if container else null

func _on_building_placed(building: PlacedBuilding) -> void:
	_refresh_road_markers()
	_spawn_building_node(building)
	var n = building_node(building)
	if n:
		n.play_built()
	var w = _world()
	if w:
		w.clear_details_rect(building.grid_origin, building.get_size())
	if building.building_id == "house":
		CitizenManager.house_homeless()
		CitizenManager.reset_wage_pressure()

# Map expansion: taking a building to its max level (global 9) masters it and
# permanently grants the city an extra building plot (BuildingManager counts them).
func _on_building_upgraded(building: PlacedBuilding) -> void:
	_refresh_building_node(building)
	var n = building_node(building)
	if n:
		n.play_upgraded()
	if building.building_id == "house":
		CitizenManager.house_homeless()
	if building.building_id == "trade_port" and building.level == 1 and building.tier == 1:
		_sync_port_visuals()
		SignalBus.show_notification.emit("The Trade Port is repaired and open for trade!")
	if building.building_id != "town_hall" and building.get_global_level() >= BuildingManager.MAX_GLOBAL_LEVEL:
		SignalBus.show_notification.emit(
			"%s mastered! The city expands — +1 building plot." % building.get_display_name()
		)

# Rebuild a building's map node so sprite/name changes (specialization,
# future tier art) show up immediately.
func _refresh_building_node(building: PlacedBuilding) -> void:
	var container = get_node_or_null("Buildings")
	if not container:
		return
	var node = container.get_node_or_null(NodePath(building.id))
	if node:
		node.name = building.id + "_stale"
		node.queue_free()
	_spawn_building_node(building)
	_refresh_road_markers()

func _on_citizen_arrived(npc: NPC) -> void:
	_spawn_citizen_node(npc, true)   # newcomers walk in from the forest trail

# ── Road visuals ──────────────────────────────────────────────────────────────

# Signposts over buildings with no road: refreshed (at most once a frame)
# whenever roads or buildings change.
var _markers_pending := false

func _refresh_road_markers() -> void:
	if _markers_pending:
		return
	_markers_pending = true
	call_deferred("_do_refresh_road_markers")

func _do_refresh_road_markers() -> void:
	_markers_pending = false
	var container := get_node_or_null("Buildings")
	if container == null:
		return
	for n in container.get_children():
		if n.has_method("update_road_marker"):
			n.update_road_marker()

func _on_road_painted(cell: Vector2i, _road_type: String) -> void:
	_refresh_road_markers()
	var w = _world()
	if w:
		w.clear_detail(cell)

func _on_road_erased(cell: Vector2i) -> void:
	_refresh_road_markers()
	var w = _world()
	if w and MapManager.building_at(cell) == null:
		w.restore_detail(cell)

func _on_grove_cleared(cell: Vector2i) -> void:
	if _trees():
		_trees().fell(cell)
	if _world():
		_world().refresh_all()

# ── Building / citizen visuals ────────────────────────────────────────────────

func _spawn_building_node(building: PlacedBuilding) -> void:
	var container = get_node_or_null("Buildings")
	if not container:
		return
	var scene = load("res://scenes/buildings/BuildingNode.tscn")
	if not scene:
		push_error("[GameManager] BuildingNode.tscn not found")
		return
	var node: BuildingNode = scene.instantiate()
	node.name = building.id
	node.position = Iso.footprint_center(building.grid_origin, building.get_size())
	container.add_child(node)
	node.setup(building)

func _spawn_citizen_node(npc: NPC, arriving: bool = false) -> void:
	var container = get_node_or_null("NPCs")
	if not container:
		return
	var scene = load("res://scenes/npcs/Citizen.tscn")
	if not scene:
		return
	var citizen = scene.instantiate()
	citizen.arriving = arriving
	if citizen.has_method("setup"):
		citizen.setup(npc)
	container.add_child(citizen)

# ── Travellers ────────────────────────────────────────────────────────────────

# A famous city draws more visitors: the number of travellers on the roads at
# once scales with reputation. They only appear once there are roads to travel.
func _desired_traveller_count() -> int:
	if not RoadManager.has_roads():
		return 0
	# One or two wanderers even in a small hamlet, scaling up with the city's
	# fame — a renowned kingdom sees a steady stream of visitors on its roads.
	return clampi(1 + int(ReputationManager.reputation / 250.0), 1, MAX_TRAVELLERS)

func _update_travellers() -> void:
	var container := get_node_or_null("Travellers")
	if not container:
		return
	var desired := _desired_traveller_count()
	# Travellers despawn on their own after their visit, so we only ever top up —
	# one at a time, so they trickle in rather than pop in all at once.
	if container.get_child_count() < desired:
		_spawn_traveller(container)

func _spawn_traveller(container: Node) -> void:
	var scene = load(TRAVELLER_SCENE)
	if not scene:
		return
	var trav = scene.instantiate()
	if trav.has_method("setup"):
		trav.setup()
	container.add_child(trav)

# ── Offline earnings (GDD: Idle System) ──────────────────────────────────────
# "Offline earnings accrue up to an 8-hour cap (upgradeable to 24h)" — the cap
# grows 2h per Town Hall level, from 8h at level 1 to 24h at level 9.
# "Active play provides roughly 2-3x the income of pure idle" — offline time pays
# OFFLINE_RATE of the live rate, so a player who's present earns 2x from
# buildings alone before minigames, trading and quests are counted.
const OFFLINE_BASE_HOURS: float = 8.0
const OFFLINE_HOURS_PER_TH_LEVEL: float = 2.0
const OFFLINE_RATE: float = 0.5

func get_offline_cap_hours() -> float:
	var th_level := 1
	for b in BuildingManager.get_buildings_of_type("town_hall"):
		th_level = maxi(th_level, b.get_global_level())
	return OFFLINE_BASE_HOURS + OFFLINE_HOURS_PER_TH_LEVEL * float(th_level - 1)

func _calculate_offline_earnings(save_timestamp: int) -> void:
	if save_timestamp <= 0:
		return
	var delta = Time.get_unix_time_from_system() - float(save_timestamp)
	if delta < 60.0:
		return  # less than a minute — not worth computing
	# Deliveries don't care about the idle cap — the carter arrives regardless.
	MarketManager.advance_orders(delta)
	var cap_hours := get_offline_cap_hours()
	var capped_seconds = minf(delta, cap_hours * 3600.0)
	var offline_minutes = capped_seconds / 60.0

	# Potions, meals and festival boosts wait for the player: a brew with seconds
	# left must not boost eight hours away, so they neither count nor run down.
	var on_hold: Array = RecipeManager.active_effects
	RecipeManager.active_effects = []

	# Sum building income at saved productivity (staff happiness persists in the save),
	# with the same season and lasting multipliers a live tick would apply
	var income_per_minute = 0.0
	for b in BuildingManager.placed_buildings:
		if b.is_active:
			income_per_minute += BuildingManager.get_live_income_per_minute(b)
	income_per_minute *= RecipeManager.get_income_multiplier() * TimeManager.get_income_multiplier() * PrestigeManager.get_income_multiplier()

	# One offline minute is one game day, and a day's revenue settles net of the
	# wage bill — so offline earnings are netted the same way, then paid at the
	# idle rate.
	var wage_bill_per_day = 0.0
	for c in CitizenManager.citizens:
		if c.is_employed:
			wage_bill_per_day += c.daily_wage
	var net_per_day = maxf(income_per_minute - wage_bill_per_day, 0.0)
	var offline_gold = net_per_day * offline_minutes * OFFLINE_RATE
	var banked_gold = EconomyManager.add_gold(offline_gold, "Offline earnings") if offline_gold >= 1.0 else 0.0

	# Resource production accrues offline too, at the same idle rate
	var resources_gained := _accrue_offline_resources(offline_minutes * OFFLINE_RATE)
	RecipeManager.active_effects = on_hold

	if banked_gold >= 1.0 or not resources_gained.is_empty():
		# The HUD and the welcome panel may not exist yet on a cold start — defer.
		call_deferred("_show_welcome_back", {
			"gold": banked_gold,
			"resources": resources_gained,
			"seconds_away": delta,
			"seconds_counted": capped_seconds,
			"cap_hours": cap_hours,
		})

# Runs every producing building's output over the offline window, adding the
# resources straight into ResourceManager (which persists on the next save).
func _accrue_offline_resources(offline_minutes: float) -> Dictionary:
	var gained: Dictionary = {}
	for b in BuildingManager.placed_buildings:
		if not b.is_active or b.assigned_staff.is_empty():
			continue
		var production: Dictionary = b.get_level_data().get("resource_production", {})
		if production.is_empty():
			continue
		var yield_mult = BuildingManager.get_yield_multiplier(b)
		for resource_id in production:
			var amount = float(production[resource_id]) * b.assigned_staff.size() * offline_minutes * yield_mult
			if amount <= 0.0:
				continue
			ResourceManager.add(resource_id, amount, "Offline: " + b.get_display_name())
			gained[resource_id] = gained.get(resource_id, 0.0) + amount
	return gained

# GDD core loop, stage 1 ("Return & collect"): a proper welcome-back moment with
# a collect button, not a line that lands silently in the news log. The summary
# is also archived to the news log so it can be looked up later.
func _show_welcome_back(summary: Dictionary) -> void:
	var parts: Array = []
	if summary.gold >= 1.0:
		parts.append("%.0f gold" % summary.gold)
	for res_id in summary.resources:
		parts.append("%d %s" % [int(summary.resources[res_id]), ResourceManager.get_item_label(res_id)])
	if parts.is_empty():
		return
	NewsManager.add("Welcome back! Collected %s while you were away." % _join_readable(parts), false, true)
	SignalBus.show_welcome_back.emit(summary)

func _join_readable(parts: Array) -> String:
	if parts.size() <= 1:
		return "".join(PackedStringArray(parts))
	if parts.size() == 2:
		return "%s and %s" % [parts[0], parts[1]]
	var head: Array = parts.slice(0, parts.size() - 1)
	return "%s, and %s" % [", ".join(PackedStringArray(head)), parts[parts.size() - 1]]

func _rebuild_visuals_from_save() -> void:
	# Towns from before roads and buildings were kept apart: lift any road that
	# runs under a building, or people would walk through its walls.
	for building in BuildingManager.get_all_buildings():
		for c in MapManager.footprint(building):
			if RoadManager.is_road(c):
				RoadManager.erase(c)
	_refresh_road_markers()
	var build_grid = get_node_or_null("BuildGrid")
	for building in BuildingManager.get_all_buildings():
		_spawn_building_node(building)
		if _world():
			_world().clear_details_rect(building.grid_origin, building.get_size())
		if build_grid:
			build_grid.occupy_cells(building.grid_origin, building.get_size(), building.id)
	for npc in CitizenManager.citizens:
		_spawn_citizen_node(npc)
	for cell in RoadManager.road_cells:
		if _world():
			_world().clear_detail(cell)
	if _trees():
		_trees().resync()
	_sync_port_visuals()
	print("[GameManager] Visuals rebuilt from save.")

# The boardwalk out to the port is rotten until the port is repaired.
func _sync_port_visuals() -> void:
	var world = _world()
	if world and world.has_method("set_port_repaired"):
		world.set_port_repaired(BuildingManager.has_working_trade_port())
