extends Node3D

## A level's data and its geometry questions: floors, stairwells, rooms, spawns and where a witch is.



const LmPaths := preload("lm_paths.gd")
const LmWeatherHash := preload("lm_hash.gd")
const LmSurfaces := preload("lm_surfaces.gd")

const CHANNEL := "lookatme.level"

## Kenney's furniture is built about 0.43 of a person's size.
const FURNITURE_SCALE := 2.3

## Furniture by what a room is called: something to hide behind that belongs there.
const FURNITURE := {
	"kitchen": ["kitchenFridge", "kitchenStove", "kitchenCabinet", "kitchenSink", "table"],
	"bath": ["bathtub", "bathroomSink", "washer", "dryer"],
	"study": ["bookcaseClosed", "bookcaseOpen", "bookcaseClosedWide", "desk", "loungeChair", "lampRoundFloor"],
	"sitting": ["loungeSofa", "loungeChair", "tableCoffee", "pottedPlant", "bookcaseClosedWide", "lampRoundFloor"],
	"bedroom": ["sideTableDrawers", "bookcaseClosed", "cardboardBoxClosed", "coatRackStanding", "loungeChair"],
	"store": ["cardboardBoxClosed", "cardboardBoxClosed", "bookcaseClosedWide", "table", "washer"],
}

const ROOM_THEMES := {
	"kitchen": "kitchen", "pantry": "kitchen", "larder": "kitchen", "dining": "kitchen", "servants": "kitchen",
	"bath": "bath", "laundry": "bath",
	"library": "study", "study": "study", "gallery": "study", "music": "study",
	"parlour": "sitting", "lobby": "sitting", "landing": "sitting", "hall": "sitting", "conservatory": "sitting", "chapel": "sitting",
	"bedroom": "bedroom", "nursery": "bedroom", "sewing": "bedroom",
}

const DOOR_WIDTH := 1.5

## A door's "side" as the way it faces, out of the room it is entered from.
const SIDE_NORMALS := {"n": Vector3(0, 0, -1), "s": Vector3(0, 0, 1), "w": Vector3(-1, 0, 0), "e": Vector3(1, 0, 0)}

## How close to a teleport door's face (metres) a player is taken through it.
const WARP_REACH := 0.75

## What [method witch_doors] was last asked (the clock; speed, dwell and witches), and its answer.
var _doors_seconds := -1.0
var _doors_rules := Vector3.ZERO
var _doors_open := PackedStringArray()


const DOOR_HEIGHT := 2.3


## A door fitted in a converted map's doorway: up into its lintel, which is higher than a built house's.
const WORLD_DOOR_HEIGHT := 2.9


const WALL := 0.15


const SLAB := 0.25


var doc: Dictionary = {}
## Room id -> a lift car: {cycle: GSFpsLiftCycle, body, gate (barrier on the head landing), gate_y, rect (local, xz), bottom, rise, size_y}. Only stairwells that say `lift`.
var lifts: Dictionary = {}


## room id -> {"rect": Rect2 (x, z in metres), "doc": room, "floor": int, "floors": int (2 for
## a stairwell), "kind": "room" | "corridor" | "stair"}.
var rooms: Dictionary = {}


## door id -> {"centre": Vector3, "normal": Vector3 (from a into b), "body": StaticBody3D, "doc": door}.
var doors: Dictionary = {}


## item id -> {"at": Vector3, "node": Node3D, "doc": item}.
var items: Dictionary = {}


## station id -> {"at": Vector3, "node": Node3D, "doc": station}.
var stations: Dictionary = {}


## Each witch's loop: {"points": PackedVector3Array, "lengths": PackedFloat32Array, "total",
## "speed", "sight", "cone"}.
var witches: Array = []


## event id -> the event's document: what the house does to a player on the way (the lights
## of a room die, a door slams, she is seen at a distance). [LmGame] fires them per player.
var events: Dictionary = {}


## room id -> [{"light": OmniLight3D, "bulb": Node3D, "energy": float}]: a room's lamps, so a
## client can put them out ([method set_room_light]). Empty on a server.
var lamps: Dictionary = {}


