extends RefCounted

## F9 spawn editing for mg-look-at-me: gs-game's [GSGameMapEditSpawns] over each level's start room. One point per level ("start", the first slot's place); an edit moves the whole ring of slots and turns everybody who arrives. The model is kept as game meta.

const GAME_ID := "mg-look-at-me"
const META := &"spawn_model"


## The model over [param game]'s levels, made on the first ask. Its map is the level the first player stands on.
static func model_for(game: Node) -> GSGameMapEditSpawns:
	if not game.has_meta(META):
		var id_fn := func() -> String: return make_current_id(game)  # hot-script: hook callback for events, setup or a script override, not on a traced tick path. Per-tick work here: WRITE IT IN RUST.
		var base_fn := func(map_id: String) -> Array: return make_points(game, map_id)  # hot-script: hook callback for events, setup or a script override, not on a traced tick path. Per-tick work here: WRITE IT IN RUST.
		game.set_meta(META, GSGameMapEditSpawns.make(GAME_ID, id_fn, base_fn))
	return game.get_meta(META)


## The doc id of the level the first player is on, else level 1.
static func make_current_id(game: Node) -> String:
	var number := 1
	for key: Variant in game.players:
		number = int(game.players[key].level)
		break
	var level: Variant = game.levels.get(number, game.levels.get(1, null))
	return "" if level == null else str(level.doc.get("id", ""))


## The level whose doc id is [param map_id], or null.
static func make_level(game: Node, map_id: String) -> Variant:
	for number: Variant in game.levels:
		if str(game.levels[number].doc.get("id", "")) == map_id:
			return game.levels[number]
	return null


## One point: the first slot of the start room, in world space.
static func make_points(game: Node, map_id: String) -> Array[Variant]:
	var out: Array[Variant] = []
	var level: Variant = make_level(game, map_id)
	if level == null:
		return out
	out.append({"id": "start", "pos": level.position + level.spawn_point(0), "yaw": level.spawn_yaw(), "team": "1"})
	return out


## Where slot [param slot] of [param level] stands and faces: its own, carried to where an F9 edit put the first slot. Returns [position, yaw].
static func make_spot(game: Node, level: Variant, slot: int) -> Array[Variant]:
	var at: Vector3 = level.position + level.spawn_point(slot)
	var yaw: float = level.spawn_yaw()
	if not game.has_meta(META):
		return [at, yaw]
	var model: GSGameMapEditSpawns = game.get_meta(META)
	var list: Variant = model.spawn_list("1", str(level.doc.get("id", "")))
	if list.is_empty():
		return [at, yaw]
	var base: Vector3 = level.position + level.spawn_point(0)
	return [at + ((list[0]["pos"] as Vector3) - base), float(list[0]["yaw"])]


## Registers the model's profile set on [param wb] before it starts, adds [param wb] to [param host], and attaches F9 once its api exists (with_editor).
static func wire(game: Node, wb: GSGameWorkbench, host: Node, with_editor: bool) -> void:
	var model := model_for(game)
	model.register(wb)
	host.add_child(wb)
	if with_editor:
		model.attach_when_ready(host, wb, func() -> Camera3D: return host.get_viewport().get_camera_3d(), func() -> Node: return game)
