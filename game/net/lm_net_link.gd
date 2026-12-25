extends GSGameNetLink

## This game's link: the shared skeleton in [GSGameNetLink] (the RPCs, channels, loopback seam and counters), plus the names that are its own.

## The node name both ends must use. It is the routing, so it is a constant.
const NODE_NAME := &"LookAtMe"


func _init() -> void:
	channel = "lookatme.link"


static func attached_to(parent: Node, p_bridge: Node, server: bool) -> Node:
	# new() and not a self-preload: a script holding itself is never freed at exit.
	var link = new()
	link.bridge = p_bridge
	link.is_server = server
	return link
