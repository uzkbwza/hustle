extends "res://main.gd"

# delete character cache button
func _ready():
	var mod_toggle = $"%ModToggle" if has_node("%ModToggle") else null
	var container = mod_toggle.get_parent() if mod_toggle else null

	if container and container.get_node_or_null("DeleteCache") == null:
		var btt = Button.new()
		btt.name = "DeleteCache"
		btt.text = "delete character cache"
		container.add_child(btt)
		container.move_child(btt, mod_toggle.get_index())
		btt.connect("pressed", self, "_delete_char_cache", [btt])

func _delete_char_cache(btt):
	var dir = Directory.new()
	_Global.css_instance.charPackages = {}
	if dir.dir_exists("user://char_cache"):
		for f in ModLoader._get_all_files("user://char_cache"):
			dir.remove(f)
		dir.remove("user://char_cache")
	if dir.dir_exists("user://mod_temp_packs"):
		for f in ModLoader._get_all_files("user://mod_temp_packs"):
			dir.remove(f)
		dir.remove("user://mod_temp_packs")
	get_tree().quit()
