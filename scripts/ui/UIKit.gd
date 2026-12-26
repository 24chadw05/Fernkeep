class_name UIKit
extends RefCounted

# UIKit — the one place Fernkeep's interface is made. Panels never style things
# themselves: they ask for a window, a card, a chip, a button by role, and get
# the same walnut, brass and parchment everywhere. The look itself lives in
# ui_theme.tres (type variations) and assets/ui/kit (textures); both are
# generated, so change the generators rather than the files.
#
# Text styles (Label variations):  Title Display H1 H2 Strong Body Small Caption
#                                  Num NumBig NumSmall HudNum HudSub HudLabel
#                                  LightBody LightTitle
# Button roles:                    paper green gold crimson wood blue violet ghost
# Surfaces (PanelContainer):       "" (card) CardHover CardOn CardOff CardDark
#                                  Well WellDark Chip ChipTint Plaque Tray Badge

const KIT := "res://assets/ui/kit/"
const ICONS := "res://assets/ui/icons/"

# Ink for text on parchment (all >= 4.5:1 on a card)
const INK := Color("3a2414")
const BODY := Color("4d3620")
const MUTED := Color("6d5232")
const GOLD := Color("85540a")
const GREEN := Color("33691a")
const RED := Color("9c261c")
const BLUE := Color("245a80")
const VIOLET := Color("5f3b88")
const AMBER := Color("8f4d07")
# Light text for walnut surfaces
const CREAM := Color("fff4d8")
const CREAM_GREEN := Color("bfe58a")
const CREAM_RED := Color("ffb09c")
const CREAM_GOLD := Color("ffdc82")

const ROLES := {
	"paper": "", "green": "ButtonGreen", "gold": "ButtonGold", "crimson": "ButtonCrimson",
	"wood": "ButtonWood", "blue": "ButtonBlue", "violet": "ButtonViolet", "ghost": "Ghost",
}
# Chip tints by tone (multiplied onto a white pill) and the ink that goes on them
const TONES := {
	"plain": [Color("f0dcae"), INK], "gold": [Color("ffe3a0"), GOLD], "green": [Color("dcefbd"), GREEN],
	"red": [Color("ffd8cb"), RED], "blue": [Color("d3e8f6"), BLUE], "violet": [Color("e9dcf7"), VIOLET],
	"amber": [Color("ffe2b8"), AMBER],
}

# Where an icon lives when it has no file of its own name yet.
const ICON_ALIASES := {
	"gold": ["stat_gold"], "coin": ["stat_gold"], "wood": ["stat_wood"], "stone": ["stat_stone"],
	"people": ["stat_people", "citizens"], "mood": ["stat_happy"], "happy": ["stat_happy"], "heart": ["stat_happy"],
	"reputation": ["stat_star"], "fame": ["stat_star"], "star": ["stat_star"], "level": ["stat_star"], "crown": ["stat_star"],
	"day": ["stat_sun"], "season_spring": ["stat_sun"], "season_summer": ["stat_sun"], "season_autumn": ["stat_sun"], "season_winter": ["stat_sun"],
	"ledger": ["revenue"], "chest": ["../../items/backpack", "revenue"], "bag": ["../../items/backpack"], "kitchen": ["../cooking_pot"], "pot": ["../cooking_pot"],
	"news": ["../newspaper"], "book": ["quests"], "scales": ["revenue"], "settings": ["menu"],
	"house": ["town"], "home": ["house", "town"], "hammer": ["build"], "job": ["build"], "gift": ["../../items/backpack"], "caravan": ["../../items/backpack"], "festival": ["stat_star"],
	"scroll": ["quests"], "guild": ["quests"], "market": ["scales", "revenue"], "port": ["caravan"], "food": ["plates", "../cooking_pot"], "bed": ["house", "town"],
	"wage": ["stat_gold"], "sound": ["music"], "xp": ["stat_star"], "sell": ["stat_gold"], "trash": ["cross"], "herb": ["../../forage/herbs"],
}
# …and the plain glyph that stands in if none of those exist.
const ICON_GLYPHS := {
	"check": "check", "cross": "cross", "arrow_up": "up", "arrow_right": "arrow", "plus": "plus", "minus": "minus", "lock": "lock",
	"info": "info", "sparkle": "sparkle", "clock": "clock", "potion": "sparkle", "warning": "warn", "sword": "star", "key": "lock", "dot": "dot",
}

static var _cache: Dictionary = {}

# ── textures ─────────────────────────────────────────────────────────────────

static func tex(name: String) -> Texture2D:
	return _load(KIT + name + ".png")

static func glyph(name: String) -> Texture2D:
	return _load(KIT + "glyph_" + name + ".png")

