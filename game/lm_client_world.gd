extends Node3D

## The client's state and what it draws of the house: the witches, doors, events and scares.

const LmBindings := preload("lm_bindings.gd")
const LmGame := preload("lm_game.gd")
const LmSettings := preload("lm_settings.gd")
const LmPlayer := preload("lm_player.gd")
const LmLevel := preload("lm_level.gd")
const LmNetBridge := preload("net/lm_net_bridge.gd")
const LmServices := preload("lm_services.gd")
const LmAudio := preload("lm_audio.gd")
const LmWitch := preload("lm_witch.gd")
const LmScares := preload("lm_scares.gd")
const LmTouch := preload("lm_touch.gd")
const LmScareView := preload("lm_scare_view.gd")

## Where gs-server's client publishes its link before the game scene loads.
const LINK_SERVICE := &"gs_client_link"

const CHANNEL := "lookatme.client"

## The use key's action, and what it is bound to when nothing else has bound it. The prompt
## and the key line draw the action's binding, never a letter written here, so a project or a
## player that binds it elsewhere is told the key that works.
const USE_ACTION := LmBindings.USE
const USE_DEFAULT := "E"

## The lamp's amber, which is also the glance pieces' highlight.
const LAMP_COLOUR := Color(1.0, 0.80, 0.48)

## The key line along the bottom ([method _refresh_key_line]).
var _key_line: Label = null
## The phone's buttons; null on a device without touch.
var touch: LmTouch = null

@export var local_key: StringName = &"you"
@export var local_name: String = "You"

## Level to start on instead of the lobby, for a screenshot.
@export var start_level: int = 1

var game: LmGame = null
var player: LmPlayer = null
var camera: Camera3D = null
var flashlight: SpotLight3D = null
## The gs-flashlight node and the beams of the other players, shown from their `flashlight` flag.
var fl: GSFlashlight = null
var fl_config: GSFlashlightConfig = null
var crowd: GSFlashlightCrowd = null
var third_person: bool = false

var _probe: GSCameraProbe = null
var _fade: GSCameraFade = null
var _focus: Marker3D = null

var _env: Environment = null
var _witch_views: Dictionary = {}

## The events this client has shown, for the level it showed them on ([method _draw_house]).
var _events_shown: Dictionary = {}
var _events_level := -1
## Room id -> seconds into its lamps' dying flicker.
var _dying: Dictionary = {}
## Seconds the lamps have been running, for their flicker ([GSLampFlicker]).
var _lamp_time := 0.0
## Her, at the far end of a corridor, for a moment (a "glimpse" event); and for how long.
var _glimpse: Node3D = null
var _glimpse_left := 0.0
var _hud: Control = null
var _step: Label = null
var _objective: VBoxContainer = null
var _holds: Label = null
## "Take the red key" with the use key drawn as a key, while something is in reach. gs-ui's
## [GSKeyPrompt]; Not a Label with the letter fixed.
var prompt: GSKeyPrompt = null
var _message: Label = null
var _meter_bar: ProgressBar = null
var _vignette: ColorRect = null
var _command: LineEdit = null
var _message_left := 0.0
var _held_sampler: GSFpsSampler = null

var net: GSNetManager = null
## Asks a server whether this player may edit it (sv_workbench_remote); null offline.
var workbench_remote: GSGameWorkbenchRemoteClient = null
## The tuning panel's host: F9 solo, the admin's remote panel on a server that allows it.
var workbench: GSGameWorkbench = null
var bridge: LmNetBridge = null
var link: Node = null

## The Tab board, the menu's ([member GSGameClient.board]). See [method _dress_board].
var board: GSMenuScoreboard = null

