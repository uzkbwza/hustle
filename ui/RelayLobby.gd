extends Control

onready var join_button = $"%JoinButton"
onready var host_button = $"%HostButton"
onready var start_button = $"%NetworkStartButton"
onready var spectate_button = $"%SpectateButton"

onready var name_edit = $"%NameEdit"
onready var ip_edit = $"%IPEdit"
onready var port_edit = $"%PortEdit"
onready var charloader_button = $"%CharloaderButton"

onready var item_list = $"%PlayerList"
onready var error_label = $"%NetworkErrorLabel"
onready var connect_container = $"%ConnectContainer"

onready var spectate_status = $"%SpectateStatusLabel"

onready var room_lobby = $"%RoomLobby"
onready var room_title_label = $"%RoomTitleLabel"
onready var room_code_label = $"%RoomCodeLabel"
onready var room_players_label = $"%RoomPlayersLabel"
onready var room_spectators_label = $"%RoomSpectatorsLabel"
onready var room_start_button = $"%RoomStartButton"
onready var leave_room_button = $"%LeaveRoomButton"
onready var room_info_timer = $"%RoomInfoTimer"

onready var room_chat_scroll = $"%RoomChatScroll"
onready var room_chat_history = $"%RoomChatHistory"
onready var room_chat_edit = $"%RoomChatEdit"
onready var room_chat_send_button = $"%RoomChatSendButton"

var replay_challenge_button: Button
var replay_side_overlay: Control
var replay_side_label: Label
var replay_side_p1_button: Button
var replay_side_p2_button: Button
var replay_side_restore_timers: CheckBox
var replay_side_cancel: Button
var name_flash_tween: SceneTreeTween
var incoming_challenge_overlay: Control
var incoming_challenge_label: Label
var incoming_challenge_accept: Button
var incoming_challenge_decline: Button
var pending_replay_match_data = null
var pending_replay_path = ""

var ready_button: Button
var resume_spectate_button: Button
var resume_spectate = false

signal quit_on_rematch()

export var direct_connect = true

const MAX_SPECTATORS = 64
const VERSION_MISMATCH_WARNING = "Mismatched versions. Make sure your game is fully updated, or you have the same mods enabled."

var show_match_list = true
var showing = false
var start_in_progress = false

var show_custom_character_lobbies = true
var show_vanilla_lobbies = true

var match_list = []

var match_list_request_in_flight = false
var _last_match_list_signature = ""

var current_room_code = ""

var room_code_prefix = "Room: "

var lan_room_name = ""
var lan_room_address = ""
var lan_room_port = 0
var pending_lan_room_name = ""

var experimental_mode = false

var _connect_margin_bottom = 0.0
var relay_connect_timeout = 8.0

func _ready():
	# Called every time the node is added to the scene.
	_connect_margin_bottom = $BrowsePanel/ConnectPanel.margin_bottom
	connect_container.connect("resized", self, "_update_panel_heights")
	Network.connect("connection_failed", self, "_on_connection_failed")
	Network.connect("connection_succeeded", self, "_on_connection_success")
	Network.connect("player_list_changed", self, "refresh_lobby")
	if !direct_connect:
		Network.connect("match_list_received", self, "_on_match_list_received")
		Network.connect("player_count_received", self, "_on_player_count_received")
#	Network.connect("game_ended", self, "_on_game_ended")
	Network.connect("game_error", self, "_on_game_error")
#	Network.connect("game_start", self, "_on_game_start")
	join_button.connect("pressed", self, "_on_join_pressed")
	host_button.connect("pressed", self, "_on_host_pressed")
	start_button.connect("pressed", self, "_on_start_pressed")
	spectate_button.connect("pressed", self, "_on_spectate_code_pressed")
	$"%BackButton".connect("pressed", self, "_on_back_button_pressed")
	$"%SteamButton".visible = not (Global.is_mobile_device or Global.winws_detected)
	$"%CrossplayButton".visible = true
	$"%DirectButton".visible = true
	$"%SpectateHeader".visible = !direct_connect
	$"%SteamButton".connect("pressed", self, "_on_steam_button_pressed")
	$"%CrossplayButton".connect("pressed", self, "_on_crossplay_button_pressed")
	$"%DirectButton".connect("pressed", self, "_on_direct_button_pressed")
	_update_nav_tabs()
	if UIManager.is_connected("swiped_back", self, "_on_back_button_pressed"):
		UIManager.disconnect("swiped_back", self, "_on_back_button_pressed")
	UIManager.connect("swiped_back", self, "_on_back_button_pressed")
	if !Global.is_connected("mobile_ui_changed", self, "_on_mobile_ui_changed"):
		Global.connect("mobile_ui_changed", self, "_on_mobile_ui_changed")
	$"%RefreshTimer".connect("timeout", self, "_on_refresh_timer_timeout")
	$"%RefreshButton".connect("pressed", self, "_on_filter_refresh_pressed")
	$"%FilterIncompatibleButton".connect("toggled", self, "_on_filter_changed")
	$"%FilterFullButton".connect("toggled", self, "_on_filter_changed")
	$"%SortButton".connect("item_selected", self, "_on_filter_changed")
	$"%CustomCharOn".connect("toggled", self, "_on_custom_char_on_toggled")
	$"%CustomCharOff".connect("toggled", self, "_on_custom_char_off_toggled")
	$"%CodeSearch".connect("text_entered", self, "_on_code_search_text_entered")
	$"%SearchButton".connect("pressed", self, "_on_filter_search_pressed")
	$"%CodeSearch".placeholder_text = "search by ip" if direct_connect else "search by code"
	$"%CodeSearch".max_length = 21 if direct_connect else 6
	$"%RoomCodeEdit".connect("text_changed", self, "_on_room_code_edit_text_changed")
	$"%IPEdit".connect("text_changed", self, "_on_ip_edit_text_changed")
	Network.connect("spectate_declined", self, "_on_spectate_declined")
	Network.connect("spectator_error", self, "_on_spectator_error")
	Network.connect("received_spectator_match_data", self, "_on_spectate_accepted")
	Network.connect("relay_match_joined", self, "_on_relay_match_joined")
	Network.connect("room_info_received", self, "_on_room_info_received")
	Network.connect("room_closed", self, "_on_room_closed")
	Network.connect("ready_changed", self, "_on_ready_changed")
	Network.connect("match_live_changed", self, "_on_match_live_changed")
	Network.connect("opponent_left", self, "_on_opponent_left")
	Network.connect("room_chat_received", self, "_on_room_chat_received")
	Network.connect("room_chat_history_received", self, "_on_room_chat_history_received")
	Network.connect("relay_replay_challenge_received", self, "_on_relay_replay_challenge_received")
	Network.connect("relay_replay_challenge_declined", self, "_on_relay_replay_challenge_declined")
	Network.connect("relay_replay_challenge_cancelled", self, "_on_relay_replay_challenge_cancelled")
	if direct_connect:
		Network.connect("lan_rooms_changed", self, "_on_lan_rooms_changed")
		Network.connect("multiplayer_stopped", self, "_on_multiplayer_stopped")
	room_start_button.connect("pressed", self, "_on_start_pressed")
	leave_room_button.connect("pressed", self, "_on_leave_room_pressed")
	room_info_timer.connect("timeout", self, "_on_room_info_timer_timeout")
	room_code_label.connect("pressed", self, "_on_room_code_pressed")
	room_chat_edit.connect("text_entered", self, "_on_room_chat_text_entered")
	room_chat_send_button.connect("pressed", self, "_on_room_chat_send_pressed")
	charloader_button.disabled = !ModLoader.active
	charloader_button.pressed = false
	$"%RefreshTimer".wait_time = 2.0
	experimental_mode = "unstable" in Global.VERSION
	if experimental_mode:
		$"%MatchmakingDisabledLabel".show()
	_create_room_controls()
	_create_replay_challenge_ui()

	UIManager.register_menu(self, [
		$"%NavBar", $"%SteamButton", $"%CrossplayButton", $"%DirectButton",
		$"%NameEdit", $"%RoomNameEdit",
		$"%RefreshButton", $"%FilterIncompatibleButton", $"%FilterFullButton", $"%SortButton",
		$"%CustomCharOn", $"%CustomCharOff", $"%CodeSearch", $"%SearchButton",
		$"%ConnectContainer", $"%HostRow", $"%JoinContainer", $"%JoinButtons", $"%HostButton", $"%PublicButton", $"%CharloaderButton", $"%JoinButton", $"%SpectateButton",
		$"%IPEdit", $"%PortEdit", $"%RoomCodeEdit",
		$"%NetworkStartButton", $"%BackButton",
		$"%RoomCodeLabel", $"%RoomStartButton", $"%LeaveRoomButton",
		$"%RoomChatContainer", $"%RoomChatEdit", $"%RoomChatSendButton",
	])

	$"%FilterBar".connect("resized", self, "_on_filter_bar_resized")
	_on_filter_bar_resized()
	_update_panel_heights()
	call_deferred("_update_panel_heights")

