extends GSGameRealMatch

## Look-at-Me's real-match capture on gs-game's shared GSGameRealMatch (docs/real-match.md there): the shipped client offline with bots, one stretch of play.
## The game has no map picker, so it plays the map it boots into.

func _is_live() -> bool:
	var p: Variant = client.get("player")
	return p != null and is_instance_valid(p)
