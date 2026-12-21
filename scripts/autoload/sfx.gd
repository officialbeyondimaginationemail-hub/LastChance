extends Node
## Procedural sound effects: every sound is synthesised at startup (no audio files), then played from small pools.
## Sfx.play(name)            -> 2D/UI sound
## Sfx.play_at(name, pos)    -> positional sound in the 3D walk mode
## Sfx.loop(name, on)        -> looping beds (ambience, riot alarm)

const RATE := 22050
var _cache := {}
var _pool2d: Array = []
var _pool3d: Array = []
var _loops := {}
var _i2 := 0
var _i3 := 0
var enabled := true

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	for i in 10:
		var p := AudioStreamPlayer.new()
		p.bus = "Master"
		add_child(p)
		_pool2d.append(p)
	for i in 14:
		var p3 := AudioStreamPlayer3D.new()
		p3.unit_size = 4.0
		p3.max_distance = 40.0
		p3.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
		add_child(p3)
		_pool3d.append(p3)

func play(name: String, volume_db := 0.0, pitch := 1.0) -> void:
	if not enabled or DisplayServer.get_name() == "headless":
		return
	var p: AudioStreamPlayer = _pool2d[_i2 % _pool2d.size()]
	_i2 += 1
	p.stream = _sound(name)
	p.volume_db = volume_db
	p.pitch_scale = pitch * randf_range(0.96, 1.04)
	p.play()

func play_at(name: String, pos: Vector3, volume_db := 0.0, pitch := 1.0) -> void:
	if not enabled or DisplayServer.get_name() == "headless":
		return
	var p: AudioStreamPlayer3D = _pool3d[_i3 % _pool3d.size()]
	_i3 += 1
	p.stream = _sound(name)
	p.global_position = pos
	p.volume_db = volume_db
	p.pitch_scale = pitch * randf_range(0.95, 1.05)
	p.play()

func loop(name: String, on: bool, volume_db := -12.0) -> void:
	if DisplayServer.get_name() == "headless":
		return
	var p: AudioStreamPlayer = _loops.get(name)
	if on:
		if p == null:
			p = AudioStreamPlayer.new()
			var st: AudioStreamWAV = _sound(name).duplicate()
			st.loop_mode = AudioStreamWAV.LOOP_FORWARD
			st.loop_begin = 0
			st.loop_end = st.data.size() / 2
			p.stream = st
			add_child(p)
			_loops[name] = p
		p.volume_db = volume_db
		if not p.playing and enabled:
			p.play()
	elif p != null and p.playing:
		p.stop()

# ------------------------------------------------------------------ synthesis
func _sound(name: String) -> AudioStreamWAV:
	if not _cache.has(name):
		_cache[name] = _make(name)
	return _cache[name]

func _wav(samples: PackedFloat32Array) -> AudioStreamWAV:
	var data := PackedByteArray()
	data.resize(samples.size() * 2)
	for i in samples.size():
		var v := int(clampf(samples[i], -1.0, 1.0) * 32000.0)
		data.encode_s16(i * 2, v)
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = RATE
	w.stereo = false
	w.data = data
	return w

func _env(t: float, a: float, d: float) -> float:
	## attack / exponential decay envelope
	if t < a:
		return t / a
	return exp(-(t - a) / d)