func _on_filter_bar_resized():
	var bar = $"%FilterBar"
	bar.rect_position.y = -bar.rect_size.y

func _update_panel_heights():
	var bottom = connect_container.rect_position.y + connect_container.rect_size.y + 2.0
	$BrowsePanel/ConnectPanel.margin_top = min($BrowsePanel/ConnectPanel.margin_top, connect_container.rect_position.y - 6.0)
	$BrowsePanel/ConnectPanel.margin_bottom = max(_connect_margin_bottom, bottom)

func _on_mobile_ui_changed(mobile):
	var bar = $"%FilterBar"
	if !mobile:
		bar.rect_size.y = 18
	_on_filter_bar_resized()
	call_deferred("_update_panel_heights")

func refresh_multiplayer(_index=null):
	item_list.clear()
	$"%ActivePlayers".clear()
	var client = _begin_relay_connect()
	if not is_instance_valid(client):
		_on_relay_connect_failed()
		return
	var deadline = OS.get_ticks_msec() + int(relay_connect_timeout * 1000.0)
	while is_instance_valid(client) and !client.connected and !client._ended and Network.multiplayer_client == client and OS.get_ticks_msec() < deadline:
		yield(get_tree().create_timer(0.1), "timeout")
	if !showing:
		$"%ConnectingLabel".hide()
		return
	if not is_instance_valid(client) or Network.multiplayer_client != client or !client.connected:
		if Network.multiplayer_client == client:
			_on_relay_connect_failed()
		return
	$"%ConnectingLabel".hide()
	show()

func _on_refresh_timer_timeout():
	if !showing:
		$"%RefreshTimer".stop()
		return
	if show_match_list:
		if direct_connect:
			Network.refresh_lan_rooms()
		else:
			refresh_match_list()
	else:
		$"%RefreshTimer".stop()

func get_server_address():
	return "ws://168.235.104.144:52450"

func _on_room_code_edit_text_changed(text):
	if !direct_connect:
		var empty = (text.strip_edges() == "")
		join_button.disabled = empty
		spectate_button.disabled = empty

func _on_ip_edit_text_changed(text):
	if direct_connect:
		join_button.disabled = (text.strip_edges() == "")

func show():
	.show()
	showing = true
	$"%ConnectingLabel".hide()
	$"%RefreshTimer".stop()
	match_list_request_in_flight = false
	_last_match_list_signature = ""
	$"%CodeSearch".clear()
	if direct_connect and Network.lan_room_active:
		_enter_lan_room_view()
		return
	if !direct_connect and Network.relay_room_code != "" and !Network.relay_spectating:
		_enter_room_view(Network.relay_room_code)
		return
	_exit_room_view()
	_restore_browse_ui()
	if name_edit.text.strip_edges() == "":
		var player_data = Global.get_player_data()
		if player_data.has("username"):
			name_edit.text = Global.get_display_name(player_data.username)
	name_edit.show()
	name_edit.editable = true
	join_button.show()
	host_button.show()
	connect_container.show()
	charloader_button.show()
	if !direct_connect:
		$"%PlayerList".hide()
		$"%UserListPanel".hide()
		$"%MatchListPanel".show()
		$"%IPEdit".hide()
		$"%PortEdit".hide()
		$"%RoomCodeEdit".show()
		$"%RoomNameEdit".show()
		$"%SpectateButton".show()
		$"%PublicButton".show()
		show_match_list = true
		$"%DirectConnectWarning".hide()
		$"%NetworkStartButton".hide()
		var client = Network.multiplayer_client
		if client != null and is_instance_valid(client) and client.connected and !Network.direct_connect:
			_finish_relay_browse()
		else:
			client = _begin_relay_connect()
			if not is_instance_valid(client):
				_on_relay_connect_failed()
				return
			var deadline = OS.get_ticks_msec() + int(relay_connect_timeout * 1000.0)
			while is_instance_valid(client) and !client.connected and !client._ended and Network.multiplayer_client == client and OS.get_ticks_msec() < deadline:
				if !showing:
					return
				yield(get_tree().create_timer(0.1), "timeout")
			if !showing:
				return
			if not is_instance_valid(client) or Network.multiplayer_client != client or !client.connected:
				if Network.multiplayer_client == client:
					_on_relay_connect_failed()
				return
			_finish_relay_browse()
	else:
		$"%PlayerList".hide()
		$"%UserListPanel".hide()
		$"%MatchListPanel".show()
		$"%MatchListContainer".show()
		$"%DirectConnectWarning".text = "host on the same Wi-Fi network, or type an IP and port to join. If no rooms appear, allow the game through your firewall."
		$"%DirectConnectWarning".show()
		$"%RoomCodeEdit".hide()
		$"%RoomNameEdit".show()
		$"%SpectateButton".hide()
		$"%PublicButton".hide()
		$"%IPEdit".show()
		$"%PortEdit".show()
		$"%JoinButtons".show()
		$"%JoinButton".show()
		$"%NetworkStartButton".hide()
		$"%ConnectingLabel".hide()
		$"%ActivePlayers".clear()
		$"%BackButton".show()
		_on_ip_edit_text_changed($"%IPEdit".text)
		if Network.multiplayer_active or Network.peer != null:
			Network.stop_multiplayer()
		Network.lan_room_active = false
		Network.start_lan_browsing()
		$"%RefreshTimer".start()
		_refresh_lan_rows(Network.get_lan_rooms())
		connect_container.show()

	name_edit.editable = true
	call_deferred("_update_panel_heights")

func _begin_relay_connect():
	Network.stop_multiplayer()
	Network.setup_relay_multiplayer(get_server_address())
	host_button.disabled = true
	join_button.disabled = true
	$"%ConnectingLabel".show()
	return Network.multiplayer_client

func _on_relay_connect_failed():
	$"%ConnectingLabel".hide()
	host_button.disabled = false
	join_button.disabled = false
	_on_room_code_edit_text_changed($"%RoomCodeEdit".text)
	Network.stop_multiplayer()
	_set_error("Connection failed.")

func _relay_client_connected() -> bool:
	return !Network.direct_connect and Network.multiplayer_client != null and is_instance_valid(Network.multiplayer_client) and Network.multiplayer_client.connected

func _reconnect_relay():
	host_button.disabled = true
	join_button.disabled = true
	yield(get_tree(), "idle_frame")
	if !showing:
		return false
	var client = _begin_relay_connect()
	if not is_instance_valid(client):
		_on_relay_connect_failed()
		return false
	var deadline = OS.get_ticks_msec() + int(relay_connect_timeout * 1000.0)
	while is_instance_valid(client) and !client.connected and !client._ended and Network.multiplayer_client == client and OS.get_ticks_msec() < deadline:
		if !showing:
			return false
		yield(get_tree().create_timer(0.1), "timeout")
	if !showing:
		return false
	if not is_instance_valid(client) or Network.multiplayer_client != client or !client.connected:
		if Network.multiplayer_client == client:
			_on_relay_connect_failed()
		return false
	$"%ConnectingLabel".hide()
	host_button.disabled = false
	join_button.disabled = false
	_on_room_code_edit_text_changed($"%RoomCodeEdit".text)
	return true

func _finish_relay_browse():
	$"%ConnectingLabel".hide()
	$"%RefreshTimer".start()
	host_button.disabled = false
	_on_room_code_edit_text_changed($"%RoomCodeEdit".text)
	if !experimental_mode:
		refresh_match_list()
	$"%PublicButton".pressed = true
	if experimental_mode:
		$"%PublicButton".pressed = false
		$"%PublicButton".disabled = true
	call_deferred("_update_panel_heights")

func refresh_match_list():
	if match_list_request_in_flight:
		return
	match_list_request_in_flight = true
	Network.request_match_list()
	Network.request_player_count()

func _set_error(text):
	var mismatch = _is_version_mismatch_message(text)
	$"%WrongVersionScreen".visible = mismatch
	if mismatch:
		$"%WrongVersionLabel".text = str(text)
	error_label.text = "" if mismatch else text
	error_label.visible = not mismatch and text != ""

func _on_wrong_version_back_pressed():
	$"%WrongVersionScreen".hide()

