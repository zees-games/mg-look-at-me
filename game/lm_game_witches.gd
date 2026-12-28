extends "lm_game_senses.gd"

## What a witch sees and hears: gs-sim's `GSSimWitches` runs every witch for every player in one call a
## tick and moves their gaze and meters; this side sends the signals. Without the library no witch
## sees or hears anybody. A game's script that overrides `noise_radius`, `exposure`, `_clear_between`, `_listen` or
## `_watch` is asked instead of the native step, and a level script's own `witch_doors` says which doors stand open.

const STOCK := "lm_game_witches.gd"
## Steps that run inside `GSSimWitches` now, with nothing left to call.
const MOVED: Array[String] = [
	"_watch_script", "_watch_native", "_watch_call", "_listen_witch", "_sense", "_mode_walk", "_mode_listen", "_mode_turn", "_mode_chase",
	"_mode_back", "witch_pose_for", "_pose_of",
]

## The `GSSimWitches` the witches run in; null until the first watch, and without the library.
var _witches: RefCounted = null
## Level instance id -> true, for every level registered with [member _witches].
var _witch_levels: Dictionary = {}
## Level instance id -> its door ids by slot, for [method _clear_by_slot].
var _witch_slots: Dictionary = {}
## Level instance id -> whether that level's script overrides `witch_doors`.
var _own_doors: Dictionary = {}
## Whether a game's script overrides [method _watch] and [method _listen].
var _own_watch: bool = false
var _own_listen: bool = false


## Every witch on each of [param watched]'s levels looks for them, and their meters move. With
## [param fills] off they only listen and turn.
func _watch_all(watched: Array[LmPlayer], seconds: float, delta: float, fills: bool = true) -> void:
	if not _has_witches():
		return

	var seen: Array[Object] = []
	var levels: Array[Object] = []

	for player in watched:
		var level := level_of(player)

		if level == null:
			continue

		# Behind its client's cover a player sees nothing, so a witch's look must not fill its meter.
		# The one place a catch starts; the rest of the tick (doors, exits) is not a harm. A catch
		# already in progress is stepped before this and is not interrupted.
		if fills and not can_be_harmed(player.player_key):
			player.seen_by = 0
			continue

		_know_level(level)
		seen.append(player)
		levels.append(level)

	if seen.is_empty():
		return

	if fills and _own_listen:
		_watch_after_own_listen(seen, levels, seconds, delta)
		return

	# perf-lint: allow dynamic_call one a tick
	var told: PackedInt32Array = _witches.call(&"watch_all", seen, levels, _witch_config(), _watch_rules(),
		seconds, delta, _witch_space(), fills)

	for i in range(0, told.size(), 2):
		var key: StringName = (seen[told[i]] as LmPlayer).player_key

		if told[i + 1] >= 0:
			listened.emit(key, told[i + 1])
			continue

		_catch(key)


func _catch(key: StringName) -> void:
	caught.emit(key)
	said.emit(key, "SHE SEES YOU")


## [method _watch_all] where a game's script listens itself: [method _listen] for each of [param seen], then the meters.
func _watch_after_own_listen(seen: Array[Object], levels: Array[Object], seconds: float, delta: float) -> void:
	for i in seen.size():
		_listen(seen[i] as LmPlayer, levels[i] as LmLevel, seconds, delta)

	# perf-lint: allow dynamic_call one a tick
	var filled: PackedInt32Array = _witches.call(&"fill_all", seen, levels, _witch_config(), _watch_rules(),
		seconds, delta, _witch_space())

	for i in filled:
		_catch((seen[i] as LmPlayer).player_key)


## The doors each of [param who] walks through now: what he opened, and what a witch holds open by the clock every
## machine shares, so a predicting client agrees with the server (Decision 2). One native call for everybody.
func _open_doors(who: Array[LmPlayer]) -> void:
	var movers: Array[Object] = []
	var houses: Array[Object] = []
	# Level instance id -> the door bodies its own `witch_doors` holds open, asked once a level.
	var own: Dictionary = {}

	for player in who:
		var level := level_of(player)

		if level == null:
			player.lift_level = null
			player.set_open_doors([])
		elif _has_witches():
			_know_level(level)
			_ask_own_doors(level, own)
			movers.append(player)
			houses.append(level)

	if not movers.is_empty():
		# perf-lint: allow dynamic_call one a tick
		_witches.call(&"open_doors", movers, houses, _witch_config(), seconds_now(), own)


