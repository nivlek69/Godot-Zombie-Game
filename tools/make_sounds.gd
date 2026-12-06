extends SceneTree
## Makes every sound effect and music track in res://audio/ from scratch,
## using maths instead of recordings, so they're all original.
##
## Run it again after changing anything here:
##   C:\Godot\Godot_v4.7.2-stable_win64_console.exe --headless --path . --script res://tools/make_sounds.gd
##
## You can also replace any .wav in audio/ with your own sound that has the
## same name; the game will use it.

const RATE := 22050
const OUT := "res://audio/"

var rng := RandomNumberGenerator.new()


# ================================================================ tiny DSP toolkit

## One-pole low-pass filter (removes high frequencies).
class LP:
	var y := 0.0
	var a := 0.0

	func _init(fc: float) -> void:
		set_fc(fc)

	func set_fc(fc: float) -> void:
		a = 1.0 - exp(-TAU * fc / 22050.0)

	func run(x: float) -> float:
		y += a * (x - y)
		return y


## State-variable band-pass filter (keeps a band around fc). Used for
## voices, metal clanks and wind.
class SVF:
	var low := 0.0
	var band := 0.0
	var f := 0.0
	var q := 0.0

	func _init(fc: float, resonance: float) -> void:
		set_fc(fc, resonance)

	func set_fc(fc: float, resonance: float) -> void:
		f = 2.0 * sin(PI * minf(fc, 4000.0) / 22050.0)
		q = 1.0 / resonance

	func bp(x: float) -> float:
		low += f * band
		var high := x - low - q * band
		band += f * high
		return band


func midi(note: float) -> float:
	return 440.0 * pow(2.0, (note - 69.0) / 12.0)


func buf(seconds: float) -> PackedFloat32Array:
	var b := PackedFloat32Array()
	b.resize(int(seconds * RATE))
	b.fill(0.0)
	return b


## Adds `src` into `dst` starting at `at` seconds. With wrap, anything past
## the end continues at the start (for seamless music loops).
func mix(dst: PackedFloat32Array, src: PackedFloat32Array, at: float, gain: float = 1.0, wrap: bool = false) -> void:
	var start := int(at * RATE)
	var n := dst.size()
	for i in src.size():
		var j := start + i
		if wrap:
			j = j % n
		elif j >= n:
			break
		dst[j] += src[i] * gain


func normalize(b: PackedFloat32Array, peak: float = 0.9) -> PackedFloat32Array:
	var m := 0.0
	for v in b:
		m = maxf(m, absf(v))
	if m > 0.0:
		var k := peak / m
		for i in b.size():
			b[i] *= k
	return b


func save(sound_name: String, b: PackedFloat32Array, loop: bool = false) -> void:
	normalize(b)
	if not loop:
		var fade := mini(int(0.01 * RATE), b.size())
		for i in fade:
			b[b.size() - 1 - i] *= float(i) / fade
	var bytes := PackedByteArray()
	bytes.resize(b.size() * 2)
	for i in b.size():
		bytes.encode_s16(i * 2, int(clampf(b[i], -1.0, 1.0) * 32767.0))
	var stream := AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = RATE
	stream.stereo = false
	stream.data = bytes
	stream.save_to_wav(ProjectSettings.globalize_path(OUT + sound_name + ".wav"))
	print("  made %s.wav (%.1f s)" % [sound_name, float(b.size()) / RATE])


func noise() -> float:
	return rng.randf_range(-1.0, 1.0)


# ================================================================ building blocks

func gunshot(length: float, crack_fc: float, thump_hz: float, tail_fc: float, tail_decay: float, crack_decay: float) -> PackedFloat32Array:
	var b := buf(length)
	var lp1 := LP.new(crack_fc)
	var lp2 := LP.new(tail_fc)
	var phase := 0.0
	for i in b.size():
		var t := float(i) / RATE
		var n := noise()
		var crack := lp1.run(n) * exp(-t * crack_decay) * 1.8
		if t < 0.003:
			crack += n
		var tail := lp2.run(n) * exp(-t * tail_decay) * 1.2
		phase += thump_hz * (1.0 + 1.5 * exp(-t * 50.0)) / RATE
		var thump := sin(TAU * phase) * exp(-t * 16.0)
		b[i] = tanh((crack + tail + thump * 0.9) * 1.4)
	# Slap-back echo off the town walls.
	var echo := b.duplicate()
	mix(b, echo, 0.11, 0.22)
	return b


