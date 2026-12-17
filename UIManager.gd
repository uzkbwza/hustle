extends Node

const SIZE_SCALE = 1.25
const MIN_BUTTON_HEIGHT = 24
const MAX_BUTTON_HEIGHT = 32
const MIN_BUTTON_WIDTH = 24
const MIN_GAP = 2
const SCROLL_DRAG_THRESHOLD = 6.0

signal swiped_back()
signal scroll_drag_started()

var _menus = {}
var _elements = {}

var _mobile = false
var _force_button = null
var _drag_scroll = null
var _drag_active = false
var _drag_pending = false
var _drag_start = Vector2()
var _drag_last = Vector2()
var _drag_touch_id = -1

var _readout_layer: CanvasLayer
var _readout_label: Label
var _readout_font: DynamicFont
var _readout_owner = null
var _readout_until = 0

func _exit_tree():
	if is_inside_tree():
		var vp = get_viewport()
		if vp != null and vp.is_connected("size_changed", self, "_on_viewport_resized"):
			vp.disconnect("size_changed", self, "_on_viewport_resized")
	if get_tree().is_connected("node_added", self, "_on_force_button_added"):
		get_tree().disconnect("node_added", self, "_on_force_button_added")
	if Global.is_connected("mobile_ui_changed", self, "_on_mobile_ui_changed"):
		Global.disconnect("mobile_ui_changed", self, "_on_mobile_ui_changed")
	if Global.is_connected("option_changed", self, "_on_option_changed"):
		Global.disconnect("option_changed", self, "_on_option_changed")

func _ready():
	Global.connect("mobile_ui_changed", self, "_on_mobile_ui_changed")
	Global.connect("option_changed", self, "_on_option_changed")
	var vp = get_viewport()
	if vp != null and not vp.is_connected("size_changed", self, "_on_viewport_resized"):
		vp.connect("size_changed", self, "_on_viewport_resized")
	_mobile = Global.mobile_ui
	call_deferred("_find_force_button")

func _process(_delta):
	if _readout_label != null and _readout_label.visible:
		if not Global.touch_readout_enabled or OS.get_ticks_msec() > _readout_until:
			hide_touch_readout(null)

func _on_viewport_resized():
	if _mobile:
		_apply_all()
	if _readout_label != null and _readout_label.visible:
		hide_touch_readout(null)

func _ensure_readout():
	if _readout_label != null:
		return
	_readout_layer = CanvasLayer.new()
	_readout_layer.layer = 128
	add_child(_readout_layer)
	_readout_label = Label.new()
	_readout_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_readout_label.add_color_override("font_color", Color(1, 1, 1, 1))
	_readout_font = DynamicFont.new()
	_readout_font.font_data = load("res://ui/PixeloidSans-Bold.ttf")
	_readout_font.size = 28
	_readout_font.outline_size = 3
	_readout_font.outline_color = Color(0, 0, 0, 1)
	_readout_label.add_font_override("font", _readout_font)
	_readout_layer.add_child(_readout_label)
	_readout_label.hide()

func _apply_readout_size():
	if _readout_font == null:
		return
	var scale = clamp(float(Global.touch_readout_size), 0.5, 2.0)
	_readout_font.size = int(round(14.0 * scale))
	_readout_font.outline_size = int(round(1.5 * scale))

func show_touch_readout(owner, text: String, anchor_pos: Vector2) -> void:
	if not Global.touch_readout_enabled:
		hide_touch_readout(null)
		return
	_ensure_readout()
	_apply_readout_size()
	_readout_owner = owner
	_readout_label.text = text
	_readout_label.show()
	var size = _readout_label.get_minimum_size()
	var viewport_size = get_viewport().size
	var pos = anchor_pos - Vector2(size.x * 0.5, size.y + 46.0)
	pos.x = clamp(pos.x, 4.0, max(4.0, viewport_size.x - size.x - 4.0))
	pos.y = clamp(pos.y, 4.0, max(4.0, viewport_size.y - size.y - 4.0))
	_readout_label.rect_position = pos.round()
	_readout_label.rect_size = size
	_readout_until = OS.get_ticks_msec() + 1200

func hide_touch_readout(owner) -> void:
	if _readout_label == null or not _readout_label.visible:
		return
	if owner != null and _readout_owner != owner:
		return
	_readout_owner = null
	_readout_label.hide()