func _flash_invalid_name():
	_set_error("Invalid username!")
	if name_flash_tween != null and name_flash_tween.is_valid():
		name_flash_tween.kill()
	name_flash_tween = create_tween()
	for _i in 3:
		name_flash_tween.tween_property(name_edit, "modulate", Color(1, 0, 0), 0.0)
		name_flash_tween.tween_interval(0.12)
		name_flash_tween.tween_property(name_edit, "modulate", Color(1, 1, 1), 0.0)
		name_flash_tween.tween_interval(0.12)

func _on_host_pressed():
	if name_edit.text == "":
		_flash_invalid_name()
		return
	if !direct_connect and (Network.relay_host_pending or Network.relay_room_code != ""):
		return
	if !direct_connect and !_relay_client_connected():
		if not yield(_reconnect_relay(), "completed"):
			return

	start_button.show()
	start_button.disabled = true
	_set_error("")
	if !direct_connect:
		connect_container.hide()
	name_edit.editable = false
	name_edit.hide()
	join_button.hide()
	host_button.hide()
	charloader_button.hide()
	$"%RoomCodeEdit".hide()
	$"%RoomNameEdit".hide()
	$"%FilterBar".hide()
	var player_name = ProfanityFilter.filter(name_edit.text)
	if direct_connect:
		var port_text = port_edit.text.strip_edges()
		if !port_text.is_valid_integer():
			port_text = "52450"
		var port = int(port_text)
		if port <= 0 or port > 65535:
			port = 52450
		lan_room_name = ProfanityFilter.filter($"%RoomNameEdit".text.strip_edges())
		if lan_room_name == "":
			lan_room_name = player_name + "'s room"
		lan_room_address = Network.get_local_lan_address()
		lan_room_port = port
		Network.charloader_enabled = charloader_button.pressed and ModLoader.active
		var host_err = Network.host_game_direct(player_name, str(port))
		if host_err != OK:
			_return_to_lobby_browse()
			return
		Network.start_lan_hosting(lan_room_name, lan_room_address, lan_room_port, 1)
		_enter_lan_room_view()
	else:
		var room_name = ProfanityFilter.filter($"%RoomNameEdit".text.strip_edges())
		Network.charloader_enabled = charloader_button.pressed and ModLoader.active
		Network.setup_network_ids(player_name)
		Network.host_game_relay(player_name, $"%PublicButton".pressed, room_name)
		var room_code = yield(Network, "match_code_received")
		if Network.relay_room_code != "":
			room_code = Network.relay_room_code
		_enter_room_view(str(room_code).to_upper())
	show_match_list = false
	start_button.hide()
	start_button.disabled = true
	refresh_lobby()
	save_username()

func _on_join_pressed():
	if name_edit.text == "":
		_flash_invalid_name()
		return
	if !direct_connect and (Network.relay_join_pending or Network.relay_room_code != ""):
		return
	if !direct_connect and !_relay_client_connected():
		if not yield(_reconnect_relay(), "completed"):
			return
	_set_error("")
	host_button.disabled = true
	join_button.disabled = true
#	name_edit.editable = false
	name_edit.hide()
	$"%RoomNameEdit".hide()
	charloader_button.hide()
	var player_name = ProfanityFilter.filter(name_edit.text)
	if direct_connect:
		var ip = ip_edit.text.strip_edges()
		var port_text = port_edit.text.strip_edges()
		if not ip.is_valid_ip_address():
			_set_error("Invalid IP address!")
			host_button.disabled = false
			join_button.disabled = false
			name_edit.show()
			$"%RoomNameEdit".show()
			charloader_button.show()
			return
		if !port_text.is_valid_integer() or int(port_text) <= 0 or int(port_text) > 65535:
			_set_error("Invalid port!")
			host_button.disabled = false
			join_button.disabled = false
			name_edit.show()
			$"%RoomNameEdit".show()
			charloader_button.show()
			return
		var lan_entry = _match_entry_for_code("%s:%d" % [ip, int(port_text)])
		if lan_entry != null and !_versions_match(str(lan_entry.get("version", ""))):
			_set_error(VERSION_MISMATCH_WARNING)
			host_button.disabled = false
			join_button.disabled = false
			name_edit.show()
			$"%RoomNameEdit".show()
			charloader_button.show()
			return
		var join_err = Network.join_game_direct(ip, port_text, player_name)
		if join_err != OK:
			_return_to_lobby_browse()
			return
		Network.lan_room_active = true
		Network.lan_room_name = pending_lan_room_name
		pending_lan_room_name = ""
		Network.lan_room_address = ip
		Network.lan_room_port = int(port_text)
		_enter_lan_room_view()
	else:
		var code = $"%RoomCodeEdit".text.strip_edges().to_upper()
		var relay_entry = _match_entry_for_code(code)
		if relay_entry != null and !_versions_match(str(relay_entry.get("version", ""))):
			_set_error(VERSION_MISMATCH_WARNING)
			host_button.disabled = false
			join_button.disabled = false
			name_edit.show()
			$"%RoomNameEdit".show()
			charloader_button.show()
			return
		Network.setup_network_ids(player_name)
		current_room_code = code
		Network.join_game_relay(player_name, code)
	show_match_list = false
	$"%MatchListContainer".hide()
	$"%FilterBar".hide()
	save_username()

func save_username():
	if name_edit.text.strip_edges() == "":
		name_edit.text = "username"
	var chosen = ProfanityFilter.filter(name_edit.text.strip_edges())
	Global.custom_name = chosen
	Global.save_player_data({"username": chosen})

func hide():
	showing = false
	$"%RefreshTimer".stop()
	room_info_timer.stop()
	$"%ConnectingLabel".hide()
	$"%WrongVersionScreen".hide()
	_hide_replay_challenge_ui()
	if is_instance_valid(ready_button):
		ready_button.hide()
	if is_instance_valid(resume_spectate_button):
		resume_spectate_button.hide()
	if is_instance_valid(room_lobby):
		room_lobby.hide()
	if direct_connect:
		Network.stop_lan_browsing()
	.hide()

func leave_lobby():
	showing = false
	$"%RefreshTimer".stop()
	room_info_timer.stop()
	if direct_connect:
		Network.stop_lan_browsing()
		Network.stop_lan_hosting()
		Network.lan_room_active = false
		if Network.multiplayer_active or Network.peer != null:
			Network.stop_multiplayer()
	else:
		if Network.relay_replay_challenge_pending:
			Network.decline_relay_replay_challenge()
		else:
			Network.cancel_relay_replay_challenge()
		if Network.relay_spectating or Network.relay_spectate_pending:
			Network.end_spectate()
		elif current_room_code != "" or Network.relay_room_code != "":
			Network.leave_match()
		Network.cancel_spectate_request()
		Network.clear_relay_room_state()
		if Network.multiplayer_active or Network.multiplayer_client != null:
			Network.stop_multiplayer()
	_reset_lobby_session()
	hide()

func _reset_lobby_session():
	resume_spectate = false
	current_room_code = ""
	room_code_prefix = "Room: "
	pending_lan_room_name = ""
	match_list = []
	match_list_request_in_flight = false
	_last_match_list_signature = ""
	room_info_timer.stop()
	_hide_replay_challenge_ui()
	if is_instance_valid(ready_button):
		ready_button.hide()
	if is_instance_valid(resume_spectate_button):
		resume_spectate_button.hide()
	if is_instance_valid(room_lobby):
		room_lobby.hide()
	show_match_list = true

func _exit_room_view():
	resume_spectate = false
	current_room_code = ""
	room_code_prefix = "Room: "
	pending_lan_room_name = ""
	room_info_timer.stop()
	_hide_replay_challenge_ui()
	if is_instance_valid(ready_button):
		ready_button.hide()
	if is_instance_valid(resume_spectate_button):
		resume_spectate_button.hide()
	if is_instance_valid(room_lobby):
		room_lobby.hide()

