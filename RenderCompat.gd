extends Node

const CONFIG_PATH := "user://render_compat.cfg"
const CONFIG_SECTION := "render"
const PROBE_VERSION := 1
const PROBE_SCRIPT := "res://render_compat_probe.gd"
const PROBE_MARKER := "RENDER_COMPAT_PROBE_OK"
const PROBE_FLAG := "--render-compat-probe"
const PROBE_DIR := "user://render_compat_probe"

var _probe_thread = null
var _relaunching = false


func _ready() -> void:
	if not OS.has_feature("standalone"):
		return
	if OS.get_name() != "Windows" and OS.get_name() != "X11":
		return
	var args = OS.get_cmdline_args()
	if args.has(PROBE_FLAG):
		return
	if _has_video_driver_arg(args):
		return
	if OS.get_video_driver_name(OS.get_current_video_driver()) != "GLES3":
		return
	if str(ProjectSettings.get_setting("display/window/stretch/mode")) != "viewport":
		return

	var cached = _load_cache()
	if str(cached["driver"]) == "GLES2":
		print("RenderCompat: this GPU was detected as broken before, relaunching with GLES2")
		_relaunch_gles2()
		return
	if int(cached["probe_version"]) >= PROBE_VERSION:
		return
	_start_probe()


func _process(_delta :float) -> void:
	if _probe_thread == null or _probe_thread.is_alive():
		return
	var result = _probe_thread.wait_to_finish()
	_probe_thread = null
	if typeof(result) != TYPE_DICTIONARY or not bool(result.get("rendered", false)):
		push_warning("RenderCompat: renderer probe did not run; retrying on next launch")
		_remove_probe_pack()
		return
	if bool(result.get("broken", false)):
		_save_cache("GLES2", PROBE_VERSION)
		print("RenderCompat: probe found the GLES3 presentation failure, relaunching with GLES2")
		_relaunch_gles2()
	else:
		_save_cache("GLES3", PROBE_VERSION)
		print("RenderCompat: probe confirmed GLES3 presentation works, keeping the default renderer")


func _exit_tree() -> void:
	if _probe_thread != null:
		_probe_thread.wait_to_finish()
		_probe_thread = null


func _start_probe() -> void:
	var exe = OS.get_executable_path()
	if exe.empty():
		return
	var pack = _ensure_probe_pack()
	if pack.empty():
		push_warning("RenderCompat: could not build the isolated renderer probe; leaving the renderer untouched")
		return
	print("RenderCompat: probing GLES3 presentation in a background process")
	_probe_thread = Thread.new()
	var err = _probe_thread.start(self, "_run_probe", [exe, pack])
	if err != OK:
		_probe_thread = null
		push_warning("RenderCompat: could not start the renderer probe (error %d)" % err)


func _run_probe(payload :Array) -> Dictionary:
	var args = PoolStringArray([
		"--main-pack", String(payload[1]),
		"--video-driver", "GLES3",
		"--no-window",
		"--verbose",
		"--audio-driver", "Dummy",
		"-s", PROBE_SCRIPT,
		PROBE_FLAG,
	])
	var output = []
	var exit_code = OS.execute(String(payload[0]), args, true, output, true)
	var text = ""
	for entry in output:
		if entry is String:
			text += entry
	var result = {
		"rendered": text.find(PROBE_MARKER) != -1,
		"broken": _contains_blit_failure(text),
		"exit_code": exit_code,
		"bytes": text.length(),
	}
	print("RenderCompat: probe exited with code %d (%d bytes of output, rendered=%s, broken=%s)"
			% [exit_code, text.length(), str(result["rendered"]), str(result["broken"])])
	return result


