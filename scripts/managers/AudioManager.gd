extends Node

# AudioManager — music, ambience and sound effects. All of it is synthesized by
# tools/audio (studio.py's instruments, score.py's tunes, sounds.py's effects).
#
# Music: a small songbook. Between pieces the vale is left to itself for a little
# while, then the next piece is chosen to suit the season, the hour and any
# festival. Ambience: birds, crickets, sea, river, rain and the murmur of the
# town, each as loud as the place the camera is looking at deserves.
#
# Most effects are wired here to signals the game already emits, so gameplay
# code rarely has to call play() itself. Every Button in the game clicks
# automatically (see _on_node_added).

const MUSIC_DIR := "res://assets/audio/music/"
const AMBIENCE_DIR := "res://assets/audio/ambience/"
const SFX_DIR := "res://assets/audio/sfx/"
const VOICES: int = 10           # simultaneous effects before the oldest is reused
const MUSIC_FADE_IN: float = 2.0
const GAP := Vector2(9.0, 22.0)  # seconds of quiet between pieces
const BEDS: Array = ["day", "night", "rain", "sea", "river", "town"]

var _sfx: Dictionary = {}        # name → AudioStream
var _players: Array = []
var _next_player: int = 0
var _music: AudioStreamPlayer = null
var _quiet_until_msec: int = 0
var _last_played: Dictionary = {}  # name → msec, so bursts of one event don't stack
var _last_pending: int = 0

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_ensure_bus("Music")
	_ensure_bus("Ambience")
	_ensure_bus("SFX")
	apply_volumes()

	for f in ResourceLoader.list_directory(SFX_DIR):
		if f.ends_with(".ogg"):
			_sfx[f.get_basename()] = load(SFX_DIR + f)
	for i in VOICES:
		var p := AudioStreamPlayer.new()
		p.bus = "SFX"
		add_child(p)
		_players.append(p)

	_music = AudioStreamPlayer.new()
	_music.bus = "Music"
	add_child(_music)
	_music.finished.connect(func(): _gap = randf_range(GAP.x, GAP.y))
	_play_track("hearth_and_hamlet")
	for bed in BEDS:
		var p := AudioStreamPlayer.new()
		p.bus = "Ambience"
		p.volume_db = -80.0
		var st = load(AMBIENCE_DIR + bed + ".ogg")
		if st is AudioStreamOggVorbis:
			st.loop = true
		p.stream = st
		add_child(p)
		_beds[bed] = p

	# Every button clicks — including ones panels build at runtime.
	get_tree().node_added.connect(_on_node_added)

	# Gameplay sounds, hung off signals the game already emits.
	BuildingManager.building_placed.connect(func(_b): play("build"))
	BuildingManager.building_upgraded.connect(func(_b): play("upgrade"))
	MapManager.grove_cleared.connect(func(_c): play("tree_fall", 0.12, 120))
	EconomyManager.day_settled.connect(func(_r, _w, payout): if payout >= 1.0: play("coin"))
	EconomyManager.earnings_collected.connect(func(_a): play("coin"))
	ProgressionManager.level_up.connect(func(_l, _u): play("level_up"))
	CitizenManager.arrival_queue_changed.connect(_on_arrival_queue_changed)
	SignalBus.show_notification_timed.connect(func(_m, _d): play("error"))
	ForageManager.foraged.connect(func(_r, _a): play("pop"))
	_hook_panel_signals()

# ── public API ────────────────────────────────────────────────────────────────

# Play a named effect. pitch_jitter varies repeats (clicks, pops) so they don't
# sound machine-gunned; min_gap_ms drops a repeat of the same sound fired within
# that window (e.g. a batch of buildings placed in one frame at load).
func play(sound: String, pitch_jitter: float = 0.04, min_gap_ms: int = 60) -> void:
	if Time.get_ticks_msec() < _quiet_until_msec:
		return
	var stream = _sfx.get(sound)
	if stream == null:
		return
	var now := Time.get_ticks_msec()
	if now - int(_last_played.get(sound, -100000)) < min_gap_ms:
		return
	_last_played[sound] = now
	var p: AudioStreamPlayer = _players[_next_player]
	_next_player = (_next_player + 1) % VOICES
	p.stream = stream
	p.pitch_scale = 1.0 + randf_range(-pitch_jitter, pitch_jitter)
	p.play()

# Silence effects for a moment — GameManager calls this while it builds the
# starting city or rebuilds a loaded one, so the player isn't greeted by a
# volley of construction thumps.
func hush(seconds: float) -> void:
	_quiet_until_msec = Time.get_ticks_msec() + int(seconds * 1000.0)

# Settings are stored as linear 0..1 in SaveManager.settings.
func apply_volumes() -> void:
	_set_bus_linear("Music", float(SaveManager.settings.get("music_volume", 0.6)))
	_set_bus_linear("SFX", float(SaveManager.settings.get("sfx_volume", 0.8)))
	_set_bus_linear("Ambience", float(SaveManager.settings.get("sfx_volume", 0.8)))

# ── internals ─────────────────────────────────────────────────────────────────

func _ensure_bus(bus_name: String) -> void:
	if AudioServer.get_bus_index(bus_name) != -1:
		return
	AudioServer.add_bus()
	var idx := AudioServer.bus_count - 1
	AudioServer.set_bus_name(idx, bus_name)
	AudioServer.set_bus_send(idx, "Master")

