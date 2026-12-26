class_name LessonBook
extends RefCounted

# What each lesson says. Every number, price and "used for" is read from the
# managers and data files as the page is made, so a lesson can't drift away from
# the game it describes.
#
#   {title, icon, accent, picture, line,
#    steps:  [[icon, text]]            how it works
#    gives:  heading for the row below
#    items:  [{item | icon | building, count, name, text: [lines]}]
#    go:     what the main button says
#    opens:  the window it leads to}

const DOCK := {"quests": "quests", "forage": "forage", "kitchen": "kitchen", "fish": "fish", "ledger": "ledger"}

static func title(id: String) -> String:
	return page(id).get("title", id)

static func page(id: String) -> Dictionary:
	match id:
		"quests": return _quests()
		"town_hall": return _town_hall()
		"forage": return _forage()
		"kitchen": return _kitchen()
		"adventure": return _adventure()
		"decor": return _decor()
		"fish": return _fish()
		"ledger": return _ledger()
		"mining_operation": return _mine()
		"farm": return _farm()
		"festival": return _festival()
		"market": return _market()
		"stall": return _stall()
		"guild_hall": return _guild()
		"trade_port": return _port()
		"magic_tower": return _tower()
		"blacksmith": return _smith()
		"caravan": return _caravan()
	return {}

# Take them there. layer is the CanvasLayer the windows live in.
static func go(id: String, layer: Node) -> void:
	match id:
		"quests": SignalBus.open_quest_panel.emit()
		"town_hall":
			SignalBus.open_town_hall_panel.emit(_first("town_hall"))
			layer.get_node("TownHallPanel")._show_tab("hall")
		"forage": SignalBus.open_forage_panel.emit()
		"kitchen": SignalBus.open_kitchen_panel.emit()
		"adventure": SignalBus.open_adventure_panel.emit()
		"decor": layer.get_node("BuildMenu").show_tab("decor")
		"fish": SignalBus.open_fishing_panel.emit()
		"ledger": SignalBus.open_revenue_panel.emit()
		"festival": SignalBus.open_festival_panel.emit()
		"stall": SignalBus.open_stall_panel.emit()
		"caravan": SignalBus.open_caravan_panel.emit()
		"trade_port":
			if BuildingManager.has_working_trade_port():
				SignalBus.open_trade_port_panel.emit(_first(id))
			else:
				SignalBus.open_building_inspector.emit(_first(id))
		_:
			var b := _first(id)
			if b == null:
				layer.get_node("BuildMenu").show_tab("buildings")
				return
			match id:
				"market": SignalBus.open_market_panel.emit(b)
				"guild_hall": SignalBus.open_guild_hall_panel.emit(b)
				"magic_tower": SignalBus.open_magic_tower_panel.emit(b)
				_: SignalBus.open_building_inspector.emit(b)

# ── pages ────────────────────────────────────────────────────────────────────

static func _quests() -> Dictionary:
	return {"title": "Quests", "icon": "quests", "accent": "red", "picture": UIKit.portrait_by_index(3),
		"line": "Your people have plans and troubles. Help them, and they pay you back.",
		"steps": [["people", "Quests come by themselves as the town grows."],
			["check", "Do what one asks. It keeps count for you."],
			["gift", "The reward is yours the moment it's done."]],
		"gives": "What you get", "items": [
			{"icon": "gold", "name": "Gold", "text": ["Building, upgrades and wages"]},
			{"icon": "xp", "name": "Experience", "text": ["New levels open new things", "+%d for every quest" % int(ProgressionManager.XP_REWARDS["quest_completed"])]},
			{"icon": "reputation", "name": "Reputation", "text": ["More people want to live here"]}],
		"go": "See your quests", "opens": "QuestPanel"}