## When this client started, for an offline board's "time".
var _started_msec: int = Time.get_ticks_msec()
var _offline: bool = true
## Connected, the keys are sampled here and sent; the local player is predicted from them.
var _sampler: GSFpsSampler = null
var chat: GSGameChatClient = null
## Look at a player and press G to stop hearing them, K to mute them; connected games only.
var look_mute: GSVoiceLookMute = null
## The house's sounds, through gs-audio. See [LmAudio].
var audio: LmAudio = null
## The catch, felt: a red flash and a jolt through gs-fx, so the settings' "allow flashes" and
## "shake" reach them. See [method _build_effects].
var effects: GSFxManager = null
var _flash_rect: ColorRect = null
## The catch already shown, so a catch is flashed once and not every frame it lasts.
var _was_caught := false
var _dread_level := 0.0
## The house, the scare and the fog of a frame, and everybody in it, drawn by gs-sim over this node's fields.
var _house: RefCounted = GSNativeHooks.make(&"GSSimWitchDraw", "no witch, door or event is drawn")
var _people: RefCounted = GSNativeHooks.make(&"GSSimWitchPeople", "nobody is drawn")
var _flicker_left := 0.0
var _flicker_rng := RandomNumberGenerator.new()
const FOG_CALM := 0.05
const FLASH_ENERGY := 3.2
## Witch views (by key) that are standing listening this frame: their hum stops, which is the tell.
var _witch_listening: Dictionary = {}
var _rest_level := -1
## Whether any witch saw the local player last frame, for the stinger on the first sight.
var _was_seen := false
## How long the witch that has you is in your face.
const SCARE_SECONDS := 0.9
## The witch that lunges at a caught player: in front of the camera for the first moment of a
## catch. See [method _scare_at].
var _scare: Node3D = null
var _scare_left := 0.0
## Sanity scares, demons and the look-behind whisper (see [LmScares]): the client's own, drawn
## by the view.
var scares: LmScares = null
var scare_view: LmScareView = null
## Metres the local player has walked since their last footfall, and where they were.
var _stride := 0.0
var _stride_from := Vector3.INF
## Doors the local player had open last frame, to hear the ones they open (offline and
## connected alike: the owner's progress is theirs either way).
var _doors_heard: Dictionary = {}
var _doors_level := -1

## The player's own settings and the screen Escape opens. See [LmSettings].
var settings: LmSettings = null

## The player's console ([member GSGameClient.console]).
var console: GSConsoleController = null

## gs-game's client platform: the loading cover (held until this player exists and the camera
## is current), the settings' menu, the console, the HUD's theme, Tab, M, the pointer and the
## input block the samplers follow. See [GSGameClient].
var platform: GSGameClient = null


## A command to walk with instead of the keys: what a headless client in a suite has.
var command_override: GSFpsCommand = null


## Dithers the screen so a smooth dark gradient is not drawn as stripes (see _build_hud).
const DITHER_SHADER := "shader_type canvas_item;
uniform sampler2D screen : hint_screen_texture, filter_nearest;
float hash(vec2 p) {
	return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453);
}
void fragment() {
	vec2 p = FRAGCOORD.xy;
	float noise = hash(p) + hash(p + 17.31) - 1.0;
	COLOR = vec4(texture(screen, SCREEN_UV).rgb + vec3(noise * 2.0 / 255.0), 1.0);
}
"


## Whether the pointer counts as captured: null asks the window, a bool decides. For a suite,
## since a headless run has no pointer to capture.
var mouse_capture_override: Variant = null


## True while the load gate covers the screen or settles the body: no input, no round clock,
## no catches. False without a gate (a suite that adopts without this node's `_ready`).
func _covered() -> bool:
	var gate := platform.gate if platform != null else null
	return gate != null and is_instance_valid(gate) and not gate.is_open()


## Everything the sanity meter drives goes back to rest: audio layers, pending jump scare, demons,
## the gs-fx flash and shake. The HUD's meter and vignette follow `player.meter`, which the server
## resets with the player.
func rest_sanity() -> void:
	if audio != null:
		audio.rest()

	if scare_view != null:
		scare_view.rest()

	if effects != null:
		effects.clear()

	if _flash_rect != null:
		_flash_rect.color = Color(0, 0, 0, 0)


## The house closes in as the meter rises: the fog thickens and goes faintly red, and the
## flashlight stutters. Cheap, and all of it the client's own. The stutter is a flash, so
## "allow flashes" off keeps the beam steady.
func _dread(delta: float, caught: bool) -> void:
	if _house != null:
		_house.call(&"dread", self, player, game.level_of(player), caught, _flashes_allowed(), delta)  # perf-lint: allow dynamic_call the library is optional


## Sound and effects, once a frame, after the camera is placed.
func _present(delta: float) -> void:
	# Scares, sounds and the stinger wait: the cover shows nothing and they would be spent.
	if _covered():
		return

	var caught := player.caught_left > 0.0

	# Dying, coming back and leaving the level each put the madness to rest: the heartbeat, the
	# whispers, a jump scare half shown, the flash and the shake. Before the catch's own scream.
	if caught != _was_caught or player.level != _rest_level:
		rest_sanity()
		_rest_level = player.level

	if caught and not _was_caught:
		if effects != null:
			var _flashed := effects.flash(&"caught")
			effects.shake_at(&"caught_jolt", camera.global_position)
		if audio != null:
			var _screamed := audio.scream()
		_scare_left = SCARE_SECONDS
		if _scare != null:
			_scare.call(&"lunge")

	_was_caught = caught
	_scare_at(delta)

	if scare_view != null:
		var _told := scare_view.present(delta, scare_view_state())

	_dread(delta, caught)

	if audio != null:
		# A caught player's meter is pinned at full for the length of the catch: no heartbeat.
		audio.meter = 0.0 if caught else player.meter
		audio.listen_from(camera.global_position)

	if effects != null:
		effects.viewer_position = camera.global_position
		effects.viewer_forward = -camera.global_basis.z
		effects.advance(delta)
		# gs-fx computes the jolt and touches no camera; it is added here, after the camera
		# is placed from the player, so it never feeds back into where the player looks.
		camera.global_position += camera.global_basis * effects.shake.offset()
		_flash_rect.color = effects.flash_colour


