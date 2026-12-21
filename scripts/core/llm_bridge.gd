extends RefCounted
## Thin wrapper over the NobodyWho GDExtension. Dialogue loads this script dynamically and only when the
## extension is present, so a missing DLL can never break compilation of the rest of the game.

var model = null
var chat = null

func load_model(path: String, use_gpu: bool) -> bool:
	model = await NobodyWhoModel.create(path, {"use_gpu": use_gpu})
	return model != null

func begin_chat(system_prompt: String) -> bool:
	if model == null:
		return false
	if chat == null:
		chat = await NobodyWhoChat.create(model, {"system_prompt": system_prompt, "n_ctx": 2048})
		return chat != null
	await chat.reset_chat(system_prompt, [])
	return true

func ask(text: String):
	return await chat.ask(text)

func stop() -> void:
	if chat != null:
		chat.stop_generation()

func release() -> void:
	chat = null
	model = null