static func _town_hall() -> Dictionary:
	var th := _first("town_hall")
	var steps: Array = []
	var items: Array = []
	var step := KitBuilding.next_step(th) if th else {}
	if step.is_empty():
		steps.append(["build", "It gives you %d building plots." % BuildingManager.get_building_slot_limit()])
		steps.append(["people", "Up to %d citizens can live here." % BuildingManager.get_total_citizen_cap()])
	else:
		var now := th.get_level_data()
		steps.append(["build", "More building plots: %d now, %d after the next upgrade." % [int(now.get("building_slots", 0)), int(step.data.get("building_slots", 0))]])
		steps.append(["people", "Room for more people: %d now, then %d." % [int(now.get("citizen_cap", 0)), int(step.data.get("citizen_cap", 0))]])
		items = _cost_items(KitBuilding.next_cost(th))
	var opens: Array = []
	for lvl in range(2, BuildingManager.MAX_GLOBAL_LEVEL + 1):
		for id in ProgressionManager.town_hall_opens(lvl):
			opens.append(("%s at level %d" if opens.is_empty() else "%s at %d") % [DataManager.get_building(id)["name"], lvl])
	steps.append(["key", "It opens new buildings: %s." % ", ".join(PackedStringArray(opens))])
	return {"title": "The Town Hall", "icon": "town", "accent": "violet", "picture": UIKit.building_thumb("town_hall"),
		"line": "Every town is as big as its Town Hall. Raise it when you run out of room.",
		"steps": steps, "gives": "The next upgrade needs", "items": items,
		"go": "See the hall", "opens": "TownHallPanel"}

static func _forage() -> Dictionary:
	var items: Array = []
	var pool: Array = ForageManager.COMMON_POOL.duplicate()
	pool.append_array(ForageManager.SEASON_POOL.get(TimeManager.get_season_name(), []))
	for e in pool:
		if not items.any(func(i): return i["item"] == e[0]):
			items.append(_item(e[0]))
	return {"title": "Foraging", "icon": "forage", "accent": "green", "picture": _scene("forest"),
		"line": "Walk out into the wild and bring home what you find.",
		"steps": [["tree", "Pick a place. New ones open as you level up."],
			["forage", "Tap what you see. Searching a bush takes longer."],
			["clock", "Up to %d trips saved up. You get one back each day." % ForageManager.MAX_CHARGES]],
		"gives": "What you get", "items": items.slice(0, 4),
		"go": "Go foraging", "opens": "TripPanel"}

static func _kitchen() -> Dictionary:
	# what goes into the dishes they know: first those they could cook today, then
	# the commonest
	var tally := {}
	for id in RecipeManager.unlocked_dishes:
		var d := DataManager.get_dish(id)
		if int(d.get("tavern_tier_required", 1)) <= RecipeManager.get_best_tier("tavern"):
			for r in d.get("ingredients", {}):
				tally[r] = int(tally.get(r, 0)) + (100 if CookingManager._within_reach(d) else 1)
	var ids: Array = tally.keys()
	ids.sort_custom(func(a, b): return tally[a] > tally[b])
	var items: Array = []
	for r in ids.slice(0, 4):
		var from := sources(r)
		items.append({"item": r, "name": ResourceManager.get_item_label(r), "text": [_first_use(r, "Cooking").trim_prefix("Cooking: "), "From: %s" % _some(from)]})
	return {"title": "The Kitchen", "icon": "kitchen", "accent": "red", "picture": UIKit.building_thumb("tavern"),
		"line": "Townsfolk come to the Tavern hungry. Cook what they ask for.",
		"steps": [["people", "Up to %d people ask for a dish. Each waits %d days." % [CookingManager.MAX_REQUESTS, CookingManager.REQUEST_DAYS]],
			["kitchen", "Add the ingredients in order, then keep the fire in the green."],
			["star", "Up to 3 stars. A good meal brings reputation and a bonus for the town."]],
		"gives": "What goes in the pot", "items": items,
		"go": "Go to the Kitchen", "opens": "KitchenPanel"}