static func _load(path: String) -> Texture2D:
	if _cache.has(path):
		return _cache[path]
	if not ResourceLoader.exists(path):
		return null
	var t = load(path)
	if t is Texture2D:
		_cache[path] = t
		return t
	return null

# An icon by meaning ("gold", "heart", "season_spring") or by item id ("herbs").
static func icon(name: String) -> Texture2D:
	if name.begins_with("item:"):      # when an item shares its name with an icon (fish)
		return item_icon(name.substr(5))
	var t := _load(ICONS + name + ".png")
	if t == null and ResourceManager.ITEM_INFO.has(name):
		t = item_icon(name)
	if t == null:
		for alt in ICON_ALIASES.get(name, []):
			t = _load((ICONS + str(alt) + ".png").simplify_path())
			if t:
				break
	if t == null and ICON_GLYPHS.has(name):
		t = glyph(ICON_GLYPHS[name])
	return t if t else tex("diamond")

# The face that goes with a happiness score.
static func mood(value: float) -> String:
	return "stat_happy" if value >= 60.0 else ("stat_ok" if value >= 40.0 else "stat_sad")

static func item_icon(res_id: String) -> Texture2D:
	if res_id == "gold":
		return icon("gold")
	var path := ResourceManager.get_item_icon_path(res_id)
	var t := _load(path) if path != "" else null
	return t if t else icon("chest")

static func portrait(npc: NPC) -> Texture2D:
	return portrait_by_index(npc.look_index() if npc else 1)

static func portrait_by_index(i: int) -> Texture2D:
	return _load("res://assets/characters/villager_%d_portrait.png" % i)

static func building_thumb(building_id: String, sprite_path: String = "") -> Texture2D:
	var path := sprite_path
	if path == "" or not ResourceLoader.exists(path):
		path = str(BuildingNode.SPRITE_MAP.get(building_id, ""))
	return _load(path) if path != "" else null

static func season_icon(index: int) -> Texture2D:
	return icon(["season_spring", "season_summer", "season_autumn", "season_winter"][clampi(index, 0, 3)])

static func rect(texture: Texture2D, px: float, tint: Color = Color.WHITE) -> TextureRect:
	var t := TextureRect.new()
	t.texture = texture
	t.custom_minimum_size = Vector2(px, px)
	t.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	t.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	t.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	t.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	t.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	t.mouse_filter = Control.MOUSE_FILTER_IGNORE
	t.modulate = tint
	return t

static func icon_rect(name: String, px: float, tint: Color = Color.WHITE) -> TextureRect:
	var t := icon(name)
	# White stand-in glyphs need ink to show on parchment
	if tint == Color.WHITE and ICON_GLYPHS.has(name) and t == glyph(ICON_GLYPHS[name]):
		return rect(t, px * 0.8, MUTED)
	return rect(t, px, tint)

static func glyph_rect(name: String, px: float, tint: Color = MUTED) -> TextureRect:
	return rect(glyph(name), px, tint)

# ── text ─────────────────────────────────────────────────────────────────────

static func label(text: String, style: String = "Body", color = null, wrap: bool = false) -> Label:
	var l := Label.new()
	l.text = text
	l.theme_type_variation = style
	if color is Color:
		l.add_theme_color_override("font_color", color)
	if wrap:
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l

static func centered(l: Label) -> Label:
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	return l

# One line that gives way with "…" instead of pushing its neighbours around.
static func ellipsis(l: Label) -> Label:
	l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	l.clip_text = true
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return l

# Messages raised by game code may carry emoji or dingbats; the UI uses icons.
static func clean(text: String) -> String:
	var out := ""
	for i in text.length():
		var c := text.unicode_at(i)
		if (c >= 0x2500 and c < 0x2C00) or c >= 0xFE00 or c == 0x2139 or c == 0x24D8 or c == 0x200D:
			continue
		out += text[i]
	while out.contains("  "):
		out = out.replace("  ", " ")
	return out.strip_edges()

static func num(v: float) -> String:
	var a := absf(v)
	if a >= 999500.0:        # these limits are where the next size down would round up
		return "%.1fM" % (v / 1000000.0)
	if a >= 99950.0:
		return "%.0fk" % (v / 1000.0)
	if a >= 10000.0:
		return "%.1fk" % (v / 1000.0)
	return commas(v)

static func commas(v: float) -> String:
	var s := str(absi(roundi(v)))
	var out := ""
	while s.length() > 3:
		out = "," + s.right(3) + out
		s = s.left(-3)
	return ("−" if roundi(v) < 0 else "") + s + out

static func signed(v: float) -> String:
	return "0" if roundi(v) == 0 else ("+" if v > 0.0 else "") + num(v)

