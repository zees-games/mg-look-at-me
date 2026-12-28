extends "lm_game_witches.gd"

## The house: every level at once, side by side, every player on the level they are on, and the witches. Headless; [LmClient] draws.
## A server that never ends: no rounds or sides, only each player's own progress. Being seen is a meter: each tick a witch asks whether she
## sees a player (range, cone, line of sight; nearer, lit and moving is faster); it climbs while she does, drains after a pause, full is caught.

const LmRows := preload("lm_rows.gd")


func ensure_runtime() -> GSProfileRuntime:
	if profile_runtime == null:
		profile_runtime = GSProfileRuntime.new()
		profile_runtime.permit = func(actor: Variant, _flag: String) -> bool:
			return typeof(actor) == TYPE_STRING_NAME and actor == &"local"
	return profile_runtime


## Everybody's movement tick as one native loop.
var _rows := LmRows.new()
## `GSSimLookAtMePlay`: who moves, the lifts, and for whom something is due.
var _play: RefCounted = GSNativeHooks.make(&"GSSimLookAtMePlay", "nobody moves, and no lift or event runs")
## Who [method _move_players] found in play this tick: one list, filled again every tick.
var _playing: Array[LmPlayer] = []


func _init() -> void:
	config = LmConfig.new()


## A player's motor mask under `mp_solidplayers`: the walls, and the other players when they
## are solid. Their capsule is already on LAYER_PLAYERS, so the mask is the whole change.
func _apply_body_mask(player: LmPlayer) -> void:
	if player != null and player.controller != null:
		body_rules.apply_to(player.controller, LAYER_WORLD, LAYER_PLAYERS)


func _on_body_rules_changed() -> void:
	for key in players:
		_apply_body_mask(players[key] as LmPlayer)
	apply_pass_through()


## The side a player is on for gs-team's block rules: everybody is one, because the house is played together.
func team_of_side(_key: Variant) -> Variant:
	return "1"


## Hands every controller the bodies it passes through under `block_rules`; the same call on every machine, or a client predicts a wall.
func apply_pass_through() -> void:
	var entries := {}
	for key: Variant in players:
		var who := players[key] as LmPlayer
		if who != null and who.controller != null:
			entries[key] = {"body": who, "controller": who.controller}
	body_rules.apply_exceptions(entries)


func _ready() -> void:
	if config_binder == null:
		config_binder = LmConfig.make_binder(config, "user://cfg/lookatme.json")
	var loaded := config_binder.load_layers()
	if not loaded.ok:
		GSGameConfigBinder.fail_boot(get_tree(), loaded)
		return
	tick_rate = Engine.physics_ticks_per_second
	# The config's old switch is the server rule's first value until a cvar says otherwise.
	if not config.allow_third_person:
		view_rules.force_view = GSPlayerViewRules.FIRST_ONLY
	if not body_rules.changed.is_connected(_on_body_rules_changed):
		body_rules.changed.connect(_on_body_rules_changed)

	if authoritative:
		_find_houses()
		follow_content(GSContentIndex.shared(), accepted_map_kinds())
		var _rotation := load_rotation()
		var start := asked_start_map()
		start = RETIRED_HOUSES.get(start, start) as StringName
		if not houses.has(start):
			start = StringName(config.house) if houses.has(StringName(config.house)) else &"house"
		var _h := change_house(start)
		_read_winners()

	if register_service:
		GSRegistry.register(SERVICE, self)

	set_physics_process(self_tick)
	GSLog.info(CHANNEL, "the house is ready", {"levels": levels.size(), "refused": refused.size()})


func _exit_tree() -> void:
	if register_service:
		GSRegistry.unregister_instance(SERVICE, self)


## Plays house [param id]: its levels replace these, and everybody starts again in its lobby.
## What the vote does, and what `lm_house` does for an operator.
func change_house(id: StringName) -> GSResult:
	sync_content()
	id = RETIRED_HOUSES.get(id, id) as StringName

	if not houses.has(id):
		return GSResult.fail(GSError.CODE_INVALID, "There is no house '%s'." % id)

	documents.clear()
	refused.clear()
	var _n := load_directory(str(houses[id]["directory"]))

	if documents.is_empty():
		return GSResult.fail(GSError.CODE_INVALID, "House '%s' has no levels." % id)

	build_levels()
	house_id = id
	_select_winners()

	for key: StringName in players:
		var player: LmPlayer = players[key]
		player.best = 1
		send_to(player, 1)

	if has_rotation_file() and _defs.get_map(id) != null:
		_rotation.note_played(id)

	GSLog.info(CHANNEL, "a house opened", {"house": String(id), "levels": levels.size()})
	house_changed.emit(id)
	return GSResult.success(id)