## Puts into [param own] what [param level]'s own `witch_doors` holds open now, where its script overrides it.
func _ask_own_doors(level: LmLevel, own: Dictionary) -> void:
	var key := level.get_instance_id()

	if own.has(key):
		return

	if not _own_doors.has(key):
		var stock := GSNativeHooks.stock(level, "lm_level.gd")
		_own_doors[key] = stock != null and GSNativeHooks.overridden(level, stock, ["witch_doors"], "witches: doors")

	if not _own_doors[key]:
		return

	var rids: Array[RID] = []

	for door_id: String in level.witch_doors(seconds_now(), config.witch_speed_scale, config.witch_head_sweep,
			config.witch_door_seconds):
		rids.append(level.door_rid(door_id))

	own[key] = rids


## [method _watch_all] for one player.
func _watch(player: LmPlayer, seconds: float, delta: float) -> void:
	_watch_all([player] as Array[LmPlayer], seconds, delta)


## The tick's watch for everybody: in one call, or by [method _watch] each where a game's script overrides it.
func _watch_tick(watched: Array[LmPlayer], seconds: float, delta: float) -> void:
	if not (_has_witches() and _own_watch):
		_watch_all(watched, seconds, delta)
		return

	for player in watched:
		if level_of(player) != null:
			_watch(player, seconds, delta)


func _has_witches() -> bool:
	if _witches == null and GSSim.has(&"witches"):
		_witches = ClassDB.instantiate(&"GSSimWitches")
		_hook_witches()

	return _witches != null


## Hands [member _witches] what a game's script overrides of the witches' steps.
func _hook_witches() -> void:
	var stock := GSNativeHooks.stock(self, STOCK)

	if stock == null or stock == get_script():
		return

	_own_watch = GSNativeHooks.overridden(self, stock, ["_watch"], "witches: watch")
	_own_listen = GSNativeHooks.overridden(self, stock, ["_listen"], "witches: listen")
	_witches.call(&"set_hooks",
		noise_radius if GSNativeHooks.overridden(self, stock, ["noise_radius"], "witches: noise") else Callable(),
		_clear_by_slot if GSNativeHooks.overridden(self, stock, ["_clear_between"], "witches: line of sight") else Callable(),
		exposure if GSNativeHooks.overridden(self, stock, ["exposure"], "witches: exposure") else Callable())
	GSNativeHooks.moved(self, stock, MOVED, "witches",
		"noise_radius, exposure, _clear_between, _listen or _watch")


## [method _clear_between] as `GSSimWitches` asks it, with the open door by its slot (-1 for none).
func _clear_by_slot(from: Vector3, to: Vector3, player: LmPlayer, slot: int) -> bool:
	var level := level_of(player)
	var slots: Array = _witch_slots.get(level.get_instance_id(), []) if level != null else []
	return _clear_between(from, to, player, str(slots[slot]) if slot >= 0 and slot < slots.size() else "")


func _witch_space() -> PhysicsDirectSpaceState3D:
	return get_world_3d().direct_space_state if is_inside_tree() else null


## [member config]'s part of the noise and the meter, in `GSSimWitches.watch_all`'s order.
func _watch_rules() -> PackedFloat64Array:
	return PackedFloat64Array([
		config.witch_hear_range, config.run_speed, config.witch_noise_boost, 1.0 if config.witch_hear_voice else 0.0,
		config.decay_delay, config.decay_rate, config.caught_seconds,
	])


## Registers [param level] with [member _witches] the first time it is met.
func _know_level(level: LmLevel) -> void:
	var key := level.get_instance_id()

	if not _witch_levels.has(key):
		_register_witches(level, key)


## [member config] in `GSSimWitches.watch`'s order.
func _witch_config() -> PackedFloat64Array:
	return PackedFloat64Array([
		config.witch_speed_scale, 1.0 if config.witch_head_sweep else 0.0, config.witch_door_seconds,
		config.witch_sight_scale, config.flashlight_sight, config.witch_cone_scale, config.exposure_rate,
		config.opening_ease, float(config.opening_levels), config.flashlight_exposure, config.crouch_exposure,
		config.still_exposure, config.witch_listen_hearing, config.witch_light_range, config.witch_hear_walls,
		config.witch_reaction_seconds, config.witch_alert_seconds, 1.0 if config.witch_listens else 0.0,
		config.witch_listen_seconds, config.witch_listen_confirm, config.witch_listen_cooldown,
		config.witch_turn_delay, config.witch_chase_seconds, config.witch_turn_rate, config.witch_chase_speed,
	])


