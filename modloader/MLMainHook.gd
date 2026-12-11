extends Node



func _ready():
	_addModToggle(ModLoader.active)
#	if ModLoader.active:
#		#old
#		#_addModList()
#		#_addMisingList()
	if _should_build_modlist():
		var menu = _add_modlist()
		_populate_mod_menu(menu)
		_addMisingList()
	
	if ModLoader.has_merged_mod_installed and not ModLoader.shown_merged_mod_warning:
		_add_merged_mod_warning()
		ModLoader.shown_merged_mod_warning = true
		
	if ModLoader.active:
		_add_mod_options_menu()
	var ready_target = get_node_or_null("../..")
	if is_instance_valid(ready_target):
		yield(ready_target, "ready")
	call_deferred("late_init")



func _should_build_modlist() -> bool:
	return ModLoader.active or Global.load_modlist_when_mods_disabled



func late_init():
	if ModLoader.active:
		var ModOptions = get_node_or_null("../../ModOptions")
		if ModOptions == null or ModOptions.menu == null:
			return
		for key in ModOptions.menu.menus:
			ModOptions.menu.menus[key].emit_signal("late_init")



#Creates mod menu and places it in the options container
func _add_modlist():
	var menu = load("res://modloader/ModLoaderMenu.tscn").instance()
	var credits = load("res://modloader/ModLoaderCredits.tscn").instance()
	var uilayer = $"%OptionsContainer/.."
	uilayer.add_child_below_node($"%OptionsContainer", credits, true)
	uilayer.add_child_below_node($"%OptionsContainer", menu, true)
	menu.credits = credits
	menu.connect("uploader_clicked", uilayer, "on_workshop_uploader_clicked")
	var btn:Node = addMainMenuButton("Mod List")
	btn.connect("pressed", menu, "_mainmenu_button_pressed")
	var browse_btn:Node = addMainMenuButton("Mod Workshop")
	browse_btn.connect("pressed", menu, "_modio_clicked")
	return menu



func _add_mod_options_menu():
	var menu = load("res://SoupModOptions/ModOptionsMenu.tscn").instance()
	var uilayer = $"%OptionsContainer/.."
	uilayer.add_child_below_node($"%OptionsContainer", menu, true)
	
	var btn:Node = addMainMenuButton("Mod Options")
	
	btn.connect("pressed", menu, "_mainmenu_button_pressed")



func _add_merged_mod_warning():
	var container = load("res://modloader/MergedModAlert.tscn").instance()
	$"%MainMenu".add_child(container)
	for mod_name in ModLoader.merged_mods_detected:
		var friendly_name = ModLoader.known_merged_mod_names[mod_name]
		container.add_mod_name(friendly_name)



#Calls function from ModLoaderMenu.gd to populate list of mods
func _populate_mod_menu(menu):
	if ModLoader.active:
		for mod in ModLoader.all_mods:
			menu.add_mod(mod)
	menu.file_manager._restore_current_state()



func _addModList():
	# add the mod list container
	var list = addContainer("ModListContainer", "Mod List")

	# add the contents into it
	var close = generateButton("Close")
	
	# close button function
	close.connect("pressed", self, "_modlist_closebutton_pressed")
	
	# add close button to title bar
	list.get_node("VBoxContainer").get_node("TitleBar").get_node("Title").add_child(close)
	# add list into contents
	var xbox = VBoxContainer.new()
	xbox.name = "XBoxContainer"
	
	var label = Label.new()
	label.text = "ModLoader by ZT2wo#9157 and Ted#0420"
	label.align = Label.ALIGN_CENTER
	label.modulate.a = 0.25
	list.list_container.add_child(label)
	#list.get_node("VBoxContainer").get_node("Contents").add_child(xbox)
	# add content into contents list
	for entry in ModLoader.active_mods:
		var mod = entry.duplicate()
		var info = addContainer("ModInfoContainer", "Mod Info")
		var modclose = generateButton("Close")
		#var b = generateLabel(mod[2].friendly_name, 1) # generate a button with that name ## 1 = ALIGN_CENTER
		if mod.size() > 2:
			mod.pop_at(1)
		var b = generateButton(mod[1].friendly_name)
		list.list_container.add_child(b) # and add it
		b.connect("pressed", self, "_mod_button_pressed", [info])
		modclose.connect("pressed", self, "_mod_closebutton_pressed", [info])
		info.get_node("VBoxContainer").get_node("TitleBar").get_node("Title").add_child(modclose)
		var xbox2 = VBoxContainer.new()
		xbox2.name = "XBoxContainer"

		#Create contents 
		info.get_node("VBoxContainer").get_node("Contents").add_child(xbox2)
		var name = "Name: " + mod[1].friendly_name
		var name_lab = generateLabel(name, 0)
		var desc_header = generateLabel("Description: ", 0)
		var desc = mod[1].description
		var desc_lab = generateRichLabel(desc)
		var auth = "Author: " + mod[1].author
		var auth_lab = generateLabel(auth, 0)
		var ver = "Version: " + mod[1].version
		var ver_lab = generateLabel(ver, 0)
		var infoBox = info.get_node("VBoxContainer").get_node("Contents").get_node("XBoxContainer")
		infoBox.add_child(name_lab)
		infoBox.add_child(auth_lab)
		infoBox.add_child(ver_lab)
		infoBox.add_child(desc_header)
		infoBox.add_child(desc_lab)
		if not mod[1].requires.empty():
			var req = "Requires: " + str(mod[1].requires)
			var req_lab = generateLabel(req, 0)
			info.get_node("VBoxContainer").get_node("Contents").get_node("XBoxContainer").add_child(req_lab)

	#Shows the mods that are disabled because of missing dependencies
	for missing in ModLoader.mods_w_missing_depend:
		var b = generateButton(missing + " (Disabled Missing Dependencies)")
		b.set("custom_colors/font_color_disabled", Color(1,0,0,.8))
		b.disabled = true
		list.list_container.add_child(b) # and add it

	for mod_name in ModLoader.mods_w_load_errors:
		var b = generateButton(mod_name + " (Disabled: " + str(ModLoader.mods_w_load_errors[mod_name]) + ")")
		b.set("custom_colors/font_color_disabled", Color(1,0,0,.8))
		b.disabled = true
		list.list_container.add_child(b)
	
	# add the button into the main menu
	var btn = addMainMenuButton("Mod List")
	# function for the button
	btn.connect("pressed", self, "_modlist_button_pressed")



