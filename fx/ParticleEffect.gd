extends Node2D

class_name ParticleEffect

const FPS = 60

export var free=true
export var one_shot = true
export var lifetime = 1.0
export var start_enabled = true

var emitting = true
var enabled = true
var tick = 0

# Modding hooks node (ParticleHooks or a subclass). Grabbed from the
# scene in _ready; see ParticleHooks.gd. Carried in fx/ParticleEffect.tscn
# (script overridden in fx/CustomTrailParticle.tscn).
var hooks = null

var sounds_played = {
	
}

onready var tick_timer = $Timer

func _ready():
	emitting = start_enabled
	for child in get_children():
		if child is Particles2D:
			child.one_shot = one_shot
			child.emitting = start_enabled
		elif child is CPUParticles2D:
			child.one_shot = one_shot
			child.emitting = start_enabled
		elif child is AnimatedSprite:
			child.playing = false
			child.frame = 0
		elif child is AudioStreamPlayer2D:
			sounds_played[child] = false
#		if child is Node2D:
#			child.set_material(get_material())
	if !ReplayManager.playback:
		set_enabled(false)
		if not tick_timer.is_connected("timeout", self, "on_tick_timer_timeout"):
			tick_timer.connect("timeout", self, "on_tick_timer_timeout")
	call_deferred("update_dir")
	# Gated on ModLoader.active — with mods off, hooks stays null so the
	# fire-sites skip (inert scene node just left unused). See ParticleHooks.gd.
	if ModLoader.active:
		hooks = get_node_or_null("Hooks")
		if hooks:
			hooks.host = self
			hooks.ready()

func update_dir():
	var timer = get_tree().create_timer(0.016)
	timer.connect("timeout", self, "on_update_timer_timeout")

func on_update_timer_timeout():
	for child in get_children():
		if child is CPUParticles2D:
			if scale.x < 0 or Utils.ang2vec(rotation).x < 0:
				child.gravity.x = -child.gravity.x

func set_speed_scale(speed):
	for child in get_children():
		if child.get("speed_scale") != null:
			child.speed_scale = speed

func on_tick_timer_timeout():
	if enabled:
		set_enabled(false)

func start_emitting():
	if hooks:
		hooks.start_emitting()
	show()
	emitting = true
	set_enabled(true)
	for child in get_children():
		if child is Particles2D:
			child.emitting = true
			child.restart()
		if child is CPUParticles2D:
			child.emitting = true
			child.restart()

func start():
	if hooks:
		hooks.start()
	start_emitting()
	for child in get_children():
		if child is AnimatedSprite:
			child.playing = false
			child.frame = 0


func stop_emitting():
#	emitting = false
	if hooks:
		hooks.stop_emitting()
	for child in get_children():
		if child is Particles2D:
			child.emitting = false
		if child is CPUParticles2D:
			child.emitting = false

func tick():
	if hooks:
		hooks.tick()
	set_enabled(true)
	tick_timer.start()
	tick += 1
	for child in get_children():
		if child is AnimatedSprite:
			# AnimatedSprite without frames (e.g., custom hitspark whose
			# config hasn't been applied yet) — skip rather than crash.
			if child.frames == null:
				continue
			if child.frames.get_frame_count(child.animation) > tick:
				child.frame = tick
			else:
				child.queue_free()
		if child is AudioStreamPlayer2D:
			if !child.playing and !sounds_played[child]:
				child.play()
				sounds_played[child] = true
	if free:
		if tick / 60.0 >= lifetime:
			queue_free()

func get_enabled():
	return enabled

func set_enabled(on):
	enabled = on
	set_process_internal(on)
	for child in get_children():
		if child is Particles2D:
			child.set_process_internal(on)
		elif child is CPUParticles2D:
			child.set_process_internal(on)
