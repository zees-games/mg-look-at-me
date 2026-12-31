extends "lm_game_senses.gd"

## What a witch sees and hears: gs-sim's `GSSimLookAtMeTick` runs every witch for every player in one call a
## tick, moves their gaze and meters and sends the signals. Without the library no witch
## sees or hears anybody. A game's script that overrides `noise_radius`, `exposure`, `_clear_between`, `_listen` or
## `_watch` is asked instead of the native step, and a level script's own `witch_doors` says which doors stand open.

const STOCK := "lm_game_witches.gd"
const NO_POSE: Dictionary[Variant, Variant] = {}
const NO_SLOTS: Array[String] = []
## Steps that run inside `GSSimWitches` now, with nothing left to call.
const MOVED: Array[String] = [
	"_watch_script", "_watch_native", "_watch_call", "_listen_witch", "_sense", "_mode_walk", "_mode_listen", "_mode_turn", "_mode_chase",
	"_mode_back", "witch_pose_for", "_pose_of",
]

## The `GSSimWitches` the witches run in; null without the library.
var _witches: RefCounted = null
## Level instance id -> true, for every level registered with [member _witches].
var _witch_levels: Dictionary[Variant, Variant] = {}
## Level instance id -> its door ids by slot, for [method _clear_by_slot].
var _witch_slots: Dictionary[Variant, Variant] = {}
## Level instance id -> whether that level's script overrides `witch_doors`.
var _own_doors: Dictionary[Variant, Variant] = {}
## Whether a game's script overrides [method _watch] and [method _listen].
var _own_watch: bool = false
var _own_listen: bool = false


## Every witch on [param player]'s level looks for them, and their meter moves. Everybody's own is one call in
## `GSSimLookAtMeTick.step`; this is where a game's script overrides it.
# native-twin: GSSimLookAtMeTick.watch
func _watch(player: LmPlayer, seconds: float, delta: float) -> void:
	if _ticker != null:
		_ticker.watch(self, player, seconds, delta, true)


## Makes [member _witches] and tells it what a game's script overrides; once, as the game is made.
func _setup_witches() -> void:
	if GSSim.has(&"witches"):
		_witches = ClassDB.instantiate(&"GSSimWitches")
		_setup_witch_hooks()


## Hands [member _witches] what a game's script overrides of the witches' steps.
func _setup_witch_hooks() -> void:
	var stock := GSNativeHooks.stock(self, STOCK)

	if stock == null or stock == get_script():
		return

	_own_watch = GSNativeHooks.overridden(self, stock, ["_watch"], "witches: watch")
	_own_listen = GSNativeHooks.overridden(self, stock, ["_listen"], "witches: listen")
	_witches.set_hooks(
		noise_radius if GSNativeHooks.overridden(self, stock, ["noise_radius"], "witches: noise") else Callable(),
		_clear_by_slot if GSNativeHooks.overridden(self, stock, ["_clear_between"], "witches: line of sight") else Callable(),
		exposure if GSNativeHooks.overridden(self, stock, ["exposure"], "witches: exposure") else Callable())
	GSNativeHooks.moved(self, stock, MOVED, "witches",
		"noise_radius, exposure, _clear_between, _listen or _watch")


## [method _clear_between] as `GSSimWitches` asks it, with the open door by its slot (-1 for none).
func _clear_by_slot(from: Vector3, to: Vector3, player: LmPlayer, slot: int) -> bool:
	var level := level_of(player)
	var slots: Array[String] = _witch_slots.get(level.get_instance_id(), NO_SLOTS) if level != null else NO_SLOTS
	return _clear_between(from, to, player, slots[slot] if slot >= 0 and slot < slots.size() else "")


## Gives [member _witches] [param level]'s witch loops and door bodies (a door by its slot), and
## forgets the levels since freed.
func _setup_level_witches(level: LmLevel, key: int) -> void:
	for old: int in _witch_levels.keys():
		if not is_instance_id_valid(old):
			_witches.remove_level(old)
			_witch_levels.erase(old)
			_witch_slots.erase(old)

	_witches.clear_level(key)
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

		_witches.add_witch(key, loop["points"], loop["lengths"], doors, float(loop["total"]),
			float(loop["speed"]), float(loop["sight"]), float(loop["cone"]))

	_witches.set_doors(key, rids)
	_witch_levels[key] = true
	var stock := GSNativeHooks.stock(level, "lm_level.gd")
	_own_doors[key] = stock != null and GSNativeHooks.overridden(level, stock, ["witch_doors"], "witches: doors")
	_witch_slots[key] = slots


## How fast witch [param index] of [param level] fills [param player]'s meter, per second; 0 where she cannot
## see them, and without the library.
# native-twin: GSSimLookAtMeTick.rate
func exposure(player: LmPlayer, level: LmLevel, index: int, seconds: float) -> float:
	return _ticker.rate(self, player, level, index, seconds) if _ticker != null else 0.0


## Witch [param index]'s pose for [param player]: the clock's, held back by the seconds she has stood listening or
## run, with her head where she has turned it and herself where she runs at a sound. Empty without the library.
# native-twin: GSSimLookAtMeTick.pose
func witch_pose_for(player: LmPlayer, level: LmLevel, index: int, seconds: float) -> Dictionary[Variant, Variant]:
	return _ticker.pose(self, player, level, index, seconds) if _ticker != null else NO_POSE


## Somebody's voice went out: a witch near them hears it for a moment. Server only, and cheap:
## one float, read by the noise the witches already perceive. A relayed packet comes here only when a mod overrides this.
# native-twin: GSSimLookAtMeTick.voice_heard
func hear_voice(key: StringName) -> void:
	if _ticker != null:
		_ticker.voice_heard(self, key)


## How far off a witch hears [param player] right now, in metres: footsteps scaled by speed,
## less crouched, nothing standing still, and a door or a use louder for a moment.
# native-twin: GSSimLookAtMeTick.noise
func noise_radius(player: LmPlayer) -> float:
	return _ticker.noise(self, player) if _ticker != null else 0.0


## [method _watch] without the meter: the witches hear, turn and run, and nobody is caught.
# native-twin: GSSimLookAtMeTick.watch
func _listen(player: LmPlayer, _level: LmLevel, seconds: float, delta: float) -> void:
	if _ticker != null:
		_ticker.watch(self, player, seconds, delta, false)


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