func _set_bus_linear(bus_name: String, linear: float) -> void:
	var idx := AudioServer.get_bus_index(bus_name)
	if idx == -1:
		return
	linear = clampf(linear, 0.0, 1.0)
	AudioServer.set_bus_mute(idx, linear <= 0.001)
	AudioServer.set_bus_volume_db(idx, linear_to_db(maxf(linear, 0.001)))

var _gap: float = -1.0            # seconds of quiet left before the next piece
var _track: String = ""
var _beds: Dictionary = {}
var _levels: Dictionary = {}
var _bed_acc: float = 1.0

func _play_track(track: String) -> void:
	var path := MUSIC_DIR + track + ".ogg"
	if not ResourceLoader.exists(path):
		return
	_track = track
	_gap = -1.0
	_music.stream = load(path)
	_music.volume_db = -30.0
	_music.play()
	create_tween().tween_property(_music, "volume_db", 0.0, MUSIC_FADE_IN)

# What suits the vale right now, never the same piece twice running.
func _next_track() -> String:
	if FestivalManager.is_available() and _track != "the_fair" and randf() < 0.4:
		return "the_fair"
	var pool: Array = []
	if BuildingNode.night > 0.5:
		pool = ["lamplight", "lamplight", "long_shadows"]
	else:
		match TimeManager.current_season_index:
			0: pool = ["hearth_and_hamlet", "market_morning"]
			1: pool = ["market_morning", "hearth_and_hamlet", "the_fair"]
			2: pool = ["long_shadows", "hearth_and_hamlet", "market_morning"]
			_: pool = ["first_snow", "first_snow", "long_shadows"]
	pool = pool.filter(func(t): return t != _track)
	return "hearth_and_hamlet" if pool.is_empty() else pool[randi() % pool.size()]

# Cross-fade to a piece at once (a festival starts, say).
func play_now(track: String) -> void:
	if _track == track and _music.playing:
		return
	var tw := create_tween()
	tw.tween_property(_music, "volume_db", -40.0, 0.8)
	tw.tween_callback(_play_track.bind(track))

func _process(delta: float) -> void:
	if _gap > 0.0:
		_gap -= delta
		if _gap <= 0.0:
			_play_track(_next_track())
	_bed_acc += delta
	if _bed_acc > 0.5:
		_bed_acc = 0.0
		_listen()
	for bed in _beds:
		var p: AudioStreamPlayer = _beds[bed]
		var want := float(_levels.get(bed, 0.0))
		var now := db_to_linear(p.volume_db)
		now = move_toward(now, want, delta * 0.6)
		p.volume_db = linear_to_db(maxf(now, 0.0001))
		if now > 0.002 and not p.playing:
			p.play(randf() * 10.0)
		elif now <= 0.002 and p.playing:
			p.stop()

# Work out what can be heard from where the camera is.
func _listen() -> void:
	_levels.clear()
	var cam := get_viewport().get_camera_2d()
	var atmo := get_tree().root.get_node_or_null("Node2D/Atmosphere")
	if cam == null or atmo == null:
		return
	var c := Iso.to_cell(cam.get_screen_center_position())
	var near := clampf(cam.zoom.x / 0.8, 0.45, 1.0)
	var sea := 0.0
	var river := 0.0
	for d in range(0, 21, 3):
		for dir in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1), Vector2i(1, 1), Vector2i(-1, 1), Vector2i(1, -1), Vector2i(-1, -1)]:
			var t := MapLayout.terrain(c + dir * d)
			var w := 1.0 - d / 24.0
			if t == MapLayout.T.WATER or t == MapLayout.T.SHALLOW:
				sea = maxf(sea, w)
			elif t == MapLayout.T.RIVER:
				river = maxf(river, w)
	var folk := 0
	for n in get_tree().get_nodes_in_group("citizen_node"):
		if n.visible and Vector2(Iso.to_cell(n.position) - c).length() < 14.0:
			folk += 1
	var night := BuildingNode.night
	var winter := TimeManager.current_season_index == 3
	var rain := 1.0 if atmo.raining else 0.0
	_levels = {
		"day": (1.0 - night) * (1.0 - rain * 0.7) * (0.35 if winter else 1.0),
		"night": 0.0 if winter else night * (1.0 - rain * 0.8),
		"rain": rain,
		"sea": sea * sea * 1.1,
		"river": river * river * near,
		"town": clampf(folk / 8.0, 0.0, 1.0) * near * (1.0 - night * 0.7),
	}

func _on_node_added(node: Node) -> void:
	if node is BaseButton and not node.has_meta("_audio_hooked"):
		node.set_meta("_audio_hooked", true)
		node.pressed.connect(func(): play("click", 0.06, 30))

func _on_arrival_queue_changed() -> void:
	# Only ring for a new face at the gates, not when the queue shrinks.
	var n := CitizenManager.get_pending_count()
	if n > _last_pending:
		play("arrival")
	_last_pending = n

# Every SignalBus "open_*" signal is a panel opening; give them all the same
# soft two-note pluck without hand-wiring twenty-odd signals. unbind() drops
# whatever arguments each signal carries.
func _hook_panel_signals() -> void:
	for sig in SignalBus.get_signal_list():
		var sig_name: String = sig["name"]
		if sig_name.begins_with("open_"):
			var cb := func(): play("open", 0.02)
			var n_args: int = sig["args"].size()
			# unbind(0) is an error in Godot, so argument-less signals connect as-is
			SignalBus.connect(sig_name, cb.unbind(n_args) if n_args > 0 else cb)
	SignalBus.close_all_panels.connect(func(): play("close", 0.02, 200))
