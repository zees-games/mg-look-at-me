extends GSNetInput

## One tick of a player's input: the movement command, nothing else. Using and the flashlight
## are requests (reliable, rare); only what is predicted travels here.

var move: GSFpsCommand = GSFpsCommand.new()


func _write(writer: GSNetWriter) -> void:
	move.write(writer)


## [method _read] as rows of kind, bits, min and max ([code]GSNetReader.Field[/code] by number), so gs-sim reads a packet's commands in one call.
## Change it with [method _write]: a debug build says so when the two differ.
func _wire_layout() -> PackedFloat64Array:
	# Empty with an older gs-player-controller: _read reads.
	return move.call(&"wire_layout") if move.has_method(&"wire_layout") else PackedFloat64Array()  # perf-lint: allow dynamic_call once per script, an older addon lacks it


func _wire_names() -> PackedStringArray:
	return move.call(&"wire_names", "move") if move.has_method(&"wire_names") else PackedStringArray()  # perf-lint: allow dynamic_call once per script, an older addon lacks it


func _read(reader: GSNetReader) -> void:
	move = GSFpsCommand.new()
	move.read(reader)


func _sanitise() -> void:
	move.sanitise()


func _equals(other: GSNetInput) -> bool:
	return other != null and other.get("move") != null and move.equals(other.get("move"))