static func _adventure() -> Dictionary:
	var loot: Array = []
	for p in AdventureManager.data.get("postings", {}).values():
		if int(p.get("min_level", 1)) <= ProgressionManager.player_level:
			for r in p.get("loot", {}):
				if not (r in loot):
					loot.append(r)
	var items: Array = [{"icon": "gold", "name": "Gold", "text": ["Building, upgrades and wages"]},
		{"icon": "reputation", "name": "Reputation", "text": ["More people want to live here"]}]
	for r in loot.slice(0, 2):
		items.append(_item(r))
	return {"title": "Tavern Quests", "icon": "sword", "accent": "red", "picture": _scene("ruins"),
		"line": "Strangers pin notices to the Tavern wall. Go and see what they want.",
		"steps": [["quests", "Tap the Tavern, then Notice board. There are %d notices, new each morning." % AdventureManager.BOARD_SIZE],
			["people", "Take up to %d citizens. The right trade gives +%d%% to a choice." % [AdventureManager.MAX_PARTY, roundi(AdventureManager.SKILL_BONUS * 100.0)]],
			["heart", "You have %d hearts. Lose them all and half your finds are gone." % AdventureManager.HEARTS],
			["clock", "Afterwards your people rest for %d days." % AdventureManager.REST_DAYS]],
		"gives": "What you can win", "items": items,
		"go": "Read the notices", "opens": "AdventurePanel"}

static func _decor() -> Dictionary:
	var items: Array = []
	for id in ["flower_bed", "bench", "lamp", "well"]:
		items.append({"building": id, "name": DataManager.get_building(id)["name"],
			"text": ["%d gold" % int(DataManager.get_building_level_data(id, 1, 1).get("gold_cost", 0)), "Makes homes nearby happier"]})
	return {"title": "A Lovelier Town", "icon": "tree", "accent": "green", "picture": UIKit.building_thumb("fountain"),
		"line": "Pretty streets and good roads make people happy, and happy people work harder.",
		"steps": [["heart", "Decorations within %d tiles of a home give up to +%d happiness." % [int(CitizenManager.BEAUTY_RADIUS), int(CitizenManager.MAX_BEAUTY)]],
			["tree", "Mix them. Different ones count for more than many the same."],
			["road", "Join every building to a road. People hate walking to work over grass."]],
		"gives": "A few to start with", "items": items,
		"go": "Decorate", "opens": "BuildMenu"}

static func _fish() -> Dictionary:
	var items: Array = []
	for f in FishingManager.CATCH_TABLE:
		if int(f["min_level"]) <= ProgressionManager.player_level:
			items.append(_item(f["id"]))
	return {"title": "Fishing", "icon": "../icons/fish", "accent": "blue", "picture": _scene("river"),
		"line": "A quiet hour by the water, and something for the pot.",
		"steps": [["../icons/fish", "Cast, and wait for a bite. You get %d casts a trip." % FishingManager.CASTS_PER_TRIP],
			["check", "Stop the marker inside the green to land it."],
			["clock", "Up to %d trips saved up. You get one back each day." % FishingManager.MAX_CHARGES]],
		"gives": "What you get", "items": items,
		"go": "Go fishing", "opens": "TripPanel"}

static func _ledger() -> Dictionary:
	return {"title": "The Ledger", "icon": "ledger", "accent": "gold", "picture": UIKit.icon("ledger"),
		"line": "Every coin in and out of town, and who earned it.",
		"steps": [["clock", "Takings build up all day. A day lasts %s." % _minutes(TimeManager.DAY_LENGTH_SECONDS)],
			["wage", "At day's end wages are paid out of them first."],
			["gold", "What's left goes into your purse."]],
		"gives": "What to look for", "items": [
			{"icon": "gold", "name": "Businesses", "text": ["What each one earns, less its wages"]},
			{"icon": "house", "name": "Homes", "text": ["The rent your people pay"]},
			{"icon": "arrow_up", "name": "Profit a day", "text": ["Below zero? Hire fewer, or earn more"]}],
		"go": "Open the Ledger", "opens": "RevenuePanel"}