func _enter_room_view(code, spectating=false):
	resume_spectate = false
	code = str(code).strip_edges().to_upper()
	current_room_code = code
	$"%ConnectingLabel".hide()
	_hide_browse_ui()
	$"%RefreshTimer".stop()
	$"%MatchListContainer".hide()
	$"%PlayerList".hide()
	$"%RoomCodeEdit".hide()
	$"%RoomNameEdit".hide()
	connect_container.hide()
	host_button.hide()
	join_button.hide()
	name_edit.editable = false
	room_title_label.text = "Spectating" if spectating else "Waiting Room"
	room_players_label.text = "Players\n  (waiting for players)"
	room_spectators_label.text = "Spectators\n  (none)"
	if spectating:
		room_code_label.text = "Room: " + code
		room_code_label.show()
		room_start_button.hide()
		leave_room_button.show()
		spectate_status.text = "Requesting to spectate..."
		spectate_status.show()
	else:
		room_code_label.text = "Room: " + code
		room_code_label.show()
		room_start_button.disabled = true
		room_start_button.show()
		leave_room_button.show()
		spectate_status.hide()
	room_lobby.show()
	replay_challenge_button.hide()
	if is_instance_valid(ready_button):
		ready_button.hide()
	if is_instance_valid(resume_spectate_button):
		resume_spectate_button.hide()
	$"%NetworkStartButton".hide()
	$"%BackButton".hide()
	if is_instance_valid(room_chat_history):
		_render_room_chat_history(Network.relay_room_chat_history)
		if is_instance_valid(room_chat_edit):
			room_chat_edit.clear()
	Network.request_room_info(code)
	room_info_timer.start()
	if !spectating:
		Network.set_ready(true)
		Network.request_ready_state()

func _enter_lan_room_view():
	show_match_list = false
	Network.stop_lan_browsing()
	match_list = []
	_last_match_list_signature = ""
	var rows = $"%MatchListContainer"
	for child in rows.get_children():
		child.queue_free()
	$"%RefreshTimer".stop()
	$"%MatchListPanel".hide()
	$"%MatchListContainer".hide()
	$"%FilterBar".hide()
	$"%PlayerList".hide()
	$"%UserListPanel".hide()
	$"%RoomCodeEdit".hide()
	$"%RoomNameEdit".hide()
	$"%IPEdit".hide()
	$"%PortEdit".hide()
	$"%JoinButtons".hide()
	$"%SpectateButton".hide()
	$"%LobbyLabel".hide()
	$"%DirectConnectWarning".hide()
	$"%ConnectingLabel".hide()
	$"%NetworkStartButton".hide()
	$"%BackButton".hide()
	connect_container.hide()
	host_button.hide()
	join_button.hide()
	name_edit.hide()
	name_edit.editable = false
	current_room_code = "%s:%d" % [Network.lan_room_address, Network.lan_room_port]
	room_code_prefix = "Address: "
	room_title_label.text = Network.lan_room_name if Network.lan_room_name != "" else "LAN Room"
	room_code_label.text = room_code_prefix + current_room_code
	room_code_label.show()
	room_players_label.text = "Players\n  (waiting for players)"
	room_spectators_label.text = "Spectators\n  (not available on LAN)"
	room_start_button.disabled = true
	room_start_button.show()
	leave_room_button.show()
	spectate_status.hide()
	room_lobby.show()
	replay_challenge_button.hide()
	if is_instance_valid(ready_button):
		ready_button.hide()
	if is_instance_valid(resume_spectate_button):
		resume_spectate_button.hide()
	if is_instance_valid(room_chat_history):
		_render_room_chat_history(Network.relay_room_chat_history)
	if is_instance_valid(room_chat_edit):
		room_chat_edit.clear()
	_update_lan_room_info()
	Network.set_ready(true)

func _lan_player_names():
	var names = []
	for id in Network.players.keys():
		names.append(str(Network.players[id]))
	names.sort()
	return names

func _ready_count_lan():
	var count = 0
	for id in Network.players:
		if bool(Network.lan_ready.get(id, false)):
			count += 1
	return count

func _lan_both_ready():
	if Network.players.size() < 2:
		return false
	for id in Network.players:
		if !bool(Network.lan_ready.get(id, false)):
			return false
	return true

func _update_lan_room_info():
	if !direct_connect or !is_instance_valid(room_lobby) or !room_lobby.visible:
		return
	var names = _lan_player_names()
	room_players_label.text = _format_players(names)
	var both_ready = _lan_both_ready()
	if is_instance_valid(ready_button):
		ready_button.visible = names.size() >= 1
		ready_button.disabled = false
		ready_button.set_pressed_no_signal(bool(Network.lan_ready.get(Network.get_self_id(), false)))
		ready_button.text = "ready (%d/%d)" % [_ready_count_lan(), max(2, names.size())]
	if is_instance_valid(resume_spectate_button):
		resume_spectate_button.hide()
	if Network.is_host():
		room_start_button.disabled = names.size() < 2 or !both_ready
		Network.update_lan_hosting_players(names.size())
	else:
		room_start_button.disabled = true
	if is_instance_valid(replay_challenge_button):
		replay_challenge_button.visible = names.size() >= 2 and both_ready and !is_instance_valid(Network.game) and !Network.relay_spectating

func _on_lan_rooms_changed(rooms):
	if !showing or !direct_connect or !show_match_list:
		return
	_refresh_lan_rows(rooms)

func _refresh_lan_rows(rooms):
	if !is_instance_valid($"%MatchListContainer"):
		return
	var list = []
	for room in rooms:
		if !(room is Dictionary):
			continue
		var ip = str(room.get("ip", ""))
		var port = int(room.get("port", 0))
		if ip == "" or port <= 0:
			continue
		var room_name = str(room.get("name", ""))
		if room_name == "":
			room_name = str(room.get("host", "")) + "'s room"
		list.append({
			"code": "%s:%d" % [ip, port],
			"ip": ip,
			"port": port,
			"name": room_name,
			"host": str(room.get("host", "")),
			"started": int(room.get("players", 1)) >= 2,
			"players": int(room.get("players", 1)),
			"max_players": 2,
			"version": str(room.get("version", "")),
			"charloader_enabled": bool(room.get("charloader_enabled", false)),
			"spectators": 0,
		})
	match_list = []
	for room in list:
		if room is Dictionary:
			match_list.append(_normalize_match_entry(room))
	_populate_match_rows(match_list)

func _on_room_code_pressed():
	if current_room_code == "":
		return
	var base = room_code_prefix + current_room_code
	OS.clipboard = current_room_code
	room_code_label.text = base + "  (copied!)"
	yield(get_tree().create_timer(1.0), "timeout")
	if is_instance_valid(room_code_label) and current_room_code != "":
		room_code_label.text = base

func _on_room_chat_text_entered(text):
	_submit_room_chat(text)

func _on_room_chat_send_pressed():
	_submit_room_chat(room_chat_edit.text)

func _submit_room_chat(text):
	if text.strip_edges() == "":
		return
	Network.send_room_chat(text)
	room_chat_edit.clear()

func _on_room_chat_received(sender_name, message):
	if !showing:
		return
	_render_room_chat(sender_name, message)
	_scroll_room_chat_to_bottom()

func _on_room_chat_history_received(history):
	if !showing or !is_instance_valid(room_chat_history):
		return
	_render_room_chat_history(history)
	_scroll_room_chat_to_bottom()

func _render_room_chat_history(history):
	if !is_instance_valid(room_chat_history):
		return
	room_chat_history.clear()
	if !(history is Array):
		return
	for entry in history:
		if entry is Dictionary:
			_render_room_chat(entry.get("name", ""), entry.get("message", ""), entry.get("color", ""))

func _render_room_chat(sender_name, message, color=""):
	if !is_instance_valid(room_chat_history):
		return
	if color == "":
		color = Network.name_color_for(str(sender_name))
	var safe_color = ProfanityFilter.sanitize_color_hex(str(color), "ffffff")
	var safe_name = ProfanityFilter.display_text(sender_name)
	var safe_message = ProfanityFilter.display_text(message)
	var text = "<[color=#%s]%s[/color]> %s" % [safe_color, safe_name, safe_message]
	room_chat_history.append_bbcode(text + "\n")

func _scroll_room_chat_to_bottom():
	yield(get_tree(), "idle_frame")
	yield(get_tree(), "idle_frame")
	if is_instance_valid(room_chat_scroll):
		room_chat_scroll.scroll_vertical = 10000000000000000

func _create_room_controls():
	var column = $"%RoomStartButton".get_parent()
	var row = HBoxContainer.new()
	row.name = "RoomRoleRow"
	row.add_constant_override("separation", 4)
	column.add_child(row)
	column.move_child(row, $"%RoomStartButton".get_index())

	ready_button = Button.new()
	ready_button.rect_min_size.y = 24
	ready_button.toggle_mode = true
	ready_button.text = "ready"
	ready_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ready_button.connect("toggled", self, "_on_ready_toggled")
	row.add_child(ready_button)

	resume_spectate_button = Button.new()
	resume_spectate_button.rect_min_size.y = 24
	resume_spectate_button.text = "watch"
	resume_spectate_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	resume_spectate_button.connect("pressed", self, "_on_resume_spectate_pressed")
	row.add_child(resume_spectate_button)

	ready_button.hide()
	resume_spectate_button.hide()
	UIManager.register_menu(self, [ready_button, resume_spectate_button])