func _ensure_probe_pack() -> String:
	var dir = Directory.new()
	if dir.make_dir_recursive(PROBE_DIR) != OK and not dir.dir_exists(PROBE_DIR):
		return ""
	var pack_path = PROBE_DIR + "/probe_v%d.pck" % PROBE_VERSION
	var file = File.new()
	if file.file_exists(pack_path):
		return ProjectSettings.globalize_path(pack_path)

	if not _write_text(PROBE_DIR + "/project.godot", _probe_project_settings()):
		return ""
	var source = File.new()
	if source.open(PROBE_SCRIPT, File.READ) != OK:
		return ""
	var script_text = source.get_as_text()
	source.close()
	if not _write_text(PROBE_DIR + "/probe.gd", script_text):
		return ""

	var packer = PCKPacker.new()
	if packer.pck_start(pack_path) != OK:
		return ""
	if packer.add_file("res://project.godot", PROBE_DIR + "/project.godot") != OK:
		return ""
	if packer.add_file(PROBE_SCRIPT, PROBE_DIR + "/probe.gd") != OK:
		return ""
	if packer.flush() != OK:
		return ""
	if not file.file_exists(pack_path):
		return ""
	return ProjectSettings.globalize_path(pack_path)


func _probe_project_settings() -> String:
	var width = int(ProjectSettings.get_setting("display/window/size/width"))
	var height = int(ProjectSettings.get_setting("display/window/size/height"))
	var aspect = str(ProjectSettings.get_setting("display/window/stretch/aspect"))
	if width <= 0:
		width = 640
	if height <= 0:
		height = 360
	if aspect.empty():
		aspect = "keep"
	return "config_version=4\n" \
			+ "\n[application]\n\nconfig/name=\"RenderCompatProbe\"\n" \
			+ "\n[display]\n\nwindow/size/width=%d\nwindow/size/height=%d\nwindow/size/borderless=true\nwindow/stretch/mode=\"viewport\"\nwindow/stretch/aspect=\"%s\"\n" % [width, height, aspect]


func _write_text(path :String, text :String) -> bool:
	var file = File.new()
	if file.open(path, File.WRITE) != OK:
		return false
	file.store_string(text)
	file.close()
	return true


func _remove_probe_pack() -> void:
	var dir = Directory.new()
	dir.remove(PROBE_DIR + "/probe_v%d.pck" % PROBE_VERSION)


func _contains_blit_failure(text :String) -> bool:
	var lower = text.to_lower()
	if lower.find("gl error") == -1:
		return false
	return lower.find("invalid_operation") != -1 \
			or lower.find("invalid framebuffer operation") != -1 \
			or lower.find("invalid_framebuffer_operation") != -1 \
			or lower.find("source and destination dimensions") != -1


func _relaunch_gles2() -> void:
	if _relaunching:
		return
	_relaunching = true
	var exe = OS.get_executable_path()
	if exe.empty():
		return
	var args = PoolStringArray(["--video-driver", "GLES2"])
	for arg in OS.get_cmdline_args():
		args.append(str(arg))
	var pid = OS.execute(exe, args, false)
	if pid <= 0:
		push_warning("RenderCompat: could not relaunch with GLES2 (error %d)" % pid)
		_save_cache("", 0)
		_relaunching = false
		return
	print("RenderCompat: relaunched with GLES2 (pid %d)" % pid)
	get_tree().quit()


func _has_video_driver_arg(args :Array) -> bool:
	for arg in args:
		var text = str(arg)
		if text == "--video-driver" or text.begins_with("--video-driver="):
			return true
	return false


func _load_cache() -> Dictionary:
	var data = {
		"driver": "",
		"probe_version": 0,
		"vendor": "",
		"adapter": "",
	}
	var config = ConfigFile.new()
	if config.load(CONFIG_PATH) != OK:
		return data
	for key in data.keys():
		if config.has_section_key(CONFIG_SECTION, key):
			data[key] = config.get_value(CONFIG_SECTION, key)
	if str(data["vendor"]) != _vendor() or str(data["adapter"]) != _adapter():
		data["driver"] = ""
		data["probe_version"] = 0
	return data


func _save_cache(driver :String, probe_version :int) -> void:
	var config = ConfigFile.new()
	config.set_value(CONFIG_SECTION, "driver", driver)
	config.set_value(CONFIG_SECTION, "probe_version", probe_version)
	config.set_value(CONFIG_SECTION, "vendor", _vendor())
	config.set_value(CONFIG_SECTION, "adapter", _adapter())
	var err = config.save(CONFIG_PATH)
	if err != OK:
		push_warning("RenderCompat: could not save %s (error %d)" % [CONFIG_PATH, err])


func _vendor() -> String:
	return VisualServer.get_video_adapter_vendor()


func _adapter() -> String:
	return VisualServer.get_video_adapter_name()