## The figure an avatar action plays on: that peer's player, or the local one offline.
func _avatar_figure(peer_id: int) -> Object:
	var who: LmPlayer = null
	if bridge != null and peer_id != 0:
		who = game.players.get(bridge.key_of_peer(peer_id), null)
	if who == null and player != null and (net == null or peer_id == net.local_peer_id):
		who = player
	return who.figure.person if who != null and who.figure != null else null


func _hold_names(level: LmLevel) -> PackedStringArray:
	var out := PackedStringArray()

	for item_id in player.holds:
		var named := item_id

		if level != null:
			for item: Dictionary in level.doc.get("items", []):
				if str(item["id"]) == item_id:
					named = str(item["name"])

			for station: Dictionary in level.doc.get("stations", []):
				if str(station.get("gives", "")) == item_id:
					named = str(station["gives_name"]) if station.has("gives_name") else ("bucket of water" if str(station.get("kind", "")) == "tap" else "a key from the vent")

		out.append(named)

	return out


## The camera on the drawn eye, or swept back from it in third person with gs-core's
## [GSCameraProbe] (set 3.2 m back it sat inside walls). The server's `mp_forceview` applies here
## every frame.
func _place_camera() -> void:
	third_person = game.view_rules.resolve(third_person)
	var eye := player.drawn_eye_position()
	var basis := Basis.from_euler(Vector3(deg_to_rad(player.controller.state.pitch), deg_to_rad(player.controller.state.yaw), 0.0))

	if _fade == null:
		_fade = GSCameraFade.new()
		_fade.name = "Fade"
		_fade.bodies_fn = _other_players
		camera.add_child(_fade)

	if third_person:
		if _probe == null:
			_probe = GSCameraProbe.new(camera.get_world_3d(), LmGame.LAYER_WORLD)
		var back := basis.z * 3.2 + Vector3(0, 0.6, 0)
		camera.global_transform = Transform3D(basis, _probe.resolve(eye, eye + back, get_process_delta_time()))
		if _focus == null or _focus.get_parent() != player:
			_focus = Marker3D.new()
			_focus.name = "CameraFocus"
			_focus.position = Vector3(0.0, 1.5, 0.0)
			player.add_child(_focus)
		_fade.focus = _focus
	else:
		if _probe != null:
			_probe.reset()
		camera.global_transform = Transform3D(basis, eye)
		_fade.focus = null


## Everybody else in the house, for the camera fade: hidden at the lens, faded between the
## third-person camera and you.
func _other_players() -> Array:
	var out: Array = []
	for key in game.players:
		var other: Node3D = game.players[key]
		if other != player and is_instance_valid(other):
			out.append(other)
	return out


## The house for one frame, in gs-sim's `GSSimWitchDraw`: each witch where the clock puts her, her footfalls and
## hum, the stinger when one starts seeing you, the doors you have opened, the events and the lamps.
func _draw_house(delta: float) -> void:
	var level := game.level_of(player)
	var slots: Array = []

	if level != null:
		# The predicting controller passes the doors a witch has open, as the server's does.
		game._apply_doors(player)

		if game._has_witches():
			game._know_level(level)
			slots = game._witch_slots.get(level.get_instance_id(), slots)

	if audio != null:
		audio.listen_from(camera.global_position)

	if _house == null:
		return

	_house.call(&"world", self, game, player, level, game._witches, game._witch_config(), game._witch_space(), slots, _flashes_allowed(), delta)  # perf-lint: allow dynamic_call the library is optional


## Witch [param index] of [param level], made the first time she is drawn.
func _new_witch(level: LmLevel, index: int) -> Node3D:
	var loop: Dictionary = level.witches[index]
	var view := LmWitch.new()
	# In the tree first: her hat and eyes are placed from where her head is.
	add_child(view)
	view.call(&"build", float(loop["sight"]) * game.config.witch_sight_scale, float(loop["cone"]) * game.config.witch_cone_scale)
	return view


