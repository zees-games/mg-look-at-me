extends GSNetBehaviour

## One player on the wire: movement (gs-player-controller's own sync, predicted by the owner), plus what everybody needs
## to draw them and what only they need to play. The server simulates for real; the owner predicts with the same controller.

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


## Both halves of a tick, a peer's command and the step, in gs-sim. The server and the predictor call it directly; the two
## methods below are for a script that calls or extends them.
var _work: RefCounted = LmSeatWire.player_work
