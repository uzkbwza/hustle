extends Control

# Debug constants
# set to false if you need breakpoints in spots that are normally multi-threaded
const CHAR_LOAD_THREAD = true

var buttons = []
var _pending_texture_cap_button = null

signal match_ready(data)
signal opened()
signal mods_loaded()

var pressed_button = null
var hovered_characters = {}
var selected_characters = {}
var selected_styles = {
			1: null,
			2: null
		}
	
var singleplayer = true
var current_player = 1
var network_match_data = {}

### Custom Character Loader ###
# the way this works: modders will use addCustomChar that will add their character's data to an array, queue its button creation and ONLY load the character's portrait.

# thanks to that, whenever a player clicks on a character button it will use the character's data to load its scene and all of the assets on the spot (if no .import
# folder is included with the character, the game will take some time to convert all of the .png and .wav files to their import formats).

# after a character gets loaded for the first time it remains loaded until the game is closed. (the data itself may get unloaded after changing menus but the assets remain loaded)

# as modloader can't extend global, Network will be used as a global object for now
var _Global = Network


# Character data vars #
var customCharNumber = 0

var charList = [] # will hold all of the data needed to load every character
var loadedChars = [] # will hold the name of the characters that are already loaded
var buttonsToLoad = [] # will hold the same data as charList, but is used only to load buttons. this data gets set on addCustomChar()

var charPortrait = {} # will hold the portrait textures to be shown on unloaded characters
var errorMessage = {} # will hold a list of missing files for any characters that don't load correctly
var importWarnings = {} # chars that loaded but still have import issues (will show in the bottom warning regardless of load success)
var charExColors = {} # will hold the dictionaries containing the extra colors of unloaded characters

var loadThread # a thread that will be used to load characters so the game doesn't get completely stuck
var loadThread2
var _mods_finished = false
var _mod_thread_done = false
var _mod_signature = ""
var currentlyLoading = false # remains true while a character is loading, used to prevent weird shit from happening
var _selection_request = 0
var _files_to_delete = [] # files to delete on main thread (Directory not thread-safe in Godot 3.x)


# Button vars #
#var rows = 1
var charPage = 0;
var buttons_x = 0;
var maxRows = 5;

var arrowSprites = [null, null]

onready var bttContainer = self.get_node("%CharacterButtonContainer")
onready var loading_text = $LoadingText
onready var game_settings_panel_container = $"%GameSettingsPanelContainer"
onready var scroll_container = $ScrollContainer
onready var go_button = $"%GoButton"
onready var selecting_label = $"%SelectingLabel"
onready var h_box_container = $HBoxContainer
onready var quit_button = $"%QuitButton"
onready var chat_button = $"%ChatButton"



var btt_disableTimer = 0 # this is a countdown, whenever it's greater than 0 all of the buttons are disabled


# Finder maps and functions #
var name_to_folder = {}
var name_to_index = {} # "index" refers to the index of the character in the charList array
var hash_to_folder = {}


# Label things #
var loadingLabel
var importWarningLabel
var loadingText = ""
var retract_loaded = false # whenever this is true the loading label will start to dissapear after a few seconds...
var labelTimer = 0 # ...using this timer

var loaded_mods = false

var pageLabel
var searchBar

func _ready():
	bttContainer.hide()
	loading_text.show()
	go_button.hide()
	
	$"%P1Display".connect("style_selected", self, "_on_style_selected", [1])
	$"%P2Display".connect("style_selected", self, "_on_style_selected", [2])
	
	$"%GoButton".connect("pressed", self, "go")
#	$"%ShowSettingsButton".connect("toggled", self, "_on_show_settings_toggled")
	$"%QuitButton".connect("pressed", self, "quit")
	$"%ChatButton".connect("pressed", self, "_on_chat_button_pressed")
	var cap_warning = $"%TextureCapWarning"
	cap_warning.find_node("KeepButton", true, false).connect("pressed", self, "_on_texture_cap_keep")
	cap_warning.find_node("UncapButton", true, false).connect("pressed", self, "_on_texture_cap_uncap")
	if UIManager.is_connected("swiped_back", self, "_on_swiped_back"):
		UIManager.disconnect("swiped_back", self, "_on_swiped_back")
	UIManager.connect("swiped_back", self, "_on_swiped_back")
	if not Global.is_connected("option_changed", self, "_on_global_option_changed"):
		Global.connect("option_changed", self, "_on_global_option_changed")
	Network.connect("character_selected", self, "_on_network_character_selected")
	UIManager.register_menu(self, [
		$"%QuitButton",$"%GameSettingsPanelContainer",$"%TextureCapWarning",
	])
	Network.connect("match_locked_in", self, "_on_network_match_locked_in")
	if not SteamLobby.is_connected("css_packet_received", self, "_on_css_packet_received"):
		SteamLobby.connect("css_packet_received", self, "_on_css_packet_received")
	var dir = Directory.new()

	searchBar = load("res://ui/CSS/BetterSearchBar.tscn").instance()

	add_child(searchBar)
	move_child(h_box_container, get_child_count() - 1)
	# for retro compatibility reasons, copying PlayerInfo over from characters/ (5.0 onwards) to ui/ (4.10 and below)
	if (dir.file_exists("res://characters/PlayerInfo.tscn") && !dir.file_exists("res://ui/PlayerInfo.tscn")):
		var pi_scene = load("res://characters/PlayerInfo.tscn").instance()
		ModLoader.saveScene(pi_scene, "res://ui/PlayerInfo.tscn")
		pi_scene.queue_free()
	# TriMay: I don't know why we're doing this... I mean I'm not touching it but I'm confused by it

	#get headers
	var h = File.new()
	h.open("res://cl_port/headers/sample.header", File.READ)
	sample_header = h.get_buffer(h.get_len())
	h.close()
	h.open("res://cl_port/headers/oggstr.header", File.READ)
	oggstr_header = h.get_buffer(h.get_len())
	h.close()
	loadingLabel = createLabel("Character Loaded", "Loaded", 4, 345)
	loadingLabel.percent_visible = 0
	importWarningLabel = createLabel("", "ImportWarning", 4, 332)
	importWarningLabel.modulate = Color(1, 0.45, 0.35)
	importWarningLabel.rect_min_size = Vector2(632, 0)
	move_child($"%TextureCapDim", get_child_count() - 1)
	move_child($"%TextureCapWarning", get_child_count() - 1)
	
	# get all of the modsses
	_Global.css_instance = self
	self.visible = false

	Global.mods_loaded = false

	var new_dir = Directory.new()
	if (!new_dir.dir_exists("user://char_cache")):
		new_dir.make_dir("user://char_cache")
	var caches = ModLoader._get_all_files("user://char_cache", "pck")

	_mod_signature = _mod_cache_signature(ModLoader._modZipFiles, caches)
	if Global.mod_import_cache.get("signature", "") == _mod_signature:
		_apply_cached_mods(Global.mod_import_cache)
		_mod_thread_done = true
		call_deferred("on_mods_load_finished")
	else:
		loadThread2 = Thread.new()
		loadThread2.start(self, "load_mods", caches)

	yield(self, "mods_loaded")

	
	loaded_mods = true
	yield(get_tree(), "idle_frame")
	net_updateModLists()
	yield(get_tree(), "idle_frame")
	Global.mods_loaded = true
	bttContainer.show()
	go_button.show()
	loading_text.hide()



func _on_style_selected(style, player_id):
	$SelectionArt.apply_style(player_id, style)



func _mod_cache_signature(zips, caches: Array) -> String:
	var zip_paths = []
	for zip in zips:
		zip_paths.append(str(zip))
	zip_paths.sort()
	var cache_paths = caches.duplicate()
	cache_paths.sort()
	return PoolStringArray(zip_paths).join("|") + "::" + PoolStringArray(cache_paths).join("|")


func _apply_cached_mods(cache: Dictionary) -> void:
	hash_to_folder = cache.get("hash_to_folder", {})
	hash_folders = cache.get("hash_folders", {})
	server_folders = cache.get("server_folders", {})
	serverMods = cache.get("serverMods", [])
	Network.hash_to_folder = cache.get("network_hash_to_folder", {})
	charPackages = cache.get("charPackages", {})
	_files_to_delete = []


func load_mods(caches: Array):
	hash_to_folder = {}
	hash_folders = {}
	server_folders = {}
	serverMods = []
	Network.hash_to_folder = {}
	charPackages = {}
	var total = ModLoader._modZipFiles.size()
	var done = 0
	for zip in ModLoader._modZipFiles:
		Global.loading_character = str(zip).split("/")[-1]
		Global.loading_progress = str(done + 1) + " / " + str(total)
		_load_mod_zip(zip, caches)
		done += 1
	Global.loading_progress = str(total) + " / " + str(total)
	_mod_thread_done = true
	call_deferred("on_mods_load_finished")


func _load_mod_zip(zip, caches):
	var gdunzip = load("res://modloader/gdunzip/gdunzip.gd").new()
	if !gdunzip.load(zip):
		print("Mod is not a readable zip: " + str(zip))
		return
	var hashy = ModLoader._hash_file(zip)
	var folders = _zip_mod_folders(gdunzip.files)
	if folders.empty() or folders[0] == "":
		print("No mod folder in zip: " + str(zip))
		return
	hash_to_folder[hashy] = folders[0]
	hash_folders[hashy] = folders
	Network.hash_to_folder[hashy] = PoolStringArray(folders).join(", ") # shown when mod lists differ
	for folder in folders:
		var md = ModLoader._readMetadata(folder + "/_metadata")
		if typeof(md) != TYPE_DICTIONARY:
			continue
		if !md.has("name") or !md.has("author"):
			print("Metadata missing name or author in " + str(zip))
			continue
		var is_serverSided = true
		if md.has("client_side"):
			if md["client_side"]:
				is_serverSided = false
		if is_serverSided:
			if !(hashy in serverMods):
				serverMods.append(hashy)
			server_folders[folder] = true
		var cache_name = _char_cache_name(md, hashy)
		for f in caches:
			var fName = f.replace("user://char_cache/", "")
			if fName == cache_name:
				charPackages[md.name] = f
			elif _is_char_cache_of(fName, md):
				# Collect files to delete on main thread (Directory not thread-safe in Godot 3.x)
				_files_to_delete.append(f)


