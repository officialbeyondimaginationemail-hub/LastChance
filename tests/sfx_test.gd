extends SceneTree
## Synthesises every sound effect and checks length, peak and loudness (no silent, clipped or NaN sounds).
func _initialize() -> void:
	var sfx = root.get_node("Sfx")
	var fails := 0
	var dir := "user://"
	if OS.get_cmdline_user_args().size() > 0:
		dir = OS.get_cmdline_user_args()[0]
	for n in ["gunshot", "taser", "punch", "baton", "door_slide", "door_swing", "lock", "step", "click", "wheel", "reload", "empty", "alarm", "ambience", "horn", "buzzer"]:
		var t0 := Time.get_ticks_msec()
		var w: AudioStreamWAV = sfx._sound(n)
		var ms := Time.get_ticks_msec() - t0
		var d := w.data
		var cnt := d.size() / 2
		var peak := 0.0
		var sq := 0.0
		for i in cnt:
			var v := float(d.decode_s16(i * 2)) / 32768.0
			peak = maxf(peak, absf(v))
			sq += v * v
		var rms := sqrt(sq / maxf(1.0, cnt))
		var ok := cnt > 100 and peak > 0.05 and peak < 0.999 and rms > 0.005
		print("%s %-11s %5.2fs  peak %.2f  rms %.3f  (%d ms)" % ["OK  " if ok else "BAD ", n, float(cnt) / w.mix_rate, peak, rms, ms])
		w.save_to_wav(dir.path_join("sfx_%s.wav" % n))
		if not ok:
			fails += 1
	print("RESULT: %d bad sound(s)" % fails)
	quit(1 if fails > 0 else 0)
