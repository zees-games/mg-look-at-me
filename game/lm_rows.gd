extends RefCounted

## The players' movement tick as one native loop: gs-player-controller's roster rows (its API 88), one row a player.
## The game prepares every player ([method LmPlayer.before_tick]), calls [method tick] once, then does its own work on each.
## [method ready] is false on an older addon or without the native class: the game then ticks each player itself.

const LmPlayer := preload("lm_player.gd")
const ROSTER_ROWS := "res://addons/gs_player_controller/fp/nodes/gs_fps_roster_rows.gd"

var _rows: RefCounted = null
var _seated: Array[LmPlayer] = []
var _stale := true


func _init() -> void:
	if ResourceLoader.exists(ROSTER_ROWS):
		_rows = (load(ROSTER_ROWS) as GDScript).new()


## Somebody joined or left: the rows are made again before the next tick.
# hot-script: runs when somebody joins or leaves, not per tick
func reseat() -> void:
	_stale = true


## Whether [method tick] may run for [param players] now.
# hot-script: one question to the addon a tick, no loop over players
func ready(players: Dictionary) -> bool:  # perf-lint: allow untyped_array the game's own table
	if _rows == null:
		return false
	if _stale:
		_seat(players)
	return _rows.call(&"ready")  # perf-lint: allow dynamic_call an addon script older pins lack; once a tick


# hot-script: runs once after a join or a leave, not per tick
func _seat(players: Dictionary) -> void:  # perf-lint: allow untyped_array the game's own table
	_stale = false
	_seated.clear()
	var controllers: Array[GSFpsController] = []  # perf-lint: allow alloc once per join
	var nodes: Array[Node3D] = []  # perf-lint: allow alloc once per join
	for key: StringName in players:
		var player: LmPlayer = players[key]
		_seated.append(player)
		controllers.append(player.controller)
		nodes.append(player)
	_rows.call(&"set_rows", controllers, nodes)  # perf-lint: allow dynamic_call an addon script older pins lack; once per join


## Moves everybody [param on] names, one byte a player in the dictionary's order, and stands their bodies on their feet.
# hot-script: one call for everybody; the walk is GSSimRosterLanes.run
func tick(tick_number: int, delta: float, on: PackedByteArray) -> void:
	_rows.set(&"on", on)  # perf-lint: allow dynamic_call one column for everybody, once a tick
	var _due: PackedInt64Array = _rows.call(&"tick", tick_number, delta)  # perf-lint: allow dynamic_call an addon script older pins lack; once a tick
