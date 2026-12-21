class_name IconRect
extends Control
## A vector icon (RadialIcons) as a UI control.

var icon := "info":
	set(v):
		icon = v
		queue_redraw()
var color := Color(1, 1, 1):
	set(v):
		color = v
		queue_redraw()

func _draw() -> void:
	var s := minf(size.x, size.y)
	RadialIcons.draw(self, icon, size * 0.5, s, color)