func _on_ready_toggled(pressed):
	if !showing:
		return
	Network.set_ready(pressed)

func _on_ready_changed():
	if !showing:
		return
	if direct_connect:
		_update_lan_room_info()
	elif is_instance_valid(room_lobby) and room_lobby.visible and Network.relay_room_info is Dictionary:
		_update_room_role_ui(Network.relay_room_info)

func _on_match_live_changed(live):
	if direct_connect or !showing:
		return
	if is_instance_valid(room_lobby) and room_lobby.visible:
		if live and !Network.relay_spectating and !Network.relay_spectate_pending and current_room_code != "":
			Network.request_spectate(current_room_code)
		elif Network.relay_room_info is Dictionary:
			_update_room_role_ui(Network.relay_room_info)

func _on_resume_spectate_pressed():
	if direct_connect or current_room_code == "" or Network.relay_spectating:
		return
	_set_error("")
	resume_spectate_button.disabled = true
	resume_spectate = true
	Network.request_spectate(current_room_code)

func _relay_is_fighter() -> bool:
	var info = Network.relay_room_info
	if !(info is Dictionary):
		return false
	return bool(info.get("you_are_player", false))

func _update_room_role_ui(info):
	if direct_connect or !is_instance_valid(ready_button):
		return
	var players = info.get("players", [])
	var is_fighter = bool(info.get("you_are_player", false))
	var is_spectator = bool(info.get("you_are_spectator", false))
	var both_ready = is_fighter and Network.relay_opponent_id() != 0 and Network.relay_ready and Network.peer_ready
	var ready_count = (1 if Network.relay_ready else 0) + (1 if Network.peer_ready else 0)

	ready_button.visible = is_fighter
	ready_button.set_pressed_no_signal(Network.relay_ready)
	ready_button.disabled = false
	ready_button.text = "ready (%d/2)" % ready_count
	resume_spectate_button.visible = is_spectator and Network.match_live and !Network.relay_spectating
	resume_spectate_button.disabled = false

	room_start_button.visible = is_fighter
	if Network.is_host():
		room_start_button.disabled = players.size() < 2 or !both_ready
	else:
		room_start_button.disabled = true

	if is_instance_valid(replay_challenge_button):
		replay_challenge_button.visible = _relay_can_challenge()

func _create_replay_challenge_ui():
	replay_challenge_button = Button.new()
	replay_challenge_button.rect_min_size.y = 24
	replay_challenge_button.text = "Replay Challenge (WIP)"
	replay_challenge_button.connect("pressed", self, "_on_replay_challenge_pressed")
	var buttons_column = $"%RoomStartButton".get_parent()
	buttons_column.add_child(replay_challenge_button)
	buttons_column.move_child(replay_challenge_button, $"%RoomStartButton".get_index())
	replay_challenge_button.hide()

	var side_parts = _create_dialog_overlay("ReplayChallengeSidePicker")
	replay_side_overlay = side_parts[0]
	var side_box = side_parts[1]
	replay_side_label = Label.new()
	replay_side_label.align = Label.ALIGN_CENTER
	side_box.add_child(replay_side_label)
	var side_buttons = HBoxContainer.new()
	side_buttons.alignment = BoxContainer.ALIGN_CENTER
	side_box.add_child(side_buttons)
	replay_side_p1_button = Button.new()
	replay_side_p1_button.connect("pressed", self, "_on_replay_side_picked", [1])
	side_buttons.add_child(replay_side_p1_button)
	replay_side_p2_button = Button.new()
	replay_side_p2_button.connect("pressed", self, "_on_replay_side_picked", [2])
	side_buttons.add_child(replay_side_p2_button)
	replay_side_restore_timers = CheckBox.new()
	replay_side_restore_timers.text = "restore timers"
	side_box.add_child(replay_side_restore_timers)
	replay_side_cancel = Button.new()
	replay_side_cancel.text = "cancel"
	replay_side_cancel.connect("pressed", self, "_on_replay_side_cancelled")
	side_box.add_child(replay_side_cancel)

	var incoming_parts = _create_dialog_overlay("ReplayChallengeIncoming")
	incoming_challenge_overlay = incoming_parts[0]
	var incoming_box = incoming_parts[1]
	incoming_challenge_label = Label.new()
	incoming_challenge_label.align = Label.ALIGN_CENTER
	incoming_challenge_label.autowrap = true
	incoming_challenge_label.rect_min_size = Vector2(320, 0)
	incoming_box.add_child(incoming_challenge_label)
	var incoming_buttons = HBoxContainer.new()
	incoming_buttons.alignment = BoxContainer.ALIGN_CENTER
	incoming_box.add_child(incoming_buttons)
	incoming_challenge_accept = Button.new()
	incoming_challenge_accept.text = "accept"
	incoming_challenge_accept.connect("pressed", self, "_on_incoming_challenge_accept")
	incoming_buttons.add_child(incoming_challenge_accept)
	incoming_challenge_decline = Button.new()
	incoming_challenge_decline.text = "decline"
	incoming_challenge_decline.connect("pressed", self, "_on_incoming_challenge_decline")
	incoming_buttons.add_child(incoming_challenge_decline)

	UIManager.register_menu(self, [
		replay_challenge_button,
		replay_side_p1_button, replay_side_p2_button, replay_side_restore_timers, replay_side_cancel,
		incoming_challenge_accept, incoming_challenge_decline,
	])

func _create_dialog_overlay(node_name):
	var overlay = ColorRect.new()
	overlay.name = node_name
	overlay.color = Color(0, 0, 0, 0.65)
	overlay.anchor_right = 1.0
	overlay.anchor_bottom = 1.0
	overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	overlay.hide()
	add_child(overlay)
	var center = CenterContainer.new()
	center.anchor_right = 1.0
	center.anchor_bottom = 1.0
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	overlay.add_child(center)
	var panel = PanelContainer.new()
	center.add_child(panel)
	var margin = MarginContainer.new()
	margin.add_constant_override("margin_left", 16)
	margin.add_constant_override("margin_top", 12)
	margin.add_constant_override("margin_right", 16)
	margin.add_constant_override("margin_bottom", 12)
	panel.add_child(margin)
	var box = VBoxContainer.new()
	box.rect_min_size = Vector2(320, 0)
	box.add_constant_override("separation", 8)
	margin.add_child(box)
	return [overlay, box]

func _relay_opponent_name() -> String:
	for id in Network.players:
		if id != Network.get_self_id():
			return str(Network.players[id])
	return ""

func _relay_can_challenge() -> bool:
	if Network.steam:
		return false
	if !showing or current_room_code == "":
		return false
	if Network.relay_spectating or is_instance_valid(Network.game):
		return false
	if direct_connect:
		return Network.players.size() >= 2 and _lan_both_ready()
	if !_relay_is_fighter():
		return false
	return Network.relay_opponent_id() != 0 and Network.relay_ready and Network.peer_ready

func _on_replay_challenge_pressed():
	if !_relay_can_challenge():
		return
	var ui_layer = get_parent()
	if !ui_layer.is_connected("replay_picked_for_challenge", self, "_on_replay_picked_for_challenge"):
		ui_layer.connect("replay_picked_for_challenge", self, "_on_replay_picked_for_challenge")
	ui_layer.open_replay_picker_for_challenge(_relay_opponent_name())

func _on_replay_picked_for_challenge(match_data, path):
	if Network.steam:
		return
	if !(match_data is Dictionary) or !_relay_can_challenge():
		return
	pending_replay_match_data = match_data
	pending_replay_path = path
	_show_replay_side_picker()

func _show_replay_side_picker():
	var p1_name = "P1"
	var p2_name = "P2"
	if pending_replay_match_data and pending_replay_match_data.get("selected_characters") is Dictionary:
		var sc = pending_replay_match_data.selected_characters
		if sc.get(1) is Dictionary and sc[1].has("name"):
			p1_name = Global.character_display_name(sc[1]["name"])
		if sc.get(2) is Dictionary and sc[2].has("name"):
			p2_name = Global.character_display_name(sc[2]["name"])
	replay_side_label.text = "Pick your side\n%s vs %s" % [p1_name, p2_name]
	replay_side_p1_button.text = "P1 (" + p1_name + ")"
	replay_side_p2_button.text = "P2 (" + p2_name + ")"
	var has_timer = false
	if pending_replay_match_data:
		var mode = pending_replay_match_data.get("timer_mode", null)
		if mode == null:
			has_timer = pending_replay_match_data.get("chess_timer", false)
		else:
			has_timer = mode != "none"
	var has_timer_state = has_timer and pending_replay_match_data.has("chess_timer_state")
	replay_side_restore_timers.visible = has_timer_state
	replay_side_restore_timers.pressed = has_timer_state
	replay_side_overlay.show()

