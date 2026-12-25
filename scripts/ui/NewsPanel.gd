extends KitPanel

# The city news log — every notification the game has raised, newest first.
#
# Read state follows the player's eyes rather than the act of opening: only the
# cards actually on screen are marked read. Scrolling further down marks the
# cards that come into view, so a backlog of 15 opened to reveal 5 leaves the
# other 10 unread until they're scrolled to.

# A card counts as "seen" once at least this much of its height is inside the
# scroll viewport — a sliver peeking over the edge isn't something you've read.
const VISIBLE_FRACTION: float = 0.5

# card node → the entry Dictionary it renders, so visibility checks can map back
var _cards: Dictionary = {}
var _scroll: ScrollContainer
var _summary: HBoxContainer

func _ready() -> void:
	make_window("Town News", Vector2(1040, 860), "red", "news")
	SignalBus.open_news_panel.connect(open_panel)
	NewsManager.news_changed.connect(refresh_if_open)
	_summary = UIKit.hbox(8)
	win.header.add_child(_summary)
	_scroll = win.scroller()
	_scroll.get_v_scroll_bar().value_changed.connect(func(_v): _mark_visible_read())

func _refresh() -> void:
	var list := win.list(8)
	UIKit.clear(list)
	_cards.clear()
	UIKit.clear(_summary)
	var unread := NewsManager.get_unread_count()
	_summary.add_child(UIKit.chip("news", UIKit.plural(NewsManager.entries.size(), "story", "stories")))
	_summary.add_child(UIKit.chip("", "%d new" % unread, "red") if unread > 0 else UIKit.chip("check", "All read", "green"))
	if NewsManager.entries.is_empty():
		list.add_child(UIKit.empty_state("news", "No news yet", "Whatever happens around town will be written up here."))
		return
	for entry in NewsManager.entries:
		var card := _build_card(entry)
		list.add_child(card)
		_cards[card] = entry
	_after_layout()

# The cards have no size until the container has laid them out, and call_deferred
# isn't ordered against that pass — awaiting real frames is. (Two: refresh_if_open
# restores the reader's scroll position on the first.)
func _after_layout() -> void:
	await get_tree().process_frame
	await get_tree().process_frame
	_mark_visible_read()

func _build_card(entry: Dictionary) -> Control:
	var unread: bool = not entry.get("read", false)
	var urgent: bool = entry.get("urgent", false)
	var card := UIKit.card("" if unread else "Well")
	var row := UIKit.hbox(14)
	card.add_child(row)
	row.add_child(UIKit.glyph_rect("warn" if urgent else "dot", 30 if urgent else 20, UIKit.RED if urgent else (Color("c23b2c") if unread else Color("b79a6a"))))
	row.add_child(UIKit.label(UIKit.clean(str(entry.get("msg", ""))), "Strong" if unread else "Body", UIKit.RED if urgent else null, true))
	var stamp := UIKit.label(NewsManager.time_ago(entry), "Small")
	stamp.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(stamp)
	return card

# Marks every card currently inside the scroll viewport as read. Called on open
# and on every scroll, so news is only ever consumed by being looked at.
func _mark_visible_read() -> void:
	if not is_open() or _cards.is_empty():
		return
	var top := float(_scroll.scroll_vertical)
	var bottom := top + _scroll.size.y
	var seen: Array = []
	for card in _cards:
		if not is_instance_valid(card) or card.size.y <= 0.0 or _cards[card].get("read", false):
			continue
		var overlap := minf(card.position.y + card.size.y, bottom) - maxf(card.position.y, top)
		if overlap >= card.size.y * VISIBLE_FRACTION:
			seen.append(_cards[card])
	if not seen.is_empty():
		_quiet = true               # keep the "new" look while the reader is looking
		NewsManager.mark_read(seen)
		_quiet = false

var _quiet := false

func refresh_if_open(_a = null, _b = null, _c = null) -> void:
	if not _quiet:
		super.refresh_if_open()

func show_panel() -> void:
	open_panel()