func on_mods_load_finished():
	if _mods_finished:
		return
	_mods_finished = true
	Global.loading_character = ""
	Global.loading_progress = ""
	Global.mod_import_cache = {
		"signature": _mod_signature,
		"hash_to_folder": hash_to_folder,
		"hash_folders": hash_folders,
		"server_folders": server_folders,
		"serverMods": serverMods,
		"network_hash_to_folder": Network.hash_to_folder,
		"charPackages": charPackages,
	}
	emit_signal("mods_loaded")

func force_finish_mods(reason):
	if _mods_finished:
		return
	_mods_finished = true
	printerr("Forcing mod load to finish: " + str(reason))
	Global.loading_character = ""
	Global.loading_progress = ""
	emit_signal("mods_loaded")

func _join_mod_thread():
	if loadThread2 == null or !_mod_thread_done:
		return
	loadThread2.wait_to_finish()
	loadThread2 = null
	var dir = Directory.new()
	for f in _files_to_delete:
		if dir.file_exists(f):
			dir.remove(f)
	_files_to_delete.clear()



func _on_network_character_selected(player_id, character, style=null):
	selected_characters[player_id] = character
	selected_styles[player_id] = style
	if Network.is_host() and player_id == Network.player_id:
		$"%GameSettingsPanelContainer".hide()
	if selected_characters[1] != null and selected_characters[2] != null:
#		$"%GoButton".disabled = false
		if Network.is_host():
			Network.rpc_("send_match_data", get_match_data())



func _on_network_match_locked_in(match_data):
	network_match_data = match_data
	if SteamLobby.LOBBY_ID != 0 and SteamLobby.OPPONENT_ID != 0:
		Steam.setLobbyMemberData(SteamLobby.LOBBY_ID, "character", match_data.selected_characters[SteamLobby.PLAYER_SIDE].name)
	if (loadThread != null):
		loadThread.wait_to_finish()
	if CHAR_LOAD_THREAD:
		loadThread = Thread.new()
		loadThread.start(self, "net_async_loadOtherChar")
	else:
		net_async_loadOtherChar()



func reset():
	$SelectionArt.reset()
	apply_selection_art_setting()
	_hide_chat()
	hide()

func _on_chat_button_pressed():
	if get_parent() == null:
		return
	var chat = get_parent().get_node_or_null("%ChatWindow")
	if chat == null:
		return
	if chat.visible:
		chat.hide()
		chat.unfocus_line_edit()
	else:
		chat.show()
		chat.raise()
		chat.line_edit_focus()

func _hide_chat():
	if get_parent() == null:
		return
	var chat = get_parent().get_node_or_null("%ChatWindow")
	if chat != null:
		chat.hide()
		chat.unfocus_line_edit()

func apply_selection_art_setting():
	$SelectionArt.apply_visibility_setting()




func init(singleplayer=true):
	$SelectionArt.reset()
	apply_selection_art_setting()
	show()
	emit_signal("opened")
	loadingLabel_vanish()
	loadingLabel.text = ""
	_update_import_warning()
	currentlyLoading = false
#	if Network.steam:
#		$"%QuitButton".hide()
	for button in buttons:
		button.disabled = false
#	$"%ShowSettingsButton".show()
#	$"%GameSettingsPanelContainer".hide()
	$"%GoButton".disabled = true
	$"%GoButton".show()
	self.singleplayer = singleplayer
	$"%ChatButton".visible = !singleplayer
	if singleplayer:
		_hide_chat()
	if !singleplayer and Network.multiplayer_active and !Network.steam:
		var hex = Global.get_name_color().to_html(false) if Global.has_name_color() else ""
		Network.rpc_("sync_name_color", [Network.player_id, hex])
	$"%GameSettingsPanelContainer".init(singleplayer)
#	$"%GameSettingsPanelContainer".singleplayer = singleplayer
#	$"%P2Display".set_enabled(singleplayer)
	$"%SelectingLabel".text = "P1 SELECT YOUR CHARACTER" if singleplayer else "SELECT YOUR CHARACTER"
	$"%SelectingLabel".modulate = Color.dodgerblue if singleplayer else Color.white
	$"%P1Display".init()
	$"%P2Display".init()
	if Network.steam:
		$"%GameSettingsPanelContainer".hide()


	selected_styles = {
		1: null,
		2: null
	}
	
	hovered_characters = {
		1: null,
		2: null,
	}

	selected_characters = {
		1: null,
		2: null
	}
	
	current_player = 1 if singleplayer else Network.player_id
	
	if !singleplayer:
		if current_player == 1:
			$"%P2Display".set_enabled(false)
			$"%P1Display".load_last_style()
		else:
			$"%P1Display".set_enabled(false)
			$"%P2Display".load_last_style()
		$"%GoButton".hide()
	else:
		$"%P2Display".save_style = false
	$"%P1Display".load_last_style()
	pressed_button = null
	buttons = []
	for child in $"%CharacterButtonContainer".get_children():
		$"%CharacterButtonContainer".remove_child(child)
		child.queue_free()
	for char_name in Global.name_paths:
#		if (name in Global.paid_characters) and !Global.full_version():
#			continue
		var button = preload("res://ui/CSS/CharacterButton.tscn").instance()
		button.name = char_name
		if char_name in Global.characters_cache:
			button.character_scene = Global.get_cached_character(char_name)
		else:
			continue
		$"%CharacterButtonContainer".add_child(button)
		UIManager.register_menu(self, [button])
#		button.action_mode = BaseButton.ACTION_MODE_BUTTON_PRESS
#		var character = button.character_scene.instance()
		button.text = char_name
		buttons.append(button)
		if !button.is_connected("pressed", self, "_on_button_pressed"):
			button.connect("pressed", self, "_on_button_pressed", [button])
			button.connect("mouse_entered", self, "_on_button_mouse_entered", [button])
		$ButtonSoundPlayer.add_container($"%CharacterButtonContainer")
		$ButtonSoundPlayer.setup()
	if !buttonsToLoad.empty():
		_buttons_dirty = true
	if !buttons.empty():
		_on_button_mouse_entered(buttons[0])



func get_character_data(button):
	var data = {}
	data["name"] = button.name
	return data



func get_portrait_data(button):
	var data = {}
	data["border_portrait"] = null
	data["border_background"] = null
	data["use_custom_default_extra"] = false
	data["custom_default_extra_1"] = Color.white
	data["custom_default_extra_2"] = Color.white
	data["select_sfx"] = []
	var scene = button.character_scene.instance() if button.character_scene else null
	if scene == null:
		return data
	if "border_portrait" in scene:
		data["border_portrait"] = scene.border_portrait
		data["border_background"] = scene.border_background
		data["use_custom_default_extra"] = scene.use_custom_unstyled_potrait_colors
		data["custom_default_extra_1"] = scene.unstyled_portrait_extra_1
		data["custom_default_extra_2"] = scene.unstyled_portrait_extra_2
		if scene.select_sfx_1 != null:
			data["select_sfx"].append({
				"sfx": scene.select_sfx_1,
				"delay": scene.select_sfx_1_delay_sec,
				"volume_db": scene.select_sfx_1_vol_db,
				"base_pitch": scene.select_sfx_1_base_pitch,
				"pitch_variation": scene.select_sfx_1_pitch_variation,
			})
		if scene.select_sfx_2 != null:
			data["select_sfx"].append({
				"sfx": scene.select_sfx_2,
				"delay": scene.select_sfx_2_delay_sec,
				"volume_db": scene.select_sfx_2_vol_db,
				"base_pitch": scene.select_sfx_2_base_pitch,
				"pitch_variation": scene.select_sfx_2_pitch_variation,
			})
	scene.free()
	return data



func get_display_data(button):
	var data = {}
	if !isCustomChar(button.name) or (button.name in loadedChars):
		var scene = button.character_scene.instance() if button.character_scene else null
		if scene == null:
			data["name"] = "(broken)"
			data["portrait"] = null
			# Failed to instance means the cache is broken even if loading
			# previously appeared to succeed. Surface it in the bottom warning.
			importWarnings[button.name] = ["character_scene failed to instance"]
			_update_import_warning()
			return data
		data["name"] = scene.name
		data["portrait"] = scene.character_portrait
		if scene.has_method("get_limb_data"):
			data["limb_data"] = scene.get_limb_data().duplicate(true)
		if scene.use_extra_color_1:
			data["use_extra_color_1"] = scene.use_extra_color_1
			data["extra_color_1"] = scene.extra_color_1
		if scene.use_extra_color_2:
			data["use_extra_color_2"] = scene.use_extra_color_2
			data["extra_color_2"] = scene.extra_color_2
		scene.free()
	else:
		data["name"] = button.name
		data["portrait"] = charPortrait[button.name]
		if isCustomChar(button.name) and button.name in charExColors:
			if charExColors[button.name].get("use_extra_color_1") == true:
				data["use_extra_color_1"] = true
				data["extra_color_1"] = charExColors[button.name].get("extra_color_1")
			if charExColors[button.name].get("use_extra_color_2") == true:
				data["use_extra_color_2"] = true
				data["extra_color_2"] = charExColors[button.name].get("extra_color_2")

		if (button.name in errorMessage.keys()):
			data["name"] = errorMessage[button.name]
	return data

func _on_button_mouse_entered(button):
	var data = get_display_data(button)
	display_character(current_player, data)
	pass

func display_character(id, data):
	var display = $"%P1Display" if id == 1 else $"%P2Display"
	display.load_character_data(data)



func _on_button_pressed(button):
	if btt_disableTimer > 0:
		button.set_pressed_no_signal(false)
		return
	if currentlyLoading and isCustomChar(button.name):
		button.set_pressed_no_signal(false)
		return
	_select_character(button)