func click(length: float = 0.02, bright: float = 3000.0) -> PackedFloat32Array:
	var b := buf(length)
	var lp := LP.new(bright)
	for i in b.size():
		var t := float(i) / RATE
		var n := noise()
		b[i] = (n - lp.run(n)) * exp(-t * 300.0)
	return b


func clank(length: float, fc: float, decay: float) -> PackedFloat32Array:
	var b := buf(length)
	var f := SVF.new(fc, 6.0)
	for i in b.size():
		var t := float(i) / RATE
		var n := noise()
		var v := f.bp(n) * exp(-t * decay) * 2.0
		v += (sin(TAU * fc * 0.5 * t) + 0.5 * sin(TAU * fc * 1.37 * t) + 0.3 * sin(TAU * fc * 2.71 * t)) * exp(-t * decay * 1.5) * 0.3
		if t < 0.002:
			v += n * 0.8
		b[i] = v
	return b


func rustle(length: float) -> PackedFloat32Array:
	var b := buf(length)
	var f := SVF.new(1500.0, 1.0)
	for i in b.size():
		var t := float(i) / RATE
		b[i] = f.bp(noise()) * sin(PI * t / length)
	return b


func thump(length: float, hz: float, decay: float, drop: float = 1.0) -> PackedFloat32Array:
	var b := buf(length)
	var phase := 0.0
	for i in b.size():
		var t := float(i) / RATE
		phase += hz * (1.0 + drop * exp(-t * 30.0)) / RATE
		b[i] = sin(TAU * phase) * exp(-t * decay)
	return b


func noise_burst(length: float, fc: float, decay: float) -> PackedFloat32Array:
	var b := buf(length)
	var lp := LP.new(fc)
	for i in b.size():
		var t := float(i) / RATE
		b[i] = lp.run(noise()) * exp(-t * decay)
	return b


## A zombie-ish voice: a buzzy sound shaped by "formant" filters (which make
## vowel sounds), with a rough growl and breath noise.
## formants: [[centre Hz, sharpness, loudness], ...]
func voice(length: float, f0_start: float, f0_end: float, formants: Array, growl_hz: float, breath: float, attack: float = 0.15) -> PackedFloat32Array:
	var b := buf(length)
	var filters := []
	for f in formants:
		filters.append(SVF.new(f[0], f[1]))
	var lp := LP.new(3000.0)
	var phase := 0.0
	for i in b.size():
		var t := float(i) / RATE
		var k := t / length
		var f0 := lerpf(f0_start, f0_end, k) * (1.0 + 0.04 * sin(TAU * 5.5 * t) + rng.randf_range(-0.03, 0.03))
		phase = fmod(phase + f0 / RATE, 1.0)
		var src := phase * 2.0 - 1.0
		src *= 0.6 + 0.4 * sin(TAU * growl_hz * t)
		src += noise() * breath
		var v := 0.0
		for j in filters.size():
			v += filters[j].bp(src) * formants[j][2]
		var env := minf(t / attack, 1.0) * clampf((length - t) / 0.3, 0.0, 1.0)
		env *= 0.8 + 0.2 * sin(TAU * 1.3 * t)
		b[i] = tanh(lp.run(v) * 2.0) * env
	return b


func whoosh(length: float, fc_start: float, fc_end: float) -> PackedFloat32Array:
	var b := buf(length)
	var f := SVF.new(fc_start, 1.5)
	for i in b.size():
		var t := float(i) / RATE
		if i % 32 == 0:
			f.set_fc(lerpf(fc_start, fc_end, t / length), 1.5)
		b[i] = f.bp(noise()) * sin(PI * t / length)
	return b


## A bell / chime note.
func bell(freq: float, length: float, decay: float) -> PackedFloat32Array:
	var b := buf(length)
	var partials := [[1.0, 1.0], [2.0, 0.5], [3.01, 0.25], [4.2, 0.12]]
	for i in b.size():
		var t := float(i) / RATE
		var v := 0.0
		for p in partials:
			v += sin(TAU * freq * p[0] * t) * p[1] * exp(-t * decay * p[0])
		b[i] = v * minf(t / 0.003, 1.0)
	return b