## Whether this level draws (meshes, labels, lamps). Off on a server.
var draws: bool = true


## Whether the document's furniture is built (`lm_furniture_enabled`). It is collision as well
## as a drawing, so a server and its clients must agree.
var furnished: bool = true


var _materials: Dictionary = {}


## Seconds a door a witch opened stays open after she leaves the doorway, before it closes.
const DOOR_HELD := 2.0




const WALLPAPERS := [Color(0.32, 0.26, 0.24), Color(0.24, 0.27, 0.25), Color(0.27, 0.25, 0.3), Color(0.3, 0.29, 0.24)]


const DOOR_COLOURS := {
	"red": Color(0.6, 0.12, 0.1), "blue": Color(0.12, 0.2, 0.6), "green": Color(0.12, 0.45, 0.16),
	"yellow": Color(0.75, 0.62, 0.12), "purple": Color(0.4, 0.15, 0.5), "orange": Color(0.75, 0.38, 0.1),
	"white": Color(0.8, 0.8, 0.78), "black": Color(0.07, 0.07, 0.08), "gold": Color(0.85, 0.65, 0.15),
	"brown": Color(0.3, 0.19, 0.11), "wood": Color(0.42, 0.3, 0.18), "steel": Color(0.45, 0.48, 0.52), "iron": Color(0.2, 0.2, 0.22),
}


func number() -> int:
	return int(doc.get("number", 0))


## Metres from one floor to the next: a room's height and two slabs, the ceiling of the room
## below and the floor of the one above, one over the other (two boxes in one place flicker).
func storey() -> float:
	return float(doc.get("storey", float(doc.get("height", 3.2)) + SLAB * 2.0))


## The height of [param room_id]'s floor, local to the level: a converted map's rooms each have
## their own ("y"), as the map built them.
func room_base(room_id: String) -> float:
	if in_world():
		return float(rooms[room_id]["doc"].get("y", 0.0))

	return float(rooms[room_id]["floor"]) * storey()


## Whether this level stands in a converted map's own building (the document's "world").
func in_world() -> bool:
	return doc.has("world")


## Metres a stairwell climbs, foot to head; a storey in a built house.
func _rise(room: Dictionary) -> float:
	if in_world() and room["doc"].has("y2"):
		return float(room["doc"]["y2"]) - float(room["doc"].get("y", 0.0))

	return storey()


func _spans_floor(room: Dictionary, floor_index: int) -> bool:
	return floor_index >= int(room["floor"]) and floor_index < int(room["floor"]) + int(room["floors"])


func _room_point(room_id: String, at: Variant) -> Vector3:
	var rect: Rect2 = rooms[room_id]["rect"]
	var f: Array = at if at is Array else [0.5, 0.5]
	var point := Vector3(rect.position.x + rect.size.x * float(f[0]), 0.0, rect.position.y + rect.size.y * float(f[1]))
	point.y = floor_at(room_id, point)
	return point


## The height of the floor you stand on at [param local] in [param room_id]: the room's floor,
## or in a stairwell its foot landing, the ramp, or its head landing.
func floor_at(room_id: String, local: Vector3) -> float:
	var room: Dictionary = rooms[room_id]
	var base := room_base(room_id)

	if str(room["kind"]) != "stair":
		return base

	var cell := float(doc.get("cell", 8.0))
	var run := _stair_length(room) - cell * 2.0
	return base + clampf((_along_stair(room, local) - cell) / maxf(run, 0.01), 0.0, 1.0) * _rise(room)


func _stair_length(room: Dictionary) -> float:
	var rect: Rect2 = room["rect"]
	return rect.size.x if str(room["doc"].get("up", "e")) in ["e", "w"] else rect.size.y


## Metres from a stairwell's foot wall to [param local], up the stairs.
func _along_stair(room: Dictionary, local: Vector3) -> float:
	var rect: Rect2 = room["rect"]
	match str(room["doc"].get("up", "e")):
		"e":
			return local.x - rect.position.x
		"w":
			return rect.end.x - local.x
		"s":
			return local.z - rect.position.y
		_:
			return rect.end.y - local.z


