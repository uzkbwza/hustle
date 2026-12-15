extends Window

signal confirmed

const DESKTOP_WIDTH := 360.0
const HEIGHT := 110.0
const MOBILE_SCREEN_MARGIN := 8.0

onready var title_label: Label = $VBoxContainer/TitleBar/Title
onready var message_label: Label = $"%Message"
onready var confirm_btn: Button = $"%Confirm"
onready var cancel_btn: Button = $"%Cancel"


func _ready() -> void:
	$"%Close".connect("pressed", self, "_on_cancel")
	cancel_btn.connect("pressed", self, "_on_cancel")
	confirm_btn.connect("pressed", self, "_on_confirm")
	UIManager.register_menu(self, [$"%Close", cancel_btn, confirm_btn])
	Global.connect("mobile_ui_changed", self, "adjust_ui")


func open(title: String, message: String, confirm_text := "confirm") -> void:
	title_label.text = title
	message_label.text = message
	confirm_btn.text = confirm_text
	adjust_ui(Global.mobile_ui)
	show()
	raise()


func adjust_ui(_is_mobile: bool) -> void:
	var width = min(DESKTOP_WIDTH, max(1.0, get_viewport_rect().size.x - MOBILE_SCREEN_MARGIN * 2.0))
	margin_left = -width * 0.5
	margin_right = width * 0.5
	margin_top = -HEIGHT * 0.5
	margin_bottom = HEIGHT * 0.5


func _on_confirm() -> void:
	hide()
	emit_signal("confirmed")


func _on_cancel() -> void:
	hide()