static func _mine() -> Dictionary:
	var made: Dictionary = DataManager.get_building_level_data("mining_operation", 1, 1)
	var steps := [_build_step("mining_operation"),
		["people", "Hire someone. Each worker digs %s stone a day." % UIKit.amount(float(made["resource_production"]["stone"]))],
		["arrow_up", "Upgrade it for richer stone and more jobs."]]
	return _building("mining_operation", "job", "gold", "Stone for bigger buildings, dug out of the hills.", steps, "What you get", _made_by("mining_operation"))

static func _farm() -> Dictionary:
	var made: Dictionary = DataManager.get_building_level_data("farm", 1, 1)["resource_production"]
	var per: Array = []
	for r in made:
		per.append("%s %s" % [UIKit.amount(float(made[r])), ResourceManager.get_item_label(r).to_lower()])
	var steps := [_build_step("farm"),
		["people", "Hire someone. Each worker brings in %s a day." % " and ".join(PackedStringArray(per))],
		["season_summer", "Summer doubles the harvest."]]
	return _building("farm", "tree", "green", "Food from your own fields.", steps, "What you get", _made_by("farm").slice(0, 4))

static func _festival() -> Dictionary:
	var f := FestivalManager.current_festival()
	return {"title": "Festivals", "icon": "festival", "accent": "violet", "picture": UIKit.season_icon(TimeManager.current_season_index),
		"line": "Every season brings a festival. This one is %s." % UIKit.clean(str(f["name"])).replace("The ", "the "),
		"steps": [["chest", "Gather what it needs. You have until the season ends."],
			["festival", "Host it from the purple tag above the dock, once a season."],
			["gift", "It brings %d gold, %d reputation, and %d days of good cheer." % [int(f["reward_gold"]), int(f["reward_reputation"]), int(FestivalManager.BUFF_DAYS)]]],
		"gives": "What it needs", "items": _cost_items(f["cost"]),
		"go": "See the festival", "opens": "FestivalPanel"}

static func _market() -> Dictionary:
	var items: Array = []
	for r in _to_sell(4):
		items.append({"item": r, "count": floorf(ResourceManager.get_amount(r)), "name": ResourceManager.get_item_label(r), "text": [_first_use(r, "Sells")]})
	if items.size() < 2:
		items = _cost_items(DataManager.get_building_level_data("market", 1, 1).get("resource_cost", {}))
	return _building("market", "scales", "gold", "Buy what you're short of, and sell what you have too much of.",
		[_build_step("market"),
		["scales", "Prices move. Selling a lot at once brings them down."],
		["caravan", "Dearer goods are ordered, and take %s to come." % _days(MarketManager.DELIVERY_DAYS_BY_TIER[1])],
		["people", "Your people buy their food here, and you earn from it."]],
		"What you could sell" if _to_sell(4).size() >= 2 else "What it needs", items)

static func _stall() -> Dictionary:
	var items: Array = []
	for r in _to_sell(4):
		items.append({"item": r, "count": floorf(ResourceManager.get_amount(r)), "name": ResourceManager.get_item_label(r), "text": ["Worth about %d each" % maxi(1, roundi(MarketManager.get_current_value(r)))]})
	return {"title": "Your Market Stall", "icon": "market", "accent": "green", "picture": UIKit.building_thumb("market"),
		"line": "Mind the stall yourself, and haggle for a better price.",
		"steps": [["chest", "Lay out up to %d kinds of goods." % StallManager.GOODS],
			["people", "%d customers come. Name a price; ask too much and they leave." % StallManager.CUSTOMERS],
			["heart", "Fair prices in a row earn tips, up to %d%%." % roundi(StallManager.MAX_TIP * 100.0)],
			["clock", "A market day comes round every %d days." % StallManager.MARKET_DAYS]],
		"gives": "Ready to sell", "items": items,
		"go": "Set out the stall", "opens": "StallPanel"}

