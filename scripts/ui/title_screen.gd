class_name TitleScreen
extends Control
## Title menu -> warden creator -> opening cutscene (the death-row cell and the Representative's offer).

signal new_game(name: String, look: Dictionary)
signal continue_game
signal quit_game
signal options_requested

const SKINS := [Color("f1d0b5"), Color("e0b48f"), Color("c68e63"), Color("a26a42"), Color("7a4a2a"), Color("5a3520")]
const HAIRS := [Color("1a1410"), Color("3b2414"), Color("6b4423"), Color("a77b4a"), Color("d9b36c"), Color("8a8a8a"), Color("b0451f")]
const SLIDES := [
	["STATE OF WESTMARK. SUPERMAX 9. DEATH ROW.", "Cell 14. Execution date: Friday, 06:00.\nYou used to run the biggest criminal organization in the country. Now you run nothing."],
	["", "The door opens. Nobody opens that door unless it is Friday.\n\nA man in a government suit steps in, sets a briefcase on the bunk, and looks at you like a problem he has already solved."],
	["THE REPRESENTATIVE", "\"You were the best organization manager this country ever produced.\n\nThe state has a prison it cannot afford to run and a budget it cannot afford to lose. So I have a proposition.\""],
	["THE REPRESENTATIVE", "\"A small abandoned prison on a flat piece of land, and ten thousand dollars to restore it. Run it as well as you ran your empire and you live.\""],
	["THE REPRESENTATIVE", "\"Fail...\" He taps the deed. \"...and you and the prison burn.\"\n\nHe almost smiles.\n\n\"You have an opportunity.\""],
]

var _state := "menu"
var _slide := 0
var _typed := 0.0
var _name_edit: LineEdit
var _look := {"skin": SKINS[1], "hair": HAIRS[1], "hair_style": 1, "build": 1.0, "height": 1.0, "beard": false}
var _box: VBoxContainer
var _preview: Control
var _t := 0.0
var _slide_text: Label
var _slide_head: Label
var _cut_panel: PanelContainer

func _ready() -> void:
	theme = UIKit.make_theme()
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_box = VBoxContainer.new()
	_box.add_theme_constant_override("separation", 10)
	add_child(_box)
	_show_menu()

func _process(delta: float) -> void:
	_t += delta
	if not visible:
		return
	if _state == "cutscene" and _slide_text != null and _slide < SLIDES.size():
		var full: String = SLIDES[_slide][1]
		_typed = minf(float(full.length()), _typed + delta * 38.0)
		_slide_text.text = full.substr(0, int(_typed))
	queue_redraw()

func _clear() -> void:
	UIKit.clear(_box)
	_cut_panel = null
	_slide_text = null

func _place(w: float, h: float) -> void:
	_box.custom_minimum_size = Vector2(w, 0)
	_box.size = Vector2(w, h)
	_box.position = Vector2((size.x - w) / 2.0, (size.y - h) / 2.0 + 70.0)

# ------------------------------------------------------------------ menu
func _show_menu() -> void:
	_state = "menu"
	_clear()
	var eyebrow := UIKit.head("WESTMARK CORRECTIONAL  ·  EST. 1961", 13, UIKit.DIM)
	eyebrow.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_box.add_child(eyebrow)
	var t := UIKit.head("LAST CHANCE", 84, UIKit.AMBER)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	t.add_theme_constant_override("outline_size", 10)
	t.add_theme_color_override("font_outline_color", Color(0.12, 0.07, 0.01, 0.9))
	_box.add_child(t)
	var s := UIKit.label("You were the best. Now run a prison, or burn with it.", 17, Color(0.78, 0.8, 0.85))
	s.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_box.add_child(s)
	_box.add_child(UIKit.sep(22))
	if Game.has_save():
		var c := UIKit.primary("CONTINUE", func(): continue_game.emit(), "Your one hardcore save")
		c.custom_minimum_size.y = 46
		c.add_theme_font_size_override("font_size", 16)
		_box.add_child(c)
	var new_cb := func(): _confirm_new() if Game.has_save() else _show_create()
	var n: Button = UIKit.button("NEW GAME", new_cb) if Game.has_save() else UIKit.primary("NEW GAME", new_cb)
	n.custom_minimum_size.y = 44
	n.add_theme_font_size_override("font_size", 15)
	n.add_theme_font_override("font", UIKit.head_font())
	_box.add_child(n)
	var o := UIKit.button("OPTIONS", func(): options_requested.emit())
	o.custom_minimum_size.y = 36
	_box.add_child(o)
	var q := UIKit.button("QUIT", func(): quit_game.emit())
	q.custom_minimum_size.y = 36
	_box.add_child(q)
	_box.add_child(UIKit.sep(10))
	var ver := UIKit.label("v2  ·  Regimes · Policies · Logistics · Programs · Security · Events · Court", 11, UIKit.DIM)
	ver.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_box.add_child(ver)
	_place(440, 400)

