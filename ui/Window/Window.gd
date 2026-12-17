extends Control

class_name Window

var drag_position

export var static_ = false

var _touch_id = -1
var _user_origin = null

func _enter_tree():
	add_to_group("ui_window")

func _ready():
	hint_tooltip = name
	connect("resized", self, "_restore_user_origin")

func _restore_user_origin():
	if _user_origin != null and drag_position == null and _touch_id == -1:
		rect_global_position = _user_origin

func _remember_origin():
	_user_origin = rect_global_position

func _input(event: InputEvent):
	if static_ or not is_visible_in_tree():
		return
	if event is InputEventMouseButton and event.button_index == BUTTON_LEFT:
		if event.pressed:
			_raise_if_topmost(event.position)
			if _can_drag_at(event.position):
				drag_position = get_global_mouse_position() - rect_global_position
				get_tree().set_input_as_handled()
		else:
			if drag_position != null:
				_remember_origin()
				get_tree().set_input_as_handled()
			drag_position = null
	elif event is InputEventScreenTouch:
		if event.pressed:
			_raise_if_topmost(event.position)
			if _touch_id == -1 and _can_drag_at(event.position):
				_touch_id = event.index
				drag_position = event.position - rect_global_position
				get_tree().set_input_as_handled()
		elif event.index == _touch_id:
			_touch_id = -1
			if drag_position != null:
				_remember_origin()
				get_tree().set_input_as_handled()
			drag_position = null
	elif event is InputEventMouseMotion and drag_position != null:
		if event.button_mask & BUTTON_MASK_LEFT:
			rect_global_position = get_global_mouse_position() - drag_position
			snap_to_boundaries()
			_user_origin = rect_global_position
			get_tree().set_input_as_handled()
	elif event is InputEventScreenDrag:
		if event.index == _touch_id:
			rect_global_position = event.position - drag_position
			snap_to_boundaries()
			_user_origin = rect_global_position
			get_tree().set_input_as_handled()


func _raise_if_topmost(pos: Vector2) -> void:
	if not get_global_rect().has_point(pos):
		return
	if _topmost_at(pos) != self:
		return
	raise()


func _topmost_at(pos: Vector2):
	var parent = get_parent()
	if parent == null:
		return self
	var found = null
	for child in parent.get_children():
		if not (child is Control) or not child.is_visible_in_tree():
			continue
		if child.mouse_filter == Control.MOUSE_FILTER_IGNORE:
			continue
		if child.get_global_rect().has_point(pos):
			found = child
	return found

func _can_drag_at(pos: Vector2) -> bool:
	if not get_global_rect().has_point(pos):
		return false
	if _topmost_at(pos) != self:
		return false
	if _nested_window_at(self, pos):
		return false
	return _interactive_at(self, pos) == null


func _nested_window_at(root, pos: Vector2) -> bool:
	for child in root.get_children():
		if child.is_in_group("ui_window") and child.is_visible_in_tree() and child.get_global_rect().has_point(pos):
			return true
		if _nested_window_at(child, pos):
			return true
	return false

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
	if node is BaseButton or node is Slider or node is SpinBox or node is LineEdit or node is ScrollContainer or node is Tabs:
		return true
	if node.has_method("_handle_touch_drag") or node.has_method("_handle_drag_event"):
		return true
	if node.has_method("get_data") or node.has_method("get_value"):
		return true
	return false

func snap_to_boundaries():
	var viewport_size = get_viewport_rect().size
	if rect_global_position.x < 0:
		rect_global_position.x = 0
	if rect_global_position.y < 0:
		rect_global_position.y = 0
	if rect_global_position.x + rect_size.x > viewport_size.x:
		rect_global_position.x = viewport_size.x - rect_size.x
	if rect_global_position.y + rect_size.y > viewport_size.y:
		rect_global_position.y = viewport_size.y - rect_size.y