static func _guild() -> Dictionary:
	return _building("guild_hall", "guild", "blue", "Guilds post contracts. Bring them goods and they pay well.",
		[_build_step("guild_hall"),
		["quests", "%d contracts at a time, each asking for goods from your stores." % GuildHallManager.QUESTS_PER_TIER[1]],
		["clock", "New ones come every %d minutes, or %d with a Taskmaster on staff." % [roundi(GuildHallManager.BASE_REFRESH_UNSTAFFED / 60.0), roundi(GuildHallManager.REFRESH_STAFFED_MAX / 60.0)]]],
		"What you get", [
			{"icon": "gift", "name": "Gold or goods", "text": ["Worth %s what you hand over" % ("twice" if GuildHallManager.REWARD_VALUE_MULT == 2.0 else "%s times" % UIKit.amount(GuildHallManager.REWARD_VALUE_MULT))]},
			{"icon": "xp", "name": "Experience", "text": ["+%d for every contract" % int(ProgressionManager.XP_REWARDS["quest_completed"])]},
			{"icon": "people", "name": "Taskmaster", "text": ["Takes %d%% of each reward to begin with" % roundi(GuildHallManager.CUT_MIN * 100.0)]}])

static func _port() -> Dictionary:
	var working := BuildingManager.has_working_trade_port()
	var steps := [["port", "Repair the old port down on the coast."] if not working else ["port", "Your port is working. Ships have started to call."],
		["scales", "%d offers off the ships. You pay in goods, not gold." % TradePortManager.OFFER_COUNT],
		["gift", "Each is %d to %d%% cheaper than it's worth." % [roundi(TradePortManager.DISCOUNT_MIN * 100.0), roundi(TradePortManager.DISCOUNT_MAX * 100.0)]],
		["clock", "New ships come every %d minutes." % roundi(TradePortManager.REROLL_SECONDS / 60.0)]]
	var th := _first("trade_port")
	var items := _cost_items(KitBuilding.next_cost(th)) if th and not working else []
	items.append({"icon": "../icons/fish", "name": "The Long Pier", "text": ["A working port lets you fish the open sea"]})
	return {"title": "The Trade Port", "icon": "port", "accent": "blue", "picture": _scene("sea"),
		"line": "Swap what you have for what you need, straight off the ships.",
		"steps": steps, "gives": "And with it" if working else "Repairs need", "items": items,
		"go": "Go to the port", "opens": "TradePortPanel" if working else "BuildingInspector"}

static func _tower() -> Dictionary:
	var items: Array = []
	var first := {}
	for id in RecipeManager.unlocked_potions:
		var p := DataManager.get_potion(id)
		if first.is_empty():
			first = p
		for r in p.get("ingredients", {}):
			if not items.any(func(i): return i["item"] == r):
				items.append({"item": r, "name": ResourceManager.get_item_label(r), "text": [_first_use(r, "Potions").trim_prefix("Potions: "), "From: %s" % _some(sources(r))]})
	var steps := [_build_step("magic_tower"), ["potion", "Choose a potion and put in its ingredients. One brews at a time."]]
	if not first.is_empty():
		steps.append(["sparkle", "%s: %s for %s minutes." % [first["name"], RecipeManager.describe_effect(first.get("effect", {})), UIKit.amount(float(first.get("duration_minutes", 0)))]])
	return _building("magic_tower", "potion", "violet", "Brew potions that help the whole town.", steps, "What goes in", items.slice(0, 4))