func _confirm_new() -> void:
	_clear()
	var t := UIKit.label("DELETE YOUR CURRENT RUN?", 24, UIKit.RED)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_box.add_child(t)
	_box.add_child(UIKit.wrap_label("Hardcore keeps exactly one save. Starting a new game replaces it for good.", 13, UIKit.TEXT))
	_box.add_child(UIKit.sep(8))
	var y := UIKit.button("Yes, abandon that run and start over", func(): Game.delete_save(); _show_create())
	y.custom_minimum_size.y = 40
	_box.add_child(y)
	_box.add_child(UIKit.button("Cancel", func(): _show_menu()))
	_place(460, 220)

# ------------------------------------------------------------------ warden creator
func _show_create() -> void:
	_state = "create"
	_clear()
	var t := UIKit.label("WHO WERE YOU?", 28, UIKit.AMBER)
	_box.add_child(t)
	_box.add_child(UIKit.wrap_label("Create your Warden. This is the man in the deal, and the face every inmate will remember.", 13))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 20)
	_box.add_child(row)
	_preview = Control.new()
	_preview.custom_minimum_size = Vector2(150, 190)
	_preview.draw.connect(_draw_preview)
	row.add_child(_preview)
	var col := VBoxContainer.new()
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.add_theme_constant_override("separation", 6)
	row.add_child(col)
	col.add_child(UIKit.label("Name", 12, UIKit.DIM))
	_name_edit = LineEdit.new()
	_name_edit.text = "Marcus Vance"
	_name_edit.max_length = 24
	col.add_child(_name_edit)
	col.add_child(UIKit.label("Skin", 12, UIKit.DIM))
	col.add_child(_swatches(SKINS, "skin"))
	col.add_child(UIKit.label("Hair colour", 12, UIKit.DIM))
	col.add_child(_swatches(HAIRS, "hair"))
	col.add_child(UIKit.label("Hair style", 12, UIKit.DIM))
	var hs := HBoxContainer.new()
	for i in 4:
		var b := UIKit.button(["Bald", "Short", "Long", "Afro"][i], func(): _look.hair_style = i)
		hs.add_child(b)
	col.add_child(hs)
	var cb := CheckBox.new()
	cb.text = "Beard"
	cb.toggled.connect(func(on): _look.beard = on)
	col.add_child(cb)
	var go := UIKit.button("TAKE THE DEAL", func(): _start_cutscene())
	go.custom_minimum_size.y = 40
	_box.add_child(go)
	_box.add_child(UIKit.button("Back", func(): _show_menu()))
	_place(520, 420)

func _swatches(cols: Array, key: String) -> Control:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 4)
	for c in cols:
		var b := Button.new()
		b.custom_minimum_size = Vector2(26, 26)
		b.focus_mode = Control.FOCUS_NONE
		b.add_theme_stylebox_override("normal", UIKit.box(c, UIKit.LINE, 2, 1))
		b.add_theme_stylebox_override("hover", UIKit.box(c, UIKit.AMBER, 2, 2))
		b.add_theme_stylebox_override("pressed", UIKit.box(c, UIKit.AMBER, 2, 2))
		b.pressed.connect(func(): _look[key] = c)
		h.add_child(b)
	return h