func _select_character(button):
	if isCustomChar(button.name) and !net_isCharacterAvailable(button.name):
		button.set_pressed_no_signal(false)
		return
	_selection_request += 1
	var request = _selection_request
	#var miss = []
	$SelectionArt.animate_reveal(current_player)
	$SelectionArt.animate_load_started(current_player)
	$SelectionArt.set_portrait(current_player, null)
	$SelectionArt.set_background(current_player, null)

	if (isCustomChar(button.name)):
		loadingText = "Loading " + getCharName(button.name) + " scene..."
		loadingLabel_start()
		start_char_load(name_to_index[button.name], false, button, request)
	else:
		buffer_select(button)

	for button in buttons:
		button.set_pressed_no_signal(false)



func _select_loaded_character(button):
	buffer_select(button)
	loadingText = getCharName(button.name) + " Loaded"



func _show_texture_cap_warning():
	var warning = $"%TextureCapWarning"
	warning.find_node("Message", true, false).text = "This character's textures are bigger than your texture size cap (" + str(Global.texture_cap) + "), so they were shrunk down to save memory. They might look compressed.\n\nYou can turn the cap off here and adjust it in the options menu for this and future characters, but the change takes effect after you restart the game."
	$"%TextureCapDim".show()
	warning.show()

func _close_texture_cap_warning():
	$"%TextureCapDim".hide()
	$"%TextureCapWarning".hide()

func _on_texture_cap_keep():
	var button = _pending_texture_cap_button
	_pending_texture_cap_button = null
	if button != null and is_instance_valid(button):
		button.set_meta("texture_cap_kept", true)
	_close_texture_cap_warning()
	if button != null and is_instance_valid(button):
		_select_loaded_character(button)

func _on_texture_cap_uncap():
	Global.set_texture_cap(0)
	var button = _pending_texture_cap_button
	_pending_texture_cap_button = null
	_close_texture_cap_warning()
	if button != null and is_instance_valid(button):
		_select_loaded_character(button)

func _on_global_option_changed(option, _value):
	if option == "texture_cap":
		_clear_texture_cap_warnings()

func _clear_texture_cap_warnings():
	for button in bttContainer.get_children():
		if button.has_meta("texture_cap_kept"):
			button.remove_meta("texture_cap_kept")

func _should_warn_texture_cap(button, capped):
	return Global.texture_cap > 0 and capped and not button.has_meta("texture_cap_kept")

func _on_swiped_back():
	for path in ["%P1Display/MenuLayer/StyleMenu", "%P1Display/MenuLayer/RandomMenu", "%P2Display/MenuLayer/StyleMenu", "%P2Display/MenuLayer/RandomMenu"]:
		var menu = get_node_or_null(path)
		if menu != null and menu.visible:
			menu.hide()
			return
	quit()

func quit():
	if not visible: return
	_hide_chat()
	var was_online = Network.multiplayer_active
	var return_direct = Network.direct_connect
	if Network.multiplayer_active:
		if !Network.steam and !Network.direct_connect:
			Network.leave_match()
		Network.stop_multiplayer()
	if was_online and !Network.steam:
		Global.return_to_multiplayer = true
		Global.return_to_multiplayer_direct = return_direct
	SteamLobby.quit_match()
	Global.reload()

func get_match_data():
	if singleplayer:
		selected_styles = {
			1: $"%P1Display".get_style_for_match(randi()),
			2: $"%P2Display".get_style_for_match(randi())
		}
	var data = {
		"singleplayer": singleplayer,
		"selected_characters": selected_characters,
		"selected_styles": selected_styles,
#		"selected_customs": selected_customs,
	}
	if singleplayer or Network.is_host():
		randomize()
		data.merge({"seed": randi()})
	
	if SteamLobby.LOBBY_ID != 0 and SteamLobby.MATCH_SETTINGS:
		data.merge(SteamLobby.MATCH_SETTINGS)
	elif !Network.steam and Network.multiplayer_active and !Network.is_host() and !Network.relay_match_settings.empty():
		data.merge(Network.relay_match_settings)
	else:
		data.merge($"%GameSettingsPanelContainer".get_data())
	return data

func go():
	if !singleplayer:
		var latest = {}
		if !Network.steam:
			if Network.is_host():
				latest = $"%GameSettingsPanelContainer".get_data()
			elif !Network.relay_match_settings.empty():
				latest = Network.relay_match_settings
		if !latest.empty():
			network_match_data = network_match_data.duplicate(true)
			network_match_data.merge(latest, true)
		emit_signal("match_ready", network_match_data)
	else:
		emit_signal("match_ready", get_match_data())
	hide()

func _exit_tree():
	if loadThread2 != null:
		loadThread2.wait_to_finish()
		loadThread2 = null
	if loadThread != null:
		loadThread.wait_to_finish()
		loadThread = null

func _process(delta):
	if loadThread2 != null and _mods_finished:
		_join_mod_thread()
	Global.css_open = visible
	if !loaded_mods:
		return

	# update network lists
	if !updatedNetworkLists:
		net_updateModLists()
		updatedNetworkLists = true

	if _Global.isSteamGame:
		Network.multiplayer_host = Network.steam_isHost

	if !is_visible_in_tree():
		buffer_go = false
		enable_online_go = false
		return

	if (_buttons_dirty and !_create_buttons_queued):
		_create_buttons_queued = true
		createdButtons = true
		call_deferred("createButtons")

	# new version code thing
#	Global.VERSION = _Global.ogVersion.split("Modded")[0] + "CL-" + clVersion

	var btts = bttContainer.get_children()
	
	
	if (btt_disableTimer > 0):
		btt_disableTimer -= delta * 60
		btt_disableTimer = max(btt_disableTimer, 0)

	_refresh_char_availability()

	for j in len(btts):
		var b = btts[j]
		if (!b.is_visible()):
			continue

		# disable chars that opponent doesnt have
		if (!_char_is_available_cached(b.name)):
			b.disabled = true

	var connected = SteamLobby.connected()
	var custom_allowed = true
	if connected:
		custom_allowed = SteamLobby.LOBBY_CHARLOADER_ENABLED
	elif Network.multiplayer_active and !Network.steam:
		custom_allowed = Network.charloader_enabled
	for j in len(btts):
		var b = btts[j]
		if isCustomChar(b.name):
			b.visible = custom_allowed
	_clear_unavailable_custom_selection()
			

	# searchBar.visible = $ScrollContainer.get_v_scrollbar().is_visible_in_tree()

	
	$"%QuitButton".disabled = currentlyLoading

	# loading label thing, waits like 3 seconds to start dissapearing
	loadingLabel.text = loadingText

	if (retract_loaded):
		if labelTimer == 0:
			loadingLabel.percent_visible += delta * 3
		if (loadingLabel.percent_visible >= 1):
			labelTimer += delta
		if (labelTimer > 2):
			loadingLabel.percent_visible -= delta * 2
			if (loadingLabel.percent_visible - delta * 4 <= 0):
				retract_loaded = false
				loadingLabel.percent_visible = 0

	# this buffer go thing is done bc if the go() function is called inside of a thread the game doesn't load correctly
	if (buffer_go):
		if loadThread != null:
			loadThread.wait_to_finish()
			loadThread = null
		buffer_go = false
		go()

# managing clicks to the page arrows and click outside of the search bar
func _input(event):
	if event is InputEventMouseButton:
		if event.button_index == BUTTON_LEFT and event.pressed:
			if event.position.y > 240 and event.position.y < 280:
				var pageChange = 0
				if event.position.x > 640 - 14:
					pageChange = 1
				elif event.position.x < 14:
					pageChange = -1
				if (pageChange != 0):
					charPage += pageChange
					btt_disableTimer = 20
					searchBar.release_focus()

func dict_findKey(_dictionary, _value):
	for key in _dictionary.keys():
		if (_dictionary[key] == _value):
			return key
	return -1

func folder_to_name(_folder): # having the names as keys and the folders as values ensures that no character will get replaced when there's more than 1 in the same mod folder
	return dict_findKey(name_to_folder, _folder)

func folder_to_hash(_folder): # same here, there might be multiple .zip files that have the same mod folder name
	for h in hash_folders:
		if _folder in hash_folders[h]:
			return h
	return dict_findKey(hash_to_folder, _folder)

# A zip can hold several mods, each in its own folder. hash_to_folder keeps the
# first one (what it always held); hash_folders has all of them.
var hash_folders = {} # zip hash -> mod folders in that zip, in zip order
var server_folders = {} # mod folders whose mod is server-sided

# The top-level folders of a zip that have a _metadata file, in zip order. If
# none do, the first folder, as before (it's then skipped for having no metadata).
func _zip_mod_folders(files):
	var first = ""
	var folders = []
	for path in files:
		if path.find(".import") != -1:
			continue
		var folder = "res://" + path.rsplit("/")[0]
		if first == "":
			first = folder
		if !(folder in folders) and files.has(folder.trim_prefix("res://") + "/_metadata"):
			folders.append(folder)
	if folders.empty() and first != "":
		folders.append(first)
	return folders

# Whether zip `h` has mod folder `folder`.
func _hash_has_folder(h, folder):
	if hash_folders.has(h):
		return folder in hash_folders[h]
	return hash_to_folder.has(h) and hash_to_folder[h] == folder

func loadingLabel_start():
	retract_loaded = false
	labelTimer = 0
	loadingLabel.percent_visible = 1

func loadingLabel_vanish():
	retract_loaded = true
	labelTimer = 0

func loadingLabel_stop():
	loadingLabel.percent_visible = 0
	retract_loaded = false


# These are fighter variables that are used both when a character is added and when a character is loaded #
# They represent the 'current' fighter that's trying to be added/loaded #
var curModFolder
var curFighter
var curBttName