func soft_chord(notes: Array, length: float, attack: float) -> PackedFloat32Array:
	var b := buf(length)
	for i in b.size():
		var t := float(i) / RATE
		var v := 0.0
		for n in notes:
			var f := midi(n)
			v += sin(TAU * f * t) + 0.25 * sin(TAU * f * 2.0 * t)
		var env := minf(t / attack, 1.0) * clampf((length - t) / (length * 0.5), 0.0, 1.0)
		b[i] = v * env
	return b


## Several sawtooth waves (a rich, buzzy sound) through a low-pass filter.
func saw_chord(notes: Array, length: float, cutoff: float, attack: float, release: float, detune: float = 0.1) -> PackedFloat32Array:
	var b := buf(length + release)
	var freqs := PackedFloat64Array()
	var phases := PackedFloat64Array()
	for n in notes:
		for d in [-detune, detune]:
			freqs.append(midi(n + d))
			phases.append(rng.randf())
	var lp := LP.new(cutoff)
	var lp2 := LP.new(cutoff)
	for i in b.size():
		var t := float(i) / RATE
		if i % 64 == 0:
			lp.set_fc(cutoff * (0.75 + 0.25 * sin(TAU * t / 5.0)))
			lp2.a = lp.a
		var v := 0.0
		for k in freqs.size():
			phases[k] = fmod(phases[k] + freqs[k] / RATE, 1.0)
			v += phases[k] * 2.0 - 1.0
		var env := minf(t / attack, 1.0)
		if t > length:
			env *= maxf(0.0, 1.0 - (t - length) / release)
		b[i] = lp2.run(lp.run(v / freqs.size())) * env
	return b


# ================================================================ drums for the music

func kick() -> PackedFloat32Array:
	var b := buf(0.4)
	var phase := 0.0
	for i in b.size():
		var t := float(i) / RATE
		phase += (45.0 + 110.0 * exp(-t * 25.0)) / RATE
		b[i] = sin(TAU * phase) * exp(-t * 8.0)
		if t < 0.002:
			b[i] += noise() * 0.5
	return b


func snare() -> PackedFloat32Array:
	var b := buf(0.25)
	var f := SVF.new(1800.0, 0.7)
	for i in b.size():
		var t := float(i) / RATE
		b[i] = f.bp(noise()) * exp(-t * 18.0) * 1.5 + sin(TAU * 190.0 * t) * exp(-t * 25.0) * 0.6
	return b


func hat(length: float) -> PackedFloat32Array:
	var b := buf(length)
	var lp := LP.new(6000.0)
	for i in b.size():
		var t := float(i) / RATE
		var n := noise()
		b[i] = (n - lp.run(n)) * exp(-t * 60.0)
	return b


func bass_pluck(freq: float, length: float) -> PackedFloat32Array:
	var b := buf(length)
	var lp := LP.new(1200.0)
	var phase := 0.0
	for i in b.size():
		var t := float(i) / RATE
		if i % 32 == 0:
			lp.set_fc(200.0 + 1000.0 * exp(-t * 12.0))
		phase = fmod(phase + freq / RATE, 1.0)
		b[i] = lp.run(phase * 2.0 - 1.0) * exp(-t * 4.0) * minf(t / 0.005, 1.0)
	return b


# ================================================================ making everything

func _init() -> void:
	rng.seed = 1337
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT))
	var started := Time.get_ticks_msec()
	print("Making sounds...")
	_make_guns()
	_make_zombies()
	_make_player()
	_make_ui()
	_make_ambience()
	print("Making music...")
	_make_music()
	# Added later; made last so the sounds above come out exactly the same.
	_make_extras()
	_make_weather()
	print("Done in %.1f s." % ((Time.get_ticks_msec() - started) / 1000.0))
	quit()


