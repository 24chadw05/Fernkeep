class_name Landmark
extends Node2D

# A fixed place in the vale (MapLayout.LANDMARKS): the ruins, the standing stones,
# the beekeeper's meadow and the lake jetty. Nothing can be built there; tapping
# one takes you to what it's for.

var id: String = ""

func setup(landmark_id: String) -> void:
	id = landmark_id
	name = "Landmark_" + id
	var d: Dictionary = MapLayout.LANDMARKS[id]
	position = Iso.to_world(Vector2(d["origin"]) + Vector2(d["size"]) / 2.0)
	z_index = 0
	y_sort_enabled = false
	if SpriteDB.tex(id, "shadow"):
		var sh := Sprite2D.new()
		sh.texture = SpriteDB.tex(id, "shadow")
		sh.centered = false
		sh.offset = -SpriteDB.shadow_anchor(id)
		sh.z_index = -5
		sh.modulate = Color(1, 1, 1, 0.8)
		add_child(sh)
	_body = Sprite2D.new()
	_body.texture = SpriteDB.tex(id)
	_body.centered = false
	_body.offset = -SpriteDB.anchor(id)
	add_child(_body)
	_snow = Sprite2D.new()
	_snow.texture = SpriteDB.tex(id, "snow")
	_snow.centered = false
	_snow.offset = _body.offset
	add_child(_snow)
	_glow = Sprite2D.new()
	_glow.texture = SpriteDB.tex(id, "glow")
	_glow.centered = false
	_glow.offset = _body.offset
	_glow.material = BuildingNode.additive()
	add_child(_glow)

var _body: Sprite2D
var _snow: Sprite2D
var _glow: Sprite2D

func _process(_delta: float) -> void:
	_snow.modulate.a = BuildingNode.snow
	_snow.visible = BuildingNode.snow > 0.01
	_glow.modulate.a = BuildingNode.night
	_glow.visible = BuildingNode.night > 0.01

func is_hit(at: Vector2) -> bool:
	if _body.texture == null:
		return false
	var p := to_local(at) - _body.offset
	return Rect2(Vector2.ZERO, _body.texture.get_size()).has_point(p) and _body.is_pixel_opaque(_body.to_local(at))

func activate() -> void:
	var tw := create_tween()
	tw.tween_property(_body, "scale", Vector2(1.02, 0.98), 0.07)
	tw.tween_property(_body, "scale", Vector2.ONE, 0.16).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	match id:
		"ruins": _forage("ruins")
		"apiary": _forage("meadow")
		"jetty":
			if FishingManager.water_blocker("lake") != "":
				SignalBus.show_notification.emit("The old jetty on Mirror Lake. %s to fish here." % FishingManager.water_blocker("lake"))
			else:
				SignalBus.go_fishing.emit("lake")
		"standing_stones": _offering()

func _forage(ground: String) -> void:
	var g: Dictionary = ForageManager.GROUNDS[ground]
	if ProgressionManager.player_level < int(g["min_level"]):
		SignalBus.show_notification.emit("%s. Reach level %d to explore it." % [g["name"], int(g["min_level"])])
	else:
		SignalBus.go_foraging.emit(ground)

# The stones like herbs. Leave some, once a season, and they return the favour.
const OFFERING := 5.0
const GIFTS := [
	["The Stones Hum", {"income_bonus": 0.10}], ["A Light Heart", {"city_happiness_bonus": 6.0}],
	["Green Whispers", {"farm_yield_bonus": 0.30}], ["Far-Carried Songs", {"reputation_gain_bonus": 0.30}],
]

func _offering() -> void:
	var stamp := "stones_%d_%d" % [TimeManager.current_year, TimeManager.current_season_index]
	if stamp in QuestManager.permanent_unlocks:
		SignalBus.show_notification.emit("The stones are quiet. Come back when the season turns.")
	elif not ResourceManager.can_afford("herbs", OFFERING):
		SignalBus.show_notification.emit("The old altar is bare. It looks as if herbs were once left here (%d)." % int(OFFERING))
	else:
		ResourceManager.spend("herbs", OFFERING, "Offering")
		QuestManager.permanent_unlocks = QuestManager.permanent_unlocks.filter(func(f): return not str(f).begins_with("stones_"))
		QuestManager.permanent_unlocks.append(stamp)
		var g: Array = GIFTS[randi() % GIFTS.size()]
		RecipeManager.add_timed_effect("stones", g[0], g[1], 5.0 * TimeManager.DAY_LENGTH_SECONDS, false)
		AudioManager.play("sparkle")
		SignalBus.show_notification.emit("%s: %s for five days." % [g[0], RecipeManager.describe_effect(g[1])])
