extends "res://bordermanager/FullArtManager.gd"



onready var sfx_nodes = {
	1: [$"%LeftSFX1", $"%LeftSFX2"],
	2: [$"%RightSFX1", $"%RightSFX2"],
}

# global trim on per-character select sfx (~1/2 perceived loudness)
const SELECT_SFX_TRIM_DB = -10.0

# currently unused, planned for use
var swap_sides = false

var active_banners = { 1:null, 2:null }

# swaps that side's banner for a mod's scene, setting it null puts the default back
func show_custom_banner(id, scene):
	if is_instance_valid(active_banners[id]):
		active_banners[id].queue_free()
	active_banners[id] = null
	var side = $LeftOffset if id == 1 else $RightOffset
	side.visible = scene == null
	if scene == null:
		return
	var banner = scene.instance()
	add_child(banner)
	if id == 2:
		banner.mirror()
	active_banners[id] = banner

func _ready():
	for player_id in sfx_nodes:
		for node in sfx_nodes[player_id]:
			node.get_node("Timer").connect("timeout", node, "play")
	reset()



func reset():
	$"%LeftAnimPlayer".play("RESET")
	$"%RightAnimPlayer".play("RESET")
	$"%LeftLoadingAnimPlayer".play("RESET")
	$"%RightLoadingAnimPlayer".play("RESET")
	
	set_style_params(1, null)
	set_style_params(2, null)
	apply_style(1, null)
	apply_style(2, null)
	
	for player_id in sfx_nodes:
		for node in sfx_nodes[player_id]:
			node.stop()
			node.get_node("Timer").stop()
	# these 2 calls sets both side banners to their vanilla default
	show_custom_banner(1, null)
	show_custom_banner(2, null)


func apply_visibility_setting():
	visible = Global.show_selection_art

func animate_reveal(id :int):
	if not Global.show_selection_art:
		return
	var anim_player = $"%LeftAnimPlayer" if id == 1 else $"%RightAnimPlayer"
	if is_instance_valid(active_banners[id]):
		active_banners[id].animate_reveal(id) # checks to see if there is a scene, if so, call its func
	else:
		anim_player.play("reveal") # if not, just play the default banner
	BorderManager.set_border_color(id, BorderManager.dark_color)



func animate_unreveal(id :int):
	var anim_player = $"%LeftAnimPlayer" if id == 1 else $"%RightAnimPlayer"
	if is_instance_valid(active_banners[id]):
		active_banners[id].animate_unreveal(id)
	else:
		anim_player.play("RESET")
	BorderManager.set_border_color(id, BorderManager.menu_color)



func animate_load_started(id :int):
	if not Global.show_selection_art:
		return
	var anim_player = $"%LeftLoadingAnimPlayer" if id == 1 else $"%RightLoadingAnimPlayer"
	if is_instance_valid(active_banners[id]):
		active_banners[id].animate_load_started(id)
	else:
		anim_player.play("loop")



func animate_load_done(id :int):
	if not Global.show_selection_art:
		return
	var anim_player = $"%LeftLoadingAnimPlayer" if id == 1 else $"%RightLoadingAnimPlayer"
	if is_instance_valid(active_banners[id]):
		active_banners[id].animate_load_done(id)
	else:
		anim_player.play("load_done")



func set_sfx_data(id, sfx_data : Array):
	if not sfx_nodes.has(id):
		return
	var side_sfx_nodes = sfx_nodes[id]
	var sound_num = 0
	for entry in sfx_data:
		if not (entry is Dictionary):
			continue
		var used_sfx_node = side_sfx_nodes[sound_num]
		var sfx_timer :Timer = used_sfx_node.get_node("Timer")
		
		used_sfx_node.pitch_scale = entry.get("base_pitch", 0.0)
		used_sfx_node.pitch_scale_ = used_sfx_node.pitch_scale
		used_sfx_node.pitch_variation = entry.get("pitch_variation", 0.1)
		used_sfx_node.stream = entry.get("sfx", null)
		used_sfx_node.volume_db = entry.get("volume_db", -10) + SELECT_SFX_TRIM_DB
		sfx_timer.wait_time = max(entry.get("delay", 0), 0.00001)
		sfx_timer.start()
		
		sound_num += 1
		if sound_num >= 2: # max sounds
			break