func _on_replay_side_picked(side):
	if pending_replay_match_data == null:
		return
	pending_replay_match_data["restore_timers"] = replay_side_restore_timers.visible and replay_side_restore_timers.pressed
	Network.send_relay_replay_challenge(pending_replay_match_data, side)
	_clear_pending_replay()
	replay_side_overlay.hide()

func _on_replay_side_cancelled():
	_clear_pending_replay()
	replay_side_overlay.hide()

func _clear_pending_replay():
	pending_replay_match_data = null
	pending_replay_path = ""

func _on_relay_replay_challenge_received(challenger_name, replay_data, challenger_side):
	if !showing or direct_connect:
		return
	var p1_name = "P1"
	var p2_name = "P2"
	if replay_data.get("selected_characters") is Dictionary:
		var sc = replay_data.selected_characters
		if sc.get(1) is Dictionary and sc[1].has("name"):
			p1_name = Global.character_display_name(sc[1]["name"])
		if sc.get(2) is Dictionary and sc[2].has("name"):
			p2_name = Global.character_display_name(sc[2]["name"])
	var their_char = p1_name if challenger_side == 1 else p2_name
	var your_side = 2 if challenger_side == 1 else 1
	var your_char = p2_name if challenger_side == 1 else p1_name
	incoming_challenge_label.text = "%s wants to replay-challenge you.\n%s vs %s\nThey'd play P%d (%s) — you'd play P%d (%s)." % [challenger_name, p1_name, p2_name, challenger_side, their_char, your_side, your_char]
	incoming_challenge_accept.show()
	incoming_challenge_decline.text = "decline"
	incoming_challenge_overlay.show()
	if visible:
		$ChallengeSound.play()

func _on_incoming_challenge_accept():
	Network.accept_relay_replay_challenge()
	incoming_challenge_overlay.hide()

func _on_incoming_challenge_decline():
	if Network.relay_replay_challenge_pending:
		Network.decline_relay_replay_challenge()
	incoming_challenge_overlay.hide()

func _on_relay_replay_challenge_declined(reason, detail):
	if !showing or direct_connect:
		return
	var msg = "Replay challenge declined."
	if reason == "missing_mods":
		var missing = []
		if detail is Array:
			for n in detail:
				missing.append(str(n))
		msg = "Opponent is missing required mods:\n%s" % ", ".join(missing)
	elif reason == "version":
		msg = "Opponent is on a different game version (%s)." % str(detail)
	elif reason == "busy":
		msg = "Opponent is busy right now."
	incoming_challenge_label.text = msg
	incoming_challenge_accept.hide()
	incoming_challenge_decline.text = "ok"
	incoming_challenge_overlay.show()

func _on_relay_replay_challenge_cancelled():
	if !showing or direct_connect:
		return
	incoming_challenge_overlay.hide()

func _hide_replay_challenge_ui():
	if is_instance_valid(replay_challenge_button):
		replay_challenge_button.hide()
	if is_instance_valid(replay_side_overlay):
		replay_side_overlay.hide()
	if is_instance_valid(incoming_challenge_overlay):
		incoming_challenge_overlay.hide()
	_clear_pending_replay()

func _hide_browse_ui():
	name_edit.hide()
	$"%LobbyLabel".hide()
	$"%FilterBar".hide()
	$"%MatchListPanel".hide()
	$"%UserListPanel".hide()
	if has_node("%NavBar"):
		$"%NavBar".hide()

func _restore_browse_ui():
	$"%FilterBar".show()
	if has_node("%NavBar"):
		$"%NavBar".show()
	if !direct_connect:
		$"%MatchListPanel".show()

func _on_relay_match_joined():
	if direct_connect:
		return
	if !showing:
		Network.leave_match()
		return
	var code = Network.relay_room_code if Network.relay_room_code != "" else current_room_code
	if str(code) != "":
		_enter_room_view(code)

func _on_leave_room_pressed():
	if direct_connect:
		Network.stop_lan_hosting()
		Network.lan_room_active = false
		if Network.multiplayer_active or Network.peer != null:
			Network.stop_multiplayer()
		else:
			_return_to_lobby_browse()
		return
	if Network.relay_replay_challenge_pending:
		Network.decline_relay_replay_challenge()
	else:
		Network.cancel_relay_replay_challenge()
	if Network.relay_spectating or Network.relay_spectate_pending:
		Network.end_spectate()
	else:
		Network.leave_match()
	Network.clear_relay_room_state()
	_return_to_lobby_browse()

func _on_opponent_left(_username, _reason):
	if !showing:
		return
	if !direct_connect:
		if Network.relay_replay_challenge_pending:
			Network.decline_relay_replay_challenge()
		else:
			Network.cancel_relay_replay_challenge()
	_hide_replay_challenge_ui()
	if is_instance_valid(room_lobby) and room_lobby.visible:
		replay_challenge_button.hide()
		if direct_connect:
			if Network.is_host():
				_update_lan_room_info()
			else:
				Network.lan_room_active = false
				Network.stop_multiplayer()
				if is_instance_valid(room_lobby) and room_lobby.visible:
					_return_to_lobby_browse()
			return
		if Network.is_host():
			Network.request_room_info(current_room_code)
			return
		Network.leave_match()
		Network.clear_relay_room_state()
		_return_to_lobby_browse()
		return
	var css = get_parent().get_node_or_null("%CharacterSelect") if get_parent() != null else null
	if css != null and css.visible:
		css.reset()
		Global.return_to_multiplayer = true
		Global.return_to_multiplayer_direct = direct_connect
		Network.stop_multiplayer()
		Global.reload()

func _on_room_closed(_reason, player_name):
	if !showing:
		return
	_hide_replay_challenge_ui()
	Network.clear_relay_room_state()
	if is_instance_valid(room_lobby) and room_lobby.visible:
		_return_to_lobby_browse()
		if player_name != "":
			_set_error("The room was closed by " + str(player_name) + ".")

func _on_multiplayer_stopped():
	if !showing or !direct_connect:
		return
	if is_instance_valid(room_lobby) and room_lobby.visible:
		_return_to_lobby_browse()

func _return_to_lobby_browse():
	Network.cancel_spectate_request()
	$"%ConnectingLabel".hide()
	resume_spectate = false
	current_room_code = ""
	room_code_prefix = "Room: "
	pending_lan_room_name = ""
	match_list = []
	for child in $"%MatchListContainer".get_children():
		child.queue_free()
	$"%CodeSearch".clear()
	if direct_connect:
		Network.stop_lan_hosting()
		Network.lan_room_active = false
	else:
		Network.clear_relay_room_state()
	room_info_timer.stop()
	_hide_replay_challenge_ui()
	if is_instance_valid(ready_button):
		ready_button.hide()
	if is_instance_valid(resume_spectate_button):
		resume_spectate_button.hide()
	if is_instance_valid(room_lobby):
		room_lobby.hide()
	show_match_list = true
	match_list_request_in_flight = false
	_last_match_list_signature = ""
	name_edit.editable = true
	name_edit.show()
	join_button.show()
	host_button.show()
	host_button.disabled = false
	connect_container.show()
	charloader_button.show()
	if direct_connect:
		$"%MatchListPanel".show()
		$"%MatchListContainer".show()
		$"%RoomNameEdit".show()
		$"%IPEdit".show()
		$"%PortEdit".show()
		$"%JoinButtons".show()
		$"%JoinButton".show()
		$"%NetworkStartButton".hide()
		$"%BackButton".show()
		$"%DirectConnectWarning".show()
		join_button.disabled = false
		host_button.disabled = false
		_on_ip_edit_text_changed($"%IPEdit".text)
		Network.start_lan_browsing()
		$"%RefreshTimer".start()
		_refresh_lan_rows(Network.get_lan_rooms())
	else:
		$"%RoomNameEdit".show()
		$"%BackButton".show()
		$"%PlayerList".hide()
		$"%UserListPanel".hide()
		$"%MatchListPanel".show()
		$"%MatchListContainer".show()
		if !experimental_mode:
			$"%PublicButton".show()
		$"%SpectateButton".show()
		$"%RoomCodeEdit".show()
		_on_room_code_edit_text_changed($"%RoomCodeEdit".text)
		$"%RefreshTimer".start()
		refresh_match_list()
	_restore_browse_ui()
	call_deferred("_update_panel_heights")

