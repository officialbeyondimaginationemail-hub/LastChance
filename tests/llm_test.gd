extends SceneTree
## Smoke test for the local LLM. Run:
##   godot --headless --path . --script res://tests/llm_test.gd -- [cpu]
## Loads the GGUF through NobodyWho, opens a prisoner-style chat and streams a reply.

func _initialize() -> void:
	_run()

func _run() -> void:
	var use_gpu := true
	for a in OS.get_cmdline_user_args():
		if a == "cpu":
			use_gpu = false
	var path := ProjectSettings.globalize_path("res://models/prisoner-brain.gguf")
	print("model: ", path, " exists=", FileAccess.file_exists(path), " gpu=", use_gpu)
	var t0 := Time.get_ticks_msec()
	var model = await NobodyWhoModel.create(path, {"use_gpu": use_gpu})
	print("model loaded: ", model != null, " in ", Time.get_ticks_msec() - t0, " ms")
	if model == null:
		quit(1)
		return
	var sys := "You are Marcus \"Knuckles\" Holloway, a prisoner at Westmark Correctional. You are talking to the Warden. Stay in character. Reply in 1-3 short spoken sentences, no stage directions, no quotation marks. You are Furious and hungry. You were convicted of armed robbery. You hate the food."
	var t1 := Time.get_ticks_msec()
	var chat = await NobodyWhoChat.create(model, {"system_prompt": sys, "n_ctx": 2048})
	print("chat created: ", chat != null, " in ", Time.get_ticks_msec() - t1, " ms")
	if chat == null:
		quit(1)
		return
	for q in ["Warden: How are you holding up in here?", "Warden: I hear you're planning something. Talk."]:
		var t2 := Time.get_ticks_msec()
		var stream = await chat.ask(q)
		if stream == null:
			print("ask returned null")
			quit(1)
			return
		var out := ""
		var first := -1
		var n := 0
		while true:
			var tok = await stream.next_token()
			if tok == null:
				break
			if first < 0:
				first = Time.get_ticks_msec() - t2
			out += str(tok)
			n += 1
		print("Q: ", q)
		print("A: ", out.strip_edges())
		print("   first token %d ms, %d tokens, total %d ms" % [first, n, Time.get_ticks_msec() - t2])
	# reuse the same loaded model for a different "prisoner"
	var t3 := Time.get_ticks_msec()
	await chat.reset_chat("You are Dwayne, a cheerful wannabe rapper in prison. Reply in one short rhyming sentence.", [])
	var s2 = await chat.ask("Warden: What's up Dwayne?")
	var out2 := ""
	while true:
		var tk = await s2.next_token()
		if tk == null:
			break
		out2 += str(tk)
	print("reset+ask: ", out2.strip_edges(), "  (", Time.get_ticks_msec() - t3, " ms)")
	quit(0)