## Gives [member _witches] [param level]'s witch loops and door bodies (a door by its slot), and
## forgets the levels since freed.
func _register_witches(level: LmLevel, key: int) -> void:
	for old: int in _witch_levels.keys():
		if not is_instance_id_valid(old):
			_witches.call(&"remove_level", old)
			_witch_levels.erase(old)
			_witch_slots.erase(old)

	_witches.call(&"clear_level", key)
	var slots: Array[String] = []
	var rids: Array[RID] = []

	for loop: Dictionary in level.witches:
		var doors := PackedInt32Array()

		for door_id: String in loop["door_ids"]:
			if door_id == "":
				doors.append(-1)
				continue

			var slot := slots.find(door_id)

			if slot < 0:
				slot = slots.size()
				slots.append(door_id)
				rids.append(level.door_rid(door_id))

			doors.append(slot)

		_witches.call(&"add_witch", key, loop["points"], loop["lengths"], doors, float(loop["total"]),
			float(loop["speed"]), float(loop["sight"]), float(loop["cone"]))

	_witches.call(&"set_doors", key, rids)
	_witch_levels[key] = true
	_witch_slots[key] = slots


## How fast each witch of [param level] fills [param player]'s meter, per second, 0 for one who cannot
## see them; empty without the library.
func exposures(player: LmPlayer, level: LmLevel, seconds: float) -> PackedFloat64Array:
	if not _has_witches():
		return PackedFloat64Array()

	_know_level(level)
	return _witches.call(&"rates_at", player, level, _witch_config(), seconds, _witch_space())


## [method exposures] for witch [param index] alone.
func exposure(player: LmPlayer, level: LmLevel, index: int, seconds: float) -> float:
	var rates := exposures(player, level, seconds)
	return rates[index] if index < rates.size() else 0.0


## Witch [param index]'s pose for [param player]: the clock's, with her head where she has turned
## it to look at a sound or the light ([method _watch_all]) when she has.
func witch_pose_for(player: LmPlayer, level: LmLevel, index: int, seconds: float) -> Dictionary:
	return _pose_of(level, index, seconds, player.gaze.get(index, {}))


## The clock's pose, held back by the seconds she has stood listening or run (`stall`: her walk
## is still a function of time, only a time that did not pass while she stood), her head where
## she has turned it, and where she is while she runs at a sound or walks back to her path.
func _pose_of(level: LmLevel, index: int, seconds: float, state: Dictionary) -> Dictionary:
	var stall := float(state.get("stall", 0.0))
	var pose := level.witch_pose(index, maxf(seconds - stall, 0.0), config.witch_speed_scale, config.witch_head_sweep, config.witch_door_seconds)
	pose["listening"] = false
	pose["running"] = false

	if state.is_empty():
		return pose

	pose["head"] = float(state["head"])
	var mode := int(state["mode"])
	pose["listening"] = mode == MODE_LISTEN
	# Facing a sound, not walking: both the listen and the turn stand still.
	pose["still"] = mode == MODE_LISTEN or mode == MODE_TURN

	if mode == MODE_CHASE or mode == MODE_BACK:
		pose["at"] = state["pos"]
		pose["facing"] = float(state["face"])
		pose["running"] = mode == MODE_CHASE
		pose["door"] = ""
		pose["open"] = 0.0

	return pose


## Somebody's voice went out: a witch near them hears it for a moment. Server only, and cheap:
## one float, read by the noise the witches already perceive.
func hear_voice(key: StringName) -> void:
	var talker: LmPlayer = players.get(key, null)

	if talker != null and config.witch_hear_voice:
		talker.voice_left = config.witch_voice_seconds


## How far off a witch hears [param player] right now, in metres: footsteps scaled by speed,
## less crouched, nothing standing still, and a door or a use louder for a moment.
func noise_radius(player: LmPlayer) -> float:
	if not _has_witches():
		return 0.0

	return float(_witches.call(&"noise_of", player, _witch_config(), _watch_rules()))


## [method _watch] without the meter: the witches hear, turn and run, and nobody is caught.
func _listen(player: LmPlayer, _level: LmLevel, seconds: float, delta: float) -> void:
	_watch_all([player] as Array[LmPlayer], seconds, delta, false)


## Nothing solid between a witch's eye and a player's: walls, and doors still shut for THAT
## player (one they opened is open for them, and she sees through it).
func _clear_between(from: Vector3, to: Vector3, player: LmPlayer, open_door: String = "") -> bool:
	var space := get_world_3d().direct_space_state if is_inside_tree() else null

	if space == null:
		return true

	var query := PhysicsRayQueryParameters3D.create(from, to, LAYER_WORLD)
	var exclude: Array[RID] = [player.get_rid()]
	var level := level_of(player)

	var open_ids: Array = player.opened.keys()

	# A door she is standing in, open, is no more in her way than one the player opened.
	if open_door != "":
		open_ids.append(open_door)

	for door_id: String in open_ids:
		var rid := level.door_rid(door_id) if level != null else RID()

		if rid.is_valid():
			exclude.append(rid)

	query.exclude = exclude
	return space.intersect_ray(query).is_empty()