func _on_spectator_error(message):
	if !showing:
		return
	_return_to_lobby_browse()
	_set_error(message)

func _on_spectate_declined(reason=""):
	if !showing:
		return
	if resume_spectate and is_instance_valid(room_lobby) and room_lobby.visible and current_room_code != "":
		if reason == "not_in_game":
			_set_error("That match hasn't started yet.")
		elif reason == "finished":
			_set_error("That match has already ended.")
		else:
			_set_error("Could not spectate that match.")
		if is_instance_valid(resume_spectate_button):
			resume_spectate_button.disabled = false
		Network.request_room_info(current_room_code)
		return
	resume_spectate = false
	_return_to_lobby_browse()

func _on_room_info_timer_timeout():
	if !showing:
		return
	if current_room_code != "":
		Network.request_room_info(current_room_code)

func _on_room_info_received(info):
	if !showing:
		return
	if !(info is Dictionary):
		return
	var info_code = str(info.get("code", "")).strip_edges().to_upper()
	if info_code != current_room_code:
		return
	if !info.get("exists", false):
		if is_instance_valid(room_lobby) and room_lobby.visible and current_room_code != "":
			_return_to_lobby_browse()
		return
	var players = info.get("players", [])
	var spectators = info.get("spectators", [])
	if is_instance_valid(room_lobby) and room_lobby.visible:
		var room_name = info.get("name", "")
		if room_name != "":
			room_title_label.text = room_name
		room_players_label.text = _format_players(players)
		room_spectators_label.text = _format_spectators(spectators)
		_update_room_role_ui(info)
		if is_instance_valid(replay_challenge_button):
			replay_challenge_button.visible = _relay_can_challenge()
		if not Network.match_live and not Network.peer_ready and Network.relay_opponent_id() != 0:
			Network.request_ready_state()

func _format_players(players):
	var seen = {}
	var unique = []
	for p in players:
		var name = str(p)
		if not seen.has(name):
			seen[name] = true
			unique.append(name)
	var text = "Players\n"
	if unique.size() == 0:
		text += "  (waiting for players)\n"
	for p in unique:
		text += "  " + p + "\n"
	return text

func _format_spectators(spectators):
	var seen = {}
	var unique = []
	for s in spectators:
		var name = str(s)
		if not seen.has(name):
			seen[name] = true
			unique.append(name)
	var text = "Spectators\n"
	if unique.size() == 0:
		text += "  (none)\n"
	for s in unique:
		text += "  " + s + "\n"
	return text

func _versions_match(version) -> bool:
	var v = str(version).strip_edges()
	var lower = v.to_lower()
	if lower == "" or lower == "unknown":
		return false
	return Global.base_version(v) == Global.base_version(Global.VERSION)

func _match_entry_for_code(code):
	var c = str(code)
	for entry in match_list:
		if entry is Dictionary and str(entry.get("code", "")) == c:
			return entry
	return null

func _is_version_mismatch_message(message) -> bool:
	var text = str(message)
	return text == VERSION_MISMATCH_WARNING or text.begins_with("Mismatched game versions")

func _on_lobby_entry_selected(entry):
	if !show_match_list:
		return
	for lobby in $"%MatchListContainer".get_children():
		if lobby != entry and lobby.has_method("deselect"):
			lobby.deselect()
	if !(entry.lobby_data is Dictionary):
		return
	var version = str(entry.lobby_data.get("version", ""))
	var match_entry = _match_entry_for_code(entry.lobby_id)
	if match_entry != null:
		version = str(match_entry.get("version", version))
	if !_versions_match(version):
		_set_error(VERSION_MISMATCH_WARNING)
		return
	var full = int(entry.lobby_data.get("player_count", 0)) >= int(entry.lobby_data.get("max_players", 2))
	if full:
		if !direct_connect:
			$"%RoomCodeEdit".text = str(entry.lobby_id)
			_on_room_code_edit_text_changed($"%RoomCodeEdit".text)
			$"%JoinButton".disabled = true
		return
	_on_row_join_pressed(entry.lobby_id)

func _on_player_count_received(count):
	if !showing or !show_match_list:
		return
	var color = Color.green
	if count > 200:
		color = Color.greenyellow
	if count > 400:
		color = Color.yellow
	if count > 600:
		color = Color.orange
	if count > 800:
		color = Color.red
	$"%ActivePlayers".clear()
	$"%ActivePlayers".append_bbcode("[color=#" + color.to_html() + "]Connected players: " + str(count) + "[/color]")
#		$"%ActivePlayers".modulate = color

func _on_match_list_received(list):
	match_list_request_in_flight = false
	if !showing or !show_match_list:
		return
	var signature = JSON.print(list)
	if signature != null and signature == _last_match_list_signature:
		return
	_last_match_list_signature = signature
	match_list = []
	for entry in list:
		if entry is Dictionary:
			match_list.append(_normalize_match_entry(entry))
	_populate_match_rows(match_list)

func _populate_match_rows(list):
	var container = $"%MatchListContainer"
	for child in container.get_children():
		child.queue_free()
	var filtered = _filtered_match_list(list)
	container.visible = show_match_list and filtered.size() > 0
	for match_ in filtered:
		create_match_row(match_)

func _normalize_match_entry(entry):
	var started = bool(entry.get("started", false))
	var normalized = entry.duplicate()
	if !normalized.has("players"):
		normalized["players"] = 2 if started else 1
	if !normalized.has("max_players"):
		normalized["max_players"] = 2
	normalized["version"] = str(normalized.get("version", ""))
	return normalized

func _filtered_match_list(list):
	var query = $"%CodeSearch".text.strip_edges().to_lower()
	var same_version = $"%FilterIncompatibleButton".pressed
	var include_full = $"%FilterFullButton".pressed
	var filtered = []
	for entry in list:
		if !(entry is Dictionary):
			continue
		var players = int(entry.get("players", 1))
		var max_players = int(entry.get("max_players", 2))
		if !include_full and max_players > 0 and players >= max_players:
			continue
		if same_version:
			var version = str(entry.get("version", ""))
			if !_versions_match(version):
				continue
		var custom_characters = bool(entry.get("charloader_enabled", false))
		if custom_characters and !show_custom_character_lobbies:
			continue
		if !custom_characters and !show_vanilla_lobbies:
			continue
		if query != "":
			var haystack = "%s %s %s %s" % [entry.get("code", ""), entry.get("name", ""), entry.get("host", ""), entry.get("ip", "")]
			if haystack.to_lower().find(query) == -1:
				continue
		filtered.append(entry)
	if $"%SortButton".selected == 1:
		filtered.sort_custom(self, "_sort_match_by_name")
	else:
		filtered.sort_custom(self, "_sort_match_by_player_count")
	return filtered

func _match_is_full(entry):
	var max_players = int(entry.get("max_players", 2))
	return max_players > 0 and int(entry.get("players", 1)) >= max_players

# Name, then code: keeps equal rooms from swapping places between refreshes
# (sort_custom isn't stable).
func _match_name_before(a, b):
	var name_a = str(a.get("name", "")).to_lower()
	var name_b = str(b.get("name", "")).to_lower()
	if name_a != name_b:
		return name_a < name_b
	return str(a.get("code", "")) < str(b.get("code", ""))

func _sort_match_by_name(a, b):
	var full_a = _match_is_full(a)
	if full_a != _match_is_full(b):
		return !full_a
	return _match_name_before(a, b)

func _sort_match_by_player_count(a, b):
	var full_a = _match_is_full(a)
	if full_a != _match_is_full(b):
		return !full_a
	var players_a = int(a.get("players", 1))
	var players_b = int(b.get("players", 1))
	if players_a != players_b:
		return players_a > players_b
	return _match_name_before(a, b)

func _on_filter_changed(_value=null):
	if show_match_list:
		_populate_match_rows(match_list)

func _on_filter_refresh_pressed():
	if direct_connect:
		Network.refresh_lan_rooms()
		_refresh_lan_rows(Network.get_lan_rooms())
	else:
		refresh_match_list()

func _on_filter_search_pressed():
	_on_filter_changed()

func _on_code_search_text_entered(_text):
	_on_filter_changed()

func _on_custom_char_on_toggled(button_pressed):
	show_custom_character_lobbies = button_pressed
	if !show_vanilla_lobbies and !show_custom_character_lobbies:
		$"%CustomCharOn".pressed = false
		$"%CustomCharOff".pressed = true
		return
	_on_filter_changed()