## The middle of a stairwell's ramp at its foot ([param head] false) or its head, on the ramp.
func stair_point(room_id: String, head: bool) -> Vector3:
	var room: Dictionary = rooms[room_id]
	var rect: Rect2 = room["rect"]
	var cell := float(doc.get("cell", 8.0))
	var s := _stair_length(room) - cell if head else cell
	var centre := rect.get_center()
	var point: Vector3
	match str(room["doc"].get("up", "e")):
		"e":
			point = Vector3(rect.position.x + s, 0.0, centre.y)
		"w":
			point = Vector3(rect.end.x - s, 0.0, centre.y)
		"s":
			point = Vector3(centre.x, 0.0, rect.position.y + s)
		_:
			point = Vector3(centre.x, 0.0, rect.end.y - s)
	point.y = room_base(room_id) + (_rise(room) if head else 0.0)
	return point


func room_centre(room_id: String) -> Vector3:
	return _room_point(room_id, [0.5, 0.5])


## The start room's id.
func spawn_room() -> String:
	for room_id: String in rooms:
		if bool(rooms[room_id]["doc"].get("spawn", false)):
			return room_id

	return str(doc["rooms"][0]["id"])


## The way a player faces when put down: south (180), or along a start room much longer east-west than deep.
func spawn_yaw() -> float:
	var rect: Rect2 = rooms[spawn_room()]["rect"]
	return 90.0 if rect.size.x > rect.size.y * 2.0 else 180.0


## Where player [param slot] is put down in the start room, local to the level.
func spawn_point(slot: int) -> Vector3:
	var rect: Rect2 = rooms[spawn_room()]["rect"]
	var ring := float(slot % 8) / 8.0 * TAU
	var radius := minf(rect.size.x, rect.size.y) * 0.25 * float(1 + slot / 8 % 2)
	return Vector3(rect.get_center().x + cos(ring) * radius, room_base(spawn_room()) + 0.1, rect.get_center().y + sin(ring) * radius)


## The room [param local] is in, or "". Each room owns the height from a little under its floor
## to a little under the floor above its top, so floors one over the other never both claim a
## point, and a body standing on a floor (or a point on it) is in that floor's room.
func room_at(local: Vector3) -> String:
	var high := storey()

	for room_id: String in rooms:
		var room: Dictionary = rooms[room_id]

		if not (room["rect"] as Rect2).grow(0.05).has_point(Vector2(local.x, local.z)):
			continue

		if in_world():
			# A converted map's floors are not a storey apart: a room owns its own floor's height
			# and two metres over it, a stairwell from its foot to over its head.
			var y := float(room["doc"].get("y", 0.0))
			var top := float(room["doc"].get("y2", y))

			if local.y >= y - 1.0 and local.y < top + 2.0:
				return room_id

			continue

		var base := float(room["floor"]) * high

		if local.y >= base - 0.9 and local.y < base + float(room["floors"]) * high - 0.9:
			return room_id

	return ""


## Whether [param local] is through the exit doorway and out of the house.
func is_out(local: Vector3) -> bool:
	var exit: Dictionary = doors.get("exit", {})

	if exit.is_empty():
		return false

	var past: float = (local - (exit["centre"] as Vector3)).dot(exit["normal"])

	# A converted map's rooms do not fill it, so "in no room" is not "out": out of the way out.
	if in_world():
		var flat := Vector2(local.x - exit["centre"].x, local.z - exit["centre"].z)
		return past > 0.6 and flat.length() <= 3.0 and room_at(local) == ""

	# Under the ground is never out, even in a wall between cellar rooms.
	return past > 0.6 and local.y > (exit["centre"] as Vector3).y - 0.9 and room_at(local) == ""


