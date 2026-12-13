extends SceneTree

const MARKER := "RENDER_COMPAT_PROBE_OK"

var _frames := 0


func _idle(_delta :float) -> bool:
	_frames += 1
	if _frames >= 3:
		print(MARKER, " stretch=", ProjectSettings.get_setting("display/window/stretch/mode"),
				" size=", OS.window_size)
		quit()
	return false