func _draw_preview() -> void:
	var c: Control = _preview
	var skin: Color = _look.skin
	var hair: Color = _look.hair
	c.draw_rect(Rect2(Vector2.ZERO, c.size), Color(0.1, 0.11, 0.14))
	c.draw_rect(Rect2(20, 125, 110, 70), Color(0.12, 0.12, 0.16))
	c.draw_rect(Rect2(70, 125, 10, 50), Color(0.9, 0.75, 0.2))
	c.draw_rect(Rect2(60, 108, 30, 20), skin.darkened(0.1))
	c.draw_rect(Rect2(40, 40, 70, 74), skin)
	match int(_look.hair_style):
		0: c.draw_rect(Rect2(40, 34, 70, 10), hair)
		1: c.draw_rect(Rect2(36, 22, 78, 26), hair)
		2:
			c.draw_rect(Rect2(36, 22, 78, 22), hair)
			c.draw_rect(Rect2(32, 40, 14, 70), hair)
			c.draw_rect(Rect2(104, 40, 14, 70), hair)
		3: c.draw_circle(Vector2(75, 40), 46, hair)
	c.draw_rect(Rect2(54, 66, 12, 8), Color(0.08, 0.06, 0.06))
	c.draw_rect(Rect2(84, 66, 12, 8), Color(0.08, 0.06, 0.06))
	c.draw_rect(Rect2(62, 94, 26, 5), skin.darkened(0.35))
	if _look.beard:
		c.draw_rect(Rect2(46, 84, 58, 26), hair.darkened(0.1))

# ------------------------------------------------------------------ cutscene
func _start_cutscene() -> void:
	_state = "cutscene"
	_slide = 0
	_typed = 0.0
	_clear()
	_cut_panel = PanelContainer.new()
	_cut_panel.add_theme_stylebox_override("panel", UIKit.box(Color(0.03, 0.035, 0.05, 0.95), UIKit.LINE, 4, 1, 16))
	_box.add_child(_cut_panel)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	_cut_panel.add_child(v)
	_slide_head = UIKit.label("", 14, UIKit.BLUE)
	v.add_child(_slide_head)
	_slide_text = UIKit.label("", 18, UIKit.TEXT)
	_slide_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_slide_text.custom_minimum_size = Vector2(720, 130)
	v.add_child(_slide_text)
	var bt := HBoxContainer.new()
	bt.alignment = BoxContainer.ALIGNMENT_END
	v.add_child(bt)
	bt.add_child(UIKit.button("Skip", func(): _finish()))
	bt.add_child(UIKit.button("Next  >", func(): _next_slide()))
	_slide_head.text = SLIDES[0][0]
	_box.position = Vector2((size.x - 760) / 2.0, size.y - 300)
	_box.custom_minimum_size = Vector2(760, 0)

func _next_slide() -> void:
	var full: String = SLIDES[_slide][1]
	if _typed < full.length():
		_typed = full.length()
		return
	_slide += 1
	if _slide >= SLIDES.size():
		_finish()
		return
	_typed = 0.0
	_slide_head.text = SLIDES[_slide][0]

func _finish() -> void:
	_state = "done"
	var nm := _name_edit.text.strip_edges() if _name_edit != null else "Marcus Vance"
	if nm == "":
		nm = "Marcus Vance"
	new_game.emit(nm, _look.duplicate())

func _unhandled_key_input(event: InputEvent) -> void:
	if _state == "cutscene" and event is InputEventKey and event.pressed and (event.keycode == KEY_SPACE or event.keycode == KEY_ENTER):
		_next_slide()