# hot-script: runs once when a player joins, not per tick
func join(key: StringName, name_text: String, avatar: GSAvatar = null) -> LmPlayer:
	if players.has(key):
		return players[key]

	var player := LmPlayer.new()
	player.name = "Player_%s" % String(key)
	player.player_key = key
	player.display_name = name_text
	player.avatar = avatar
	player.config = config
	player.tick_rate = tick_rate
	add_child(player)
	players[key] = player
	_rows.reseat()
	_apply_body_mask(player)
	apply_pass_through()
	player.won = winners.has(String(key))
	send_to(player, 1)
	player_joined.emit(key)
	return player


# hot-script: runs once when a player leaves, not per tick
func leave(key: StringName) -> void:
	var player: LmPlayer = players.get(key, null)

	if player == null:
		return

	players.erase(key)
	_rows.reseat()
	if block_rules != null:
		block_rules.call(&"forget", key)
	player.queue_free()
	apply_pass_through()
	player_left.emit(key)


func set_flashlight(key: StringName, on: bool) -> void:
	var player: LmPlayer = players.get(key, null)

	if player != null:
		player.flashlight = on


## A fright the player's client reports: raises the meter by [param amount], capped at `scare_meter_cap`; the drain waits as after a sighting.
## Refused during a catch, with demons off, or inside `scare_cooldown` of the last: a client may only ask for the meter to go UP,
## and the cooldown stops a loop of asks being the way to a catch. Returns whether it applied.
func spook(key: StringName, amount: float) -> bool:
	var player: LmPlayer = players.get(key, null)

	if player == null or player.caught_left > 0.0 or amount <= 0.0:
		return false

	if not can_be_harmed(key):
		return false

	if not config.demons_enabled and not config.look_behind_enabled and not config.clown_enabled:
		return false

	var now := seconds_now()

	if now - player.spooked_at < minf(config.scare_cooldown, 5.0):
		return false

	var top := maxf(maxf(config.demon_spike_max, config.look_behind_spike_max), config.clown_damage_max if config.clown_enabled else 0.0)
	player.spooked_at = now
	player.meter = maxf(player.meter, minf(player.meter + minf(amount, top), config.scare_meter_cap))
	player.unseen_for = 0.0
	return true



func _physics_process(delta: float) -> void:
	step(delta)


func step(delta: float) -> void:
	tick += 1
	_pose_lifts()

	if not authoritative:
		return

	var held := hold_clock.is_valid() and bool(hold_clock.call())
	_playing.assign(players.values())
	_open_doors(_playing)
	var playing := _move_players(delta, held)

	if held:
		return

	var seconds := float(tick) / float(maxi(tick_rate, 1))

	_watch_tick(playing, seconds, delta)

	if _play == null:
		return

	for player: LmPlayer in _play.due(self, playing, levels, config.slam_clear):
		fire_events(player)
		_check_warps(player)
		_check_exit(player)


## Everybody's movement tick, in gs-sim: `GSSimLookAtMePlay` finds who moves and carries whoever rides a lift, [LmRows] walks
## them. Returns who is in play, which is not a caught player waiting to be put back. [param held]: under the cover bodies
## only settle. Without the rows each player's own `simulate` runs instead.
func _move_players(delta: float, held: bool) -> Array[LmPlayer]:
	_playing.clear()

	if _play == null:
		return _playing

	var native: bool = config.native_walk and delta > 0.0 and _rows.ready(players)
	_play.begin(players, held, native, delta, tick, tick_rate)
	_playing.assign(_play.playing)

	for player: LmPlayer in _play.back:
		_put_back(player)

	if not native:
		for player in _playing:
			player.simulate(tick, delta)
		return _playing

	var on: PackedByteArray = _play.on
	var at: PackedInt32Array = _play.asked_at
	var asked: Array = _play.asked

	# This machine's own keys, and a script that overrides the step before the walk.
	for i in at.size():
		on[at[i]] = int((asked[i] as LmPlayer).before_tick(tick, delta))

	_rows.tick(tick, delta, on)
	return _playing