func update_fighter_vars(_name, _charPath, _bttName):
	curModFolder = "res://" + _charPath.split("://")[1].split("/")[0]
	curFighter = str("F-" + folder_to_hash(curModFolder) + "__" + _name).validate_node_name() # the name set under the hood has some extra info (F-[mod hash]__[name])

	curBttName = _name
	if (_bttName != ""):
		curBttName = _bttName.substr(0, 10) # more than 10 letters makes the button bigger


# General mod vars #
var serverMods = []
var charPackages = {}
onready var clVersion = ModLoader.CL_VERSION

# Header vars #
var sample_header
var oggstr_header


## Character data functions ##

func addCustomChar(_name, _charPath, _bttName = ""):
	while !loaded_mods:
		yield(get_tree(), "idle_frame")
	update_fighter_vars(_name, _charPath, _bttName)
	if !name_to_folder.has(curFighter): # prevent duplicates
		buttonsToLoad.append([_name, _charPath, _bttName])
		charList.append([_name, _charPath, _bttName])
		name_to_folder[curFighter] = curModFolder
		name_to_index[curFighter] = len(charList) - 1
		ModLoader.add_character_folder(curModFolder)
		_buttons_dirty = true


func addCharButton(_name, _charPath, _bttName = ""):
	update_fighter_vars(_name, _charPath, _bttName)

	if (bttContainer.get_node_or_null(curFighter) == null): # this check is to prevent duplicate buttons
		customCharNumber += 1
#
#		# adding a button row for every 10 characters
#		if (_Global.default_chars + customCharNumber - 10 * (rows - 1) > 10):
#			bttContainer.set_h_grow_direction(1)
#			rows += 1
#			updateButtonHeight(rows)
#
		# create the button
		var char_button = load("res://ui/CSS/CharacterButton.tscn").instance()
		bttContainer.add_child(char_button)
		UIManager.register_menu(self, [char_button])
		char_button.text = curBttName
		char_button.name = curFighter
		
		# load placeholder portrait
		_importHolderPortrait(curModFolder, _charPath, curFighter)

		# move up player portraits if theres more than 5 buttons
#		if (_Global.default_chars + customCharNumber > 5):
#			self.get_node("HBoxContainer").set_position(Vector2(0, -50))

# Loads the resources for a character in charList (imports, textures and the
# PackedScene) and returns missing files (or [] on success). Safe to call from
# the character loading worker thread: it does not touch the scene tree,
# Global state, or loadedChars. Callers apply the result on the main thread
# via _finish_char_load() (or loadListChar() for direct main-thread callers).
func _prepare_list_char(index, hideName = false):
	currentlyLoading = true
	_loaded_char_capped = false
	var _name = charList[index][0]
	var _charPath = charList[index][1]
	var _bttName = charList[index][2]

	update_fighter_vars(_name, _charPath, _bttName)

	if (curFighter in loadedChars):
		currentlyLoading = false
		return []

	var displayName = curFighter if !hideName else "Opponent's Character"

	var miss = _createImportFiles(curModFolder, displayName, _charPath) # this function will return the missing files array, it also updates the loading percent

	loadingText = "Loading " + getCharName(displayName) + " scene..."

	if (miss != []):
		errorMessage[curFighter] = "ERROR - these files are missing:"
		for f in miss:
			errorMessage[curFighter] += "\n" + f
		return miss

	var preloaded = _preload_textures(_charPath, curModFolder)
	_loaded_char_capped = preloaded.capped
	_loaded_char_packed = load(_charPath)
	_loaded_char_path = _charPath
	if _loaded_char_packed == null:
		errorMessage[curFighter] = "ERROR - scene failed to load:\n" + _charPath
		return [_charPath]

	return []



func _apply_loaded_char(fighter, char_path, packed):
	var target = bttContainer.get_node_or_null(fighter)
	var loaded_scene = _instance_loaded_char(packed, char_path, fighter)
	if loaded_scene == null:
		return null
	if target != null:
		target.character_scene = loaded_scene
	if not (fighter in loadedChars):
		loadedChars.append(fighter)
		Global.name_paths[fighter] = char_path
	return loaded_scene



func loadListChar(index, hideName = false): # hide name parameter is for online, to not reveal the other player's choice
	var miss = _prepare_list_char(index, hideName)
	if (miss == []):
		if not (curFighter in loadedChars):
			loadingLabel_start() # little message at the corner of the screen that shows up saying "Character Loaded"
			_apply_loaded_char(curFighter, _loaded_char_path, _loaded_char_packed)
	else:
		loadingLabel_start()
		loadingLabel_stop()
	return miss



func async_loadButtonChar(button):
	# SUPER TODO
	# SUPER DEPRICATED at the moment
	# this got removed in a previous commit in favor of start_char_load
	# however in an attempt to fix mod bugs, it's been temporarily re-introduced
	# may become permanent actually
	# honestly, might just have to route this as
	# >		start_char_load(name_to_index[button.name])
	# but start_char_load() currently uses the thread var that 1.10 used for this
	# something to investigate
	# - TriMay
	var miss = loadListChar(name_to_index[button.name])
	_on_button_mouse_entered(button)
	
	if (miss == []):
		buffer_select(button)
	loadingText = getCharName(button.name) + " Loaded"
	loadingLabel_vanish()
	currentlyLoading = false



var _loaded_char_packed = null
var _loaded_char_path = ""
var _loaded_char_capped = false
var _load_queue = []
var _load_worker_done = true
var _load_finishes_pending = 0

func start_char_load(index, hideName = false, button = null, request = -1):
	_load_queue.append([index, hideName, button, request])
	if loadThread != null and loadThread.is_active():
		if not _load_worker_done:
			return
		loadThread.wait_to_finish()
	_load_worker_done = false
	loadingLabel_start() # little message at the corner of the screen that shows up saying "Character Loaded"
	if CHAR_LOAD_THREAD:
		loadThread = Thread.new()
		loadThread.start(self, "_load_queue_worker", null)
	else:
		_load_queue_worker(null)

func loads_settled():
	return _load_queue.size() == 0 and _load_worker_done and _load_finishes_pending == 0

func _load_queue_worker(_unused = null):
	while true:
		if _load_queue.size() == 0:
			_loaded_char_packed = null
			_load_worker_done = true
			if _load_queue.size() == 0:
				return
			_load_worker_done = false
		var job = _load_queue.pop_front()
		var miss = _prepare_list_char(job[0], job[1])
		var capped = _loaded_char_capped
		var loaded_scene = null
		if miss == []:
			loaded_scene = _instance_loaded_char(_loaded_char_packed, _loaded_char_path, curFighter)
		_load_finishes_pending += 1
		call_deferred("_finish_char_load", job[2], miss, loaded_scene, _loaded_char_path, curFighter, capped, job[3])



func _finish_char_load(button, miss, loaded_scene, char_path, fighter, capped = false, request = -1):
	if button != null and !is_instance_valid(button):
		button = null
	if miss == []:
		var target = button
		if target == null and bttContainer.has_node(fighter):
			target = bttContainer.get_node(fighter)
		if loaded_scene != null and target != null and is_instance_valid(target):
			target.character_scene = loaded_scene
		if loaded_scene != null and not (fighter in loadedChars):
			loadedChars.append(fighter)
			Global.name_paths[fighter] = char_path
	else:
		loadingLabel_stop()
	var stale = request >= 0 and request != _selection_request
	if !stale and miss == [] and button != null and isCustomChar(button.name) and !net_isCharacterAvailable(button.name):
		stale = true
	if !stale:
		if button != null:
			_on_button_mouse_entered(button)
		_update_import_warning()
		if miss == []:
			if button != null:
				if _should_warn_texture_cap(button, capped):
					_pending_texture_cap_button = button
					_show_texture_cap_warning()
				else:
					_select_loaded_character(button)
	loadingLabel_vanish()
	currentlyLoading = false
	_load_finishes_pending -= 1



func _instance_loaded_char(packed, char_path, fighter):
	if packed == null or char_path == "" or fighter in loadedChars:
		return null
	var char_scene = packed.instance()
	if char_scene == null:
		return null
	char_scene.name = fighter
	var scene = ModLoader.saveScene(char_scene, char_path)
	char_scene.queue_free()
	return scene


const IMPORT_THREADS = 6
const IMPORT_THREADS_MOBILE = 3

const TEXTURE_BATCH_BYTES = 256 * 1024 * 1024
const TEXTURE_BATCH_BYTES_MOBILE = 64 * 1024 * 1024
const TEXTURE_THREADS = 8
const TEXTURE_THREADS_MOBILE = 4

# preload, not load(), so exports that only include used resources keep these
const TextureDecoder = preload("res://bin/GDTextureDecoder.gdns")
const AudioImport = preload("res://modloader/AudioImport.gd")

func _preload_textures(scene_path, mod_folder):
	if TextureDecoder == null:
		return {"textures": [], "capped": false}
	var decoder = TextureDecoder.new()
	if typeof(decoder) != TYPE_OBJECT or decoder == null:
		return {"textures": [], "capped": false}

	var pngs = []
	var seen = {scene_path: true}
	var todo = [scene_path]
	while !todo.empty():
		for dep in ResourceLoader.get_dependencies(todo.pop_back()):
			dep = dep.split("::")[0]
			if seen.has(dep):
				continue
			seen[dep] = true
			if dep.get_extension() == "png":
				if dep.begins_with(mod_folder + "/") and !ResourceLoader.has_cached(dep):
					pngs.append(dep)
			elif dep.get_extension() in ["tscn", "tres", "scn", "res"]:
				todo.append(dep)

	var max_batch = TEXTURE_BATCH_BYTES_MOBILE if Global.is_mobile_device else TEXTURE_BATCH_BYTES
	var threads = int(clamp(OS.get_processor_count() - 1, 1, TEXTURE_THREADS_MOBILE if Global.is_mobile_device else TEXTURE_THREADS))
	var textures = []
	var capped = false
	var batch = []
	var batch_bytes = 0
	for png in pngs:
		var stex_path = ""
		if _import_index != null:
			stex_path = _import_index.get(png + ".import", "")
		else:
			var import_file = ConfigFile.new()
			if import_file.load(png + ".import") != OK:
				continue
			stex_path = import_file.get_value("remap", "path", "")
		if typeof(stex_path) != TYPE_STRING:
			continue
		var f = File.new()
		if stex_path == "" or f.open(stex_path, File.READ) != OK:
			continue
		var header = f.get_buffer(32)
		var data_format = header[16] | header[17] << 8 | header[18] << 16 | header[19] << 24 if header.size() == 32 else 0
		var mipmaps = header[20] | header[21] << 8 | header[22] << 16 | header[23] << 24 if header.size() == 32 else 0
		if (data_format & (3 << 20)) == 0 or mipmaps != 1 or header[6] | header[7] | header[10] | header[11] != 0:
			f.close()
			continue
		f.seek(0)
		var stex = f.get_buffer(f.get_len())
		f.close()
		batch.append([png, stex])
		batch_bytes += (stex[4] | stex[5] << 8) * (stex[8] | stex[9] << 8) * 4
		if batch_bytes >= max_batch:
			if _decode_texture_batch(decoder, batch, textures, threads):
				capped = true
			batch = []
			batch_bytes = 0
	if _decode_texture_batch(decoder, batch, textures, threads):
		capped = true
	return {"textures": textures, "capped": capped}