# "+9.5", "−2.2", or a plain "0"
static func signed_amount(v: float) -> String:
	return "0" if absf(v) < 0.05 else ("+" if v > 0.0 else "−") + amount(absf(v))

# Amounts small enough that the decimal matters keep it.
static func amount(v: float) -> String:
	return num(v) if absf(v) >= 10.0 or is_equal_approx(v, roundf(v)) else "%.1f" % v

static func plural(n: int, one: String, many: String = "") -> String:
	return "%d %s" % [n, one if n == 1 else (many if many != "" else one + "s")]

static func clock(seconds: float) -> String:
	var t := maxi(0, ceili(seconds))
	return "%d:%02d" % [t / 60, t % 60]

# Colour for a 0-100 score, on parchment.
static func score_color(score: float) -> Color:
	return GREEN if score >= 70.0 else (AMBER if score >= 45.0 else RED)

static func score_tone(score: float) -> String:
	return "green" if score >= 70.0 else ("gold" if score >= 45.0 else "red")

# ── boxes ────────────────────────────────────────────────────────────────────

static func hbox(sep: int = 10, align: int = BoxContainer.ALIGNMENT_BEGIN) -> HBoxContainer:
	var b := HBoxContainer.new()
	b.add_theme_constant_override("separation", sep)
	b.alignment = align as BoxContainer.AlignmentMode
	b.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return b

static func vbox(sep: int = 8, align: int = BoxContainer.ALIGNMENT_BEGIN) -> VBoxContainer:
	var b := VBoxContainer.new()
	b.add_theme_constant_override("separation", sep)
	b.alignment = align as BoxContainer.AlignmentMode
	b.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return b

static func flow(h: int = 10, v: int = 8) -> HFlowContainer:
	var f := HFlowContainer.new()
	f.add_theme_constant_override("h_separation", h)
	f.add_theme_constant_override("v_separation", v)
	f.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return f

static func grid(columns: int, h: int = 12, v: int = 12) -> GridContainer:
	var g := GridContainer.new()
	g.columns = columns
	g.add_theme_constant_override("h_separation", h)
	g.add_theme_constant_override("v_separation", v)
	g.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return g

static func expand(c: Control, ratio: float = 1.0) -> Control:
	c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	c.size_flags_stretch_ratio = ratio
	return c

static func spacer(h: float = 0.0, v: float = 0.0) -> Control:
	var s := Control.new()
	s.custom_minimum_size = Vector2(h, v)
	s.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if h == 0.0 and v == 0.0:
		s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		s.size_flags_vertical = Control.SIZE_EXPAND_FILL
	return s

static func margin(child: Control, l: int, t: int = -1, r: int = -1, b: int = -1) -> MarginContainer:
	var m := MarginContainer.new()
	t = l if t < 0 else t
	m.add_theme_constant_override("margin_left", l)
	m.add_theme_constant_override("margin_top", t)
	m.add_theme_constant_override("margin_right", l if r < 0 else r)
	m.add_theme_constant_override("margin_bottom", t if b < 0 else b)
	m.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if child:
		m.add_child(child)
	return m

# A surface. variation: "" is the plain parchment card; see the list up top.
static func card(variation: String = "", child: Control = null) -> PanelContainer:
	var p := PanelContainer.new()
	p.theme_type_variation = variation
	p.mouse_filter = Control.MOUSE_FILTER_PASS
	if child:
		p.add_child(child)
	return p

static func scroll(horizontal: bool = false) -> ScrollContainer:
	var s := ScrollContainer.new()
	s.size_flags_vertical = Control.SIZE_EXPAND_FILL
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	s.scroll_deadzone = 26      # about 2 mm on a phone: less is a thumb rolling, not a scroll
	if horizontal:
		s.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	else:
		s.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	return s

# A vertical scroller with its list inside; returns the list.
static func scroll_list(parent: Control, sep: int = 10) -> VBoxContainer:
	var s := scroll()
	parent.add_child(s)
	# breathing room so card shadows and the scrollbar don't clip or touch
	var list := vbox(sep)
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var m := margin(list, 5, 5, 14, 8)
	m.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	m.size_flags_vertical = Control.SIZE_EXPAND_FILL
	s.add_child(m)
	return list

static func clear(node: Node) -> void:
	for c in node.get_children():
		node.remove_child(c)
		c.queue_free()

# Lets a finger drag that starts on a card or button scroll the list behind it.
static func touch_scroll(node: Node) -> void:
	for c in node.get_children():
		if c is Control:
			if c.mouse_filter == Control.MOUSE_FILTER_STOP and not (c is Range) and not (c is LineEdit) and not (c is ScrollContainer):
				c.mouse_filter = Control.MOUSE_FILTER_PASS
			touch_scroll(c)