func _make(name: String) -> AudioStreamWAV:
	var s := PackedFloat32Array()
	var lp := 0.0
	var lp2 := 0.0
	match name:
		"gunshot":
			var n := int(RATE * 0.55)
			s.resize(n)
			for i in n:
				var t := float(i) / RATE
				var noise := randf() * 2.0 - 1.0
				lp = lerpf(lp, noise, 0.55)
				var crack := noise * _env(t, 0.0005, 0.012)
				var body := lp * _env(t, 0.001, 0.07) * 0.9
				var thump := sin(TAU * 62.0 * t * (1.0 - t)) * _env(t, 0.002, 0.09)
				var tail := lp * 0.25 * exp(-t / 0.25)
				s[i] = (crack * 0.45 + body + thump * 0.9 + tail) * 0.6
		"taser":
			var n2 := int(RATE * 0.7)
			s.resize(n2)
			for i in n2:
				var t2 := float(i) / RATE
				var buzz := signf(sin(TAU * 55.0 * t2)) * 0.4 + (randf() * 2.0 - 1.0) * 0.6
				var crackle := 1.0 if randf() < 0.18 else 0.25
				s[i] = buzz * crackle * _env(t2, 0.005, 0.35) * 0.7
		"punch", "baton":
			var n3 := int(RATE * 0.25)
			s.resize(n3)
			var f0 := 95.0 if name == "punch" else 140.0
			for i in n3:
				var t3 := float(i) / RATE
				var noise3 := randf() * 2.0 - 1.0
				lp = lerpf(lp, noise3, 0.25)
				var knock := sin(TAU * f0 * t3) * _env(t3, 0.001, 0.05)
				var slap := lp * _env(t3, 0.0005, 0.02) * (1.6 if name == "baton" else 1.0)
				s[i] = (knock * 0.9 + slap) * 0.62
		"door_slide":
			var n4 := int(RATE * 1.1)
			s.resize(n4)
			for i in n4:
				var t4 := float(i) / RATE
				var noise4 := randf() * 2.0 - 1.0
				lp = lerpf(lp, noise4, 0.08)
				var rattle := (sin(TAU * 210.0 * t4) * 0.3 + sin(TAU * 333.0 * t4) * 0.2) * (0.5 + 0.5 * sin(TAU * 17.0 * t4))
				var roll := (lp * 2.0 + rattle * 0.4) * clampf(t4 / 0.1, 0.0, 1.0) * clampf((0.85 - t4) / 0.2, 0.0, 1.0)
				var clank := (sin(TAU * 420.0 * t4) * 0.6 + sin(TAU * 980.0 * t4) * 0.4) * _env(maxf(0.0, t4 - 0.85), 0.001, 0.08) * (1.0 if t4 > 0.85 else 0.0)
				s[i] = (roll * 0.55 + clank * 0.9) * 0.7
		"door_swing":
			var n5 := int(RATE * 0.6)
			s.resize(n5)
			for i in n5:
				var t5 := float(i) / RATE
				var creak := sin(TAU * (380.0 + 120.0 * sin(t5 * 9.0)) * t5) * 0.15 * clampf((0.45 - t5) * 4.0, 0.0, 1.0)
				var noise5 := randf() * 2.0 - 1.0
				lp = lerpf(lp, noise5, 0.1)
				var thud := (sin(TAU * 85.0 * t5) * 0.8 + lp) * _env(maxf(0.0, t5 - 0.45), 0.002, 0.06) * (1.0 if t5 > 0.45 else 0.0)
				s[i] = (creak + thud) * 0.6
		"lock":
			var n6 := int(RATE * 0.35)
			s.resize(n6)
			for i in n6:
				var t6 := float(i) / RATE
				var c1 := (sin(TAU * 1250.0 * t6) + sin(TAU * 2310.0 * t6) * 0.5) * _env(t6, 0.0005, 0.025)
				var c2 := (sin(TAU * 900.0 * t6) + sin(TAU * 1700.0 * t6) * 0.6) * _env(maxf(0.0, t6 - 0.12), 0.0005, 0.04) * (1.0 if t6 > 0.12 else 0.0)
				s[i] = (c1 + c2) * 0.35
		"step":
			var n7 := int(RATE * 0.12)
			s.resize(n7)
			for i in n7:
				var t7 := float(i) / RATE
				var noise7 := randf() * 2.0 - 1.0
				lp = lerpf(lp, noise7, 0.18)
				lp2 = lerpf(lp2, lp, 0.3)
				s[i] = (lp2 * 1.8 + sin(TAU * 70.0 * t7) * 0.4) * _env(t7, 0.003, 0.03) * 0.6
		"click":
			var n8 := int(RATE * 0.05)
			s.resize(n8)
			for i in n8:
				var t8 := float(i) / RATE
				s[i] = sin(TAU * 1800.0 * t8) * _env(t8, 0.0005, 0.008) * 0.35
		"wheel":
			var n9 := int(RATE * 0.09)
			s.resize(n9)
			for i in n9:
				var t9 := float(i) / RATE
				s[i] = sin(TAU * (500.0 + t9 * 3000.0) * t9) * _env(t9, 0.004, 0.03) * 0.25
		"reload":
			var na := int(RATE * 0.9)
			s.resize(na)
			for i in na:
				var ta := float(i) / RATE
				var c := 0.0
				for k in [0.05, 0.45, 0.75]:
					if ta > k:
						c += (sin(TAU * 1500.0 * (ta - k)) + (randf() * 2.0 - 1.0) * 0.5) * _env(ta - k, 0.0005, 0.03)
				s[i] = c * 0.35
		"empty":
			var nb := int(RATE * 0.08)
			s.resize(nb)
			for i in nb:
				var tb := float(i) / RATE
				s[i] = (sin(TAU * 2600.0 * tb) * 0.5 + (randf() * 2.0 - 1.0) * 0.3) * _env(tb, 0.0005, 0.012) * 0.5
		"alarm":
			var nc := int(RATE * 2.0)
			s.resize(nc)
			for i in nc:
				var tc := float(i) / RATE
				var ph := TAU * (620.0 * tc - 260.0 / (TAU * 0.5) * cos(TAU * 0.5 * tc))
				s[i] = (signf(sin(ph)) * 0.35 + sin(ph) * 0.4) * 0.35
		"ambience":
			var nd := int(RATE * 6.0)
			s.resize(nd)
			for i in nd:
				var td := float(i) / RATE
				var noise_d := randf() * 2.0 - 1.0
				lp = lerpf(lp, noise_d, 0.02)
				lp2 = lerpf(lp2, lp, 0.05)
				var hum := sin(TAU * 60.0 * td) * 0.12 + sin(TAU * 120.0 * td) * 0.05
				# loop-safe fades at both ends
				var edge := clampf(td / 0.2, 0.0, 1.0) * clampf((6.0 - td) / 0.2, 0.0, 1.0)
				s[i] = (lp2 * 1.5 + hum) * 0.5 * lerpf(1.0, edge, 0.35)
		"horn":
			var ne := int(RATE * 1.2)
			s.resize(ne)
			for i in ne:
				var te := float(i) / RATE
				var h := sin(TAU * 196.0 * te) + 0.6 * sin(TAU * 247.0 * te) + 0.3 * sin(TAU * 392.0 * te)
				s[i] = h * 0.22 * clampf(te / 0.05, 0.0, 1.0) * clampf((1.15 - te) / 0.15, 0.0, 1.0) * (1.0 if fmod(te, 0.6) < 0.45 else 0.0)
		"buzzer":
			var nf := int(RATE * 0.9)
			s.resize(nf)
			for i in nf:
				var tf := float(i) / RATE
				s[i] = signf(sin(TAU * 110.0 * tf)) * 0.25 * clampf((0.9 - tf) / 0.1, 0.0, 1.0)
		_:
			s.resize(10)
	return _wav(s)