func _on_custom_char_off_toggled(button_pressed):
	show_vanilla_lobbies = button_pressed
	if !show_vanilla_lobbies and !show_custom_character_lobbies:
		$"%CustomCharOn".pressed = false
		$"%CustomCharOff".pressed = true
		return
	_on_filter_changed()

func create_match_row(match_, container=null):
	var entry = preload("res://ui/SteamLobby/LobbyEntry.tscn").instance()
	var room_name = str(match_.get("name", ""))
	if room_name == "":
		room_name = "%s's room" % match_.get("host", "")
	var version = str(match_.get("version", ""))
	if version == "":
		version = "unknown"
	var started = bool(match_.get("started", false))
	var player_count = int(match_.get("players", 2 if started else 1))
	var max_players = int(match_.get("max_players", 2))
	var charloader = bool(match_.get("charloader_enabled", false))
	var data = {
		"name": room_name,
		"version": version,
		"player_count": player_count,
		"max_players": max_players,
		"charloader_enabled": charloader,
		"charloader_enabled_text": "Yes" if charloader else "No",
		"id": str(match_.get("code", "")),
	}
	if container == null:
		container = $"%MatchListContainer"
	container.add_child(entry)
	entry.set_data(data)
	var full = max_players > 0 and player_count >= max_players
	entry.set_spectate_enabled(!direct_connect)
	entry.set_enter_enabled(!full)
	entry.connect("selected", self, "_on_lobby_entry_selected", [entry])
	entry.connect("spectate_requested", self, "_on_row_spectate_pressed", [entry])
	return entry

func _on_row_spectate_pressed(entry):
	if !show_match_list or direct_connect:
		return
	_on_spectate_pressed(str(entry.lobby_id))

func _on_row_join_pressed(match_code):
	var match_entry = _match_entry_for_code(match_code)
	if match_entry != null and !_versions_match(str(match_entry.get("version", ""))):
		_set_error(VERSION_MISMATCH_WARNING)
		return
	if direct_connect:
		var parts = str(match_code).split(":")
		if parts.size() < 2:
			return
		pending_lan_room_name = ""
		for entry in match_list:
			if str(entry.get("code", "")) == str(match_code):
				pending_lan_room_name = str(entry.get("name", ""))
				break
		ip_edit.text = parts[0]
		port_edit.text = parts[1]
		_on_join_pressed()
		return
	$"%RoomCodeEdit".text = match_code
	_on_room_code_edit_text_changed($"%RoomCodeEdit".text)
	_on_join_pressed()

func _on_spectate_pressed(match_code):
	match_code = match_code.strip_edges().to_upper()
	if name_edit.text == "":
		_flash_invalid_name()
		return
	if !direct_connect and !_relay_client_connected():
		if not yield(_reconnect_relay(), "completed"):
			return
	_set_error("")
	Network.player_name = ProfanityFilter.filter(name_edit.text)
	Network.request_spectate(match_code)
	_enter_room_view(match_code, true)
	save_username()

func _on_spectate_code_pressed():
	var code = $"%RoomCodeEdit".text.strip_edges()
	if code == "":
		return
	if name_edit.text == "":
		_flash_invalid_name()
		return
	_on_spectate_pressed(code)

func _on_spectate_accepted(_data):
	if !showing or direct_connect:
		return
	resume_spectate = false
	$"%RefreshTimer".stop()
	spectate_status.text = "Spectating...\n(Loading Characters, this may take a while)"
	leave_room_button.hide()
			
func _on_back_button_pressed():
	if not visible: return
	if is_instance_valid(room_lobby) and room_lobby.visible:
		if direct_connect:
			Network.stop_lan_hosting()
			Network.lan_room_active = false
			Network.stop_multiplayer()
		else:
			if Network.relay_replay_challenge_pending:
				Network.decline_relay_replay_challenge()
			else:
				Network.cancel_relay_replay_challenge()
			if Network.relay_spectating or Network.relay_spectate_pending:
				Network.end_spectate()
			elif current_room_code != "" or Network.relay_room_code != "":
				Network.leave_match()
			Network.clear_relay_room_state()
		_return_to_lobby_browse()
		return
	if Network.relay_spectating or Network.relay_spectate_pending:
		Network.end_spectate()
	Network.cancel_spectate_request()
	if direct_connect:
		Network.stop_lan_browsing()
		Network.stop_lan_hosting()
	Network.stop_multiplayer()
	Global.reload()

func _update_nav_tabs():
	$"%CrossplayButton".disabled = !direct_connect
	$"%DirectButton".disabled = direct_connect
	$"%SteamButton".disabled = false
	if Global.is_mobile_device:
		for btn in [$"%SteamButton", $"%CrossplayButton", $"%DirectButton"]:
			btn.remove_color_override("font_color_hover")

func _on_steam_button_pressed():
	var ui = get_parent()
	if ui != null and ui.has_method("open_steam_lobbies"):
		ui.open_steam_lobbies()

func _on_crossplay_button_pressed():
	var ui = get_parent()
	if ui != null and ui.has_method("open_relay_lobbies"):
		ui.open_relay_lobbies()

func _on_direct_button_pressed():
	var ui = get_parent()
	if ui != null and ui.has_method("open_direct_lobbies"):
		ui.open_direct_lobbies()

func _on_connection_success():
	if !showing:
		return
	refresh_lobby()
	if direct_connect:
		_update_lan_room_info()
	pass

func _on_connection_failed():
	if !showing:
		return
	if direct_connect:
		host_button.disabled = false
		join_button.disabled = false
		Network.lan_room_active = false
		Network.lan_room_name = ""
		Network.lan_room_address = ""
		Network.lan_room_port = 0
		Network.stop_multiplayer()
		_set_error("Connection failed.")
		return
	_on_relay_connect_failed()

func refresh_lobby():
	if !showing:
		return
	var players = Network.get_player_list()
	players.sort()
	item_list.clear()
#	item_list.add_item(Network.get_player_name() + " (You)")
	for p in players:
		item_list.add_item(p)
	
	var prev_disabled = start_button.disabled
	if Network.direct_connect:
		start_button.disabled = item_list.get_item_count() <= 1 or not get_tree().is_network_server()
	else:
		start_button.disabled = item_list.get_item_count() <= 1
	if !start_button.disabled and prev_disabled:
		$ChallengeSound.play()
	if direct_connect:
		_update_lan_room_info()

func _on_game_start():
	hide()

func _relay_both_ready():
	return Network.relay_ready and Network.peer_ready and Network.relay_opponent_id() != 0

func _on_start_pressed():
	if !Network.is_host() or start_in_progress:
		return
	if !Network.steam and !Network.multiplayer_active:
		_set_error("Not connected.")
		return
	if !Network.steam:
		if direct_connect:
			if !_lan_both_ready():
				_set_error("Waiting for both players to ready up.")
				return
		elif !_relay_both_ready():
			_set_error("Waiting for both players to ready up.")
			return
	start_in_progress = true
	if direct_connect:
		Network.stop_lan_hosting()
		Network.lan_room_active = false
	Network.assign_players()
	if !Network.ids_synced:
		if Network.steam:
			yield(Network, "player_ids_synced")
		else:
			var deadline = OS.get_ticks_msec() + 5000
			while !Network.ids_synced and OS.get_ticks_msec() < deadline:
				yield(get_tree().create_timer(0.1), "timeout")
			if !Network.ids_synced:
				start_in_progress = false
				_set_error("Could not start the match. Please try again.")
				return
	hide()
	Network.clear_ready()
	Network.begin_game()
	start_in_progress = false

func _on_game_error(what):
	if !showing:
		return
#	Network.stop_multiplayer()
	print(what)
	if !Network.rematch_menu:
#		Network.stop_multiplayer()
#		refresh_multiplayer()
		var mismatch = _is_version_mismatch_message(what)
		_set_error(VERSION_MISMATCH_WARNING if mismatch else what)
		join_button.disabled = false
		host_button.disabled = false
		if direct_connect:
			if mismatch and is_instance_valid(room_lobby) and room_lobby.visible:
				Network.stop_multiplayer()
				Network.lan_room_active = false
				_return_to_lobby_browse()
				_set_error(VERSION_MISMATCH_WARNING)
				return
			_update_lan_room_info()
		if !direct_connect and current_room_code != "" and Network.relay_room_code == "":
			_return_to_lobby_browse()
		if !Network.game and !visible:
			Global.reload()
#		show()
#		Global.reload()
	else:
		emit_signal("quit_on_rematch")
#func _on_find_public_ip_pressed():
#	OS.shell_open("https://icanhazip.com/")