# ── buttons ──────────────────────────────────────────────────────────────────

static func button(text: String, role: String = "paper", on_press: Callable = Callable(), icon_name: String = "", min_size: Vector2 = Vector2(0, 76)) -> KitButton:
	var b := KitButton.new()
	b.text = text
	b.theme_type_variation = ROLES.get(role, "")
	b.custom_minimum_size = min_size
	if icon_name != "":
		b.set_picture(icon(icon_name))
		if ICON_GLYPHS.has(icon_name) and icon(icon_name) == glyph(ICON_GLYPHS[icon_name]):
			_tint_icon(b, b.get_theme_color("font_color", ROLES.get(role, "") if ROLES.get(role, "") != "" else "Button"))
	if on_press.is_valid():
		b.pressed.connect(on_press)
	return b

static func glyph_button(glyph_name: String, role: String, on_press: Callable, px: float = 64.0) -> KitButton:
	var b := button("", role, on_press, "", Vector2(px, px))
	var ink: Color = INK if role in ["paper", "gold", "ghost"] else CREAM
	_overlay_icon(b, glyph_rect(glyph_name, px * 0.36, ink), Vector2(0, -3))
	return b

# Round button. disc: wood paper gold crimson green
static func disc_button(texture: Texture2D, disc: String, on_press: Callable, px: float = 84.0, fill: float = 0.62) -> KitButton:
	var b := KitButton.new()
	b.theme_type_variation = "Disc" + disc.capitalize()
	b.custom_minimum_size = Vector2(px, px)
	b.squash = 0.9
	_overlay_icon(b, rect(texture, px * fill), Vector2.ZERO)
	if on_press.is_valid():
		b.pressed.connect(on_press)
	return b

static func close_button(on_press: Callable, px: float = 72.0) -> KitButton:
	var b := disc_button(glyph("cross"), "crimson", on_press, px, 0.40)
	b.name = "CloseButton"
	b.tooltip_text = "Close"
	b.get_child(0).modulate = CREAM
	return b

static func _overlay_icon(b: Button, r: TextureRect, nudge: Vector2) -> void:
	center_in(b, r, nudge)

# Pins a fixed-size child to the middle of its parent (works before either is
# in the tree, unlike setting `position`).
static func center_in(parent: Control, r: Control, nudge: Vector2 = Vector2.ZERO) -> void:
	parent.add_child(r)
	r.set_anchors_preset(Control.PRESET_CENTER)
	var h := r.custom_minimum_size / 2.0
	r.offset_left = -h.x + nudge.x
	r.offset_top = -h.y + nudge.y
	r.offset_right = h.x + nudge.x
	r.offset_bottom = h.y + nudge.y

static func _tint_icon(b: Button, c: Color) -> void:
	for n in ["icon_normal_color", "icon_hover_color", "icon_pressed_color", "icon_focus_color", "icon_hover_pressed_color"]:
		b.add_theme_color_override(n, c)

# Change what a button does look like after the fact (state-driven buttons).
static func set_role(b: Button, role: String) -> void:
	b.theme_type_variation = ROLES.get(role, "")

# ── bits ─────────────────────────────────────────────────────────────────────

# Small rounded tag: icon + short text.
static func chip(icon_name: String, text: String, tone: String = "plain", tip: String = "") -> PanelContainer:
	var t: Array = TONES.get(tone, TONES["plain"])
	var p := card("ChipTint")
	p.self_modulate = t[0]
	p.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var row := hbox(7)
	if icon_name != "":
		var g := icon(icon_name)
		var is_glyph: bool = ICON_GLYPHS.has(icon_name) and g == glyph(ICON_GLYPHS[icon_name])
		row.add_child(rect(g, 18 if is_glyph else 27, t[1] if is_glyph else Color.WHITE))
	var l := label(text, "NumSmall", t[1])
	row.add_child(l)
	p.add_child(row)
	p.tooltip_text = tip
	p.set_meta("label", l)
	return p

# A headline number with its meaning underneath — for the top of a panel.
static func stat(icon_name: String, value: String, caption: String, color: Color = INK) -> PanelContainer:
	var p := card()
	p.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var row := hbox(12)
	row.add_child(icon_rect(icon_name, 46))
	var col := vbox(-3, BoxContainer.ALIGNMENT_CENTER)
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var v := label(value, "Num", color)
	v.add_theme_font_size_override("font_size", 28)
	var c := label(caption, "Small")
	col.add_child(v)
	col.add_child(ellipsis(c))
	row.add_child(col)
	p.add_child(row)
	p.set_meta("value", v)
	p.set_meta("caption", c)
	return p

