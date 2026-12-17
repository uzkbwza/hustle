extends Window

const UPDATE_URL := "https://raw.githubusercontent.com/uzkbwza/hustle/main/Global.gd"
const PLAY_STORE_PACKAGE := "ivysly.hustle"
const PLAY_STORE_MARKET_URL := "market://details?id=" + PLAY_STORE_PACKAGE
const PLAY_STORE_WEB_URL := "https://play.google.com/store/apps/details?id=" + PLAY_STORE_PACKAGE
const SESSION_FLAG := "hustle_update_reminder_checked"
const REQUEST_TIMEOUT := 20.0

var _blocking = false
var _blocker = null

func _ready():
	$"%UpdateYesButton".connect("pressed", self, "_on_update_pressed")
	$"%UpdateNoButton".connect("pressed", self, "_on_stay_pressed")
	UIManager.register_menu(self, [$"%UpdateYesButton", $"%UpdateNoButton"])
	if not _can_check_updates():
		return
	if _is_suspicious_install():
		_show_suspicious_install()
		return
	var root = get_tree().get_root()
	if root.has_meta(SESSION_FLAG):
		return
	root.set_meta(SESSION_FLAG, true)
	var req = HTTPRequest.new()
	add_child(req)
	req.use_threads = true
	req.timeout = REQUEST_TIMEOUT
	req.connect("request_completed", self, "_on_request_completed", [req])
	var err = req.request(UPDATE_URL)
	if err != OK:
		req.queue_free()

func _can_check_updates():
	return _is_android() and not _is_editor_build() and not _is_steam_build()

func _is_android():
	return OS.has_feature("mobile") and OS.get_name() == "Android"

func _is_editor_build():
	return OS.has_feature("editor") or not OS.has_feature("standalone")

func _is_steam_build():
	return Steam.is_native() or "steam" in str(Global.VERSION).to_lower()

func _is_suspicious_install():
	return Global.is_suspicious_install()

func _show_suspicious_install():
	_blocking = true
	static_ = true
	pause_mode = Node.PAUSE_MODE_PROCESS
	$VBoxContainer/TitleBar/Title.text = "Install Source"
	$VBoxContainer/Contents/VBoxContainer/MessageLabel.text = "This copy of the game was not installed from Google Play and cannot be played."
	$"%UpdateYesButton".text = "Google Play"
	$"%UpdateNoButton".hide()
	$"%UpdateNoButton".disabled = true
	var border = get_node_or_null("/root/BorderManager")
	if border != null:
		border.set_border_color(1, Color(0, 0, 0))
		border.set_border_color(2, Color(0, 0, 0))
	_show_blocker()
	show()
	raise()
	get_tree().paused = true

func _ensure_blocker_on_top():
	if not _blocking or not is_inside_tree() or not is_instance_valid(_blocker):
		return
	var parent = get_parent()
	if parent == null or _blocker.get_parent() != parent:
		return
	# Controls have no z_index in Godot 3; draw order is sibling order. Keep
	# the blocker immediately below this dialog at the end of the parent so
	# menu startup code raising other siblings cannot cover the block screen.
	var count = parent.get_child_count()
	if get_index() != count - 1 or _blocker.get_index() != count - 2:
		_blocker.raise()
		raise()

func _process(_delta):
	_ensure_blocker_on_top()

func _show_blocker():
	if _blocker != null and is_instance_valid(_blocker):
		_blocker.show()
		_ensure_blocker_on_top()
		return
	var parent = get_parent()
	if parent == null:
		return
	_blocker = TextureRect.new()
	_blocker.texture = load("res://splash.png")
	_blocker.expand = true
	_blocker.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	_blocker.mouse_filter = Control.MOUSE_FILTER_STOP
	_blocker.pause_mode = Node.PAUSE_MODE_PROCESS
	parent.add_child(_blocker)
	_blocker.set_anchors_and_margins_preset(Control.PRESET_WIDE)
	_ensure_blocker_on_top()

func _unhandled_input(event):
	if not _blocking:
		return
	if event is InputEventKey and event.pressed and event.scancode == KEY_ESCAPE:
		get_tree().set_input_as_handled()
	elif event.is_action_pressed("ui_cancel"):
		get_tree().set_input_as_handled()

func _on_request_completed(result, code, _headers, body, req):
	if is_instance_valid(req):
		req.queue_free()
	if result != HTTPRequest.RESULT_SUCCESS or code != 200:
		return
	var newer_version = parse_version(body.get_string_from_utf8())
	if newer_version == "":
		return
	if is_newer(newer_version, Global.VERSION):
		$VBoxContainer/TitleBar/Title.text = "Update Reminder"
		$VBoxContainer/Contents/VBoxContainer/MessageLabel.text = "There's a newer version available on Google Play. Do you want to update now or stay on the current version?"
		$"%UpdateYesButton".text = "yes"
		$"%UpdateNoButton".text = "no"
		show()
		raise()

func parse_version(text):
	var rx = RegEx.new()
	if rx.compile("(?m)^\\s*var\\s+VERSION\\s*=\\s*\"([^\"]+)\"") != OK:
		return ""
	var m = rx.search(text)
	if m == null:
		return ""
	return m.get_string(1)

func _version_core(v):
	var s = str(v)
	var cut = s.find("-")
	if cut >= 0:
		s = s.substr(0, cut)
	cut = s.find("+")
	if cut >= 0:
		s = s.substr(0, cut)
	return s

func _version_parts(v):
	var out = []
	for p in _version_core(v).split("."):
		var digits = ""
		for i in range(p.length()):
			var ch = p.substr(i, 1)
			if ch >= "0" and ch <= "9":
				digits += ch
			else:
				break
		out.append(digits.to_int() if digits != "" else 0)
	return out

func compare_versions(a, b):
	var pa = _version_parts(a)
	var pb = _version_parts(b)
	var count = max(pa.size(), pb.size())
	for i in range(count):
		var va = pa[i] if i < pa.size() else 0
		var vb = pb[i] if i < pb.size() else 0
		if va > vb:
			return 1
		if va < vb:
			return -1
	return 0

func is_newer(remote_version, current):
	return compare_versions(remote_version, current) > 0

func _on_update_pressed():
	if not _is_android():
		hide()
		return
	var err = OS.shell_open(PLAY_STORE_MARKET_URL)
	if err != OK:
		OS.shell_open(PLAY_STORE_WEB_URL)
	if not _blocking:
		hide()

func _on_stay_pressed():
	if _blocking:
		return
	hide()
