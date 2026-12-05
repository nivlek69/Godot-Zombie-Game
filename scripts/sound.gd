extends Node
## Always loaded (an "autoload"). Plays sound effects and the music.
##
##   Sound.play("levelup")                     - a sound you hear everywhere (UI, your own gun)
##   Sound.play_at("groan_1", position)       - a sound in the 3D world (quieter far away)
##
## Sounds live in res://audio/<name>.wav (made by tools/make_sounds.gd).
## Drop in your own .wav with the same name to replace one.
##
## The music has two layers that always play in sync: a calm layer, and an
## action layer (drums and bass) that fades in when zombies are attacking.
## Call set_intensity(0..1) to control it.

const MAX_3D_SOUNDS := 40

var streams := {}
var music_calm: AudioStreamPlayer
var music_action: AudioStreamPlayer
var ambience: AudioStreamPlayer
var intensity := 0.0
var target_intensity := 0.0
var active_3d := 0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS # music keeps going when solo play is paused
	_setup_buses()
	var dir := DirAccess.open("res://audio")
	if dir:
		for file in dir.get_files():
			# Exported games list ".wav.import" files instead of ".wav".
			var file_name := file.trim_suffix(".import")
			if file_name.ends_with(".wav"):
				var key := file_name.get_basename()
				if not streams.has(key):
					var stream = load("res://audio/" + file_name)
					if stream:
						streams[key] = stream
	music_calm = _loop_player("music_calm", "Music")
	music_action = _loop_player("music_action", "Music")
	ambience = _loop_player("ambience_wind", "SFX")
	music_action.volume_db = -60.0
	ambience.volume_db = -16.0
	for p in [music_calm, music_action, ambience]:
		if p.stream:
			p.play()
	apply_settings()


func _process(delta: float) -> void:
	intensity = move_toward(intensity, target_intensity, delta * 0.4)
	if music_action:
		music_action.volume_db = linear_to_db(maxf(intensity, 0.001))
	if music_calm:
		music_calm.volume_db = linear_to_db(lerpf(0.9, 0.55, intensity))


## 0 = calm, 1 = full action music.
func set_intensity(value: float) -> void:
	target_intensity = clampf(value, 0.0, 1.0)


## Plays a sound that isn't in the 3D world (same loudness everywhere).
func play(sound_name: String, volume_db: float = 0.0, pitch_jitter: float = 0.04) -> void:
	if not streams.has(sound_name):
		return
	var p := AudioStreamPlayer.new()
	p.stream = streams[sound_name]
	p.bus = "SFX"
	p.volume_db = volume_db
	p.pitch_scale = 1.0 + randf_range(-pitch_jitter, pitch_jitter)
	add_child(p)
	p.finished.connect(p.queue_free)
	p.play()


## Plays a sound at a place in the world. Far-away sounds are quieter and muffled.
func play_at(sound_name: String, pos: Vector3, volume_db: float = 0.0, pitch_jitter: float = 0.06, pitch: float = 1.0) -> void:
	if not streams.has(sound_name) or active_3d >= MAX_3D_SOUNDS:
		return
	var scene := get_tree().current_scene
	if scene == null:
		return
	var p := AudioStreamPlayer3D.new()
	p.stream = streams[sound_name]
	p.bus = "SFX"
	p.volume_db = volume_db
	p.unit_size = 8.0
	p.max_distance = 60.0
	p.pitch_scale = pitch * (1.0 + randf_range(-pitch_jitter, pitch_jitter))
	scene.add_child(p)
	p.global_position = pos
	active_3d += 1
	p.tree_exiting.connect(func(): active_3d -= 1)
	p.finished.connect(p.queue_free)
	p.play()


## Reads volume settings from the profile.
func apply_settings() -> void:
	_set_bus_volume("Music", float(Profile.settings.get("music", 0.6)))
	_set_bus_volume("SFX", float(Profile.settings.get("sfx", 0.9)))


func _set_bus_volume(bus_name: String, linear: float) -> void:
	var idx := AudioServer.get_bus_index(bus_name)
	if idx >= 0:
		AudioServer.set_bus_volume_db(idx, linear_to_db(maxf(linear, 0.0001)))
		AudioServer.set_bus_mute(idx, linear <= 0.001)


func _setup_buses() -> void:
	for bus_name in ["Music", "SFX"]:
		if AudioServer.get_bus_index(bus_name) == -1:
			AudioServer.add_bus()
			var idx := AudioServer.bus_count - 1
			AudioServer.set_bus_name(idx, bus_name)
			AudioServer.set_bus_send(idx, "Master")


func _loop_player(sound_name: String, bus_name: String) -> AudioStreamPlayer:
	var p := AudioStreamPlayer.new()
	p.bus = bus_name
	if streams.has(sound_name):
		var stream: AudioStreamWAV = streams[sound_name].duplicate()
		stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
		stream.loop_begin = 0
		stream.loop_end = int(stream.get_length() * stream.mix_rate)
		p.stream = stream
	add_child(p)
	return p
