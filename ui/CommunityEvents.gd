extends VBoxContainer

const FEED_URL := "https://ivysly.com/hustle/announcements.json"
const LEGACY_CACHE_DIR := "user://community_events"
const CACHE_FILE := "user://community_events.cache"

const BANNER_SIZE := Vector2(112, 30)
const HOVER_TIME := 0.15
const SESSION_FLAG := "hustle_community_events_fetched"
const REQUEST_TIMEOUT := 20.0

onready var top_label := $TopLabel

var _rows := {}
var _tween: Tween
var _cached_feed: Array = []
var _cached_banners := {}
var _banners_being_fetched := {}


func _ready() -> void:
	for child in get_children():
		if child != top_label:
			child.queue_free()
	top_label.visible = false

	_tween = Tween.new()
	add_child(_tween)

	_purge_legacy_cache()
	_load_cache()

	if _cached_feed.size() > 0:
		_render(_cached_feed)

	var root := get_tree().get_root()
	if not root.has_meta(SESSION_FLAG):
		root.set_meta(SESSION_FLAG, true)
		var req := HTTPRequest.new()
		add_child(req)
		req.use_threads = true
		req.timeout = REQUEST_TIMEOUT
		req.connect("request_completed", self, "_on_feed_received", [req])
		var err := req.request(FEED_URL)
		if err != OK:
			req.queue_free()

	var roadmap := get_node_or_null("%RoadmapContainer")
	if roadmap != null:
		roadmap.connect("visibility_changed", self, "_apply_visibility")
	var events_toggle := get_node_or_null("%ShowCommunityEventsButton")
	if events_toggle != null:
		events_toggle.connect("toggled", self, "_on_events_toggle")
	_apply_visibility()


func _on_events_toggle(_pressed) -> void:
	_apply_visibility()


func _apply_visibility() -> void:
	var panel := get_parent()
	if panel == null:
		return
	var roadmap := get_node_or_null("%RoadmapContainer")
	var roadmap_visible = roadmap.visible if roadmap != null else true
	panel.visible = roadmap_visible and Global.show_community_events


func _fetch_banner(url: String, id) -> void:
	var req := HTTPRequest.new()
	add_child(req)
	req.use_threads = true
	req.timeout = REQUEST_TIMEOUT
	req.connect("request_completed", self, "_on_image_received", [req, id])
	var err := req.request(url)
	if err != OK:
		req.queue_free()


func _on_feed_received(result: int, code: int, _headers: PoolStringArray, body: PoolByteArray, req) -> void:
	if is_instance_valid(req):
		req.queue_free()
	if result != HTTPRequest.RESULT_SUCCESS or code != 200:
		return
	var text := body.get_string_from_utf8()
	var parsed = JSON.parse(text)
	if parsed.error != OK or not (parsed.result is Array):
		return
	_cached_feed = parsed.result
	_save_cache()
	_render(_cached_feed)


func _on_image_received(result: int, code: int, _headers: PoolStringArray, body: PoolByteArray, req, id) -> void:
	if is_instance_valid(req):
		req.queue_free()
	if result == HTTPRequest.RESULT_SUCCESS and code == 200 and _banners_being_fetched.has(id):
		var url = _banners_being_fetched[id]
		_cached_banners[_banner_key(id, url)] = body
		_save_cache()
		_apply_texture(id, _texture_from_png(body))
	_banners_being_fetched.erase(id)


func _render(events: Array) -> void:
	for id in _rows:
		_rows[id].button.get_parent().queue_free()
	_rows.clear()
	_banners_being_fetched.clear()

	top_label.visible = events.size() > 0

	for ev in events:
		if not (ev is Dictionary) or not ev.has("id"):
			continue
		_make_row(ev)
		if ev.has("image") and not _cached_banners.has(_banner_key(ev.id, ev.image)) and not _banners_being_fetched.has(ev.id):
			_banners_being_fetched[ev.id] = ev.image
			_fetch_banner(ev.image, ev.id)


