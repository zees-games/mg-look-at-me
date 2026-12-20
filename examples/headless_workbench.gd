extends GSGameWorkbenchSuite

## mg-look-at-me: the workbench over the config binder, one edit per profile set, the export and its cfg round trip.
## Run: godot --headless --path . res://examples/headless_workbench.tscn

const LmConfig := preload("../game/lm_config.gd")


func _make_config() -> GSConfig:
	return LmConfig.new()


func _make_binder(config: GSConfig) -> GSGameConfigBinder:
	return LmConfig.make_binder(config)


## Two spawn points, so the F9 section moves one.
func _make_spawn_model() -> GSGameMapEditSpawns:
	var points: Array = [{"id": "a", "pos": Vector3(0, 0, 0), "yaw": 0.0, "team": "1"}, {"id": "b", "pos": Vector3(4, 0, 2), "yaw": 90.0, "team": "1"}]
	return GSGameMapEditSpawns.make("mg-look-at-me", func() -> String: return "box", func(_map_id: String) -> Array: return points)
