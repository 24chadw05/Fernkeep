class_name SpriteDB
extends RefCounted

# Anchors and marker points for every rendered sprite (data/sprites.json, written
# by tools/blender/fk.py). "a" is the pixel of the footprint's centre, "sa" the
# same for the shadow image; smoke / lights / arcane / water are pixel offsets
# from that centre.

static var _db: Dictionary = {}

static func info(key: String) -> Dictionary:
	if _db.is_empty():
		_db = JSON.parse_string(FileAccess.get_file_as_string("res://data/sprites.json"))
	return _db.get("buildings/" + key, {})

static func path(key: String, layer: String = "") -> String:
	return "res://assets/buildings/%s%s.png" % [key, "_" + layer if layer != "" else ""]

static func tex(key: String, layer: String = "") -> Texture2D:
	var p := path(key, layer)
	return load(p) if ResourceLoader.exists(p) else null

static func anchor(key: String) -> Vector2:
	var a: Array = info(key).get("a", [0, 0])
	return Vector2(a[0], a[1])

static func shadow_anchor(key: String) -> Vector2:
	var a: Array = info(key).get("sa", [0, 0])
	return Vector2(a[0], a[1])

static func points(key: String, kind: String) -> Array:
	return info(key).get(kind, []).map(func(p): return Vector2(p[0], p[1]))

# Which sprite a building wears. Houses carry their chosen look in sprite_path
# (".../house_rose_t1.png"); every type grows through three tiers.
static func key_for(building_id: String, tier: int = 1, sprite_path: String = "", broken: bool = false, spec_sprite: String = "") -> String:
	if spec_sprite != "":
		return spec_sprite.get_file().get_basename()
	if building_id == "trade_port" and broken:
		return "trade_port_broken"
	var base := building_id
	if building_id == "house":
		base = "house_cottage"
		var f := sprite_path.get_file().get_basename()
		if f.begins_with("house_"):
			base = f.substr(0, f.rfind("_t")) if f.rfind("_t") > 0 else f
	elif building_id == "tree":
		return sprite_path.get_file().get_basename() if sprite_path != "" else "oak"
	var tiered := "%s_t%d" % [base, clampi(tier, 1, 3)]
	return tiered if not info(tiered).is_empty() else base
