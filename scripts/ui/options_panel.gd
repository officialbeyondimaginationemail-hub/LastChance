class_name OptionsPanel
extends PanelContainer
## Options: volume, mouse sensitivity, fullscreen, local AI. Saved to user://settings.cfg and applied at startup.

signal closed

const PATH := "user://settings.cfg"
static var volume := 0.8
static var sensitivity := 1.0
static var fullscreen := false
static var local_ai := true

static func load_and_apply() -> void:
	var cf := ConfigFile.new()
	if cf.load(PATH) == OK:
		volume = float(cf.get_value("audio", "volume", volume))
		sensitivity = float(cf.get_value("input", "sensitivity", sensitivity))
		fullscreen = bool(cf.get_value("video", "fullscreen", fullscreen))
		local_ai = bool(cf.get_value("ai", "local_ai", local_ai))
	apply()

static func apply() -> void:
	AudioServer.set_bus_volume_db(0, linear_to_db(maxf(volume, 0.0001)))
	AudioServer.set_bus_mute(0, volume <= 0.001)
	if DisplayServer.get_name() != "headless":
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN if fullscreen else DisplayServer.WINDOW_MODE_WINDOWED)
	var dlg = Engine.get_main_loop().root.get_node_or_null("Dialogue") if Engine.get_main_loop() is SceneTree else null
	if dlg != null:
		dlg.use_llm = local_ai

static func save() -> void:
	var cf := ConfigFile.new()
	cf.set_value("audio", "volume", volume)
	cf.set_value("input", "sensitivity", sensitivity)
	cf.set_value("video", "fullscreen", fullscreen)
	cf.set_value("ai", "local_ai", local_ai)
	cf.save(PATH)

func _ready() -> void:
	theme = UIKit.make_theme()
	add_theme_stylebox_override("panel", UIKit.modal_box())
	custom_minimum_size = Vector2(440, 0)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	add_child(v)
	v.add_child(UIKit.head("OPTIONS", 22, UIKit.AMBER))
	v.add_child(_slider_row("Master volume", 0.0, 1.0, volume, func(x): volume = x; apply(); Sfx.play("click", -6.0)))
	v.add_child(_slider_row("Mouse sensitivity (3D)", 0.3, 2.5, sensitivity, func(x): sensitivity = x))
	var fs := CheckBox.new()
	fs.text = "Fullscreen"
	fs.button_pressed = fullscreen
	fs.toggled.connect(func(on): fullscreen = on; apply())
	v.add_child(fs)
	var ai := CheckBox.new()
	ai.text = "Local AI conversations (off = scripted replies, saves ~1 GB of memory)"
	ai.button_pressed = local_ai
	ai.toggled.connect(func(on): local_ai = on; apply())
	v.add_child(ai)
	var b := UIKit.button("Done", func(): save(); closed.emit(); queue_free())
	b.custom_minimum_size.y = 36
	v.add_child(b)

func _slider_row(label: String, lo: float, hi: float, val: float, cb: Callable) -> Control:
	var h := HBoxContainer.new()
	var l := UIKit.label(label, 13, UIKit.TEXT)
	l.custom_minimum_size.x = 190
	h.add_child(l)
	var s := HSlider.new()
	s.min_value = lo
	s.max_value = hi
	s.step = 0.01
	s.value = val
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	s.custom_minimum_size.x = 200
	var vl := UIKit.label("%d%%" % int(val * 100.0 / hi), 12, UIKit.DIM)
	vl.custom_minimum_size.x = 44
	s.value_changed.connect(func(x): vl.text = "%d%%" % int(x * 100.0 / hi); cb.call(x))
	h.add_child(s)
	h.add_child(vl)
	return h
