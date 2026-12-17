extends "res://bordermanager/FullArtManager.gd"



onready var sfx_nodes = {
	1: [$"%LeftSFX1", $"%LeftSFX2"],
	2: [$"%RightSFX1", $"%RightSFX2"],
}

# global trim on per-character select sfx (~1/2 perceived loudness)
const SELECT_SFX_TRIM_DB = -10.0

# currently unused, planned for use
var swap_sides = false

var _fade_active = {1: false, 2: false}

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

	var cs = get_parent()
	if cs != null:
		for id in [1, 2]:
			_fade_active[id] = false
			var display_node = cs.get_node_or_null("%P1Display" if id == 1 else "%P2Display")
			if display_node != null and display_node.has_method("reset_portrait_reveal"):
				display_node.reset_portrait_reveal()

func _process(delta):
	var cs = get_parent()
	if cs == null:
		return
	var fade_enabled = Global.fade_sprites_on_character_select and Global.show_selection_art and visible
	var weight = 1.0 - pow(0.6, delta * 60.0)
	for id in [1, 2]:
		var art = $"%CharacterLeft" if id == 1 else $"%CharacterRight"
		var display_node = cs.get_node_or_null("%P1Display" if id == 1 else "%P2Display")
		if display_node == null:
			continue
		var portrait = display_node.get_node_or_null("%CharacterPortrait")
		if portrait == null:
			continue
		var fade_active = fade_enabled and cs.selected_characters.get(id) != null and art.texture != null and portrait.texture != null and portrait.is_visible_in_tree()
		if not fade_active:
			if _fade_active[id]:
				_fade_active[id] = false
				if display_node.has_method("reset_portrait_reveal"):
					display_node.reset_portrait_reveal()
			continue
		if not _fade_active[id]:
			_fade_active[id] = true
			if portrait.mouse_filter == Control.MOUSE_FILTER_IGNORE:
				portrait.mouse_filter = Control.MOUSE_FILTER_PASS
			if display_node.has_method("_on_portrait_mouse_entered") and portrait.get_global_rect().has_point(portrait.get_global_mouse_position()):
				display_node._on_portrait_mouse_entered()
		var revealed = display_node.has_method("is_portrait_revealed") and display_node.is_portrait_revealed()
		var target = 1.0 if revealed else 0.0
		var alpha = lerp(portrait.modulate.a, target, weight)
		if abs(alpha - target) < 0.001:
			alpha = target
		portrait.modulate = Color(portrait.modulate.r, portrait.modulate.g, portrait.modulate.b, alpha)



func apply_visibility_setting():
	visible = Global.show_selection_art

func animate_reveal(id :int):
	if not Global.show_selection_art:
		return
	var anim_player = $"%LeftAnimPlayer" if id == 1 else $"%RightAnimPlayer"
	anim_player.play("reveal")
	BorderManager.set_border_color(id, BorderManager.dark_color)



func animate_unreveal(id :int):
	var anim_player = $"%LeftAnimPlayer" if id == 1 else $"%RightAnimPlayer"
	anim_player.play("RESET")
	BorderManager.set_border_color(id, BorderManager.menu_color)



func animate_load_started(id :int):
	if not Global.show_selection_art:
		return
	var anim_player = $"%LeftLoadingAnimPlayer" if id == 1 else $"%RightLoadingAnimPlayer"
	anim_player.play("loop")



func animate_load_done(id :int):
	if not Global.show_selection_art:
		return
	var anim_player = $"%LeftLoadingAnimPlayer" if id == 1 else $"%RightLoadingAnimPlayer"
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