func _make_guns() -> void:
	save("shot_pistol", gunshot(0.45, 3500.0, 140.0, 900.0, 9.0, 35.0))
	save("shot_smg", gunshot(0.3, 4500.0, 170.0, 1200.0, 14.0, 50.0))
	save("shot_rifle", gunshot(0.6, 3000.0, 110.0, 800.0, 7.0, 28.0))
	save("shot_lmg", gunshot(0.55, 2600.0, 95.0, 700.0, 8.0, 30.0))
	save("shot_magnum", gunshot(1.0, 2500.0, 65.0, 500.0, 4.5, 20.0))
	var shotgun := gunshot(1.1, 2000.0, 75.0, 600.0, 5.0, 18.0)
	mix(shotgun, clank(0.2, 1400.0, 30.0), 0.5, 0.25)
	mix(shotgun, clank(0.2, 1100.0, 30.0), 0.68, 0.25)
	save("shot_shotgun", shotgun)

	var reload := buf(1.1)
	mix(reload, clank(0.25, 1800.0, 30.0), 0.0)
	mix(reload, clank(0.25, 1200.0, 25.0), 0.45, 1.2)
	mix(reload, click(), 0.8)
	mix(reload, clank(0.15, 2500.0, 40.0), 0.85, 0.8)
	save("reload", reload)

	var dry := click(0.04, 2000.0)
	mix(dry, clank(0.04, 3000.0, 120.0), 0.0, 0.4)
	save("dry_fire", dry)

	var swap := rustle(0.18)
	mix(swap, clank(0.1, 2200.0, 50.0), 0.12, 0.5)
	save("switch", swap)

	var flesh := noise_burst(0.2, 600.0, 25.0)
	mix(flesh, thump(0.2, 90.0, 25.0), 0.0, 0.8)
	save("hit_flesh", flesh)

	var wall := click(0.03, 1500.0)
	mix(wall, noise_burst(0.1, 2500.0, 40.0), 0.0, 0.6)
	save("hit_wall", wall)


func _make_zombies() -> void:
	save("groan_1", voice(1.6, 85.0, 70.0, [[650.0, 5.0, 1.0], [1080.0, 6.0, 0.6], [2500.0, 8.0, 0.2]], 35.0, 0.3))
	save("groan_2", voice(1.2, 110.0, 80.0, [[350.0, 5.0, 1.0], [900.0, 6.0, 0.6], [2300.0, 8.0, 0.2]], 45.0, 0.3))
	save("groan_3", voice(2.0, 75.0, 62.0, [[500.0, 5.0, 1.0], [1300.0, 6.0, 0.5], [2600.0, 8.0, 0.2]], 28.0, 0.35, 0.4))
	save("screech", voice(0.9, 260.0, 420.0, [[900.0, 4.0, 1.0], [2200.0, 5.0, 0.7], [3200.0, 6.0, 0.3]], 70.0, 0.5, 0.05))
	save("roar", voice(1.8, 70.0, 50.0, [[500.0, 5.0, 1.0], [900.0, 6.0, 0.7], [2400.0, 8.0, 0.25]], 25.0, 0.6, 0.1))

	var boss := voice(2.8, 55.0, 38.0, [[450.0, 5.0, 1.0], [850.0, 6.0, 0.7], [2400.0, 8.0, 0.25]], 22.0, 0.7, 0.2)
	mix(boss, noise_burst(2.8, 150.0, 1.2), 0.0, 0.6)
	save("boss_roar", boss)

	var swipe := whoosh(0.3, 400.0, 2500.0)
	mix(swipe, voice(0.35, 130.0, 100.0, [[600.0, 5.0, 1.0], [1200.0, 6.0, 0.5]], 50.0, 0.4, 0.03), 0.0, 0.7)
	save("zombie_attack", swipe)

	var die := voice(1.1, 100.0, 45.0, [[550.0, 5.0, 1.0], [1000.0, 6.0, 0.6], [2400.0, 8.0, 0.2]], 30.0, 0.5, 0.03)
	mix(die, thump(0.4, 60.0, 12.0), 0.65, 0.8)
	mix(die, noise_burst(0.3, 500.0, 15.0), 0.65, 0.5)
	save("zombie_die", die)

	var rise := noise_burst(1.4, 120.0, 0.5)
	for k in 30:
		mix(rise, noise_burst(rng.randf_range(0.03, 0.08), 900.0, 60.0), rng.randf_range(0.0, 1.2), rng.randf_range(0.3, 1.0))
	save("zombie_rise", rise)