func _put_back(player: LmPlayer) -> void:
	var keep := player.holds.duplicate()
	var keep_opened := player.opened.duplicate()
	var keep_used := player.used.duplicate()
	var keep_taken := player.taken.duplicate()
	var keep_fired := player.fired.duplicate()
	send_to(player, player.level)

	if config.caught_penalty == 0:
		player.holds.assign(keep)
		player.opened = keep_opened
		player.used = keep_used
		player.taken = keep_taken
		player.fired = keep_fired
		_apply_doors(player)


## Through an opened teleport door of the source map's: out of its other end, facing away from it.
func _check_warps(player: LmPlayer) -> void:
	var level := level_of(player)

	if level == null or player.opened.is_empty():
		return

	var to := level.warp_at(player.global_position - level.position, player.opened)

	if not to.is_empty():
		player.place_at(level.position + (to["at"] as Vector3), float(to["yaw"]))


func _check_exit(player: LmPlayer) -> void:
	var level := level_of(player)

	if level == null or not player.opened.has("exit"):
		return

	if not level.is_out(player.global_position - level.position):
		return

	var done := player.level
	level_done.emit(player.player_key, done)

	if done >= last_level():
		player.won = true
		winners[String(player.player_key)] = Time.get_datetime_string_from_system()
		_write_winners()
		won.emit(player.player_key)
		said.emit(player.player_key, "YOU GOT OUT. ALL OF IT.")
		send_to(player, 1)
		return

	said.emit(player.player_key, "LEVEL %d" % (done + 1))
	send_to(player, done + 1)


func _read_winners() -> void:
	if not FileAccess.file_exists(config.winners_file):
		return

	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(config.winners_file))

	if not (parsed is Dictionary):
		return

	_all_winners.clear()

	for k: Variant in parsed:
		if parsed[k] is Dictionary:
			var into := str(RETIRED_HOUSES.get(StringName(str(k)), StringName(str(k))))

			if not _all_winners.has(into):
				_all_winners[into] = {}

			(_all_winners[into] as Dictionary).merge(parsed[k] as Dictionary)
		else:
			# The file before houses had winners: one flat {key: when}, and the only house there
			# was the built-in one. Read as that house's, so nobody's crown goes missing.
			if not _all_winners.has("house"):
				_all_winners["house"] = {}

			_all_winners["house"][str(k)] = parsed[k]

	_select_winners()


## [member winners] made this house's, and every player's crown with it.
func _select_winners() -> void:
	var key := String(house_id)

	if not _all_winners.has(key):
		_all_winners[key] = {}

	winners = _all_winners[key]

	for player_key: StringName in players:
		(players[player_key] as LmPlayer).won = winners.has(String(player_key))


## Every house's winners: house id -> {key: when}.
func all_winners() -> Dictionary:
	return _all_winners


func _write_winners() -> void:
	DirAccess.make_dir_recursive_absolute(config.winners_file.get_base_dir())
	var file := FileAccess.open(config.winners_file, FileAccess.WRITE)

	if file != null:
		file.store_string(JSON.stringify(_all_winners, "\t"))
		file.close()
		GSWeb.sync_filesystem()


func describe() -> Dictionary:
	return {"house": String(house_id), "houses": houses.size(), "levels": levels.size(), "players": players.size(), "winners": winners.size(), "tick": tick}


func describe_lines() -> PackedStringArray:
	var lines := PackedStringArray(["look at me: %s" % describe()])

	for key: StringName in players:
		lines.append("  %s %s" % [(players[key] as LmPlayer).display_name, (players[key] as LmPlayer).describe()])

	return lines


## Every level's lift cars at this tick's time, on every end, so a mirror draws the car where the server has it.
func _pose_lifts() -> void:
	if _play != null:
		_play.pose(levels, float(tick) / float(maxi(tick_rate, 1)))


## The house this session was asked to open on (the start menu, a "Play map" link), or empty. By path:
## a GameSpice Game without the reader asks for none.
# hot-script: read when a session opens, never per tick
static func asked_start_map() -> StringName:
	var path := "res://addons/gs_game/runtime/gs_game_start_options.gd"
	return load(path).start_map() if ResourceLoader.exists(path) else &""
