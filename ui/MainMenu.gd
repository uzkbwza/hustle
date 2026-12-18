extends Control

const DISABLED_ALPHA_THRESHOLD := 0.05

func _ready():
	UIManager.register_menu(self, [
		$"%ButtonContainer",
		$"%SingleplayerButton",
		$"%MultiplayerButton",
		$"%CustomizeButton",
		$"%ReplayButton",
		$"%OptionsButton",
		$"%QuitProgramButton",
		$"%ModListButtonContainer",
		$"%RoadmapContainer",
		$"%RoadmapButton",
		$"%AnnouncementContainer",
	])

func _process(_delta):
	if not visible or not (Global.is_mobile_device or OS.has_feature("editor")):
		return
	var container = get_node_or_null("%ButtonContainer")
	if container == null:
		return
	for child in container.get_children():
		if child is BaseButton:
			_repair_menu_button(child)

func _repair_menu_button(button: BaseButton) -> void:
	if button.disabled and button.modulate.a <= DISABLED_ALPHA_THRESHOLD:
		button.disabled = false
		var color := button.modulate
		color.a = 1.0
		button.modulate = color