static func _smith() -> Dictionary:
	var who := "Someone in town"
	for c in CitizenManager.citizens:
		if c.good_skill == "blacksmith":
			who = c.first_name
			break
	return _building("blacksmith", "job", "red", "%s knows the forge. Build one, and they can work at it." % who,
		[_build_step("blacksmith"),
		["people", "Give the job to a blacksmith. The right trade makes for a happy worker."],
		["gold", "The forge earns gold every day. It pays best fully staffed."]],
		"What it needs", _cost_items(DataManager.get_building_level_data("blacksmith", 1, 1).get("resource_cost", {})))

static func _caravan() -> Dictionary:
	var items: Array = []
	for d in CaravanManager.deals:
		var r := str(d["get_res"])
		if r != "" and not items.any(func(i): return i["item"] == r):
			items.append(_item(r))
	for d in CaravanManager.deals:
		var r := str(d["give_res"])
		if r != "" and items.size() < 3 and not items.any(func(i): return i["item"] == r):
			items.append({"item": r, "name": ResourceManager.get_item_label(r), "text": ["They want to buy this", _first_use(r, "Sells")]})
	return {"title": "Caravans", "icon": "caravan", "accent": "blue", "picture": UIKit.icon("caravan"),
		"line": "Merchants on the road stop at your Market with a few good deals.",
		"steps": [["clock", "They stay %d days, then move on." % CaravanManager.STAY_DAYS],
			["scales", "Each deal is good for one trade. They sell at 30% off."],
			["reputation", "Every trade spreads your name a little."],
			["road", "Keep a road from the forest gate to the Market for them."]],
		"gives": "On the wagons today", "items": items.slice(0, 4),
		"go": "See the deals", "opens": "CaravanPanel"}

# ── parts ────────────────────────────────────────────────────────────────────

static func _building(id: String, icon: String, accent: String, line: String, steps: Array, gives: String, items: Array) -> Dictionary:
	var name := str(DataManager.get_building(id)["name"])
	var there := _first(id) != null
	var opens := "BuildMenu"
	if there:
		opens = {"market": "MarketPanel", "guild_hall": "GuildHallPanel", "magic_tower": "MagicTowerPanel"}.get(id, "BuildingInspector")
	return {"title": name, "icon": icon, "accent": accent, "picture": UIKit.building_thumb(id), "line": line, "steps": steps,
		"gives": gives, "items": items, "go": ("Visit the %s" % name) if there else "Build one", "opens": opens}

static func _first(id: String) -> PlacedBuilding:
	var all := BuildingManager.get_buildings_of_type(id)
	return all[0] if not all.is_empty() else null

static func _scene(name: String) -> Texture2D:
	return load("res://assets/ui/kit/scene_%s.jpg" % name)

static func _build_step(id: String) -> Array:
	if _first(id) != null:
		return ["check", "You already have one standing."]
	var l := DataManager.get_building_level_data(id, 1, 1)
	var parts: Array = ["%s gold" % UIKit.num(float(l["gold_cost"]) * QuestManager.get_cost_multiplier())]
	for r in l.get("resource_cost", {}):
		parts.append("%d %s" % [int(l["resource_cost"][r]), ResourceManager.get_item_label(r).to_lower()])
	return ["build", "Build one for %s." % _list(parts)]

static func _list(parts: Array) -> String:
	if parts.size() < 2:
		return "".join(PackedStringArray(parts))
	return "%s and %s" % [", ".join(PackedStringArray(parts.slice(0, -1))), parts[-1]]

# A good and what it's for: a couple of reasons at most.
static func _item(r: String) -> Dictionary:
	return {"item": r, "name": ResourceManager.get_item_label(r), "text": why(r)}

static func why(r: String, most: int = 2) -> Array:
	var uses := ResourceManager.uses_of(r)
	if uses.is_empty():
		return ["Too fine to sell. Keep it safe."]
	return uses.slice(0, most)

static func _first_use(r: String, kind: String) -> String:
	for u in ResourceManager.uses_of(r):
		if str(u).begins_with(kind):
			return u
	return why(r, 1)[0]