## Where a player at [param local] who has opened [param opened] (door id -> true) is taken: a
## teleport door's other end, stepped out of ({"at", "yaw"} local), or {} where there is none.
func warp_at(local: Vector3, opened: Dictionary) -> Dictionary:
	for door_id: String in opened:
		var door: Dictionary = doors.get(door_id, {})

		if not door.has("far"):
			continue

		for end: int in 2:
			var centre: Vector3 = door["centre"] if end == 0 else door["far"]
			var normal: Vector3 = door["normal"] if end == 0 else door["far_normal"]
			var to: Vector3 = door["far"] if end == 0 else door["centre"]
			var to_normal: Vector3 = door["far_normal"] if end == 0 else door["normal"]
			var off := local - centre
			var across := off - normal * off.dot(normal)

			if off.dot(normal) > -WARP_REACH and off.dot(normal) < 0.5 and Vector2(across.x, across.z).length() < 0.6 and absf(off.y) < 1.5:
				var out := to - to_normal * (WARP_REACH + 0.6)
				return {"at": out + Vector3(0, 0.05, 0), "yaw": rad_to_deg(atan2(to_normal.x, to_normal.z))}

	return {}


## Where witch [param index] is at [param seconds], local to the level: {"at", "facing", "head",
## "door", "open" (0 to 1)}. [param dwell] is the seconds she stands at each doorway; the walk stays
## a pure function of time. A door stays open a couple of seconds after she passes.
func witch_pose(index: int, seconds: float, speed_scale: float = 1.0, sweep: bool = true, dwell: float = 0.0) -> Dictionary:
	var loop: Dictionary = witches[index]
	var points: PackedVector3Array = loop["points"]
	var lengths: PackedFloat32Array = loop["lengths"]
	var door_ids: Array = loop["door_ids"]
	var v := maxf(float(loop["speed"]) * speed_scale, 0.001)
	var stops := 0

	if dwell > 0.0:
		for id: String in door_ids:
			if id != "":
				stops += 1

	var cycle := float(loop["total"]) / v + float(stops) * dwell
	var u := fmod(seconds + float(index) * 7.3 / v, cycle)
	var i := 0
	var at := points[0]
	var door := ""
	var open := 0.0

	while true:
		var here := dwell if (dwell > 0.0 and door_ids[i] != "") else 0.0
		var a := points[i]
		var b := points[(i + 1) % points.size()]

		if u < here:
			at = a
			door = door_ids[i]
			open = smoothstep(0.0, here * 0.5, u)
			break

		u -= here
		var leg := lengths[i] / v

		if u <= leg or i >= lengths.size() - 1:
			at = a.lerp(b, clampf(u * v / maxf(lengths[i], 0.001), 0.0, 1.0))

			if here > 0.0:
				door = door_ids[i]
				open = clampf(DOOR_HELD + 1.0 - u, 0.0, 1.0) if u > DOOR_HELD else 1.0

			break

		u -= leg
		i += 1

	var dir := points[(i + 1) % points.size()] - points[i]
	var facing := atan2(-dir.x, -dir.z) if dir.length_squared() > 0.0001 else 0.0
	var head := sin(seconds * 0.8 + float(index)) * deg_to_rad(35.0) if sweep else 0.0
	return {"at": at, "facing": facing, "head": head, "door": door if open > 0.0 else "", "open": open}


## The doors the witches hold open at [param seconds]. Every player in the house asks with the same clock, so the
## answer is kept until the clock or a setting changes.
func witch_doors(seconds: float, speed_scale: float, sweep: bool, dwell: float) -> PackedStringArray:
	var rules := Vector3(speed_scale, dwell, float(witches.size()))
	if seconds == _doors_seconds and rules == _doors_rules:
		return _doors_open
	_doors_open = PackedStringArray()
	for i in witches.size():
		var pose := witch_pose(i, seconds, speed_scale, sweep, dwell)
		var door: String = pose["door"]
		if door != "" and float(pose["open"]) > 0.3:
			_doors_open.append(door)
	_doors_seconds = seconds
	_doors_rules = rules
	return _doors_open


## The door's body, for a player's exclusion list.
func door_rid(door_id: String) -> RID:
	var body: Variant = doors.get(door_id, {}).get("body")
	return (body as CollisionObject3D).get_rid() if body is CollisionObject3D else RID()