func _decode_texture_batch(decoder, batch, textures, threads):
	if batch.empty():
		return false
	var files = []
	for entry in batch:
		files.append(entry[1])
	var decoded = decoder.decode_stex(files, threads)
	var cap = max(0, int(Global.texture_cap))
	var capped = false
	for i in decoded.size():
		var d = decoded[i]
		if d == null:
			continue
		var image = Image.new()
		image.create_from_data(d[0], d[1], false, d[2], d[3])
		var full_size = Vector2(d[0], d[1])
		if cap > 0 and max(d[0], d[1]) > cap:
			var w = d[0]
			var h = d[1]
			while max(w, h) > cap and min(w, h) > 1:
				w = max(int(w / 2), 1)
				h = max(int(h / 2), 1)
				image.resize(w, h, Image.INTERPOLATE_NEAREST)
			capped = true
		var texture = ImageTexture.new()
		texture.create_from_image(image, d[4])
		if image.get_width() != int(full_size.x) or image.get_height() != int(full_size.y):
			texture.set_size_override(full_size)
		texture.take_over_path(batch[i][0])
		textures.append(texture)
	return capped

## Button functions ##

func getButtonHeight(_divisions):
	var h = 60
	if (_divisions > 5):
		_divisions = 5
	if (_divisions > 1):
		h = 76 / 2
		if (_divisions > 3):
			h = 140 / _divisions
	return h



func updateButtonHeight(_divisions):
	# There was a bunch of commented out code here
	# (depricated, kept for mod compatibility)
	pass



func _update_import_warning():
	if !importWarningLabel:
		return
	var keys = []
	for k in errorMessage.keys():
		var txt = k
		if $"%CharacterButtonContainer".has_node(k):
			txt = $"%CharacterButtonContainer".get_node(k).text
		if !(txt in keys):
			keys.append(txt)
	for k in importWarnings.keys():
		var txt = k
		if $"%CharacterButtonContainer".has_node(k):
			txt = $"%CharacterButtonContainer".get_node(k).text
		if !(txt in keys):
			keys.append(txt)
	if keys.empty():
		importWarningLabel.text = ""
		return
	var joined = ",".join(keys)
	
	importWarningLabel.text = "[!] Broken imports (user: try Options > Delete Character Cache / modder: fix your .import files): " + joined

# this function encapsulates character selection, to be called either when a character finishes loading or when pressing a base character button
func buffer_select(button):
	if isCustomChar(button.name) and !net_isCharacterAvailable(button.name):
		button.set_pressed_no_signal(false)
		return
	var data = get_character_data(button)
	var portrait_data = get_portrait_data(button)
	var display_data = get_display_data(button)
	
	display_character(current_player, display_data)
	selected_characters[current_player] = data
	
	portrait_data["use_extra_color_1"] = display_data.get("use_extra_color_1", false)
	portrait_data["extra_color_1"] = display_data.get("extra_color_1", Color.magenta)
	portrait_data["use_extra_color_2"] = display_data.get("use_extra_color_2", false)
	portrait_data["extra_color_2"] = display_data.get("extra_color_2", Color.magenta)
	
	$SelectionArt.animate_load_done(current_player)
	$SelectionArt.set_portrait(current_player, portrait_data["border_portrait"])
	$SelectionArt.set_background(current_player, portrait_data["border_background"])
	$SelectionArt.set_sfx_data(current_player, portrait_data["select_sfx"])
	$SelectionArt.set_style_params(current_player, portrait_data)
	
	if singleplayer and current_player == 1:
		current_player = 2
		$"%SelectingLabel".text = "P2 SELECT YOUR CHARACTER"
		$"%SelectingLabel".modulate = Color.red
	else :
		for button in buttons:
			button.disabled = true
		if singleplayer:
			$"%GoButton".disabled = false
	if not singleplayer:
		var match_style = $"%P1Display".get_style_for_match(randi()) if current_player == 1 else $"%P2Display".get_style_for_match(randi())
		Network.select_character(data, match_style)

# as of update 3.3, this function gets called on _process. hopefully in the future this can be added onto another init function
func createButtons():
	_buttons_dirty = false
	_create_buttons_queued = false
	updatedNetworkLists = false
	# in case there's no custom characters installed
	if (len(buttonsToLoad)) == 0:
		_Global.default_chars = len(bttContainer.get_children())
		return

	var prevBtts = bttContainer.get_children()
	var prevChars = []
	var prevCharNames = [] # to prevent duplicates

	for child in prevBtts:
		if (!isCustomChar(child.name) and !isCustomChar(child.text) and !(child.text in prevCharNames)):
			prevChars.append([child.character_scene, child.text])
			prevCharNames.append(child.text)
		child.free()

	_Global.default_chars = len(prevChars) # only real way of actually knowing

	loadedChars = []
	buttons = []

	# re-add default buttons
	for charInfo in prevChars:
		var button = preload("res://ui/CSS/CharacterButton.tscn").instance()
		button.character_scene = charInfo[0]
		$"%CharacterButtonContainer".add_child(button)
		UIManager.register_menu(self, [button])
		button.action_mode = BaseButton.ACTION_MODE_BUTTON_PRESS
		button.text = charInfo[1]
		button.name = charInfo[1]
	
	# add custom character buttons
	customCharNumber = 0
#	rows = 1

	for data in buttonsToLoad:
		addCharButton(data[0], data[1], data[2])
#		yield(get_tree(), "idle_frame")

	# set button actions
	for button in bttContainer.get_children():
		buttons.append(button)
		if not button.is_connected("pressed", self, "_on_button_pressed"):
			button.connect("pressed", self, "_on_button_pressed", [button])
			button.connect("mouse_entered", self, "_on_button_mouse_entered", [button])
	$ButtonSoundPlayer.add_container($"%CharacterButtonContainer")
	$ButtonSoundPlayer.setup()

## Ready and Process ##

# variables to be used on _process
var updatedNetworkLists = false
var createdButtons = false
var _buttons_dirty = false
var _create_buttons_queued = false

var buffer_go = false

func on_searched(text):
	# Now handled by BetterSearchBar
	# (depricated, kept for mod compatibility)
	pass



## General helper functions ##
#
#func getPageAmmount():
#	return 1 + floor(rows / (maxRows + 1))

func textureGet(imagePath):
	var image = Image.new()
	if image.load(imagePath) == OK:
		var full_size = Vector2(image.get_width(), image.get_height())
		var cap = max(0, int(Global.texture_cap))
		if cap > 0 and max(image.get_width(), image.get_height()) > cap:
			var w = image.get_width()
			var h = image.get_height()
			while max(w, h) > cap and min(w, h) > 1:
				w = max(int(w / 2), 1)
				h = max(int(h / 2), 1)
				image.resize(w, h, Image.INTERPOLATE_NEAREST)
		var tex = ImageTexture.new()
		tex.create_from_image(image, 0)
		if image.get_width() != int(full_size.x) or image.get_height() != int(full_size.y):
			tex.set_size_override(full_size)
		return tex
	if ResourceLoader.exists(imagePath):
		var imported = load(imagePath)
		if imported is Texture:
			return imported
	return 0

func isCustomChar(_name):
	return _name.find("F-") == 0

func getCharName(_fullName):
	if (_fullName.find("__") != -1):
		return _fullName.split("__")[1]
	return _fullName

func retro_charName(_name):
	if _name in name_to_index:
		return _name
	var realName = getCharName(_name)
	for k in name_to_index.keys():
		if getCharName(k) == realName:
			return k
	return ""

func char_index_for(_name):
	var index = name_to_index.get(_name)
	if index == null:
		index = name_to_index.get(retro_charName(_name))
	return index

func createLabel(_text, _name, _x, _y, _from = self):
	var label = Label.new()
	label.text = _text
	label.name = _name
	label.set_position(Vector2(_x, _y))
	_from.add_child(label)
	return label
## Custom network things ##

var enable_online_go = false
func net_async_loadOtherChar():
	print("there should be 2 of these")
	for c in selected_characters.values():
		if (c != null):
			if (isCustomChar(c.name)):
				var miss = _prepare_list_char(name_to_index[c.name], true)
				var loaded_scene = null
				if miss == []:
					loaded_scene = _instance_loaded_char(_loaded_char_packed, _loaded_char_path, curFighter)
				_load_finishes_pending += 1
				call_deferred("_finish_char_load", null, miss, loaded_scene, _loaded_char_path, curFighter)
				loadingText = "Character Loaded"

	if !Network.multiplayer_host:
		net_sendPacket("go_button_activate")
		#Network.rpc_("go_button_activate")
	else:
		$"%GoButton".show()
		$"%GoButton".connect("pressed", self, "net_startMatch")
		if enable_online_go:
			$"%GoButton".disabled = false
			enable_online_go = false