func _make_player() -> void:
	for n in 2:
		var step := thump(0.15, 70.0 + n * 12.0, 40.0, 0.3)
		mix(step, noise_burst(0.12, 400.0, 50.0), 0.0, 0.6)
		var gravel := buf(0.12)
		var f := SVF.new(2000.0 + n * 400.0, 1.2)
		for i in gravel.size():
			var t := float(i) / RATE
			gravel[i] = f.bp(noise()) * exp(-t * 30.0) * (0.5 + 0.5 * float(rng.randf() < 0.3))
		mix(step, gravel, 0.005, 0.5)
		save("footstep_%d" % (n + 1), step)

	var hurt := thump(0.4, 60.0, 12.0, 1.5)
	mix(hurt, noise_burst(0.3, 500.0, 20.0), 0.0, 0.8)
	save("hurt", hurt)

	var heart := thump(0.5, 55.0, 25.0, 0.5)
	mix(heart, thump(0.3, 50.0, 25.0, 0.5), 0.2, 0.7)
	save("heartbeat", heart)


func _make_ui() -> void:
	var tick := buf(0.05)
	for i in tick.size():
		var t := float(i) / RATE
		tick[i] = sin(TAU * 2600.0 * t) * exp(-t * 120.0)
	mix(tick, click(0.01), 0.0, 0.4)
	save("hitmarker", tick)

	var kill := bell(1600.0, 0.3, 18.0)
	mix(kill, bell(2400.0, 0.25, 20.0), 0.05, 0.7)
	save("killmarker", kill)

	var ui := click(0.03, 2000.0)
	mix(ui, thump(0.03, 1200.0, 200.0, 0.0), 0.0, 0.3)
	save("ui_click", ui)

	var crate := buf(2.2)
	var notes := [74, 77, 81, 86]
	for i in notes.size():
		mix(crate, bell(midi(notes[i]), 1.4, 3.0), i * 0.12)
	for k in 8:
		mix(crate, bell(midi(86 + [0, 3, 7, 12][k % 4]), 0.6, 6.0), 0.5 + k * 0.08, 0.25)
	save("crate", crate)

	var level := buf(2.0)
	var up := [72, 76, 79, 84, 88]
	for i in up.size():
		mix(level, bell(midi(up[i]), 1.2, 3.0), i * 0.09)
	mix(level, soft_chord([60, 64, 67, 72], 1.5, 0.2), 0.45, 0.4)
	save("levelup", level)

	var pickup := bell(880.0, 0.4, 7.0)
	mix(pickup, bell(1320.0, 0.35, 7.0), 0.07)
	save("pickup", pickup)

	save("revive", soft_chord([60, 64, 67, 72], 0.9, 0.25))

	var horn := saw_chord([33, 40, 45], 2.4, 700.0, 0.8, 1.0, 0.08)
	mix(horn, thump(3.0, 40.0, 3.0, 0.5), 0.0, 1.2)
	mix(horn, noise_burst(1.5, 200.0, 5.0), 0.0, 0.6)
	save("wave_start", horn)

	save("wave_clear", soft_chord([62, 66, 69, 74], 2.4, 0.5))

	var over := saw_chord([26], 3.0, 400.0, 0.5, 1.0)
	var falling := [57, 53, 50]
	for i in falling.size():
		mix(over, saw_chord([falling[i]], 0.4, 900.0, 0.02, 0.3), i * 0.5, 0.8)
	save("game_over", over)

	var blip := buf(0.5)
	for i in int(0.08 * RATE):
		var t := float(i) / RATE
		blip[i] += sin(TAU * 1000.0 * t) * 0.5
	for i in int(0.12 * RATE):
		var t := float(i) / RATE
		blip[i + int(0.12 * RATE)] += sin(TAU * 1500.0 * t) * 0.5
	mix(blip, _static(0.25), 0.25, 0.3)
	save("objective", blip)

	save("radio_static", _static(0.45))

	var done := buf(3.5)
	var arp := [62, 66, 69, 74, 78]
	for i in arp.size():
		mix(done, bell(midi(arp[i]), 1.5, 2.5), i * 0.1, 0.7)
	mix(done, saw_chord([50, 57, 62, 66], 2.2, 1400.0, 0.5, 0.8), 0.4, 0.8)
	save("chapter_done", done)


func _static(length: float) -> PackedFloat32Array:
	var b := buf(length)
	var f := SVF.new(2200.0, 0.8)
	for i in b.size():
		var t := float(i) / RATE
		var v := f.bp(noise())
		if rng.randf() < 0.003:
			v += noise() * 3.0
		b[i] = v * minf(t / 0.03, 1.0) * clampf((length - t) / 0.05, 0.0, 1.0)
	return b


