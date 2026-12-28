extends RefCounted

## What frightens the player beyond the witches. Pure scheduling and geometry: [method tick] is told the time passed and where the player is and looks, and returns events [LmScareView] draws.
## Client-side because a face must not wait a round trip; an event that moves the meter carries a "spike" the client asks the server for (`LmGame.spook`), which caps and rate limits it.
## Deterministic: one generator seeded from house seed, level and player ([method reseed]). Tunables are [LmConfig]'s.

const LmConfig := preload("lm_config.gd")

const SCARE := &"scare"
const WHISPER := &"whisper"
const DEMON_SHOWS := &"demon_shows"
const DEMON_JUMPS := &"demon_jumps"
const DEMON_GONE := &"demon_gone"
const CLOWN_SHOWS := &"clown_shows"
const CLOWN_LUNGES := &"clown_lunges"
const CLOWN_GONE := &"clown_gone"
const BEHIND_WHISPER := &"behind_whisper"
const BEHIND_SCARE := &"behind_scare"

## What a sanity scare shows. Picked from the generator, so a night's mix is the seed's.
const STYLES: Array[StringName] = [&"witch", &"demon", &"flash"]

var config: LmConfig = null
var rng := RandomNumberGenerator.new()

var level: int = -1
## Whether a witch has seen the player on this level (the meter passed `demon_sight_meter`).
var sighted := false

## Progress to the next sanity scare, 0 to `_need`; it fills at 1 / interval a second, and the
## interval is the meter's, so it is read live.
var charge := 0.0
var _need := 1.0
## Seconds since anything frightened the player; the cooldown is measured on it.
var since_event := 1000.0

## Seconds until the next demon shows, or -1 while none is due (not sighted yet).
var _until_demon := -1.0
var _until_behind := -1.0
var _next_id := 1
var _until_clown := -1.0
## The one clown: {"at" (feet), "age", "looked"}, or empty.
var clown: Dictionary = {}

## Each demon: {"id", "at" (feet), "age", "looked", "whisper" (seconds to its next)}.
var demons: Array[Dictionary] = []
## An open look-behind: {"left", "back" (the unit vector pointing where the whisper came from),
## "at"}, or empty.
var behind: Dictionary = {}

## Everything told, newest last; a suite reads it, and the client takes it with [method tick].
var told: Array[Dictionary] = []

## gs-sim's `GSSimWitchScares`: every per-frame rule of the night, run over this object's fields.
var _native: RefCounted = GSNativeHooks.make(&"GSSimWitchScares", "nothing but the witches frightens anybody")


func _init(p_config: LmConfig = null) -> void:
	config = p_config if p_config != null else LmConfig.new()
	reseed(0, 0, 0)


## A new night on [param p_level]: nothing remembered, the generator back to its start.
func reseed(seed_value: int, p_level: int, who: int) -> void:
	level = p_level
	rng.seed = hash([seed_value, p_level, who, 0x5ca7e])
	sighted = false
	charge = 0.0
	_need = rng.randf_range(0.7, 1.3)
	since_event = 1000.0
	_until_demon = -1.0
	_until_behind = _roll_behind()
	demons.clear()
	behind = {}
	clown = {}
	_until_clown = _roll_clown(0.0)


## Rest: whatever was hunting the player, and the build-up to the next scare, is gone. The night's
## seed and level are kept, so only this one night's progress is lost.
func rest() -> void:
	charge = 0.0
	since_event = 1000.0
	demons.clear()
	behind = {}
	clown = {}


## The meter's curve, 0 to 1: `clown_curve` is its exponent.
static func curve(cfg: LmConfig, meter: float) -> float:
	return pow(clampf(meter, 0.0, 1.0), cfg.clown_curve)


## What the clown's lunge adds to the meter at [param meter]; and the chance a due clown shows, and
## the wait to the next roll. Static, so a check can ask them without a night.
static func clown_damage(cfg: LmConfig, meter: float) -> float:
	return lerpf(cfg.clown_damage_min, cfg.clown_damage_max, curve(cfg, meter))


## What a demon's jump and the look-behind scare add to the meter at [param meter].
static func demon_spike(cfg: LmConfig, meter: float) -> float:
	return lerpf(cfg.demon_spike_min, cfg.demon_spike_max, pow(clampf(meter, 0.0, 1.0), cfg.spike_curve))


static func look_behind_spike(cfg: LmConfig, meter: float) -> float:
	return lerpf(cfg.look_behind_spike_min, cfg.look_behind_spike_max, pow(clampf(meter, 0.0, 1.0), cfg.spike_curve))


static func clown_chance(cfg: LmConfig, meter: float) -> float:
	return lerpf(cfg.clown_chance_min, cfg.clown_chance_max, curve(cfg, meter))


static func clown_wait(cfg: LmConfig, meter: float) -> float:
	return maxf(lerpf(cfg.clown_wait_max, cfg.clown_wait_min, curve(cfg, meter)), 1.0)


func _roll_clown(meter: float) -> float:
	return clown_wait(config, meter) * rng.randf_range(0.7, 1.3)


## Seconds a sanity scare takes to come at [param meter] (0 to 1): the long wait at an empty
## meter, the short one at a full one. Static, so a check can ask it without a night.
static func interval_for(cfg: LmConfig, meter: float) -> float:
	return maxf(lerpf(cfg.scare_interval_max, cfg.scare_interval_min, clampf(meter, 0.0, 1.0)), 0.5)


func _roll_behind() -> float:
	return rng.randf_range(config.look_behind_min, config.look_behind_max)


## Advances [param delta] seconds. [param view]: "meter", "level", "eye", "feet" (Vector3), "forward", "caught" (bool), and optionally
## "clear", a Callable(from, direction, max_distance) -> float of how far that way is open, so no demon is put in a wall.
## Returns this tick's events (also appended to [member told]).
func tick(delta: float, view: Dictionary) -> Array[Dictionary]:
	var events: Array[Dictionary] = []

	if _native != null:
		# perf-lint: allow dynamic_call the library is optional
		events.assign(_native.call(&"tick", self, delta, view) as Array)

	return events


func describe() -> Dictionary:
	return {"level": level, "sighted": sighted, "charge": "%.2f/%.2f" % [charge, _need], "demons": demons.size(),
		"behind": not behind.is_empty(), "clown": not clown.is_empty(), "told": told.size()}