static func set_stat(p: Control, value: String, caption: String = "", color: Color = INK) -> void:
	var v: Label = p.get_meta("value")
	v.text = value
	v.add_theme_color_override("font_color", color)
	if caption != "":
		(p.get_meta("caption") as Label).text = caption

# "label ………… value" line.
static func stat_row(text: String, value: String, color: Color = INK, icon_name: String = "", style: String = "Body") -> HBoxContainer:
	var row := hbox(10)
	if icon_name != "":
		row.add_child(icon_rect(icon_name, 28))
	var l := label(text, style)
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	row.add_child(l)
	var v := label(value, "Num", color)
	v.add_theme_font_size_override("font_size", 22)
	v.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(v)
	row.set_meta("value", v)
	return row

# Section heading: brass diamond, small caps, a rule that fades away.
static func section(text: String, right: String = "", tone: Color = Color("7a5524")) -> HBoxContainer:
	var row := hbox(9)
	row.add_child(rect(tex("diamond"), 20))
	row.add_child(label(text.to_upper(), "Caption", tone))
	var rule := TextureRect.new()
	rule.texture = tex("rule_fade")
	rule.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	rule.stretch_mode = TextureRect.STRETCH_SCALE
	rule.custom_minimum_size = Vector2(20, 12)
	rule.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rule.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	rule.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(rule)
	if right != "":
		row.add_child(label(right, "Small"))
	return row

# tone: gold green blue red violet
static func progress(value: float, max_value: float, tone: String = "gold", height: float = 22.0, caption: String = "") -> ProgressBar:
	var p := ProgressBar.new()
	p.max_value = maxf(max_value, 0.0001)
	p.step = 0.0
	p.value = value
	p.show_percentage = false
	p.custom_minimum_size = Vector2(60, height)
	p.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	p.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_bar_tone(p, tone)
	if caption != "":
		var l := label(caption, "NumSmall", CREAM)
		l.name = "Caption"
		l.add_theme_font_size_override("font_size", 17)
		l.add_theme_color_override("font_outline_color", Color("20120a"))
		l.add_theme_constant_override("outline_size", 5)
		l.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		p.add_child(l)
	return p

static func set_bar_tone(p: ProgressBar, tone: String) -> void:
	p.theme_type_variation = "" if tone == "gold" else "Bar" + tone.capitalize()

# A framed villager. npc may be null for "nobody here yet".
static func portrait_frame(npc: NPC, px: float = 96.0) -> Control:
	return portrait_box(portrait(npc) if npc else null, px)

static func portrait_box(texture: Texture2D, px: float = 96.0) -> Control:
	var c := Control.new()
	c.custom_minimum_size = Vector2(px, px)
	c.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	c.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for part in ["portrait_bg", "", "portrait_ring"]:
		var t := TextureRect.new()
		t.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		t.mouse_filter = Control.MOUSE_FILTER_IGNORE
		t.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		if part == "":
			t.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			t.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
			t.texture = texture if texture else glyph("dot")
			if texture == null:
				t.modulate = Color(0.2, 0.3, 0.22, 0.25)
			var m := px * 0.105
			t.offset_left = m; t.offset_top = m; t.offset_right = -m; t.offset_bottom = -m
		else:
			t.texture = tex(part)
		c.add_child(t)
	return c

# A building picture on a soft well.
static func thumb_box(texture: Texture2D, box: Vector2, dim: bool = false) -> PanelContainer:
	var p := card("Well")
	p.custom_minimum_size = box
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var t := rect(texture, 0)
	t.size_flags_horizontal = Control.SIZE_FILL
	t.size_flags_vertical = Control.SIZE_FILL
	if dim:
		t.modulate = Color(0.45, 0.40, 0.36, 0.75)
	p.add_child(t)
	return p

static func rarity(res_id: String) -> String:
	if res_id.begins_with("legendary"):
		return "legendary"
	if res_id.begins_with("enchanted"):
		return "enchanted"
	if res_id.begins_with("rare") or res_id.begins_with("premium"):
		return "rare"
	if res_id in ["better_fruit", "seasonal_crops", "wild_honey", "lake_trout", "boar_meat"]:
		return "fine"
	return "common"

