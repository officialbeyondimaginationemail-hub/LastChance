class_name ChatWindow
extends PanelContainer
## Free-form conversation with one prisoner, typed in v1. Replies come from the local LLM (or scripted fallback).

signal closed

var prisoner: Prisoner = null
var _log: RichTextLabel
var _input: LineEdit
var _head: Label
var _mood: Label
var _status: Label
var _live := ""
var _send_btn: Button

func _ready() -> void:
	custom_minimum_size = Vector2(620, 330)
	add_theme_stylebox_override("panel", UIKit.modal_box())
	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 6)
	add_child(root)
	var head := HBoxContainer.new()
	root.add_child(head)
	_head = UIKit.label("", 16, UIKit.AMBER)
	_head.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(_head)
	_mood = UIKit.label("", 12, UIKit.TEXT)
	head.add_child(_mood)
	head.add_child(UIKit.button("Leave", close))
	_status = UIKit.label("", 11, UIKit.DIM)
	root.add_child(_status)
	_log = RichTextLabel.new()
	_log.bbcode_enabled = true
	_log.scroll_following = true
	_log.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_log.add_theme_stylebox_override("normal", UIKit.box(Color(0.04, 0.045, 0.06), UIKit.LINE, 3, 1, 8))
	root.add_child(_log)
	var quick := HBoxContainer.new()
	quick.add_theme_constant_override("separation", 4)
	root.add_child(quick)
	for q in [["How are you holding up?", "How are you holding up?"], ["Be straight with me", "Please, be straight with me. I want to help if I can."], ["Any plans?", "I hear someone is planning something. Any plans of escape?"], ["Who runs with you?", "Which gang are you with? Who is your leader?"], ["Threaten", "Step out of line again and you'll regret it. I'll put you in the hole."]]:
		var b := UIKit.button(q[0], func(): _send(q[1]))
		b.add_theme_font_size_override("font_size", 11)
		quick.add_child(b)
	var line := HBoxContainer.new()
	root.add_child(line)
	_input = LineEdit.new()
	_input.placeholder_text = "Say something to the prisoner... (Enter to send)"
	_input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_input.text_submitted.connect(func(t): _send(t))
	line.add_child(_input)
	_send_btn = UIKit.button("Say", func(): _send(_input.text))
	line.add_child(_send_btn)
	Dialogue.reply_streaming.connect(_on_stream)
	Dialogue.reply_finished.connect(_on_done)
	Dialogue.status_changed.connect(func(_t): _update_status())

func open_with(p: Prisoner) -> void:
	prisoner = p
	_head.text = "Talking to %s" % p.display_name()
	_log.clear()
	_log.append_text("[color=#8a8f9c][i]You face %s. Nearby inmates can overhear.[/i][/color]\n" % p.display_name())
	for e in p.chat_log.slice(maxi(0, p.chat_log.size() - 6)):
		_append(e.who, e.text)
	show()
	_update_status()
	_refresh_mood()
	_input.grab_focus()
	if Dialogue.use_llm:
		Dialogue.warm_up()

func close() -> void:
	hide()
	prisoner = null
	_input.release_focus()
	closed.emit()

func _update_status() -> void:
	_status.text = Dialogue.status_text()

func _refresh_mood() -> void:
	if prisoner == null:
		return
	_mood.text = "  Mood: %s   Fear %d   Anger %d   Respect %d" % [prisoner.mood_word(), int(prisoner.emo.fear), int(prisoner.emo.anger), int(prisoner.emo.respect)]
	_mood.add_theme_color_override("font_color", UIKit.mood_color(prisoner.mood_word()))

func _append(who: String, text: String) -> void:
	if who == "warden":
		_log.append_text("[color=#f5ab38][b]You:[/b][/color] %s\n" % text.replace("[", "(").replace("]", ")"))
	else:
		_log.append_text("[color=#e8e8ee][b]%s:[/b][/color] %s\n" % [prisoner.name.split(" ")[0], text.replace("[", "(").replace("]", ")")])

func _send(text: String) -> void:
	if prisoner == null or Dialogue.generating:
		return
	text = text.strip_edges()
	if text == "":
		return
	_input.text = ""
	_append("warden", text)
	_live = ""
	_send_btn.disabled = true
	Dialogue.say(prisoner, text)
	_input.grab_focus()

func _on_stream(id: int, partial: String) -> void:
	if prisoner == null or id != prisoner.id:
		return
	_live = partial
	_status.text = "%s is talking..." % prisoner.name.split(" ")[0]

func _on_done(id: int, text: String, effects: Array) -> void:
	_send_btn.disabled = false
	if prisoner == null or id != prisoner.id:
		return
	_append("me", text)
	for e in effects:
		_log.append_text("[color=#6b7280][i]%s[/i][/color]\n" % e)
	_update_status()
	_refresh_mood()
	_input.grab_focus()

func _unhandled_key_input(event: InputEvent) -> void:
	if visible and event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
		close()
		get_viewport().set_input_as_handled()