func net_startMatch():
	buffer_go = true
	net_sendPacket("go_button_pressed")
	#Network.rpc_("go_button_pressed")

func _on_css_packet_received(packet_name):
	if packet_name == "go_button_activate":
		if Network.is_host() and not singleplayer:
			enable_online_go = true
			if $"%GoButton".visible:
				$"%GoButton".disabled = false
	elif packet_name == "go_button_pressed":
		buffer_go = true

func net_updateModLists():
	Network.normal_mods = []
	Network.char_mods = []
	Network.normal_folders = []
	Network.char_folders = []
#	Network.generated_modlist = true
	var i = 0
	var zips_done = {}
	for mod in ModLoader.active_mods:
		# a zip with several mods has an entry per mod; count the zip once
		var zip_path = mod[mod.size() - 1].get("zip_path", "") if typeof(mod[mod.size() - 1]) == TYPE_DICTIONARY else ""
		if zip_path != "" and zips_done.has(zip_path):
			continue
		zips_done[zip_path] = true
		var has_char = false
		var has_server = false
		for folder in hash_folders.get(mod[0], [hash_to_folder[mod[0]]]):
			if folder in ModLoader.charFolders:
				has_char = true
				if !(folder in Network.char_folders):
					Network.char_folders.append(folder)
			elif server_folders.has(folder) or (!hash_folders.has(mod[0]) and mod[0] in serverMods):
				has_server = true
				if !(folder in Network.normal_folders):
					Network.normal_folders.append(folder)
		if has_char:
			Network.char_mods.append(mod[0])
		if has_server:
			Network.normal_mods.append(mod[0])
		i += 1

# this function gets called on main.gd
func net_loadReplayChars(_replayChars):
	var rc = _replayChars
	if rc == []:
		return
	for char_name in [rc[0], rc[1]]:
		if !isCustomChar(char_name):
			continue
		var index = char_index_for(char_name)
		if index != null:
			start_char_load(index)
	while not loads_settled():
		yield(get_tree(), "idle_frame")
	yield(get_tree(), "idle_frame")

var _avail_ready = false
var _avail_p1 = []
var _avail_p2 = []
var _avail_p1_folders = {}
var _avail_p2_folders = {}
var _avail_singleplayer = false
var _avail_lobby_id = 0
var _avail_lobby_charloader = false
var _avail_multiplayer = false
var _avail_steam = false
var _avail_charloader = false

func _folders_for_char_hashes(hashes):
	var folders = {}
	for h in hashes:
		if hash_folders.has(h):
			for f in hash_folders[h]:
				folders[f] = true
		elif hash_to_folder.has(h):
			folders[hash_to_folder[h]] = true
	return folders

func _refresh_char_availability():
	if (_avail_ready
			and _avail_singleplayer == singleplayer
			and _avail_lobby_id == SteamLobby.LOBBY_ID
			and _avail_lobby_charloader == SteamLobby.LOBBY_CHARLOADER_ENABLED
			and _avail_multiplayer == Network.multiplayer_active
			and _avail_steam == Network.steam
			and _avail_charloader == Network.charloader_enabled
			and _avail_p1 == Network.player1_chars
			and _avail_p2 == Network.player2_chars):
		return
	_avail_ready = true
	_avail_singleplayer = singleplayer
	_avail_lobby_id = SteamLobby.LOBBY_ID
	_avail_lobby_charloader = SteamLobby.LOBBY_CHARLOADER_ENABLED
	_avail_multiplayer = Network.multiplayer_active
	_avail_steam = Network.steam
	_avail_charloader = Network.charloader_enabled
	_avail_p1 = Network.player1_chars.duplicate()
	_avail_p2 = Network.player2_chars.duplicate()
	_avail_p1_folders = _folders_for_char_hashes(_avail_p1)
	_avail_p2_folders = _folders_for_char_hashes(_avail_p2)

func _char_is_available_cached(_charName):
	var custom = isCustomChar(_charName)
	if custom and !SteamLobby.LOBBY_CHARLOADER_ENABLED and SteamLobby.LOBBY_ID != 0:
		return false
	if custom and Network.multiplayer_active and !Network.steam and !Network.charloader_enabled:
		return false
	if (!singleplayer and custom and (_avail_p1.size() > 0 or _avail_p2.size() > 0)):
		var folder = name_to_folder.get(_charName)
		if folder == null:
			return false
		if !_avail_p1_folders.has(folder) or !_avail_p2_folders.has(folder):
			return false
	return true

func _clear_unavailable_custom_selection():
	var cleared_local = false
	for id in [1, 2]:
		var selection = selected_characters.get(id)
		if !(selection is Dictionary):
			continue
		var char_name = str(selection.get("name", ""))
		if !isCustomChar(char_name) or _char_is_available_cached(char_name):
			continue
		selected_characters[id] = null
		if id == current_player and !singleplayer:
			cleared_local = true
	if !cleared_local:
		return
	Network.rpc_("sync_character_selection", [Network.player_id, null, null])
	$SelectionArt.reset()
	var fallback = null
	for button in buttons:
		if !is_instance_valid(button) or isCustomChar(button.name):
			continue
		button.disabled = !_char_is_available_cached(button.name)
		if !button.disabled and fallback == null:
			fallback = button
	if fallback != null:
		_on_button_mouse_entered(fallback)

func net_isCharacterAvailable(_charName):
	_refresh_char_availability()
	return _char_is_available_cached(_charName)

func net_sendPacket(name):
	if (_Global.isSteamGame):
		var fullData = {"_packetName" : name}
		SteamLobby._send_P2P_Packet(SteamLobby.OPPONENT_ID, fullData)
	else:
		Network.rpc_(name)

## Import conversion things ##

# helper functions for hex values
func writeHex(_file, _hexList = [], _bits = 64):
	for h in _hexList:
		if _bits == 8:
			_file.store_8(h)
		elif _bits == 16:
			_file.store_8(h)
		elif _bits == 32:
			_file.store_16(h)
		else:
			_file.store_64(h)

var hexVal = { # yeah idk
	"0" : 0,
	"1" : 1,
	"2" : 2,
	"3" : 3,
	"4" : 4,
	"5" : 5,
	"6" : 6,
	"7" : 7,
	"8" : 8,
	"9" : 9,
	"A" : 10,
	"B" : 11,
	"C" : 12,
	"D" : 13,
	"E" : 14,
	"F" : 15
}

func writeStringHex(_file, _stringList = []):
	for s in _stringList:
		if (s[0] == "0" and s[1] == "x"):
			var num = _stringList.replace("0x", "").replace(" ", "")
			for i in len(num) / 2:
				var result = hexVal[num[i * 2]] * 16 + hexVal[num[i * 2 + 1]]
				_file.store_8(result)
		else:
			_file.store_string(s)

# save stex function taken from the aa_import plugin by lifelike
func save_stex(image, save_path):
	var tmppng = "%s-tmp.png" % [save_path]
	image.save_png(tmppng)
	var pngf = File.new()
	pngf.open(tmppng, File.READ)
	var pnglen = pngf.get_len()
	var pngdata = pngf.get_buffer(pnglen)
	pngf.close()
	Directory.new().remove(tmppng)
	var stexf = File.new()
	stexf.open(save_path, File.WRITE)
	stexf.store_string("GDST")
	stexf.store_32(image.get_width())
	stexf.store_32(image.get_height())
	stexf.store_32(0)
	stexf.store_32(0x07100000) # data format
	stexf.store_32(1) # nr mipmaps
	stexf.store_32(pnglen + 6)
	stexf.store_string("PNG ")
	stexf.store_buffer(pngdata)
	stexf.close()

# Same .stex as decoding the png and calling save_stex, but straight from the
# png file's own bytes: Godot decodes both to the same pixels, and skipping the
# decode + re-encode is most of a first-time character load. Returns false if
# the file doesn't look like a png (the caller then uses save_stex).
func save_stex_from_png(png_path, save_path):
	var pngf = File.new()
	if pngf.open(png_path, File.READ) != OK:
		return false
	var pnglen = pngf.get_len()
	var pngdata = pngf.get_buffer(pnglen)
	pngf.close()
	# png signature, then the IHDR chunk, which starts with width and height
	if pnglen < 24 or pngdata.subarray(0, 15).hex_encode() != "89504e470d0a1a0a0000000d49484452":
		return false
	var width = pngdata[16] << 24 | pngdata[17] << 16 | pngdata[18] << 8 | pngdata[19]
	var height = pngdata[20] << 24 | pngdata[21] << 16 | pngdata[22] << 8 | pngdata[23]
	var stexf = File.new()
	stexf.open(save_path, File.WRITE)
	stexf.store_string("GDST")
	stexf.store_32(width)
	stexf.store_32(height)
	stexf.store_32(0)
	stexf.store_32(0x07100000) # data format
	stexf.store_32(1) # nr mipmaps
	stexf.store_32(pnglen + 6)
	stexf.store_string("PNG ")
	stexf.store_buffer(pngdata)
	stexf.close()
	return true