# An item in its slot. count < 0 hides the number; need >= 0 shows "have/need"
# in red or green instead.
static func item_slot(res_id: String, count: float = -1.0, px: float = 96.0, need: float = -1.0) -> Control:
	var c := Control.new()
	c.custom_minimum_size = Vector2(px, px)
	c.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	c.mouse_filter = Control.MOUSE_FILTER_PASS
	c.tooltip_text = "Gold" if res_id == "gold" else ResourceManager.get_item_label(res_id)
	var bg := TextureRect.new()
	bg.texture = tex("slot_" + ("legendary" if res_id == "gold" else rarity(res_id)))
	bg.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	c.add_child(bg)
	var ic := rect(item_icon(res_id), 0)
	ic.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var m := px * (0.17 if count < 0.0 and need < 0.0 else 0.15)
	ic.offset_left = m; ic.offset_top = m * 0.9; ic.offset_right = -m; ic.offset_bottom = -m * 1.25
	c.add_child(ic)
	if count >= 0.0:
		var text := num(floorf(count)) if need < 0.0 else "%s/%d" % [num(floorf(count)), int(need)]
		var l := label(text, "NumSmall", CREAM if need < 0.0 or count >= need else CREAM_RED)
		l.add_theme_font_size_override("font_size", 17 if px < 90.0 else 20)
		l.add_theme_color_override("font_outline_color", Color("2c190b"))
		l.add_theme_constant_override("outline_size", 8)
		l.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		l.offset_right = -px * 0.10
		l.offset_bottom = -px * 0.06
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		l.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
		c.add_child(l)
		c.set_meta("label", l)
	return c

# What something costs: a slot per ingredient with the amount needed on it, and
# beneath it what you have if that isn't enough.
static func cost_row(cost: Dictionary, px: float = 70.0) -> HFlowContainer:
	var f := flow(10, 6)
	_cost_cells(f, cost, px)
	return f

# The same on one line that never wraps, for the end of a list row.
static func cost_line(cost: Dictionary, px: float = 70.0) -> HBoxContainer:
	var h := hbox(8)
	h.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_cost_cells(h, cost, px)
	return h

static func _cost_cells(into: Container, cost: Dictionary, px: float) -> void:
	for res_id in cost:
		var have: float = EconomyManager.gold if res_id == "gold" else ResourceManager.get_amount(res_id)
		var need := float(cost[res_id])
		var ok := have >= need
		var col := vbox(-2)
		var slot := item_slot(res_id, need, px)
		if not ok:
			(slot.get_meta("label") as Label).add_theme_color_override("font_color", CREAM_RED)
			(slot.get_child(1) as Control).modulate = Color(1, 1, 1, 0.55)
		slot.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		col.add_child(slot)
		var l := centered(label("have " + num(floorf(have)), "Caption", GREEN if ok else RED))
		l.add_theme_font_size_override("font_size", 16)
		col.add_child(l)
		into.add_child(col)

# A brass-knobbed slider.
static var _knobs: Dictionary = {}

static func slider(value: float, on_change: Callable, width: float = 420.0, lo: float = 0.0, hi: float = 1.0, step: float = 0.05) -> HSlider:
	if _knobs.is_empty():
		var img := tex("knob").get_image()
		if img.is_compressed():
			img.decompress()
		for e in [["grabber", 46], ["grabber_highlight", 50]]:
			var t := ImageTexture.create_from_image(img)
			t.set_size_override(Vector2i(e[1], e[1]))
			_knobs[e[0]] = t
	var s := HSlider.new()
	s.min_value = lo
	s.max_value = hi
	s.step = step
	s.value = value
	s.custom_minimum_size = Vector2(width, 60)
	s.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	s.add_theme_icon_override("grabber", _knobs["grabber"])
	s.add_theme_icon_override("grabber_highlight", _knobs["grabber_highlight"])
	s.value_changed.connect(on_change)
	return s

# An on/off switch whose knob slides across.
static func toggle(on: bool, on_change: Callable) -> TextureButton:
	var t := TextureButton.new()
	t.toggle_mode = true
	t.ignore_texture_size = true
	t.stretch_mode = TextureButton.STRETCH_SCALE
	t.custom_minimum_size = Vector2(110, 60)
	t.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	t.texture_normal = tex("toggle_off")
	t.texture_pressed = tex("toggle_on")
	t.button_pressed = on
	var k := rect(tex("knob"), 0)
	k.size = Vector2(54, 54)
	k.mouse_filter = Control.MOUSE_FILTER_IGNORE
	k.position = Vector2(53 if on else 3, 3)
	t.add_child(k)
	t.toggled.connect(func(v: bool):
		var tw := k.create_tween()
		tw.tween_property(k, "position:x", 53.0 if v else 3.0, 0.16).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		on_change.call(v))
	return t

# What a cost ({"gold": 120, "wood": 5}) still lacks, in words; "" if it can be paid.
static func missing(cost: Dictionary) -> String:
	var parts: Array = []
	for r in cost:
		var short := ceili(float(cost[r]) - (EconomyManager.gold if r == "gold" else ResourceManager.get_amount(r)))
		if short > 0:
			parts.append("%s %s" % [commas(short), "gold" if r == "gold" else ResourceManager.get_item_label(r).to_lower()])
	if parts.is_empty():
		return ""
	var last: String = parts.pop_back()
	return "You still need %s." % (last if parts.is_empty() else ", ".join(PackedStringArray(parts)) + " and " + last)