func is_scroll_dragging() -> bool:
	return _drag_active

func register_menu(menu, elements: Array = []) -> void:
	if menu == null:
		return
	var id = menu.get_instance_id()
	if not _menus.has(id):
		_menus[id] = weakref(menu)
		if not menu.is_connected("tree_exiting", self, "_on_menu_exiting"):
			menu.connect("tree_exiting", self, "_on_menu_exiting", [id])
	for el in elements:
		_dispatch_element(el)
	_prune_dead()
	for eid in _elements:
		var rec = _elements[eid]
		if rec.menu == 0 and _is_under(menu, rec):
			rec.menu = id
	_apply_menu(menu)

func _dispatch_element(el) -> void:
	var spec = _spec(el)
	if spec == null:
		return
	var node = spec.node
	if spec.kind != "":
		_add_element(node, spec.kind, spec.clamp, spec.weight, spec.position, spec.scale)
	elif node is Slider:
		scale_slider(node, spec.weight, spec.position, spec.scale)
	elif node is SpinBox:
		scale_spinbox(node, spec.weight, spec.position, spec.scale)
	elif node is LineEdit:
		scale_input(node, spec.weight, spec.position, spec.scale)
	elif node is BaseButton and not (node is TextureButton):
		scale_button(node, spec.weight, spec.position, spec.scale)
	elif node is BoxContainer:
		scale_gap(node, spec.weight, spec.position, spec.scale)
	elif node is Control:
		scale_control(node, spec.weight, spec.position, spec.scale)

func register_control(node: Control, elements: Array = []) -> void:
	for el in elements:
		_dispatch_element(el)
	if node != null:
		var rec = _elements.get(node.get_instance_id(), null)
		if rec != null:
			rec.menu = _owning_menu(node)

func unregister_menu(menu: Control) -> void:
	if menu == null:
		return
	var id = menu.get_instance_id()
	_menus.erase(id)
	_forget_elements_under(menu, true)

func _on_menu_exiting(id):
	var menu_rec = _menus.get(id, null)
	var menu = menu_rec.get_ref() if menu_rec != null else null
	if menu != null and is_instance_valid(menu) and not menu.is_queued_for_deletion():
		return
	_menus.erase(id)
	for eid in _elements:
		if _elements[eid].menu == id:
			_elements[eid].menu = 0

func _is_under(menu, rec):
	var node = rec.node.get_ref()
	if node == null or menu == null:
		return false
	return menu == node or menu.is_a_parent_of(node)

func scale_button(node: BaseButton, weight := 1.0, position = null, rect_scale = null) -> void:
	_add_element(node, "min", true, weight, position, rect_scale)

func scale_slider(node: Slider, weight := 1.0, position = null, rect_scale = null) -> void:
	_add_element(node, "min", true, weight, position, rect_scale)

func scale_spinbox(node: SpinBox, weight := 1.0, position = null, rect_scale = null) -> void:
	_add_element(node, "min", true, weight, position, rect_scale)
	var line_edit = node.get_line_edit()
	if line_edit != null:
		scale_input(line_edit, weight, position, rect_scale)

func scale_input(node: LineEdit, weight := 1.0, position = null, rect_scale = null) -> void:
	_add_element(node, "min", true, weight, position, rect_scale)

func scale_control(node: Control, weight := 1.0, position = null, rect_scale = null) -> void:
	_add_element(node, "min", false, weight, position, rect_scale)

func scale_gap(node: BoxContainer, weight := 1.0, position = null, rect_scale = null) -> void:
	_add_element(node, "gap", false, weight, position, rect_scale)

func reapply_menu(menu: Control) -> void:
	if menu == null:
		return
	var id = menu.get_instance_id()
	for eid in _elements:
		var rec = _elements[eid]
		if rec.menu == id or _is_under(menu, rec):
			rec.menu = id
			if _mobile:
				_apply_element(rec)
			else:
				_restore_element(rec)

func set_menu_weight(menu: Control, weight: float) -> void:
	if menu == null:
		return
	var id = menu.get_instance_id()
	for eid in _elements:
		var rec = _elements[eid]
		if rec.menu == id or _is_under(menu, rec):
			rec.menu = id
			rec.weight = weight
			if _mobile:
				_apply_element(rec)