func _make_ambience() -> void:
	var length := 24.0
	var wind := buf(length)
	var f := SVF.new(400.0, 1.2)
	for i in wind.size():
		var t := float(i) / RATE
		if i % 64 == 0:
			f.set_fc(400.0 + 250.0 * sin(TAU * t / 8.0) + 150.0 * sin(TAU * t / 3.0), 1.2)
		var amp := 0.5 + 0.3 * sin(TAU * t / 6.0) + 0.2 * sin(TAU * t / 2.4)
		wind[i] = f.bp(noise()) * amp
	save("ambience_wind", wind, true)


func _make_music() -> void:
	var bpm := 90.0
	var beat := 60.0 / bpm
	var bars := 12
	var bars_per_chord := 3
	var length := bars * 4 * beat
	# D minor: Dm, Bb, Gm, A
	var chords := [[50, 57, 65], [46, 53, 62], [43, 50, 58], [45, 52, 61]]

	# ---- calm layer: slow dark pads, distant bells, a soft pulse
	var calm := buf(length)
	for c in chords.size():
		var start := c * bars_per_chord * 4 * beat
		var seg := saw_chord(chords[c], bars_per_chord * 4 * beat, 600.0, 1.5, 2.0)
		mix(calm, seg, start, 1.0, true)
	var scale := [62, 65, 67, 69, 72, 74, 77]
	for slot in bars * 8:
		if rng.randf() < 0.13:
			var note: int = scale[rng.randi() % scale.size()]
			var b := bell(midi(note), 2.5, 1.6)
			mix(calm, b, slot * beat / 2.0, 0.35, true)
			mix(calm, b, slot * beat / 2.0 + beat * 0.75, 0.14, true)
	for bar in bars:
		var root: int = chords[int(bar / bars_per_chord)][0] - 12
		var pulse := buf(1.5)
		for i in pulse.size():
			var t := float(i) / RATE
			pulse[i] = sin(TAU * midi(root) * t) * minf(t / 0.05, 1.0) * exp(-t * 1.8)
		mix(calm, pulse, bar * 4 * beat, 0.8, true)
	save("music_calm", normalize(calm, 0.8), true)

	# ---- action layer: drums, driving bass, stabs (fades in during fights)
	var action := buf(length)
	var k := kick()
	var s := snare()
	var h_open := hat(0.08)
	var h_closed := hat(0.04)
	var pattern := [0, 0, 12, 0, 0, 12, 0, 7]
	for bar in bars:
		var chord: Array = chords[int(bar / bars_per_chord)]
		var root := float(chord[0] - 12)
		for e in 8:
			var t0 := (bar * 4 + e * 0.5) * beat
			mix(action, bass_pluck(midi(root + pattern[e]), beat * 0.48), t0, 0.55, true)
			mix(action, h_open if e % 2 == 1 else h_closed, t0, 0.22 if e % 2 == 1 else 0.12, true)
		for kb in [0.0, 2.0, 2.5]:
			mix(action, k, (bar * 4 + kb) * beat, 1.0, true)
		for sb in [1.0, 3.0]:
			mix(action, s, (bar * 4 + sb) * beat, 0.45, true)
		if bar % 4 == 3:
			for f in 4:
				mix(action, s, (bar * 4 + 3.0 + f * 0.25) * beat, 0.2 + 0.08 * f, true)
		if bar % 2 == 0:
			var high := []
			for n in chord:
				high.append(n + 12)
			mix(action, saw_chord(high, beat * 1.2, 2200.0, 0.01, 0.4), bar * 4 * beat, 0.3, true)
	save("music_action", normalize(action, 0.8), true)