func _make_row(ev: Dictionary) -> void:
	var row := VBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_PASS
	add_child(row)

	var button := TextureButton.new()
	button.rect_min_size = BANNER_SIZE
	button.expand = true
	button.stretch_mode = TextureButton.STRETCH_SCALE
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	var cached_tex = _load_cached_texture(ev)
	if cached_tex != null:
		button.texture_normal = cached_tex
	if ev.has("url"):
		button.connect("pressed", self, "_open_url", [ev.url])
	row.add_child(button)

	var rich := RichTextLabel.new()
	rich.bbcode_enabled = true
	rich.scroll_active = false
	rich.rect_min_size = Vector2(BANNER_SIZE.x, 0)
	rich.size_flags_horizontal = SIZE_FILL
	rich.bbcode_text = _row_bbcode(ev)
	row.add_child(rich)

	_rows[ev.id] = {"button": button, "rich": rich, "target_h": -1.0}

	button.connect("mouse_entered", self, "_expand_row", [ev.id])
	button.connect("mouse_exited", self, "_collapse_row", [ev.id])


func _row_bbcode(ev: Dictionary) -> String:
	var title := str(ev.title).replace("[", "").replace("]", "") if ev.has("title") else ""
	var desc := str(ev.description).replace("[", "").replace("]", "") if ev.has("description") else ""
	return "[center][color=#dcdcdc]%s[/color]\n[color=#b1b1b1]%s[/color][/center]" % [title, desc]


func _expand_row(id) -> void:
	if not _rows.has(id):
		return
	var r = _rows[id]
	if r.target_h < 0:
		r.target_h = r.rich.get_content_height()
	_tween_label(r.rich, r.target_h)


func _collapse_row(id) -> void:
	if not _rows.has(id):
		return
	_tween_label(_rows[id].rich, 0.0)


func _tween_label(label: Control, target_y: float) -> void:
	_tween.stop(label, "rect_min_size:y")
	_tween.interpolate_property(label, "rect_min_size:y", label.rect_min_size.y, target_y,
		HOVER_TIME, Tween.TRANS_CUBIC, Tween.EASE_IN_OUT)
	_tween.start()


func _apply_texture(id, tex) -> void:
	if tex != null and _rows.has(id):
		_rows[id].button.texture_normal = tex


func _open_url(url: String) -> void:
	if Steam.getAppID() != 0:
		Steam.activateGameOverlayToWebPage(url)
	else:
		OS.shell_open(url)


func _banner_key(id, url) -> String:
	return str(hash(str(id) + "|" + str(url)))


func _load_cache() -> void:
	var f := File.new()
	if not f.file_exists(CACHE_FILE):
		return
	if f.open(CACHE_FILE, File.READ) != OK:
		return
	var data = f.get_var(true)
	f.close()
	if data is Dictionary:
		if data.has("feed") and data.feed is Array:
			_cached_feed = data.feed
		if data.has("banners") and data.banners is Dictionary:
			_cached_banners = data.banners


func _save_cache() -> void:
	var live_keys := {}
	for ev in _cached_feed:
		if ev is Dictionary and ev.has("id") and ev.has("image"):
			live_keys[_banner_key(ev.id, ev.image)] = true
	for key in _cached_banners.keys():
		if not live_keys.has(key):
			_cached_banners.erase(key)
	var f := File.new()
	if f.open(CACHE_FILE, File.WRITE) == OK:
		f.store_var({"feed": _cached_feed, "banners": _cached_banners}, true)
		f.close()


func _load_cached_texture(ev: Dictionary):
	if not (ev is Dictionary) or not ev.has("id") or not ev.has("image"):
		return null
	var key = _banner_key(ev.id, ev.image)
	if not _cached_banners.has(key):
		return null
	return _texture_from_png(_cached_banners[key])


func _texture_from_png(bytes: PoolByteArray):
	var img := Image.new()
	if img.load_png_from_buffer(bytes) != OK:
		return null
	var tex := ImageTexture.new()
	tex.create_from_image(img, 0)
	return tex


func _purge_legacy_cache() -> void:
	var dir := Directory.new()
	if not dir.dir_exists(LEGACY_CACHE_DIR):
		return
	dir.open(LEGACY_CACHE_DIR)
	dir.list_dir_begin(true, true)
	var entry := dir.get_next()
	while entry != "":
		dir.remove(entry)
		entry = dir.get_next()
	dir.list_dir_end()
	dir.remove(LEGACY_CACHE_DIR)