# save sample function made specifically for char loader
func save_sample(og_file, dest_file):

	## READING ##
	var f = File.new()
	if f.open(og_file, File.READ) != OK:
		return false
	var fileLen = f.get_len()
	if fileLen < 44:
		f.close()
		return false

	# read channel number and sample rate
	f.seek(0x00000016)
	var channels = f.get_8()
	f.seek(0x00000018)
	var sRate = f.get_32()
	
	# get to the data header position (some files have text before the data header)
	var ind = 40
	f.seek(ind - 4)
	var data32 = f.get_32()
	while data32 != 1635017060: # this number is the word "data" spelled in hex
		ind += 1
		if ind + 4 > fileLen:
			f.close()
			return false
		f.seek(ind - 4)
		data32 = f.get_32()

	# get data chunk size
	f.seek(ind)
	var leng = f.get_32()
	if leng <= 0 or ind + 4 + leng > fileLen:
		f.close()
		return false
	
	# read the data
	f.seek(ind + 4)
	var fullWav = f.get_buffer(leng)
	if fullWav.size() == 0:
		f.close()
		return false

	leng = leng * 2 # this will be needed for later, some wav files only work when having a duplicate ammount of data (maybe it has to do with an odd number?)
	
	f.close()

	## WRITING ##
	f.open(dest_file, File.WRITE)

	# header
	f.store_buffer(sample_header)

	# MAGIC NUMBER TIME (I honestly have no idea why this needs to exist but without it the thing breaks so)
	# 02 -> is a mono file with 44100 sample rate
	# 03 -> is a stereo file with 44100 sample rate / is a mono file with a sample rate that isn't 44100
	# 04 -> is a stereo file with a sample rate that isn't 44100
	var numb = channels + 1
	if (sRate != 44100):
		numb += 1
	
	# store it on file
	writeHex(f, [0x00, numb, 0x00, 0x00], 8)
	
	# something idk
	writeHex(f, [34084860461568])
	f.store_8(0)
	
	# store the actual data
	f.store_32(leng)
	f.store_buffer(fullWav)

	# filling the whole duplicate chunk of data with 0x00, 64KB at a time
	var zeros = PoolByteArray([0])
	while zeros.size() < 65536:
		zeros.append_array(zeros)
	var left = leng / 2
	while left >= zeros.size():
		f.store_buffer(zeros)
		left -= zeros.size()
	if left > 0:
		f.store_buffer(zeros.subarray(0, left - 1))
	
	# standard bottomer(?)
	writeHex(f, [0x03, 0x00, 0x00, 0x00], 8)
	writeHex(f, [0x03, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00], 8)
	
	# storing some identifiers and their values, idk why they're so specific.
	if (sRate != 44100):
		writeHex(f, [0x07, 0x00, 0x00, 0x00, 0x03, 0x00, 0x00, 0x00], 8)
		f.store_32(sRate)
	
	if (channels == 2):
		writeHex(f, [0x08, 0x00, 0x00, 0x00, 0x02, 0x00, 0x00, 0x00], 8)
		writeHex(f, [0x01, 0x00, 0x00, 0x00], 8)
	
	# CLOSE!
	f.store_string("RSRC")
	f.close()

# save oggstr function by Supersonic#2382
func save_oggstr(og_file, dest_file):
	var f = File.new()
	f.open(og_file, File.READ)
	var _len = f.get_len()
	var buf = f.get_buffer(_len)
	f.close()

	f.open(dest_file, File.WRITE)
	f.store_buffer(oggstr_header)
	# Currently looping and loop_offset are part of the header and i'm not sure how exactly they're stored there.

	# This is probably not necessary anymore- i did this when i was confused at why it wasn't working
	# then it hit me- it was trying to save as stex at the time, and wasn't running this func at all
	var len_bytes = [_len&255,(_len&(65535))>>8,(_len&(16777216))>>16,_len>>24] 
	writeHex(f,len_bytes,8)
	f.store_buffer(buf)
	f.store_string("RSRC")
	f.close()
	

func _portrait_path_from_subresource(content, sub_id):
	var marker = "id=" + str(sub_id) + "]"
	var at = 0
	var block_start = -1
	while true:
		at = content.find("[sub_resource", at)
		if at == -1:
			break
		var line_end = content.find("\n", at)
		if line_end == -1:
			line_end = content.length()
		if content.substr(at, line_end - at).replace("\r", "").ends_with(marker):
			block_start = at
			break
		at = line_end
	if block_start == -1:
		return ""
	var block_end = content.find("\n[", block_start + 1)
	if block_end == -1:
		block_end = content.length()
	var block = content.substr(block_start, block_end - block_start)
	var ext_ind = block.find("ExtResource(")
	if ext_ind == -1:
		return ""
	var ext_start = ext_ind + 13
	var ext_end = block.find(")", ext_start)
	if ext_end == -1:
		return ""
	var ext_id = int(block.substr(ext_start, ext_end - ext_start).strip_edges())
	var ext_marker = "id=" + str(ext_id) + "]"
	for rawLine in content.split("\n"):
		var ext_line = rawLine.replace("\r", "").strip_edges()
		if ext_line.begins_with("[ext_resource") and ext_line.ends_with(ext_marker):
			var path_split = ext_line.split("path=\"")
			if path_split.size() > 1:
				return path_split[1].split("\" type=")[0]
	return ""

# this function finds the portrait image path inside a .tscn file, as well as the extra colors
func _importHolderPortrait(folder, scenePath, charName):
	var sc

	var f = File.new()
	f.open(scenePath, File.READ)
	var portPath = "res://characters/stickman/sprites/idle.png"
	var usesEx1 = false
	var usesEx2 = false
	var ex1Color = Color(0,0,0,1)
	var ex2Color = Color(0,0,0,1)
	var content = f.get_as_text()
	var portSource = 0
	var portSourceInd = content.find("character_portrait = ExtResource")
	var portSubSourceInd = content.find("character_portrait = SubResource")

	var usesEx1SourceInd = content.find("use_extra_color_1 = true")
	var usesEx2SourceInd = content.find("use_extra_color_2 = true")

	var ex1SourceInd = content.find("\nextra_color_1 = Color")
	var ex2SourceInd = content.find("\nextra_color_2 = Color")

	if (usesEx1SourceInd != -1):
		usesEx1 = true
	if (usesEx2SourceInd != -1):
		usesEx2 = true

	if (portSourceInd != -1):
		var startNumInd = portSourceInd + 33
		portSource = int(content.substr(startNumInd, content.find(" )", portSourceInd) - startNumInd))

		f.seek(0)
		var ids = ""
		var line = ""


		while ids != str(portSource) + "]":
			if f.eof_reached():
				sc = load("res://characters/BaseChar.tscn").instance()
				sc.name = "Error\ncharacter scene must be unedited"
				ModLoader.saveScene(sc, scenePath)
				sc.queue_free()

				return scenePath
				break
			line = f.get_line().replace("\n", "").replace("\r", "")
			var split = line.split("id=")
			if split.size() <= 1:
				continue
			ids = line.split("id=")[1]

		portPath = line.split("=")[1].split(" typ")[0].replace("\"", "")
	elif (portSubSourceInd != -1):
		var subStartNumInd = portSubSourceInd + 34
		var subId = int(content.substr(subStartNumInd, content.find(" )", portSubSourceInd) - subStartNumInd))
		var subPath = _portrait_path_from_subresource(content, subId)
		if subPath != "":
			portPath = subPath

	if (ex1SourceInd != -1):
		var startNumInd = ex1SourceInd + 24
		var ex1Source = content.substr(startNumInd, content.find(" )", ex1SourceInd) - startNumInd)
		var split = ex1Source.split(', ')
		ex1Color = Color(split[0].strip_edges(), split[1].strip_edges(), split[2].strip_edges(), split[3].strip_edges())

	if (ex2SourceInd != -1):
		var startNumInd = ex2SourceInd + 24
		var ex2Source = content.substr(startNumInd, content.find(" )", ex2SourceInd) - startNumInd)
		var split = ex2Source.split(', ')
		ex2Color = Color(split[0].strip_edges(), split[1].strip_edges(), split[2].strip_edges(), split[3].strip_edges())

	f.close()
	charPortrait[charName] = textureGet(portPath)
	charExColors[charName] = {}
	if usesEx1:
		charExColors[charName]["use_extra_color_1"] = true
		charExColors[charName]["extra_color_1"] = ex1Color
	if usesEx2:
		charExColors[charName]["use_extra_color_2"] = true
		charExColors[charName]["extra_color_2"] = ex2Color

# iterates through all paths listed in a .tscn file and checks if they exist
func _validateScene(scenePath, _modFolder):
	var f = File.new()
	var dir = Directory.new()
	f.open(scenePath, File.READ)
	var hintMsg = []
	var missing = []
	var line = "]"
	var sceneName = scenePath.replace(scenePath.get_base_dir() + "/", "")

	var otherScenes = [] # if any of these resources is a scene then it should also validate its files. any scene found on this scene will be queued and then validated
	while line.find("]") != -1:
		line = f.get_line().replace("\n", "").replace("\r", "")
		if line == "":
			break
		if (line.find("gd_scene") == 1): # this is the first line of the tscn file
			f.get_line() # skip the next line, that should be empty
			continue
		var resPath = line.split("path=\"")[1].split("\" type=")[0]
		loadingText = "Validating"+ sceneName +"..."
		if !dir.file_exists(resPath):
			if !ResourceLoader.exists(resPath):
				var fullMiss = resPath
				missing.append(fullMiss)
				if (resPath.find(_modFolder) == -1):
					hintMsg = [
						"## NOTICE: all of the following paths are being read from \"" + sceneName + "\".",
						"## godot automatically generates all of these paths depending on their location in the FileSystem tab."
					]
		elif resPath.find(".tscn") != -1:
			otherScenes.append(resPath) # queue scene
	
	for s in otherScenes: # validate queued scenes
		missing += _validateScene(s, _modFolder)
	return hintMsg + missing

# opening and loading packages, used for the .import file conversions. also adds a temp folder to be deleted afterwards
var p
# [mod name]-[author name]-[mod hash]-[game version][format].pck
# The format letter changes when what's in a cache changes, so old ones are
# rebuilt: "c" = has the import index (see _make_import_index).
const CHAR_CACHE_FORMAT = "c"

func _char_cache_name(md, mod_hash):
	return md.name.validate_node_name() + "-" + md.author.validate_node_name() + "-" + mod_hash + "-" + clVersion.validate_node_name() + CHAR_CACHE_FORMAT + ".pck"

# Whether a char_cache file name is some version of this mod's cache: the exact
# name and author, then a hash and a game version. (Matching on "starts with
# the name" also caught other mods whose names start the same way, by the same
# author, and deleted their caches.)
func _is_char_cache_of(file_name, md):
	var prefix = md.name.validate_node_name() + "-" + md.author.validate_node_name() + "-"
	if !file_name.begins_with(prefix) or !file_name.ends_with(".pck"):
		return false
	var rest = file_name.substr(prefix.length()).trim_suffix(".pck").split("-")
	return rest.size() == 2 and rest[0].length() == 32 and rest[0].is_valid_hex_number()