# ------------------------------------------------------------------ background art
func _draw() -> void:
	var s := size
	draw_rect(Rect2(Vector2.ZERO, s), Color(0.04, 0.045, 0.06))
	if _state == "cutscene":
		_draw_cell(s)
		return
	# moonlit prison skyline
	for i in 60:
		var sx := fmod(float(i) * 197.3, s.x)
		var sy := fmod(float(i) * 83.7, s.y * 0.5)
		draw_rect(Rect2(sx, sy, 2, 2), Color(0.5, 0.55, 0.7, 0.4 + 0.3 * sin(_t * 1.3 + i)))
	draw_circle(Vector2(s.x * 0.8, s.y * 0.18), 46, Color(0.75, 0.78, 0.88, 0.9))
	draw_circle(Vector2(s.x * 0.8 - 12, s.y * 0.18 - 8), 44, Color(0.04, 0.045, 0.06))
	var base := s.y * 0.82
	draw_rect(Rect2(0, base, s.x, s.y - base), Color(0.02, 0.025, 0.03))
	# the prison
	var cx := s.x * 0.5
	draw_rect(Rect2(cx - 330, base - 90, 660, 90), Color(0.08, 0.09, 0.12))
	for k in [-330, 280]:
		draw_rect(Rect2(cx + k - 12, base - 170, 62, 170), Color(0.09, 0.1, 0.14))
		draw_rect(Rect2(cx + k - 18, base - 186, 74, 20), Color(0.11, 0.12, 0.17))
		draw_rect(Rect2(cx + k + 6, base - 176, 14, 8), Color(1.0, 0.85, 0.4, 0.55 + 0.3 * sin(_t * 2.0 + k)))
	for i in range(-5, 6):
		draw_rect(Rect2(cx + i * 54 - 6, base - 58, 12, 22), Color(1.0, 0.8, 0.35, 0.18 + 0.12 * sin(_t * 1.7 + i * 2.1)))
	for i in range(0, int(s.x), 14):
		draw_line(Vector2(i, base + 6), Vector2(i + 14, base - 40), Color(0.25, 0.27, 0.33, 0.55), 1.0)
		draw_line(Vector2(i + 14, base + 6), Vector2(i, base - 40), Color(0.25, 0.27, 0.33, 0.55), 1.0)
	draw_rect(Rect2(0, base - 42, s.x, 3), Color(0.3, 0.32, 0.4))
	# searchlight
	var lx := cx + sin(_t * 0.5) * 380.0
	draw_colored_polygon(PackedVector2Array([Vector2(cx - 300, base - 175), Vector2(lx - 90, base + 20), Vector2(lx + 90, base + 20)]), Color(1, 0.95, 0.7, 0.06))

func _draw_cell(s: Vector2) -> void:
	var w := minf(760.0, s.x - 40.0)
	var x0 := (s.x - w) / 2.0
	var top := 70.0
	var h := s.y - 400.0
	draw_rect(Rect2(x0, top, w, h), Color(0.09, 0.1, 0.12))
	draw_rect(Rect2(x0, top + h - 40, w, 40), Color(0.06, 0.065, 0.08))
	# bars
	for i in range(0, int(w), 46):
		draw_rect(Rect2(x0 + i, top, 8, h), Color(0.22, 0.24, 0.3))
	draw_rect(Rect2(x0, top + 30, w, 8), Color(0.25, 0.27, 0.33))
	# bunk
	draw_rect(Rect2(x0 + 30, top + h - 90, 200, 50), Color(0.2, 0.22, 0.3))
	draw_rect(Rect2(x0 + 30, top + h - 100, 200, 14), Color(0.4, 0.4, 0.44))
	# the prisoner (you)
	var sk: Color = _look.skin
	draw_rect(Rect2(x0 + 110, top + h - 150, 36, 52), Color(0.92, 0.5, 0.15))
	draw_rect(Rect2(x0 + 114, top + h - 178, 28, 28), sk)
	draw_rect(Rect2(x0 + 112, top + h - 182, 32, 10), _look.hair)
	# the representative
	if _slide >= 1:
		var rx := x0 + w - 190.0
		draw_rect(Rect2(rx, top + h - 175, 44, 88), Color(0.12, 0.13, 0.18))
		draw_rect(Rect2(rx + 19, top + h - 170, 6, 60), Color(0.8, 0.2, 0.25))
		draw_rect(Rect2(rx + 6, top + h - 208, 32, 34), Color(0.88, 0.76, 0.66))
		draw_rect(Rect2(rx + 4, top + h - 212, 36, 10), Color(0.15, 0.15, 0.18))
		draw_rect(Rect2(rx - 22, top + h - 96, 40, 28), Color(0.25, 0.2, 0.15))
	draw_rect(Rect2(0, 0, s.x, 38), Color(0, 0, 0, 0.55))
	draw_string(ThemeDB.fallback_font, Vector2(24, 26), "SUPERMAX 9  -  CELL 14  -  DAYS REMAINING: 3", HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color(0.9, 0.3, 0.3))