#Main Menu button and Mod Toggle
#needed
func addMainMenuButton(_text):
	# generating the button
	var button_mainmenu = generateButton(_text)
	# adding it to the scene
	button_mainmenu.flat = false
	var main_menu = $"%MainMenu"
	main_menu.get_node("ModListButtonContainer").add_child(button_mainmenu, true)
	UIManager.register_menu(main_menu, [button_mainmenu])
	get_tree().get_root().get_node("Main/UILayer/ButtonSoundPlayer").add_container($"%MainMenu".get_node("ModListButtonContainer"))
	
	return button_mainmenu



#needed
func _addModToggle(moddedState):
	var modToggleBtn = $"%ModToggle"
	modToggleBtn.pressed = moddedState
	modToggleBtn.connect("pressed", self, "_toggle_mods_active", [modToggleBtn])



#needed
func _toggle_mods_active(btn):
	var modded_state := {"modsEnabled": true, "lastLaunchOk": true}
	
	var file = File.new()
	if file.file_exists("user://modded.json"):
		if file.open("user://modded.json", File.READ) == OK:
			var parsed = JSON.parse(file.get_as_text())
			file.close()
			if parsed.error == OK and typeof(parsed.result) == TYPE_DICTIONARY:
				modded_state = parsed.result
	
	modded_state["modsEnabled"] = btn.pressed
	
	var out = File.new()
	if out.open("user://modded.json", File.WRITE) == OK:
		out.store_string(JSON.print(modded_state, "  "))
		out.close()



func generateContainer(name_gen):
	var _container = preload("res://modloader/ModLoaderWindow.tscn").instance()
	_container.name = name_gen
	return _container



func generateLabel(text_gen, align):
	var _label = Label.new()
	_label.text = text_gen
	_label.align = align
	return _label



func generateRichLabel(text_gen):
	var _richLabel = load("res://modloader/ModdedRichText.gd").new()
	_richLabel.bbcode_enabled= true
	_richLabel.bbcode_text = text_gen
	var pulseFX = RichTextPulse.new()
	var rainFX = RichTextRain.new()
	var ghostFX = RichTextGhost.new()
	_richLabel.install_effect(pulseFX)
	_richLabel.install_effect(rainFX)
	_richLabel.install_effect(ghostFX)
	return _richLabel



func generateButton(text_gen):
	var _button = Button.new()
	_button.text = text_gen
	_button.flat = true
	_button.set("mouse_default_cursor_shape", 2) #CURSOR_POINTING_HAND
	_button.set("custom_colors/font_color_hover", Color(100.0, 0.2, 0.23, 1.0))
	return _button



func generateCheckButton(text_gen):
	var _checkButton = CheckButton.new()
	_checkButton.text = text_gen
	return _checkButton



func addContainer(_name, _text):
	var container = generateContainer(_name)
	$"%MainMenu".add_child(container)
	container.get_node("VBoxContainer").get_node("TitleBar").get_node("Title").text = _text
	container.set("visible", false)
	return container



func _addMisingList():
	var mod_w_missing = ModLoader.mods_w_missing_depend
	var list = addContainer("ModMissingContainer", "Mod Missing Dependecies")
	var close = generateButton("Close")
	close.connect("pressed", list, "hide")
	list.get_node("VBoxContainer").get_node("TitleBar").get_node("Title").add_child(close)
	if mod_w_missing.size() > 0 or ModLoader.mods_w_load_errors.size() > 0:
		for missing in mod_w_missing:
			var label = Label.new()
			label.text = missing + ": Missing Dependency: " + str(mod_w_missing.get(missing))
			list.list_container.add_child(label)
		for mod_name in ModLoader.mods_w_load_errors:
			var label = Label.new()
			label.text = mod_name + ": " + str(ModLoader.mods_w_load_errors[mod_name])
			list.list_container.add_child(label)
		$"%MainMenu".get_node("ModMissingContainer").set("visible", true)