# Each mod's import is packed into its own file, which stays mounted for the
# rest of the session. (A single shared imagepack.pck got rewritten by the next
# character's import while the previous one was still mounted from it, breaking
# that character's files.) ModLoader clears these at startup.
const IMPORT_PACK_DIR = "user://mod_temp_packs"
var _import_pack_path = "user://imagepack.pck"


# What the cached-load checks and the texture preload need from a mod's
# .import files, worked out once when the cache is built and stored in it:
#   no_import: assets without a .import file
#   expected: {.import file: the file it says the importer generates}, for
#             .import files whose asset exists
# Neither can change while the cache is valid (its name has the zip's hash),
# and reading thousands of small files out of the zip on every load was slow.
var _import_index = null

func _scan_mod_folder(folder):
	var all = ModLoader._get_all_files(folder)
	var assets = []
	var imports = []
	for f in all:
		var ext = f.get_extension()
		if ext == "png" or ext == "wav" or ext == "ogg" or ext == "mp3":
			assets.append(f)
		elif ext == "import":
			imports.append(f)
	return {"all": all, "assets": assets, "imports": imports}

func _read_import_map(scan):
	var dir = Directory.new()
	var import_set = {}
	for f in scan.imports:
		import_set[f] = true
	var dests = {}
	var expected = {}
	for f in scan.imports:
		var asset_path = f.trim_suffix(".import")
		if !dir.file_exists(asset_path):
			continue
		var c = ConfigFile.new()
		if c.load(f) != OK:
			continue
		var dest = c.get_value("remap", "path")
		if typeof(dest) != TYPE_STRING or dest == "":
			continue
		dests[asset_path] = dest
		expected[f] = dest
	var no_import = []
	for a in scan.assets:
		if !import_set.has(a + ".import"):
			no_import.append(a + ".import")
	return {"dests": dests, "expected": expected, "no_import": no_import}


func _make_import_index(folder):
	var map = _read_import_map(_scan_mod_folder(folder))
	return {"no_import": map.no_import, "expected": map.expected}


func _convert_stex(asset_path, tmp_file):
	if !save_stex_from_png(asset_path, tmp_file):
		var img = Image.new()
		if img.load(asset_path) == OK:
			save_stex(img, tmp_file)


func _convert_stex_jobs(jobs):
	for job in jobs:
		_convert_stex(job[0], job[2])
	return jobs.size()


var _import_progress_done = 0
var _import_progress_total = 0
var _import_progress_label = ""

func _import_progress_text():
	if _import_progress_total <= 0:
		return "Loading " + _import_progress_label + "..."
	var pct = int((float(_import_progress_done) / _import_progress_total) * 100)
	return "Loading " + _import_progress_label + " - " + str(clamp(pct, 0, 100)) + "%"

func _convert_stex_parallel(jobs, label):
	if jobs.empty():
		return
	var max_threads = IMPORT_THREADS_MOBILE if Global.is_mobile_device else IMPORT_THREADS
	var threads = int(clamp(OS.get_processor_count() - 1, 1, max_threads))
	threads = int(min(threads, jobs.size()))
	if threads <= 1:
		for job in jobs:
			_convert_stex(job[0], job[2])
			_import_progress_done += 1
			loadingText = _import_progress_text()
		return
	var running = []
	for t in range(threads):
		var chunk = []
		var i = t
		while i < jobs.size():
			chunk.append(jobs[i])
			i += threads
		var th = Thread.new()
		if th.start(self, "_convert_stex_jobs", chunk) == OK:
			running.append([th, chunk.size()])
		else:
			for job in chunk:
				_convert_stex(job[0], job[2])
			_import_progress_done += chunk.size()
			loadingText = _import_progress_text()
	for entry in running:
		entry[0].wait_to_finish()
		_import_progress_done += entry[1]
		loadingText = _import_progress_text()

func _import_index_path(cache_path):
	return "res://.import/" + cache_path.get_file().trim_suffix(".pck") + ".charloader-index.json"

func _read_import_index(cache_path):
	var f = File.new()
	if f.open(_import_index_path(cache_path), File.READ) != OK:
		return null
	var parsed = JSON.parse(f.get_as_text())
	f.close()
	if parsed.error != OK or typeof(parsed.result) != TYPE_DICTIONARY:
		return null
	var index = parsed.result
	if typeof(index.get("no_import")) != TYPE_ARRAY or typeof(index.get("expected")) != TYPE_DICTIONARY:
		return null
	return index

func _import_start():
	p = PCKPacker.new()
	p.pck_start(_import_pack_path)

	var dir = Directory.new()
	dir.make_dir("user://mod_temp")

func _import_copy(destFile):
	var dir = Directory.new()
	dir.copy(_import_pack_path, destFile)

func _import_end():
	p.flush()

	ProjectSettings.load_resource_pack(_import_pack_path)

func _createImportFiles(folder, _charName, _charPath): # returns an array of missing files
	var dir = Directory.new()

	# if mod cache exists, just import it and return
	var md = ModLoader._readMetadata(folder + "/_metadata")
	var modName = md.name
	_import_index = null
	if (modName in charPackages.keys()):
		loadingText = "Loading Cached Package"
		ProjectSettings.load_resource_pack(charPackages[modName])
		var soft_issues = []
		var index = _read_import_index(charPackages[modName])
		if index == null: # a cache from before there was an index
			index = _make_import_index(folder)
		_import_index = index.expected
		# 1. every asset must have a .import sidecar
		soft_issues += index.no_import
		# 2. every .import's expected destination must exist (on disk or in pck)
		for f in index.expected:
			var expected = index.expected[f]
			if !dir.file_exists(expected) and !ResourceLoader.exists(expected):
				soft_issues.append(expected)
		# 3. the scene's referenced resources must exist
		soft_issues += _validateScene(_charPath, name_to_folder.get(curFighter, ""))
		if !soft_issues.empty():
			importWarnings[curFighter] = soft_issues
			print("Cache loaded for '" + curFighter + "' but validation found issues: ", soft_issues)
		else:
			importWarnings.erase(curFighter)
		return []

	var cache_name = _char_cache_name(md, folder_to_hash(folder))
	dir.make_dir_recursive(IMPORT_PACK_DIR)
	# unique per import: an earlier one may still be mounted (even for this mod)
	_import_pack_path = IMPORT_PACK_DIR.plus_file(cache_name.trim_suffix(".pck") + "-" + str(OS.get_ticks_usec()) + ".pck")
	_import_start()

	var scan = _scan_mod_folder(folder)
	var maps = _read_import_map(scan)

	var delList = [] # list of all the temp files that should be deleted once the conversion is done
	var missingFiles = []
	var packed = {}
	var jobs = []
	var stex_jobs = []

	for asset_path in scan.assets:
		if !maps.dests.has(asset_path):
			missingFiles.append(asset_path + ".import")
			continue
		var dest = maps.dests[asset_path]
		if dir.file_exists(dest):
			packed[dest] = true
			continue
		var split = dest.split("://.import/")
		if split.size() < 2:
			missingFiles.append(dest)
			continue
		var job = [asset_path, dest, "user://mod_temp/" + split[1]]
		jobs.append(job)
		if dest.ends_with(".stex"):
			stex_jobs.append(job)

	_import_progress_done = 0
	_import_progress_total = jobs.size()
	_import_progress_label = getCharName(_charName)
	_convert_stex_parallel(stex_jobs, getCharName(_charName))
	for job in jobs:
		if job[1].ends_with(".stex"):
			continue
		var c = ConfigFile.new()
		c.load(job[0] + ".import")
		if (job[1].ends_with(".oggstr") or job[1].ends_with(".mp3str")):
			if !AudioImport.save_compressed(job[0], job[2], c) and job[1].ends_with(".oggstr"):
				save_oggstr(job[0], job[2])
		else:
			if !AudioImport.save_wav(job[0], job[2], c):
				save_sample(job[0], job[2])
		_import_progress_done += 1
		loadingText = _import_progress_text()

	for job in jobs:
		if dir.file_exists(job[2]):
			p.add_file(job[1], job[2])
			delList.append(job[2])
			packed[job[1]] = true
		else:
			missingFiles.append(job[1])

	# include every file inside the res://[mod name]/.import folder to the package (not the same as the .import folder at the root of the zip)
	if (dir.dir_exists(folder + "/.import")):
		for f in scan.all:
			var at = f.find(".import/")
			if at == -1:
				continue
			p.add_file("res://.import/" + f.substr(at + 8), f)
	
	# what later loads of this cache need from the .import files (see _make_import_index)
	var index = {"no_import": maps.no_import, "expected": maps.expected}
	_import_index = index.expected
	var index_tmp = "user://mod_temp/import_index.json"
	var index_file = File.new()
	if index_file.open(index_tmp, File.WRITE) == OK:
		index_file.store_string(JSON.print(index))
		index_file.close()
		p.add_file(_import_index_path("user://char_cache/" + cache_name), index_tmp)
		delList.append(index_tmp)

	_import_end() # this will close the package and install it, leaving the .import folder files in their place

	for f in maps.expected:
		var expected = maps.expected[f]
		if packed.has(expected):
			continue
		if !dir.file_exists(expected) and !ResourceLoader.exists(expected):
			missingFiles.append(expected)
	
	for f in delList:
		dir.remove(f)
	dir.remove("user://mod_temp")
	
	missingFiles += _validateScene(_charPath, name_to_folder[curFighter])

	if (missingFiles == []):
		var cache_path = "user://char_cache/" + cache_name
		# never replace a good cache; another of this mod's characters may have made it
		if !dir.file_exists(cache_path):
			_import_copy(cache_path) # will cache the asset package for faster load times on subsequent sessions
		# so this mod's other characters use it instead of importing it all again,
		# which used to overwrite the cache with an empty package
		charPackages[modName] = cache_path

	return missingFiles
