extends Node

# StallManager — the farmers' market. Once a day you can mind your own stall:
# pick up to four goods to lay out, then haggle with a queue of customers.
# Every customer has a hidden limit. Ask under it and they buy; ask a little over
# and they come back with a better offer; push your luck and they walk.
# A fair price (well under the limit) builds a streak, and a streak brings tips.

signal charges_changed(charges: int)
signal sold(resource_id: String, quantity: int, gold: float)

const MAX_CHARGES: int = 2
const MARKET_DAYS: int = 3          # the square fills every third day
const CUSTOMERS: int = 7
const GOODS: int = 4
const FAIR: float = 0.85           # asking under this share of their limit pleases them
const STREAK_TIP: float = 0.05
const MAX_TIP: float = 0.30

# id → how freely they spend, how many knocks they'll take, how much they buy
const KINDS: Dictionary = {
	"villager":  {"purse": [0.85, 1.25], "patience": 3, "qty": [1, 3], "lines": ["Something for the pot tonight.", "How much for these, then?", "My neighbour says yours are the best."]},
	"cook":      {"purse": [1.05, 1.45], "patience": 3, "qty": [2, 5], "lines": ["I need these before the evening rush.", "Fresh? They'd better be fresh.", "I've twenty mouths to feed."]},
	"miser":     {"purse": [0.65, 0.95], "patience": 4, "qty": [1, 3], "lines": ["Daylight robbery, I expect.", "I'll give you a fair price. A very fair price.", "In my day these were a copper a dozen."]},
	"traveller": {"purse": [1.15, 1.65], "patience": 2, "qty": [1, 4], "lines": ["My carriage leaves shortly.", "We can't get these where I'm from!", "I'll take some for the road."]},
	"noble":     {"purse": [1.4, 2.1], "patience": 1, "qty": [1, 2], "lines": ["Do be quick about it.", "I don't haggle. Often.", "Wrap them nicely."]},
}

var charges: int = 1
var total_sales: int = 0
var best_day: float = 0.0

# the session in progress (never saved: closing the stall simply ends it)
var stock: Array = []
var queue: Array = []
var takings: float = 0.0
var streak: int = 0
var served: int = 0

func _ready() -> void:
	TimeManager.new_day.connect(_on_new_day)

func _on_new_day(d: int, _s: String, _y: int) -> void:
	if d % MARKET_DAYS == 0 and charges < MAX_CHARGES:
		charges += 1
		charges_changed.emit(charges)

func blocker() -> String:
	if not BuildingManager.has_building_type("market"):
		return "Build a market first"
	if charges <= 0:
		return "The next market day is in %s" % UIKit.plural(MARKET_DAYS - TimeManager.current_day % MARKET_DAYS, "day")
	if sellable().is_empty():
		return "You have nothing to sell yet"
	return ""

func sellable() -> Array:
	return ResourceManager.ITEM_INFO.keys().filter(func(r): return r != "water" and ResourceManager.get_amount(r) >= 1.0 and MarketManager.get_current_value(r) > 0.0)

func open_stall(goods: Array) -> bool:
	if blocker() != "" or goods.is_empty():
		return false
	charges -= 1
	charges_changed.emit(charges)
	stock = goods.slice(0, GOODS)
	takings = 0.0
	streak = 0
	served = 0
	queue.clear()
	for i in CUSTOMERS:
		queue.append(_roll_kind())
	ProgressionManager.reward_xp("foraging_trip")
	return true

func _roll_kind() -> String:
	var r := randf()
	var fame := clampf(ReputationManager.reputation / 500.0, 0.0, 1.0)
	if r < 0.06 + 0.12 * fame: return "noble"
	if r < 0.26 + 0.14 * fame: return "traveller"
	if r < 0.46 + 0.10 * fame: return "cook"
	if r < 0.62 + 0.06 * fame: return "miser"
	return "villager"

# The next customer, or {} when the queue (or the stock) has run out.
func next_customer() -> Dictionary:
	var left := stock.filter(func(r): return ResourceManager.get_amount(r) >= 1.0)
	if queue.is_empty() or left.is_empty():
		return {}
	var kind: String = queue.pop_front()
	var k: Dictionary = KINDS[kind]
	var res: String = left[randi() % left.size()]
	var qty := mini(randi_range(int(k["qty"][0]), int(k["qty"][1])), int(ResourceManager.get_amount(res)))
	var worth := MarketManager.get_current_value(res) * qty
	var limit := maxf(1.0, worth * randf_range(float(k["purse"][0]), float(k["purse"][1])))
	return {
		"kind": kind, "resource": res, "quantity": qty, "worth": worth, "limit": limit,
		"offer": maxf(1.0, roundf(limit * randf_range(0.55, 0.78))), "patience": int(k["patience"]),
		"line": k["lines"][randi() % k["lines"].size()], "face": randi() % 12,
	}

# Name a price for the whole lot. Returns "sold", "counter" or "left"; the
# customer dictionary is updated in place (offer, patience, line).
func ask(c: Dictionary, price: float) -> String:
	# The day goes on behind the stall: a tavern may have cooked what they wanted.
	if not ResourceManager.can_afford(c["resource"], float(c["quantity"])):
		c["short"] = true
		c["line"] = "None left? Never mind, then."
		return "left"
	if price <= float(c["offer"]) or price <= float(c["limit"]):
		_sell(c, price)
		return "sold"
	c["patience"] = int(c["patience"]) - (1 if price <= float(c["limit"]) * 1.2 else 2)
	if int(c["patience"]) <= 0:
		streak = 0
		c["line"] = ["I'll try elsewhere.", "At that price? Good day.", "You must be joking."][randi() % 3]
		return "left"
	c["offer"] = roundf(lerpf(float(c["offer"]), float(c["limit"]), randf_range(0.35, 0.6)))
	c["line"] = ["Too dear. Call it %d.", "Hmm. I could go to %d.", "%d, and that's me being kind."][randi() % 3] % int(c["offer"])
	return "counter"

func _sell(c: Dictionary, price: float) -> void:
	if not ResourceManager.spend(c["resource"], float(c["quantity"]), "Stall"):
		return
	var fair := price <= float(c["limit"]) * FAIR
	streak = streak + 1 if fair else 0
	c["tip"] = roundf(price * minf(streak * STREAK_TIP, MAX_TIP))
	c["fair"] = fair
	var total: float = price + float(c["tip"])
	takings += total
	served += 1
	total_sales += 1
	EconomyManager.add_gold(total, "Market stall")
	sold.emit(c["resource"], int(c["quantity"]), total)

# Shut up shop: returns the summary for the day.
func close_stall() -> Dictionary:
	var rep := floorf(served / 3.0)
	if rep > 0.0:
		ReputationManager.add_reputation(rep, "A good day at the stall")
	var record := takings > best_day
	best_day = maxf(best_day, takings)
	queue.clear()
	stock.clear()
	return {"takings": takings, "served": served, "reputation": rep, "record": record and takings > 0.0}

func reset() -> void:
	charges = 1; total_sales = 0; best_day = 0.0
	stock.clear(); queue.clear()
	charges_changed.emit(charges)

func to_dict() -> Dictionary:
	return {"charges": charges, "total_sales": total_sales, "best_day": best_day}

func from_dict(d: Dictionary) -> void:
	charges = clampi(int(d.get("charges", 1)), 0, MAX_CHARGES)
	total_sales = int(d.get("total_sales", 0))
	best_day = float(d.get("best_day", 0.0))
	charges_changed.emit(charges)