func _flashes_allowed() -> bool:
	return settings == null or settings.settings.get_bool(&"allow_flashes", true)


func _glimpse_at(level: LmLevel, event: Dictionary) -> void:
	var room_id := str(event.get("room", ""))

	if not level.rooms.has(room_id):
		return

	if _glimpse == null:
		_glimpse = LmWitch.new()
		_glimpse.name = "Glimpse"
		add_child(_glimpse)
		_glimpse.call(&"build", 0.0, 0.0)
		# A cold light on her from nowhere: down a dark corridor, with the torch off, two eyes
		# alone read as a lamp; she has to be a shape standing there.
		var pale := OmniLight3D.new()
		pale.name = "Pale"
		pale.light_color = Color(0.62, 0.75, 0.85)
		pale.light_energy = 3.0
		pale.omni_range = 7.0
		pale.position = Vector3(0.0, 2.4, -0.8)
		_glimpse.add_child(pale)

	var at := level.position + level._room_point(room_id, event.get("at", [0.5, 0.5]))
	var cell := float(level.doc.get("cell", 8.0))
	var look: Array = event.get("look", [])
	var toward := Vector3(float(look[0]) * cell, 0.0, float(look[1]) * cell) + level.position if look.size() == 2 else player.global_position
	var dir := toward - at
	_glimpse.set_meta(&"at", at)
	_glimpse.set_meta(&"facing", atan2(-dir.x, -dir.z))
	_glimpse.call(&"set_seeing", false, 0.0)
	_glimpse_left = float(event.get("seconds", 2.5))
	_glimpse.visible = true
	if audio != null:
		var _stung := audio.stinger()


## The player's own footfalls, and the doors they open, heard. Both from what the world already
## says (where the player is drawn, what they have opened), so offline and connected alike.
func _hear_player(level: LmLevel) -> void:
	if _people != null and audio != null and not _covered():
		_people.call(&"hear", self, player, level)  # perf-lint: allow dynamic_call the library is optional


## The first moment of a catch: the witch that has you, in your face, arms up, with a shriek.
## Drawn and heard here only; the catch itself is the server's.
func _scare_at(delta: float) -> void:
	if _scare == null:
		_scare = LmWitch.new()
		add_child(_scare)
		_scare.call(&"build", 0.0, 0.0)
		_scare.name = "Scare"
		_scare.visible = false

	if _house != null:
		_house.call(&"scare", self, camera, delta)  # perf-lint: allow dynamic_call the library is optional


func _build_scares() -> void:
	scares = LmScares.new(game.config)
	scare_view = LmScareView.new()
	scare_view.name = "Scares"
	scare_view.director = scares
	scare_view.audio = audio
	scare_view.camera = camera
	scare_view.spook = _spook
	add_child(scare_view)
	# Under the vignette and the words, over the world: its own rect, so a flash never has to
	# share one with the catch's.
	var rect := ColorRect.new()
	rect.name = "ScareFlash"
	rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rect.color = Color(0, 0, 0, 0)
	_hud.add_child(rect)
	_hud.move_child(rect, _vignette.get_index() + 1)
	scare_view.flash = rect


## A fright moves the meter, and the meter is the server's: offline it is the house's own call,
## connected it is a request (which the server caps, and may refuse).
func _spook(amount: float) -> void:
	if player == null:
		return

	if _offline:
		var _applied := game.spook(local_key, amount)
	elif bridge != null:
		bridge.ask_act("spook", {"amount": amount})


## What the scare director is told each frame: the eye, the view, the meter, and a ray for room.
func scare_view_state() -> Dictionary:
	return {
		"meter": player.meter, "level": player.level, "who": hash(String(local_key)),
		"eye": camera.global_position, "feet": player.global_position, "forward": -camera.global_basis.z,
		"caught": player.caught_left > 0.0, "clear": _open_ahead,
	}


## How far from [param from] along [param dir] is open, up to [param reach]: a wall or a shut door ends it.
func _open_ahead(from: Vector3, dir: Vector3, reach: float) -> float:
	var query := PhysicsRayQueryParameters3D.create(from, from + dir * reach, LmGame.LAYER_WORLD)
	var hit := camera.get_world_3d().direct_space_state.intersect_ray(query)
	return reach if hit.is_empty() else from.distance_to(hit["position"] as Vector3)


func _forget_witches() -> void:
	if audio != null:
		audio.forget_witches()

	for view: Node in _witch_views.values():
		if is_instance_valid(view):
			view.queue_free()

	_witch_views.clear()
