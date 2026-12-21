class_name RadialIcons
extends RefCounted
## Small vector icons drawn with CanvasItem primitives (no image assets), used by the radial menus and hotbar.

static func draw(ci: CanvasItem, icon: String, c: Vector2, s: float, col: Color) -> void:
	var w := maxf(1.5, s * 0.09)
	match icon:
		"talk":
			ci.draw_arc(c + Vector2(0, -s * 0.08), s * 0.36, 0, TAU, 24, col, w)
			ci.draw_colored_polygon(PackedVector2Array([c + Vector2(-s * 0.2, s * 0.18), c + Vector2(-s * 0.32, s * 0.42), c + Vector2(-s * 0.02, s * 0.24)]), col)
			for i in 3:
				ci.draw_circle(c + Vector2((i - 1) * s * 0.15, -s * 0.08), w * 0.7, col)
		"hand", "patdown":
			var r := Rect2(c + Vector2(-s * 0.22, -s * 0.05), Vector2(s * 0.44, s * 0.42))
			ci.draw_rect(r, col, false, w)
			for i in 4:
				ci.draw_line(c + Vector2(-s * 0.17 + i * s * 0.11, -s * 0.05), c + Vector2(-s * 0.17 + i * s * 0.11, -s * 0.38 + absf(i - 1.5) * s * 0.06), col, w)
			ci.draw_line(c + Vector2(-s * 0.22, s * 0.12), c + Vector2(-s * 0.38, -s * 0.05), col, w)
		"fist", "punch":
			ci.draw_rect(Rect2(c + Vector2(-s * 0.26, -s * 0.2), Vector2(s * 0.52, s * 0.34)), col, false, w)
			for i in 3:
				ci.draw_line(c + Vector2(-s * 0.09 + i * s * 0.13, -s * 0.2), c + Vector2(-s * 0.09 + i * s * 0.13, -s * 0.03), col, w * 0.7)
			ci.draw_rect(Rect2(c + Vector2(-s * 0.18, s * 0.14), Vector2(s * 0.36, s * 0.22)), col, false, w)
		"search", "eye":
			ci.draw_arc(c + Vector2(-s * 0.06, -s * 0.06), s * 0.24, 0, TAU, 24, col, w)
			ci.draw_line(c + Vector2(s * 0.11, s * 0.11), c + Vector2(s * 0.34, s * 0.34), col, w * 1.6)
		"cell":
			ci.draw_rect(Rect2(c - Vector2(s * 0.32, s * 0.36), Vector2(s * 0.64, s * 0.72)), col, false, w)
			for i in 4:
				ci.draw_line(c + Vector2(-s * 0.19 + i * s * 0.13, -s * 0.36), c + Vector2(-s * 0.19 + i * s * 0.13, s * 0.36), col, w * 0.8)
		"intimidate":
			ci.draw_colored_polygon(PackedVector2Array([c + Vector2(0, -s * 0.4), c + Vector2(s * 0.38, s * 0.32), c + Vector2(-s * 0.38, s * 0.32)]), Color(col, 0.25))
			ci.draw_polyline(PackedVector2Array([c + Vector2(0, -s * 0.4), c + Vector2(s * 0.38, s * 0.32), c + Vector2(-s * 0.38, s * 0.32), c + Vector2(0, -s * 0.4)]), col, w)
			ci.draw_line(c + Vector2(0, -s * 0.14), c + Vector2(0, s * 0.1), col, w * 1.3)
			ci.draw_circle(c + Vector2(0, s * 0.2), w * 0.9, col)
		"shove":
			ci.draw_line(c + Vector2(-s * 0.38, 0), c + Vector2(s * 0.3, 0), col, w * 1.4)
			ci.draw_colored_polygon(PackedVector2Array([c + Vector2(s * 0.4, 0), c + Vector2(s * 0.14, -s * 0.2), c + Vector2(s * 0.14, s * 0.2)]), col)
			ci.draw_line(c + Vector2(-s * 0.38, -s * 0.24), c + Vector2(-s * 0.1, -s * 0.24), col, w * 0.7)
			ci.draw_line(c + Vector2(-s * 0.38, s * 0.24), c + Vector2(-s * 0.1, s * 0.24), col, w * 0.7)
		"cuffs", "restrain":
			ci.draw_arc(c + Vector2(-s * 0.17, s * 0.05), s * 0.17, 0, TAU, 20, col, w)
			ci.draw_arc(c + Vector2(s * 0.17, s * 0.05), s * 0.17, 0, TAU, 20, col, w)
			ci.draw_line(c + Vector2(-s * 0.02, s * 0.05), c + Vector2(s * 0.02, -s * 0.2), col, w * 0.7)
			ci.draw_line(c + Vector2(s * 0.02, -s * 0.2), c + Vector2(-s * 0.04, -s * 0.32), col, w * 0.7)
		"taser", "taze":
			ci.draw_colored_polygon(PackedVector2Array([c + Vector2(s * 0.06, -s * 0.42), c + Vector2(-s * 0.22, s * 0.06), c + Vector2(-s * 0.02, s * 0.06), c + Vector2(-s * 0.1, s * 0.42), c + Vector2(s * 0.24, -s * 0.08), c + Vector2(s * 0.03, -s * 0.08)]), col)
		"pistol", "shoot":
			ci.draw_rect(Rect2(c + Vector2(-s * 0.38, -s * 0.2), Vector2(s * 0.72, s * 0.16)), col)
			ci.draw_colored_polygon(PackedVector2Array([c + Vector2(-s * 0.3, -s * 0.04), c + Vector2(-s * 0.08, -s * 0.04), c + Vector2(-s * 0.14, s * 0.38), c + Vector2(-s * 0.34, s * 0.38)]), col)
			ci.draw_arc(c + Vector2(0.0, s * 0.02), s * 0.09, 0, PI, 10, col, w * 0.7)
		"baton":
			ci.draw_line(c + Vector2(-s * 0.32, s * 0.34), c + Vector2(s * 0.32, -s * 0.34), col, w * 2.0)
			ci.draw_line(c + Vector2(-s * 0.1, s * 0.12), c + Vector2(-s * 0.26, -s * 0.02), col, w * 1.4)
		"money", "bribe":
			ci.draw_rect(Rect2(c - Vector2(s * 0.38, s * 0.22), Vector2(s * 0.76, s * 0.44)), col, false, w)
			ci.draw_arc(c, s * 0.12, 0, TAU, 14, col, w)
		"solitary", "punish":
			ci.draw_rect(Rect2(c - Vector2(s * 0.3, s * 0.36), Vector2(s * 0.6, s * 0.72)), col, false, w)
			ci.draw_rect(Rect2(c + Vector2(-s * 0.14, -s * 0.22), Vector2(s * 0.28, s * 0.1)), col)
			ci.draw_circle(c + Vector2(s * 0.16, s * 0.06), w, col)
		"beat", "order_beating":
			ci.draw_line(c + Vector2(-s * 0.3, s * 0.3), c + Vector2(s * 0.1, -s * 0.1), col, w * 1.8)
			for a in [0.0, 1.2, 2.4, 3.6, 4.8]:
				ci.draw_line(c + Vector2(s * 0.2, -s * 0.2) + Vector2(cos(a), sin(a)) * s * 0.08, c + Vector2(s * 0.2, -s * 0.2) + Vector2(cos(a), sin(a)) * s * 0.2, col, w * 0.7)
		"door":
			ci.draw_rect(Rect2(c - Vector2(s * 0.24, s * 0.38), Vector2(s * 0.48, s * 0.76)), col, false, w)
			ci.draw_circle(c + Vector2(s * 0.12, s * 0.04), w, col)
		"lock", "unlock":
			ci.draw_rect(Rect2(c + Vector2(-s * 0.26, -s * 0.02), Vector2(s * 0.52, s * 0.38)), col)
			if icon == "lock":
				ci.draw_arc(c + Vector2(0, -s * 0.04), s * 0.18, PI, TAU, 14, col, w * 1.2)
			else:
				ci.draw_arc(c + Vector2(s * 0.14, -s * 0.12), s * 0.18, PI * 1.05, TAU * 0.98, 14, col, w * 1.2)
		"auto":
			ci.draw_arc(c, s * 0.3, 0.3, TAU - 0.6, 20, col, w)
			ci.draw_colored_polygon(PackedVector2Array([c + Vector2(s * 0.3, -s * 0.02), c + Vector2(s * 0.42, -s * 0.18), c + Vector2(s * 0.18, -s * 0.18)]), col)
		"3d", "goto":
			ci.draw_polyline(PackedVector2Array([c + Vector2(-s * 0.3, -s * 0.1), c + Vector2(0, -s * 0.28), c + Vector2(s * 0.3, -s * 0.1), c + Vector2(s * 0.3, s * 0.24), c + Vector2(0, s * 0.4), c + Vector2(-s * 0.3, s * 0.24), c + Vector2(-s * 0.3, -s * 0.1)]), col, w)
			ci.draw_line(c + Vector2(-s * 0.3, -s * 0.1), c + Vector2(0, s * 0.06), col, w * 0.8)
			ci.draw_line(c + Vector2(s * 0.3, -s * 0.1), c + Vector2(0, s * 0.06), col, w * 0.8)
			ci.draw_line(c + Vector2(0, s * 0.06), c + Vector2(0, s * 0.4), col, w * 0.8)
		"guard", "report", "follow":
			ci.draw_circle(c + Vector2(0, -s * 0.16), s * 0.14, col)
			ci.draw_colored_polygon(PackedVector2Array([c + Vector2(-s * 0.28, s * 0.38), c + Vector2(-s * 0.22, s * 0.06), c + Vector2(s * 0.22, s * 0.06), c + Vector2(s * 0.28, s * 0.38)]), col)
			ci.draw_rect(Rect2(c + Vector2(-s * 0.2, -s * 0.36), Vector2(s * 0.4, s * 0.08)), col)
			if icon == "follow":
				ci.draw_line(c + Vector2(s * 0.3, -s * 0.3), c + Vector2(s * 0.44, -s * 0.16), col, w)
		"select":
			ci.draw_colored_polygon(PackedVector2Array([c + Vector2(-s * 0.22, -s * 0.38), c + Vector2(s * 0.24, s * 0.06), c + Vector2(0.0, s * 0.08), c + Vector2(s * 0.12, s * 0.36), c + Vector2(-s * 0.02, s * 0.4), c + Vector2(-s * 0.12, s * 0.12), c + Vector2(-s * 0.26, s * 0.24)]), col)
		"clear":
			ci.draw_line(c + Vector2(-s * 0.3, s * 0.34), c + Vector2(s * 0.2, -s * 0.2), col, w * 1.4)
			ci.draw_colored_polygon(PackedVector2Array([c + Vector2(s * 0.06, -s * 0.36), c + Vector2(s * 0.4, -s * 0.06), c + Vector2(s * 0.26, s * 0.02), c + Vector2(-s * 0.02, -s * 0.24)]), col)
		"build":
			ci.draw_line(c + Vector2(-s * 0.3, s * 0.32), c + Vector2(s * 0.12, -s * 0.1), col, w * 1.4)
			ci.draw_rect(Rect2(c + Vector2(s * 0.02, -s * 0.38), Vector2(s * 0.36, s * 0.18)), col)
		"wall":
			for row in 3:
				var off := 0.0 if row % 2 == 0 else s * 0.16
				for i in 2:
					ci.draw_rect(Rect2(c + Vector2(-s * 0.38 + off + i * s * 0.34, -s * 0.33 + row * s * 0.23), Vector2(s * 0.3, s * 0.19)), col)
		"floor":
			for i in 3:
				for j in 3:
					ci.draw_rect(Rect2(c + Vector2(-s * 0.36 + i * s * 0.25, -s * 0.36 + j * s * 0.25), Vector2(s * 0.21, s * 0.21)), Color(col, 0.55 + 0.45 * float((i + j) % 2)))
		"demolish":
			ci.draw_line(c - Vector2(s * 0.32, s * 0.32), c + Vector2(s * 0.32, s * 0.32), col, w * 1.6)
			ci.draw_line(c + Vector2(-s * 0.32, s * 0.32), c + Vector2(s * 0.32, -s * 0.32), col, w * 1.6)
		"room":
			ci.draw_rect(Rect2(c - Vector2(s * 0.36, s * 0.3), Vector2(s * 0.72, s * 0.6)), col, false, w)
			ci.draw_line(c + Vector2(0, -s * 0.3), c + Vector2(0, s * 0.3), col, w * 0.7)
		"cancel":
			ci.draw_arc(c, s * 0.32, 0, TAU, 22, col, w)
			ci.draw_line(c + Vector2(-s * 0.22, s * 0.22), c + Vector2(s * 0.22, -s * 0.22), col, w)
		"flashlight":
			ci.draw_rect(Rect2(c + Vector2(-s * 0.38, -s * 0.08), Vector2(s * 0.42, s * 0.16)), col)
			ci.draw_colored_polygon(PackedVector2Array([c + Vector2(s * 0.04, -s * 0.14), c + Vector2(s * 0.16, -s * 0.14), c + Vector2(s * 0.16, s * 0.14), c + Vector2(s * 0.04, s * 0.14)]), col)
			ci.draw_colored_polygon(PackedVector2Array([c + Vector2(s * 0.16, -s * 0.06), c + Vector2(s * 0.42, -s * 0.3), c + Vector2(s * 0.42, s * 0.3), c + Vector2(s * 0.16, s * 0.06)]), Color(col, 0.35))
		"info":
			ci.draw_arc(c, s * 0.34, 0, TAU, 22, col, w)
			ci.draw_line(c + Vector2(0, -s * 0.02), c + Vector2(0, s * 0.2), col, w * 1.2)
			ci.draw_circle(c + Vector2(0, -s * 0.16), w * 0.9, col)
		"intake":
			ci.draw_rect(Rect2(c - Vector2(s * 0.28, s * 0.36), Vector2(s * 0.56, s * 0.72)), col, false, w)
			for i in 3:
				ci.draw_line(c + Vector2(-s * 0.16, -s * 0.18 + i * s * 0.16), c + Vector2(s * 0.16, -s * 0.18 + i * s * 0.16), col, w * 0.7)
		"tasks":
			ci.draw_rect(Rect2(c - Vector2(s * 0.28, s * 0.34), Vector2(s * 0.56, s * 0.7)), col, false, w)
			ci.draw_rect(Rect2(c + Vector2(-s * 0.12, -s * 0.42), Vector2(s * 0.24, s * 0.12)), col)
			ci.draw_polyline(PackedVector2Array([c + Vector2(-s * 0.15, 0), c + Vector2(-s * 0.04, s * 0.12), c + Vector2(s * 0.16, -s * 0.12)]), col, w)
		"staff", "person":
			ci.draw_circle(c + Vector2(0, -s * 0.18), s * 0.14, col)
			ci.draw_colored_polygon(PackedVector2Array([c + Vector2(-s * 0.3, s * 0.38), c + Vector2(-s * 0.22, s * 0.04), c + Vector2(s * 0.22, s * 0.04), c + Vector2(s * 0.3, s * 0.38)]), col)
		"inmates", "people":
			for k in [-1, 1]:
				ci.draw_circle(c + Vector2(k * s * 0.17, -s * 0.16), s * 0.11, col)
				ci.draw_colored_polygon(PackedVector2Array([c + Vector2(k * s * 0.17 - s * 0.19, s * 0.36), c + Vector2(k * s * 0.17 - s * 0.14, s * 0.02), c + Vector2(k * s * 0.17 + s * 0.14, s * 0.02), c + Vector2(k * s * 0.17 + s * 0.19, s * 0.36)]), col)
		"gangs", "star":
			var pts := PackedVector2Array()
			for i in 10:
				var ang := -PI / 2.0 + i * PI / 5.0
				var rr := s * (0.4 if i % 2 == 0 else 0.17)
				pts.append(c + Vector2(cos(ang), sin(ang)) * rr)
			ci.draw_colored_polygon(pts, col)
		"regime", "clock":
			ci.draw_arc(c, s * 0.36, 0, TAU, 26, col, w)
			ci.draw_line(c, c + Vector2(0, -s * 0.22), col, w)
			ci.draw_line(c, c + Vector2(s * 0.16, s * 0.06), col, w)
		"policy", "gavel":
			ci.draw_line(c + Vector2(0, -s * 0.36), c + Vector2(0, s * 0.3), col, w)
			ci.draw_line(c + Vector2(-s * 0.34, -s * 0.26), c + Vector2(s * 0.34, -s * 0.26), col, w)
			for k in [-1, 1]:
				ci.draw_line(c + Vector2(k * s * 0.3, -s * 0.26), c + Vector2(k * s * 0.3 - s * 0.12, s * 0.04), col, w * 0.7)
				ci.draw_line(c + Vector2(k * s * 0.3, -s * 0.26), c + Vector2(k * s * 0.3 + s * 0.12, s * 0.04), col, w * 0.7)
				ci.draw_line(c + Vector2(k * s * 0.3 - s * 0.14, s * 0.04), c + Vector2(k * s * 0.3 + s * 0.14, s * 0.04), col, w)
			ci.draw_line(c + Vector2(-s * 0.18, s * 0.34), c + Vector2(s * 0.18, s * 0.34), col, w)
		"ops", "gear":
			ci.draw_arc(c, s * 0.22, 0, TAU, 20, col, w)
			for i in 8:
				var ang := i * TAU / 8.0
				ci.draw_line(c + Vector2(cos(ang), sin(ang)) * s * 0.24, c + Vector2(cos(ang), sin(ang)) * s * 0.38, col, w * 1.3)
			ci.draw_circle(c, s * 0.07, col)
		"security", "shield":
			ci.draw_polyline(PackedVector2Array([c + Vector2(0, -s * 0.4), c + Vector2(s * 0.32, -s * 0.26), c + Vector2(s * 0.28, s * 0.1), c + Vector2(0, s * 0.4), c + Vector2(-s * 0.28, s * 0.1), c + Vector2(-s * 0.32, -s * 0.26), c + Vector2(0, -s * 0.4)]), col, w)
			ci.draw_circle(c + Vector2(0, -s * 0.02), s * 0.08, col)
		"reports", "chart":
			ci.draw_line(c + Vector2(-s * 0.36, s * 0.34), c + Vector2(s * 0.38, s * 0.34), col, w)
			ci.draw_line(c + Vector2(-s * 0.36, s * 0.34), c + Vector2(-s * 0.36, -s * 0.36), col, w)
			ci.draw_polyline(PackedVector2Array([c + Vector2(-s * 0.26, s * 0.16), c + Vector2(-s * 0.06, -s * 0.06), c + Vector2(s * 0.1, s * 0.06), c + Vector2(s * 0.32, -s * 0.24)]), col, w)
		"modes", "siren":
			ci.draw_colored_polygon(PackedVector2Array([c + Vector2(-s * 0.26, s * 0.24), c + Vector2(-s * 0.22, -s * 0.1), c + Vector2(0, -s * 0.24), c + Vector2(s * 0.22, -s * 0.1), c + Vector2(s * 0.26, s * 0.24)]), col)
			ci.draw_rect(Rect2(c + Vector2(-s * 0.36, s * 0.24), Vector2(s * 0.72, s * 0.12)), col)
			for k in [-1, 0, 1]:
				ci.draw_line(c + Vector2(k * s * 0.3, -s * 0.3 - absf(k) * -s * 0.06), c + Vector2(k * s * 0.4, -s * 0.42 + absf(k) * s * 0.06), col, w * 0.7)
		"power", "bolt":
			ci.draw_colored_polygon(PackedVector2Array([c + Vector2(s * 0.08, -s * 0.42), c + Vector2(-s * 0.22, s * 0.06), c + Vector2(-s * 0.02, s * 0.06), c + Vector2(-s * 0.1, s * 0.42), c + Vector2(s * 0.22, -s * 0.08), c + Vector2(s * 0.02, -s * 0.08)]), col)
		"food", "bowl":
			ci.draw_colored_polygon(PackedVector2Array([c + Vector2(-s * 0.38, -s * 0.02), c + Vector2(s * 0.38, -s * 0.02), c + Vector2(s * 0.24, s * 0.3), c + Vector2(-s * 0.24, s * 0.3)]), col)
			for k in [-1, 0, 1]:
				ci.draw_line(c + Vector2(k * s * 0.13, -s * 0.12), c + Vector2(k * s * 0.13 + s * 0.04, -s * 0.36), Color(col, 0.7), w * 0.6)
		"rating":
			ci.draw_arc(c + Vector2(0, s * 0.1), s * 0.36, PI, TAU, 20, col, w * 1.2)
			ci.draw_line(c + Vector2(0, s * 0.1), c + Vector2(s * 0.2, -s * 0.16), col, w)
			ci.draw_circle(c + Vector2(0, s * 0.1), w, col)
		"alert", "warning":
			ci.draw_polyline(PackedVector2Array([c + Vector2(0, -s * 0.38), c + Vector2(s * 0.38, s * 0.32), c + Vector2(-s * 0.38, s * 0.32), c + Vector2(0, -s * 0.38)]), col, w)
			ci.draw_line(c + Vector2(0, -s * 0.12), c + Vector2(0, s * 0.1), col, w)
			ci.draw_circle(c + Vector2(0, s * 0.2), w * 0.7, col)
		"menu":
			for i in 3:
				ci.draw_line(c + Vector2(-s * 0.32, (i - 1) * s * 0.22), c + Vector2(s * 0.32, (i - 1) * s * 0.22), col, w)
		"walk":
			ci.draw_circle(c + Vector2(s * 0.06, -s * 0.3), s * 0.09, col)
			ci.draw_polyline(PackedVector2Array([c + Vector2(-s * 0.2, -s * 0.02), c + Vector2(0, -s * 0.16), c + Vector2(s * 0.04, s * 0.06), c + Vector2(s * 0.2, s * 0.06)]), col, w)
			ci.draw_polyline(PackedVector2Array([c + Vector2(-s * 0.18, s * 0.38), c + Vector2(-s * 0.04, s * 0.12), c + Vector2(s * 0.04, s * 0.06)]), col, w)
			ci.draw_polyline(PackedVector2Array([c + Vector2(-s * 0.04, s * 0.12), c + Vector2(s * 0.14, s * 0.24), c + Vector2(s * 0.1, s * 0.4)]), col, w)
		"danger", "fire":
			ci.draw_colored_polygon(PackedVector2Array([c + Vector2(0, -s * 0.42), c + Vector2(s * 0.26, -s * 0.02), c + Vector2(s * 0.22, s * 0.28), c + Vector2(0, s * 0.4), c + Vector2(-s * 0.22, s * 0.28), c + Vector2(-s * 0.26, -s * 0.02)]), col)
		"needs", "heart":
			ci.draw_circle(c + Vector2(-s * 0.14, -s * 0.08), s * 0.16, col)
			ci.draw_circle(c + Vector2(s * 0.14, -s * 0.08), s * 0.16, col)
			ci.draw_colored_polygon(PackedVector2Array([c + Vector2(-s * 0.29, -s * 0.02), c + Vector2(s * 0.29, -s * 0.02), c + Vector2(0, s * 0.34)]), col)
		"rooms":
			ci.draw_rect(Rect2(c - Vector2(s * 0.36, s * 0.3), Vector2(s * 0.72, s * 0.6)), col, false, w)
			ci.draw_line(c + Vector2(-s * 0.04, -s * 0.3), c + Vector2(-s * 0.04, s * 0.3), col, w * 0.8)
			ci.draw_line(c + Vector2(-s * 0.04, 0), c + Vector2(s * 0.36, 0), col, w * 0.8)
		"camera":
			ci.draw_rect(Rect2(c + Vector2(-s * 0.32, -s * 0.16), Vector2(s * 0.46, s * 0.26)), col)
			ci.draw_colored_polygon(PackedVector2Array([c + Vector2(s * 0.14, -s * 0.08), c + Vector2(s * 0.36, -s * 0.2), c + Vector2(s * 0.36, s * 0.14), c + Vector2(s * 0.14, s * 0.02)]), col)
			ci.draw_line(c + Vector2(-s * 0.1, s * 0.1), c + Vector2(-s * 0.1, s * 0.36), col, w)
		_:
			ci.draw_circle(c, s * 0.12, col)