static func _cost_items(cost: Dictionary) -> Array:
	var out: Array = []
	for r in cost:
		if r == "gold":
			out.append({"item": r, "count": float(cost[r]), "name": "Gold", "text": ["You have %s" % UIKit.num(EconomyManager.gold)]})
		else:
			out.append({"item": r, "count": float(cost[r]), "name": ResourceManager.get_item_label(r),
				"text": ["You have %s" % UIKit.num(floorf(ResourceManager.get_amount(r))), "From: %s" % _some(sources(r))]})
	return out

# What a building turns out, and from which upgrade.
static func _made_by(id: String) -> Array:
	var out: Array = []
	for t in DataManager.get_building(id)["tiers"]:
		for l in t["levels"]:
			for r in l.get("resource_production", {}):
				if out.any(func(i): return i["item"] == r):
					continue
				var text := why(r)
				if int(t["tier"]) > 1 or int(l["level"]) > 1:
					text = [text[0], "From %s" % (("level %d" % int(l["level"])) if int(t["tier"]) == 1 else KitBuilding.step_name(int(t["tier"]), int(l["level"])).to_lower().replace("tier ii", "tier II"))]
				out.append({"item": r, "name": ResourceManager.get_item_label(r), "text": text})
	return out

static func _to_sell(n: int) -> Array:
	var ids := StallManager.sellable()
	ids.sort_custom(func(a, b): return ResourceManager.get_amount(a) * MarketManager.get_current_value(a) > ResourceManager.get_amount(b) * MarketManager.get_current_value(b))
	return ids.slice(0, n)

# Where a good comes from, read from the tables that hand it out. Places the
# town can reach now come first; if there are none, the one to look forward to.
static func sources(r: String) -> Array:
	var level: int = ProgressionManager.player_level
	var out: Array = []
	var later: Array = []
	for id in ["logging_camp", "mining_operation", "farm"]:
		var name := str(DataManager.get_building(id)["name"])
		if DataManager.get_building_level_data(id, 1, 1).get("resource_production", {}).has(r):
			out.append("a %s" % name)
			continue
		for t in DataManager.get_building(id)["tiers"]:
			if t["levels"].any(func(l): return l.get("resource_production", {}).has(r)):
				later.append("an upgraded %s" % name)
				break
	var wild: Array = ForageManager.COMMON_POOL.duplicate()
	for s in ForageManager.SEASON_POOL.values():
		wild.append_array(s)
	if wild.any(func(e): return e[0] == r):
		out.append("foraging")
	elif r in ForageManager.ENCHANTED_BY_SEASON.values():
		(out if level >= ForageManager.ENCHANTED_MIN_LEVEL else later).append("foraging, from level %d" % ForageManager.ENCHANTED_MIN_LEVEL)
	else:
		for g in ForageManager.GROUNDS.values():
			if g["extra"].any(func(e): return e[0] == r):
				var there: bool = level >= int(g["min_level"])
				(out if there else later).append("foraging" if there else "%s, from level %d" % [g["name"], int(g["min_level"])])
				break
	for f in FishingManager.CATCH_TABLE:
		if f["id"] == r:
			var bites: bool = level >= int(f["min_level"])
			(out if bites else later).append("fishing" if bites else "fishing, from level %d" % int(f["min_level"]))
	if MarketManager.goods.has(r):
		if BuildingManager.has_building_type("market"):
			out.append("the Market")
		else:
			later.push_front("a Market")
	return out + later

static func _some(from: Array) -> String:
	return " or ".join(PackedStringArray(from.slice(0, 2))) if not from.is_empty() else "a lucky find"

static func _days(d: float) -> String:
	return "a day" if is_equal_approx(d, 1.0) else "%s days" % UIKit.amount(d)

static func _minutes(s: float) -> String:
	return "a minute" if is_equal_approx(s, 60.0) else "%s minutes" % UIKit.amount(s / 60.0)