func _spec(el):
	if el == null:
		return null
	var spec = {
		"node": null,
		"kind": "",
		"clamp": false,
		"weight": 1.0,
		"position": null,
		"scale": null,
	}
	if el is Dictionary:
		spec.node = el.get("node", null)
		spec.kind = el.get("kind", "")
		spec.weight = float(el.get("weight", 1.0))
		spec.position = _as_vector2(el.get("position", null))
		spec.scale = _as_vector2(el.get("scale", el.get("rect_scale", null)))
		if not el.has("kind") and el.has("clamp"):
			spec.clamp = bool(el.get("clamp"))
	elif el is Control:
		spec.node = el
	else:
		return null
	if spec.node == null or not is_instance_valid(spec.node):
		return null
	if spec.kind != "":
		spec.clamp = spec.kind == "min" and spec.node is BaseButton
	elif spec.node is Slider or spec.node is SpinBox or spec.node is LineEdit or (spec.node is BaseButton and not (spec.node is TextureButton)):
		spec.clamp = true
	return spec

func _as_vector2(value):
	if value == null:
		return null
	if value is Vector2:
		return value
	if value is Array and value.size() == 2:
		return Vector2(value[0], value[1])
	if value is int or value is float:
		return Vector2(value, value)
	return null

func _add_element(node, kind, use_clamp: bool, weight: float, position = null, rect_scale = null):
	if node == null or not is_instance_valid(node):
		return
	var id = node.get_instance_id()
	var rec = _elements.get(id)
	if rec != null and rec.node.get_ref() == null:
		_elements.erase(id)
		rec = null
	if rec == null:
		rec = {
			"node": weakref(node),
			"kind": kind,
			"clamp": use_clamp,
			"menu": 0,
			"weight": weight,
			"scale": rect_scale,
			"position": position,
			"orig": _read_orig(node, kind),
			"orig_pos": node.rect_position if node is Control else Vector2(),
			"nudged": false,
		}
		if node is Control:
			rec["orig_size"] = node.rect_size
			rec["orig_margin"] = Rect2(node.margin_left, node.margin_top, node.margin_right, node.margin_bottom)
			rec["base_combined"] = node.get_combined_minimum_size()
		_elements[id] = rec
		if not node.is_connected("tree_exiting", self, "_on_element_exiting"):
			node.connect("tree_exiting", self, "_on_element_exiting", [id])
		if node is Control and not node.is_connected("resized", self, "_on_element_resized"):
			node.connect("resized", self, "_on_element_resized", [id])
	else:
		rec.weight = weight
		if rect_scale != null:
			rec.scale = rect_scale
		if position != null:
			rec.position = position
	if rec.menu == 0:
		rec.menu = _owning_menu(node)
	if _mobile:
		_apply_element(rec)

func _read_orig(node, kind):
	if kind == "gap":
		return float(node.get_constant("separation"))
	return node.rect_min_size

func _owning_menu(node):
	var n = node
	while n != null:
		var id = n.get_instance_id()
		if _menus.has(id):
			var menu = _menus[id].get_ref()
			if menu != null and is_instance_valid(menu):
				return id
			_menus.erase(id)
		n = n.get_parent()
	return 0

func _prune_dead():
	for id in _elements.keys():
		if _elements[id].node.get_ref() == null:
			_elements.erase(id)
	for id in _menus.keys():
		var menu = _menus[id].get_ref()
		if menu == null or not is_instance_valid(menu):
			_menus.erase(id)

func _on_element_exiting(id):
	var rec = _elements.get(id)
	if rec == null:
		return
	var node = rec.node.get_ref()
	if node == null or not is_instance_valid(node) or node.is_queued_for_deletion():
		_elements.erase(id)

func _forget_elements_under(menu, restore: bool):
	for eid in _elements.keys():
		var rec = _elements[eid]
		var node = rec.node.get_ref()
		if node == null or node == menu or (menu != null and menu.is_a_parent_of(node)):
			if restore:
				_restore_element(rec)
			_elements.erase(eid)

func _apply_menu(menu):
	_prune_dead()
	for eid in _elements:
		var rec = _elements[eid]
		if rec.menu == menu.get_instance_id() or _is_under(menu, rec):
			rec.menu = menu.get_instance_id()
			if _mobile:
				_apply_element(rec)

func _apply_all():
	_prune_dead()
	for eid in _elements:
		_apply_element(_elements[eid])

