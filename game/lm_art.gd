extends RefCounted

## Her painted maps are download groups (`groups.json`): the 4k set for a native client, its 2k copy for a
## browser ([method LmWitch._tex]), so neither fetches the other's. Every house has witches, so the loading
## cover waits for them. A process hosting a server asks for every group; run from source there is nothing to fetch.

const CHANNEL := "lookatme.content"

const LmPaths := preload("lm_paths.gd")
const LmWitch := preload("lm_witch.gd")

const NATIVE := "witch-4k"
const WEB := "witch-2k"
## The skin mask, which nothing loads: a group nobody asks for.
const UNUSED := "witch-mask"
## The cover's hold while the files come.
const HOLD := &"witch_art"


static func group() -> String:
	return WEB if OS.has_feature("web") else NATIVE


## Fetches and mounts this platform's set under [param gate]'s cover, then dresses any witch already built.
## Never fatal: without it she is drawn in her plain skin, so a failure is logged and the cover lifts.
static func fetch(tree: SceneTree, gate: GSLoadGate) -> void:
	var root := LmPaths.root()
	var cloud: Object = GSRegistry.get_service(GSGameStandaloneContent.CLOUD_SERVICE)
	if root == "res://" or cloud == null or not cloud.has_method(&"ensure_groups_at"):  # perf-lint: allow dynamic_call once per client, an optional method of the shell's gs-cloud
		return
	if gate != null:
		gate.timeout_sec = maxf(gate.timeout_sec, GSGameStandaloneContent.max_wait_sec())
		gate.hold(HOLD, "Fetching the witch")
	var got: GSResult = await cloud.call(&"ensure_groups_at", root, PackedStringArray([group()]))  # perf-lint: allow all once per client, the call guarded above
	if got.ok:
		tree.call_group(LmWitch.GROUP, &"reskin")
	else:
		GSLog.warn(CHANNEL, "could not fetch the witch's paint", {"why": got.error.message})  # perf-lint: allow alloc only when the fetch failed
	if is_instance_valid(gate):
		gate.release(HOLD)