# "gold 120" price tag that knows whether you can pay it.
static func price(gold: float, afford: bool = true, prefix: String = "") -> PanelContainer:
	return chip("gold", prefix + num(gold), "gold" if afford else "red")

static func badge(text: String = "") -> PanelContainer:
	var p := card("Badge")
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.custom_minimum_size = Vector2(33, 33)
	var l := centered(label(text, "NumSmall", CREAM))
	l.add_theme_font_size_override("font_size", 18)
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	p.add_child(l)
	p.set_meta("label", l)
	return p

# Pins a badge to a control's top-right corner.
static func attach_badge(parent: Control, inset: Vector2 = Vector2(6, -4)) -> PanelContainer:
	var b := badge()
	parent.add_child(b)
	b.anchor_left = 1.0
	b.anchor_right = 1.0
	b.offset_right = inset.x
	b.offset_left = inset.x - 33.0
	b.offset_top = inset.y
	b.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	b.visible = false
	return b

static func set_badge(b: PanelContainer, n: int) -> void:
	var l: Label = b.get_meta("label")
	var text := str(n) if n < 100 else "99+"
	var changed := l.text != text
	l.text = text
	var was := b.visible
	b.visible = n > 0
	if n > 0 and (changed or not was) and b.is_inside_tree():
		pop(b, 1.35)

# Segmented tabs. entries: [{id, label, icon}]; calls on_change(id).
static func tabs(entries: Array, current: String, on_change: Callable) -> PanelContainer:
	var tray := card("TabTray")
	var row := hbox(4)
	tray.add_child(row)
	var buttons := {}
	for e in entries:
		var b := KitButton.new()
		b.text = str(e.get("label", ""))
		b.custom_minimum_size = Vector2(0, 62)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		if e.has("icon"):
			b.set_picture(icon(e.icon))
		b.pressed.connect(func():
			set_tab(tray, str(e.id))
			on_change.call(str(e.id)))
		row.add_child(b)
		buttons[str(e.id)] = b
	tray.set_meta("tabs", buttons)
	set_tab(tray, current)
	return tray

static func set_tab(tray: Control, id: String) -> void:
	var buttons: Dictionary = tray.get_meta("tabs")
	for k in buttons:
		buttons[k].theme_type_variation = "TabOn" if k == id else "Tab"

# −  12  +   quantity picker (hold to run). Emits through on_change(value).
static func stepper(value: int, lo: int, hi: int, on_change: Callable, width: float = 76.0) -> KitStepper:
	var s := KitStepper.new()
	s.setup(value, lo, hi, on_change, width)
	return s

# What a panel shows when it has nothing to show: a picture, a line, and what
# to do about it.
static func empty_state(icon_name: String, title: String, text: String, action: Button = null) -> CenterContainer:
	var c := CenterContainer.new()
	c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	c.size_flags_vertical = Control.SIZE_EXPAND_FILL
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var col := vbox(8, BoxContainer.ALIGNMENT_CENTER)
	var med := TextureRect.new()
	med.texture = tex("disc_paper")
	med.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	med.custom_minimum_size = Vector2(136, 136)
	med.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	med.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var ic := icon_rect(icon_name, 78)
	center_in(med, ic)
	col.add_child(med)
	col.add_child(centered(label(title, "H1")))
	var t := centered(label(text, "Body", MUTED, true))
	t.custom_minimum_size = Vector2(520, 0)
	col.add_child(t)
	if action:
		action.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		col.add_child(spacer(0, 4))
		col.add_child(action)
	c.add_child(col)
	return c

# A line of advice or warning with its icon. tone picks the card tint.
static func note(text: String, tone: String = "plain", glyph_name: String = "info") -> PanelContainer:
	var t: Array = TONES.get(tone, TONES["plain"])
	var p := card("ChipTint")
	p.self_modulate = t[0]
	p.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var row := hbox(10)
	var g := glyph_rect(glyph_name, 24, t[1])
	row.add_child(g)
	row.add_child(label(text, "Small", t[1] if tone != "plain" else BODY, true))
	p.add_child(margin(row, 2, 4))
	return p

# Stars out of three.
static func stars(n: int, px: float = 34.0, of: int = 3) -> HBoxContainer:
	var row := hbox(4)
	for i in of:
		var full := _load("res://assets/ui/star_full.png")
		var empty := _load("res://assets/ui/star_empty.png")
		row.add_child(rect(full if i < n else empty, px))
	return row