func _restore_all():
	_prune_dead()
	for eid in _elements:
		_restore_element(_elements[eid])
	for eid in _elements:
		var rec = _elements[eid]
		var node = rec.node.get_ref()
		if node != null and is_instance_valid(node) and node is Control and rec.has("orig_size"):
			if _layout_managed(node):
				continue
			if rec.position == null and not rec.nudged:
				_restore_margins(node, rec)
			else:
				_restore_size(node, rec.orig_size)
				_restore_margins(node, rec)

func _restore_margins(node, rec):
	var orig_margin = rec.get("orig_margin", null)
	if not (orig_margin is Rect2):
		return
	node.margin_left = orig_margin.position.x
	node.margin_top = orig_margin.position.y
	node.margin_right = orig_margin.size.x
	node.margin_bottom = orig_margin.size.y

func _apply_element(rec):
	var node = rec.node.get_ref()
	if node == null or not is_instance_valid(node):
		return
	if rec.kind == "gap":
		var orig = float(rec.orig)
		var target = max(orig * SIZE_SCALE, MIN_GAP)
		var sep = int(round(orig + (target - orig) * rec.weight))
		node.add_constant_override("separation", sep)
		_apply_position(rec, node)
		return
	var orig = rec.orig
	if not (orig is Vector2):
		return
	node.rect_min_size = orig
	var combined = rec.get("base_combined", null)
	if not (combined is Vector2):
		combined = node.get_combined_minimum_size()
		rec["base_combined"] = combined
	var gain = Vector2(SIZE_SCALE, SIZE_SCALE)
	var target
	if rec.clamp:
		var min_x = max(combined.x, MIN_BUTTON_WIDTH)
		var min_y = clamp(combined.y * gain.y, MIN_BUTTON_HEIGHT, MAX_BUTTON_HEIGHT)
		target = Vector2(max(min_x, orig.x), max(min_y, orig.y))
	else:
		target = Vector2(max(combined.x * gain.x, orig.x), max(combined.y * gain.y, orig.y))
	var scaled = orig + (target - orig) * rec.weight
	if rec.scale != null:
		scaled = Vector2(scaled.x * rec.scale.x, scaled.y * rec.scale.y)
	scaled = _fit_size_to_parent(node, scaled, orig)
	node.rect_min_size = scaled
	_apply_position(rec, node)

func _fit_size_to_parent(node, size: Vector2, orig) -> Vector2:
	var bounds = _parent_bounds(node)
	if bounds != null:
		if size.x > bounds.x:
			size.x = max(bounds.x, orig.x)
		if size.y > bounds.y:
			size.y = max(bounds.y, orig.y)
	return size

func _apply_position(rec, node):
	if not (node is Control):
		return
	if rec.position != null:
		node.rect_position = rec.position
	elif _has_registered_ancestor(node):
		return
	elif _layout_managed(node):
		return
	elif _recenter_anchored(node, rec):
		return
	_clamp_to_screen(node, rec)

func _recenter_anchored(node, rec) -> bool:
	if abs(node.anchor_left - 0.5) >= 0.01 or abs(node.anchor_right - 0.5) >= 0.01 or abs(node.anchor_top - 0.5) >= 0.01 or abs(node.anchor_bottom - 0.5) >= 0.01:
		return false
	var margin = rec.get("orig_margin", Rect2(node.margin_left, node.margin_top, node.margin_right, node.margin_bottom))
	var h_centered = abs(margin.position.x + margin.size.x) < 0.01
	var v_centered = abs(margin.position.y + margin.size.y) < 0.01
	if not h_centered and not v_centered:
		return false
	var parent_rect = node.get_parent().get_rect() if node.get_parent() is Control else node.get_viewport().get_visible_rect()
	var center = parent_rect.position + parent_rect.size * 0.5
	var pos = node.rect_position
	if h_centered:
		pos.x = center.x - node.rect_size.x * 0.5
	if v_centered:
		pos.y = center.y - node.rect_size.y * 0.5
	if pos != node.rect_position:
		node.rect_position = pos
	return true

func _layout_managed(node):
	var n = node.get_parent()
	while n != null and n != get_tree().root:
		if n is Container:
			return true
		n = n.get_parent()
	return false