## How many floors the level has, counting a stairwell's head and any cellar under the ground.
func floor_count() -> int:
	var top := 0
	for room_id: String in rooms:
		top = maxi(top, int(rooms[room_id]["floor"]) + int(rooms[room_id]["floors"]) - 1)
	return top - lowest_floor() + 1


## The lowest floor: 0, or below it for a cellar.
func lowest_floor() -> int:
	var low := 0
	for room_id: String in rooms:
		low = mini(low, int(rooms[room_id]["floor"]))
	return low


## Floor area in square metres, a stairwell counted once per storey.
func floor_area() -> float:
	var area := 0.0
	for room_id: String in rooms:
		area += (rooms[room_id]["rect"] as Rect2).get_area() * float(rooms[room_id]["floors"])
	return area


## Whether a stairwell is a lift (its document says `lift`): a car between the stops instead of a ramp.
func is_lift(room_id: String) -> bool:
	return lifts.has(room_id)


## The car's top height, local to the level, at [param seconds] on the shared clock.
func lift_top(room_id: String, seconds: float) -> float:
	var lift: Dictionary = lifts[room_id]
	return float(lift["bottom"]) + (lift["cycle"] as GSFpsLiftCycle).fraction(seconds) * float(lift["rise"])


## Poses every car for [param seconds]; the same call on every end, so the cars agree to the bit.
func lift_pose(seconds: float) -> void:
	for room_id: String in lifts:
		var body := lifts[room_id]["body"] as Node3D
		body.position.y = lift_top(room_id, seconds) - float(lifts[room_id]["size_y"]) * 0.5
		var gate := lifts[room_id]["gate"] as Node3D
		# Shut unless the car is at the head; open, it sinks out of the way (a body that moves, like the car).
		gate.position.y = float(lifts[room_id]["gate_y"]) - (0.0 if not lift_gate_open(room_id, seconds) else 50.0)


## Whether the head landing is open at [param seconds]: only while the car stands at the top. Otherwise a barrier shuts it.
func lift_gate_open(room_id: String, seconds: float) -> bool:
	return (lifts[room_id]["cycle"] as GSFpsLiftCycle).gate_open(seconds, true)


## How far a rider at [param local] (feet, local to the level) goes up or down with a car between two instants:
## zero off a car's footprint or when the feet are not on its top. The game adds it before the move.
func lift_carry(local: Vector3, from_seconds: float, to_seconds: float) -> float:
	for room_id: String in lifts:
		var lift: Dictionary = lifts[room_id]
		var rect: Rect2 = lift["rect"]

		if rect.has_point(Vector2(local.x, local.z)):
			return (lift["cycle"] as GSFpsLiftCycle).carry(from_seconds, to_seconds, float(lift["bottom"]), float(lift["rise"]), local.y)

	return 0.0


## The middle of the car, at the floor height [param y] when [param head] is false or at the top stop when true.
func lift_car_point(room_id: String, head: bool) -> Vector3:
	var rect: Rect2 = lifts[room_id]["rect"]
	return Vector3(rect.get_center().x, float(lifts[room_id]["bottom"]) + (float(lifts[room_id]["rise"]) if head else 0.0), rect.get_center().y)


## The middle of the landing at a lift's foot ([param head] false) or head, where the car lets you off.
func lift_stop_point(room_id: String, head: bool) -> Vector3:
	var room: Dictionary = rooms[room_id]
	var rect: Rect2 = room["rect"]
	var cell := float(doc.get("cell", 8.0))
	var s := _stair_length(room) - cell * 0.5 if head else cell * 0.5
	var centre := rect.get_center()
	var point: Vector3
	match str(room["doc"].get("up", "e")):
		"e":
			point = Vector3(rect.position.x + s, 0.0, centre.y)
		"w":
			point = Vector3(rect.end.x - s, 0.0, centre.y)
		"s":
			point = Vector3(centre.x, 0.0, rect.position.y + s)
		_:
			point = Vector3(centre.x, 0.0, rect.end.y - s)
	point.y = float(lifts[room_id]["bottom"]) + (float(lifts[room_id]["rise"]) if head else 0.0)
	return point