## Grenades, knife, buying, power-ups, perks and doors.
func _make_extras() -> void:
	var boom := thump(2.2, 55.0, 2.5, 1.5)
	mix(boom, noise_burst(1.8, 900.0, 3.5), 0.0, 1.2)
	mix(boom, noise_burst(0.4, 3000.0, 12.0), 0.0, 0.6)
	for k in 14:
		mix(boom, noise_burst(rng.randf_range(0.03, 0.1), 1500.0, 50.0), rng.randf_range(0.15, 1.3), rng.randf_range(0.1, 0.4))
	save("explosion", normalize(boom))

	var toss := whoosh(0.35, 300.0, 1800.0)
	mix(toss, click(0.02, 2500.0), 0.0, 0.4)
	save("grenade_throw", toss)
	save("grenade_bounce", clank(0.15, 1600.0, 35.0))

	save("knife_swing", whoosh(0.25, 800.0, 4000.0))
	var stab := noise_burst(0.18, 700.0, 30.0)
	mix(stab, thump(0.15, 110.0, 30.0), 0.0, 0.8)
	mix(stab, clank(0.08, 3000.0, 60.0), 0.0, 0.2)
	save("knife_hit", stab)

	var buy := bell(1046.0, 0.5, 8.0)
	mix(buy, bell(1568.0, 0.5, 8.0), 0.08)
	mix(buy, clank(0.1, 3500.0, 50.0), 0.0, 0.4)
	save("buy", buy)

	var deny := buf(0.3)
	for i in deny.size():
		var t := float(i) / RATE
		deny[i] = (sin(TAU * 180.0 * t) + 0.5 * sin(TAU * 240.0 * t)) * exp(-t * 8.0) * 0.5
	save("deny", deny)

	var shimmer := buf(1.2)
	for k in 10:
		mix(shimmer, bell(midi(84 + [0, 4, 7, 11, 12][k % 5]), 0.5, 7.0), k * 0.07, 0.4)
	save("powerup_spawn", shimmer)

	var grab := buf(1.6)
	var arp := [67, 72, 76, 79, 84]
	for i in arp.size():
		mix(grab, bell(midi(arp[i]), 0.9, 4.0), i * 0.06, 0.8)
	mix(grab, soft_chord([55, 60, 64, 67], 1.2, 0.05), 0.0, 0.5)
	save("powerup", grab)

	var perk := buf(2.0)
	for k in 12:
		mix(perk, bell(rng.randf_range(400.0, 900.0), 0.15, 30.0), 0.1 + k * 0.06, 0.25)
	mix(perk, soft_chord([60, 63, 67, 70], 1.4, 0.3), 0.5, 0.7)
	save("perk", perk)

	var door := rustle(1.0)
	mix(door, clank(0.4, 700.0, 8.0), 0.0, 1.0)
	mix(door, clank(0.3, 500.0, 10.0), 0.6, 0.8)
	mix(door, thump(0.8, 50.0, 6.0, 0.5), 0.7, 0.9)
	save("door_open", normalize(door))


## Rain and thunder (added after the extras, so everything above stays the same).
func _make_weather() -> void:
	# Steady rain: a soft hiss, heavier drops pattering, and a low wash.
	var length := 20.0
	var rain := buf(length)
	var hiss := SVF.new(5200.0, 0.4)
	var wash := LP.new(400.0)
	for i in rain.size():
		var t := float(i) / RATE
		var swell := 0.85 + 0.1 * sin(TAU * t / 10.0) + 0.05 * sin(TAU * t / 4.0)
		rain[i] = (hiss.bp(noise()) * 0.55 + wash.run(noise()) * 0.5) * swell
	for k in 2600:
		var drop := noise_burst(rng.randf_range(0.006, 0.02), rng.randf_range(1800.0, 6000.0), 260.0)
		mix(rain, drop, rng.randf_range(0.0, length), rng.randf_range(0.05, 0.35), true)
	save("rain", rain, true)

	# Thunder: a sharp crack (when it's close), then a long rolling rumble.
	for v in 2:
		var length_t := 7.0
		var th := buf(length_t)
		var low := LP.new(110.0)
		var mid := LP.new(500.0)
		var roll := 0.0
		var roll_target := 1.0
		var close := v == 0
		for i in th.size():
			var t := float(i) / RATE
			if i % 900 == 0:
				roll_target = rng.randf_range(0.3, 1.0)
			roll = lerpf(roll, roll_target, 0.0015)
			var env_amp := minf(t / 0.25, 1.0) * exp(-t * 0.55) * roll
			th[i] = low.run(noise()) * 3.0 * env_amp + mid.run(noise()) * 0.6 * env_amp * exp(-t * 1.2)
		if close:
			mix(th, noise_burst(0.5, 4000.0, 9.0), 0.0, 0.9)
			mix(th, noise_burst(0.9, 1200.0, 5.0), 0.05, 0.7)
		save("thunder_%d" % (v + 1), th)