func _clamp_to_screen(node, rec):
	if not node.is_inside_tree():
		return
	var vp = node.get_viewport()
	if vp == null:
		return
	var screen = vp.get_visible_rect()
	var rect = node.get_global_rect()
	var max_pos = screen.position + screen.size - rect.size
	var target = rect.position
	target.x = clamp(target.x, screen.position.x, max(screen.position.x, max_pos.x))
	target.y = clamp(target.y, screen.position.y, max(screen.position.y, max_pos.y))
	if target != rect.position:
		node.rect_global_position = target
		rec.nudged = true

func _has_registered_ancestor(node):
	var n = node.get_parent()
	while n != null and n != get_tree().root:
		if _elements.has(n.get_instance_id()):
			return true
		n = n.get_parent()
	return false

func _on_element_resized(id):
	if not _mobile:
		return
	var rec = _elements.get(id)
	if rec == null:
		return
	var node = rec.node.get_ref()
	if node != null and is_instance_valid(node):
		_apply_position(rec, node)

func _parent_bounds(node):
	var parent = node.get_parent()
	if parent is Control and not (parent is Container) and parent.rect_size.x > 0 and parent.rect_size.y > 0:
		return parent.rect_size
	return null

func _restore_element(rec):
	var node = rec.node.get_ref()
	if node == null or not is_instance_valid(node):
		return
	if rec.kind == "gap":
		node.remove_constant_override("separation")
		if node.get_constant("separation") != rec.orig:
			node.add_constant_override("separation", rec.orig)
	else:
		if rec.orig is Vector2:
			node.rect_min_size = rec.orig
	if (rec.position != null or rec.nudged) and node is Control:
		node.rect_position = rec.orig_pos
		rec.nudged = false

func _restore_size(node, orig_size):
	if _layout_managed(node):
		return
	if node.rect_size != orig_size:
		node.rect_size = orig_size

func _on_mobile_ui_changed(mobile):
	if _mobile == mobile:
		return
	_mobile = mobile
	if mobile:
		_apply_all()
	else:
		_restore_all()
	_update_force_button()

func _on_option_changed(option, value):
	if option == "force_alt_ui":
		_update_force_button()
	elif option == "touch_readout_enabled":
		if not value:
			hide_touch_readout(null)
	elif option == "touch_readout_size":
		if _readout_label != null and _readout_label.visible:
			hide_touch_readout(null)

func _update_force_button():
	var btn = _force_button.get_ref() if _force_button else null
	if btn and is_instance_valid(btn):
		btn.set_pressed_no_signal(Global.force_alt_ui)
		var alt_text = "desktop" if Global.mobile_ui else "mobile"
		btn.text = "force " + alt_text + " ui layout"

func hide_on_device(node: CanvasItem) -> void:
	if node != null and Global.is_mobile_device:
		node.visible = false

func _find_force_button():
	var btn = get_node_or_null("%ForceAltUIButton")
	if not btn:
		btn = _find_named(get_tree().root, "ForceAltUIButton")
	if btn:
		_force_button = weakref(btn)
		_update_force_button()
	else:
		_force_button = null
		if not get_tree().is_connected("node_added", self, "_on_force_button_added"):
			get_tree().connect("node_added", self, "_on_force_button_added")

func _find_named(node, node_name):
	if node.name == node_name:
		return node
	for child in node.get_children():
		var found = _find_named(child, node_name)
		if found:
			return found
	return null

func _on_force_button_added(node):
	if node.name == "ForceAltUIButton" and node is CheckButton:
		get_tree().disconnect("node_added", self, "_on_force_button_added")
		_force_button = weakref(node)
		_update_force_button()

func _notification(what):
	if what == MainLoop.NOTIFICATION_WM_GO_BACK_REQUEST:
#		var ev = InputEventKey.new()
#		ev.scancode = KEY_ESCAPE
#		ev.physical_scancode = KEY_ESCAPE
#		ev.pressed = true
#		Input.parse_input_event(ev)
		if has_signal("swiped_back"):
			emit_signal("swiped_back")
	elif what == MainLoop.NOTIFICATION_WM_FOCUS_OUT:
		_reset_drag()

func _input(event):
	if event is InputEventScreenTouch:
		if event.pressed:
			if _drag_touch_id == -1:
				_drag_touch_id = event.index
				_begin_drag(event.position)
		elif event.index == _drag_touch_id:
			_drag_touch_id = -1
			_end_drag()
	elif event is InputEventScreenDrag:
		if event.index == _drag_touch_id:
			_update_drag(event.position)
	elif event is InputEventMouseButton and event.button_index == BUTTON_LEFT:
		if event.pressed:
			_begin_drag(event.position)
		else:
			_end_drag()
	elif event is InputEventMouseMotion and (_drag_scroll != null or _drag_pending):
		if event.button_mask & BUTTON_MASK_LEFT:
			_update_drag(event.position)
		else:
			_reset_drag()