# ── motion ───────────────────────────────────────────────────────────────────

static func pop(c: Control, amount_: float = 1.12) -> void:
	if not c.is_inside_tree():
		return
	c.pivot_offset = c.size / 2.0
	var tw := c.create_tween()
	tw.tween_property(c, "scale", Vector2(amount_, amount_), 0.08)
	tw.tween_property(c, "scale", Vector2.ONE, 0.30).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)

static func shake(c: Control) -> void:
	var x0 := c.position.x
	var last: Array = c.get_meta("_shake", [])
	if not last.is_empty() and (last[0] as Tween).is_running():     # tapped again mid-shake: start from where it belongs
		last[0].kill()
		x0 = last[1]
	var tw := c.create_tween()
	c.set_meta("_shake", [tw, x0])
	for dx in [-9.0, 8.0, -5.0, 3.0, 0.0]:
		tw.tween_property(c, "position:x", x0 + dx, 0.045)

# A few words beside a control, gone after a moment. One at a time.
static func hint(c: Control, text: String) -> void:
	preload("res://scripts/ui/kit/KitBubble.gd").show_for(c, clean(text))

# List entries fade in one after another (capped, so long lists aren't slow).
static func stagger(container: Node, step: float = 0.02, max_items: int = 12) -> void:
	var i := 0
	for c in container.get_children():
		if not (c is Control):
			continue
		if i >= max_items:
			break
		c.modulate.a = 0.0
		var tw: Tween = c.create_tween()
		tw.tween_property(c, "modulate:a", 1.0, 0.14).set_delay(0.03 + step * i)
		i += 1

# Rolls a label from one number to another. format gets the number as a String.
static func count_up(l: Label, from: float, to: float, seconds: float = 0.6, format: String = "%s") -> Tween:
	var tw := l.create_tween()
	tw.tween_method(func(v: float): l.text = format % num(v), from, to, seconds).set_trans(Tween.TRANS_QUART).set_ease(Tween.EASE_OUT)
	return tw

# Coins (or any icon) burst from one point and stream into another.
static func fly(layer: Node, from: Vector2, to: Vector2, icon_name: String = "gold", n: int = 8, on_land: Callable = Callable()) -> void:
	for i in n:
		var r := icon_rect(icon_name, 40)
		r.size = Vector2(40, 40)
		r.pivot_offset = Vector2(20, 20)
		r.z_index = 50
		layer.add_child(r)
		r.global_position = from - Vector2(20, 20)
		var burst := from + Vector2.from_angle(randf() * TAU) * randf_range(30.0, 90.0) - Vector2(20, 20)
		var tw := r.create_tween()
		tw.tween_interval(i * 0.035)
		tw.tween_property(r, "global_position", burst, 0.22).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		tw.tween_property(r, "global_position", to - Vector2(20, 20), 0.46).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)
		tw.parallel().tween_property(r, "scale", Vector2(0.6, 0.6), 0.46)
		if i == 0 and on_land.is_valid():
			tw.tween_callback(on_land)
		tw.tween_callback(r.queue_free)

# Cover the screen, run `midway` behind the cover, then reveal. The cover hangs
# off the root window, so it survives a scene change made in `midway`.
static func fade_through(midway: Callable, seconds: float = 0.35, text: String = "") -> void:
	var tree := Engine.get_main_loop() as SceneTree
	var layer := CanvasLayer.new()
	layer.layer = 200
	layer.process_mode = Node.PROCESS_MODE_ALWAYS
	var cover := ColorRect.new()
	cover.color = Color("1a0f08")
	cover.modulate.a = 0.0
	cover.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	layer.add_child(cover)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	cover.add_child(center)
	var col := vbox(14, BoxContainer.ALIGNMENT_CENTER)
	center.add_child(col)
	var gem := rect(tex("diamond"), 46)
	gem.pivot_offset = Vector2(23, 23)
	col.add_child(gem)
	if text != "":
		col.add_child(centered(label(text, "LightTitle")))
	tree.root.add_child(layer)
	var spin := gem.create_tween().set_loops()
	spin.tween_property(gem, "scale:x", -1.0, 0.45).set_trans(Tween.TRANS_SINE)
	spin.tween_property(gem, "scale:x", 1.0, 0.45).set_trans(Tween.TRANS_SINE)
	var tw := layer.create_tween()
	tw.tween_property(cover, "modulate:a", 1.0, seconds)
	await tw.finished
	if midway.is_valid():
		await midway.call()
	await tree.process_frame
	await tree.process_frame
	var out := layer.create_tween()
	out.tween_interval(0.12)
	out.tween_property(cover, "modulate:a", 0.0, seconds * 1.3)
	await out.finished
	layer.queue_free()
