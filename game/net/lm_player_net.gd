extends GSNetBehaviour

## One player on the wire: movement (gs-player-controller's own sync, predicted by the owner), plus what everybody needs
## to draw them and what only they need to play. The server simulates for real; the owner predicts with the same controller.

const LmNetCommand := preload("lm_net_command.gd")
const LmPlayer := preload("../lm_player.gd")
const LmSeatWire := preload("lm_seat_wire.gd")

## Hooks whose work moved into gs-sim: declaring one no longer changes anything, so it is said once.
const MOVED: Array[StringName] = [&"_adopt", &"_forget_the_path"]

var player: LmPlayer = null
var bridge: Node = null

var net_position: Vector3 = Vector3.ZERO
var net_velocity: Vector3 = Vector3.ZERO
var net_yaw: float = 0.0
var net_pitch: float = 0.0
var net_crouch: float = 0.0
var net_flags: int = 0
var net_modifiers: int = 0

## The jump timers (coyote, jump buffer, cooldown), owner only, for the owner's rewind. Opt-in on gs-player-controller API 10; see its docs/networking.md.
var net_timers: int = 0

## Which level they are on: everybody's, so a client draws only the people in its own house.
var net_level: int = 1
var net_flashlight: bool = true
var net_won: bool = false
## The owner's alone: how close she is to seeing them, and whether she has.
var net_meter: float = 0.0
var net_caught: bool = false
var net_warp: int = 0

var last_move: GSFpsCommand = GSFpsCommand.new()
var _seen_warp: int = -1

## The tick of the last snapshot adopted.
var last_state_tick: int = -1


func _register_net_vars() -> void:
	GSNativeHooks.moved(self, GSNativeHooks.stock(self, "lm_player_net.gd"), MOVED, "player snapshots", "pull, _net_state_applied or _net_interpolated")

	for spec in GSFpsNetSync.state_specs():
		var declaration := replicate(spec["property"], GSNetVar.Type[spec["type"]])

		if int(spec["bits"]) > 0:
			declaration.bits(int(spec["bits"]))
		if bool(spec["interpolated"]):
			declaration.interpolated()
		if spec["property"] == &"net_crouch":
			declaration.range_of(0.0, 1.0)

	# Owner-only jump timers, appended after the movement specs (declaration order is wire order).
	# Guarded: a shell without API 10 has no GSFpsNetSync.rewind_specs().
	if GSAddonApi.build_level("gs_player_controller") >= 10:
		for spec in GSFpsNetSync.rewind_specs():
			var _timers := replicate(spec["property"], GSNetVar.Type[spec["type"]]).bits(int(spec["bits"])).to_owner_only()

	replicate(&"net_level", GSNetVar.Type.UINT).bits(7)
	replicate(&"net_flashlight", GSNetVar.Type.BOOL)
	replicate(&"net_won", GSNetVar.Type.BOOL)
	var _meter := replicate(&"net_meter", GSNetVar.Type.FLOAT_RANGE).range_of(0.0, 1.0).bits(8).to_owner_only()
	var _caught := replicate(&"net_caught", GSNetVar.Type.BOOL).to_owner_only()
	replicate(&"net_warp", GSNetVar.Type.UINT).bits(4)


func _net_apply_input(input: GSNetInput, _tick: int) -> void:
	var command := input as LmNetCommand

	if command != null:
		last_move = command.move


func _net_simulate(tick: int, delta: float) -> void:
	if player == null:
		return

	if identity != null and identity.is_authoritative:
		if bridge != null:
			bridge.ensure_game_ticked(tick)
	else:
		# The prediction: the same controller, the same command, the same doors excluded.
		player.controller.apply_command(last_move.duplicate_command())
		player.carry_lift(tick)
		player.controller.simulate_tick(tick, delta)

	pull()


## What the simulation left this player as, onto the wire's columns, all in gs-sim. Ping, warps and whatever else only the server
## decides stay as the snapshot said on a predicting client: its own copy differs (a predicted pad, a replay), and copying it
## made the prediction disagree with every snapshot, a replay storm.
func pull() -> void:
	if player != null:
		LmSeatWire.pull(self)


## The server's answer, adopted wholesale. On the owner it is the rewind half of reconciliation and the predictor replays
## every unacknowledged command on top. A predicted entity's node is not moved: the predictor reads the node as what the
## client is showing. A teleport is a warp the interpolator must forget.
func _net_state_applied(tick: int) -> void:
	if player != null:
		LmSeatWire.applied(self, tick)


## Every frame on a remote player. Without this the interpolator's work sits in a property nothing reads.
func _net_interpolated(_tick: int) -> void:
	if player != null:
		LmSeatWire.interpolated(self)