func _begin_drag(pos):
	_drag_active = false
	_drag_pending = true
	_drag_start = pos
	_drag_last = pos
	_drag_scroll = null

func _resolve_drag_scroll():
	_drag_pending = false
	var pos = _drag_start
	var targets = _drag_targets_at(pos)
	var sc = targets[0]
	if sc == null or _on_scrollbar(sc, pos) or _interactive_at(sc, pos) != null:
		_drag_scroll = null
		return
	var window = targets[1]
	if window != null and window._can_drag_at(pos):
		_drag_scroll = null
		return
	_drag_scroll = sc

func _drag_targets_at(pos):
	var scroll = null
	var scroll_depth = -1
	var window = null
	var window_depth = -1
	var stack = [[get_tree().root, 0]]
	while not stack.empty():
		var item = stack.pop_back()
		var node = item[0]
		var depth = item[1]
		if node is CanvasItem and not node.is_visible_in_tree():
			continue
		if node is ScrollContainer:
			if depth > scroll_depth and node.get_global_rect().has_point(pos):
				scroll = node
				scroll_depth = depth
		elif node is Window and not node.static_ and depth >= window_depth and node.get_global_rect().has_point(pos):
			window = node
			window_depth = depth
		for child in node.get_children():
			stack.append([child, depth + 1])
	return [scroll, window]

func _interactive_at(root, pos):
	if not (root is Control) or not root.is_visible_in_tree():
		return null
	if _consumes_drag(root):
		var local = root.get_global_transform().affine_inverse().xform(pos)
		if Rect2(Vector2.ZERO, root.rect_size).has_point(local):
			return root
	for child in root.get_children():
		var found = _interactive_at(child, pos)
		if found != null:
			return found
	return null

func _consumes_drag(node) -> bool:
	if node is Slider or node is SpinBox or node is LineEdit:
		return true
	if node.has_method("_handle_touch_drag") or node.has_method("_handle_drag_event"):
		return true
	if node.has_method("get_value") or node.has_method("get_data"):
		return true
	return false

func _on_scrollbar(sc, pos):
	var vs = sc.get_v_scrollbar()
	if vs != null and vs.is_visible_in_tree() and vs.get_global_rect().has_point(pos):
		return true
	var hs = sc.get_h_scrollbar()
	if hs != null and hs.is_visible_in_tree() and hs.get_global_rect().has_point(pos):
		return true
	return false

func _update_drag(pos):
	if _drag_pending:
		if pos.distance_to(_drag_start) <= SCROLL_DRAG_THRESHOLD:
			return
		_resolve_drag_scroll()
	if _drag_scroll == null or not is_instance_valid(_drag_scroll):
		_reset_drag()
		return
	if not _drag_active and pos.distance_to(_drag_start) > SCROLL_DRAG_THRESHOLD:
		_drag_active = true
		emit_signal("scroll_drag_started")
		_cancel_pending_press()
	if _drag_active:
		_drag_scroll.scroll_horizontal -= int(pos.x - _drag_last.x)
		_drag_scroll.scroll_vertical -= int(pos.y - _drag_last.y)
		_drag_last = pos
		get_tree().set_input_as_handled()

func _end_drag():
	if _drag_active:
		_cancel_pending_press()
		get_tree().set_input_as_handled()
	_reset_drag()

func _cancel_pending_press():
	var node = _control_at(get_tree().root, _drag_start)
	while node != null:
		if node.has_method("cancel_press"):
			node.cancel_press()
			return
		node = node.get_parent()

func _control_at(root, pos):
	if root is Control:
		if not root.is_visible_in_tree():
			return null
		var local = root.get_global_transform().affine_inverse().xform(pos)
		if not Rect2(Vector2.ZERO, root.rect_size).has_point(local):
			return null
	var children = root.get_children()
	for i in range(children.size() - 1, -1, -1):
		var found = _control_at(children[i], pos)
		if found != null:
			return found
	if root is Control:
		return root
	return null

func _reset_drag():
	_drag_scroll = null
	_drag_active = false
	_drag_pending = false
