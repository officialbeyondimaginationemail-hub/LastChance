extends RefCounted
## Geometry accumulator for procedural, vertex-coloured low-poly meshes.
## Collects quads/boxes/prisms/spheres into packed arrays and commits one ArrayMesh.
## All shapes are emitted with clockwise winding (Godot's front face) and per-face shading
## baked into the vertex colour, so one unlit-looking StandardMaterial3D with
## vertex_color_use_as_albedo gives a convincingly lit, grounded look.
##
## A local transform (origin + yaw/pitch/roll) can be set with set_xf() so object models can
## be written in their own local space (+Z = front, -Z = back, origin = tile centre on the floor).

# Face table for boxes: +Y -Y +X -X +Z -Z. (u x v == n, seen from outside u is "right", v is "up")
const FACE_N: Array = [Vector3(0, 1, 0), Vector3(0, -1, 0), Vector3(1, 0, 0), Vector3(-1, 0, 0), Vector3(0, 0, 1), Vector3(0, 0, -1)]
const FACE_U: Array = [Vector3(1, 0, 0), Vector3(1, 0, 0), Vector3(0, 0, -1), Vector3(0, 0, 1), Vector3(1, 0, 0), Vector3(-1, 0, 0)]
const FACE_V: Array = [Vector3(0, 0, -1), Vector3(0, 0, 1), Vector3(0, 1, 0), Vector3(0, 1, 0), Vector3(0, 1, 0), Vector3(0, 1, 0)]
const FACE_SHADE: Array = [1.0, 0.5, 0.80, 0.70, 0.90, 0.64]

var verts := PackedVector3Array()
var norms := PackedVector3Array()
var cols := PackedColorArray()
var uvs := PackedVector2Array()
var idx := PackedInt32Array()
var uv_scale := 0.4          # texture repeats per metre (grain texture, world-space planar projection)
var ao := 0.74               # multiplier applied to the lower vertices of tall box faces (cheap ambient occlusion)

var _o := Vector3.ZERO
var _b := Basis.IDENTITY
var _o0 := Vector3.ZERO     # base transform (restored by end_sub)
var _b0 := Basis.IDENTITY
var _has_xf := false

# ------------------------------------------------------------------ transform
func set_xf(origin: Vector3, yaw := 0.0, pitch := 0.0, roll := 0.0) -> void:
	_o = origin
	_b = Basis.from_euler(Vector3(pitch, yaw, roll))
	_o0 = _o
	_b0 = _b
	_has_xf = true

func clear_xf() -> void:
	_o = Vector3.ZERO
	_b = Basis.IDENTITY
	_o0 = _o
	_b0 = _b
	_has_xf = false

## Nested transform relative to the base set by set_xf(): geometry after this is written around
## `offset` (in base-local space) and rotated by pitch/roll/yaw. end_sub() restores the base.
func sub_xf(offset: Vector3, pitch := 0.0, roll := 0.0, yaw := 0.0) -> void:
	_b = _b0 * Basis.from_euler(Vector3(pitch, yaw, roll))
	_o = _o0 + _b0 * offset
	_has_xf = true

func end_sub() -> void:
	_b = _b0
	_o = _o0

static func sh(c: Color, k: float) -> Color:
	return Color(c.r * k, c.g * k, c.b * k, c.a)

func vert_count() -> int:
	return verts.size()

# ------------------------------------------------------------------ primitives
## Generic quad. a,b,c,d must be clockwise seen from the front. Optional per-vertex normals (ZERO = flat).
## hint (if not zero) is a direction the front must face; the quad is flipped when it does not.
func quad(a: Vector3, b: Vector3, c: Vector3, d: Vector3, ca: Color, cb: Color, cc: Color, cd: Color,
		hint := Vector3.ZERO, na := Vector3.ZERO, nb := Vector3.ZERO, nc := Vector3.ZERO, nd := Vector3.ZERO) -> void:
	if _has_xf:
		a = _b * a + _o
		b = _b * b + _o
		c = _b * c + _o
		d = _b * d + _o
		hint = _b * hint
		na = _b * na
		nb = _b * nb
		nc = _b * nc
		nd = _b * nd
	var fn: Vector3 = (c - a).cross(b - a)
	if fn.length_squared() < 1e-12:
		fn = (d - a).cross(c - a)
	if fn.length_squared() < 1e-12:
		return
	fn = fn.normalized()
	if hint != Vector3.ZERO and fn.dot(hint) < 0.0:
		# flip winding: a,d,c,b
		var t := b
		b = d
		d = t
		var tc := cb
		cb = cd
		cd = tc
		var tn := nb
		nb = nd
		nd = tn
		fn = -fn
	if na == Vector3.ZERO: na = fn
	if nb == Vector3.ZERO: nb = fn
	if nc == Vector3.ZERO: nc = fn
	if nd == Vector3.ZERO: nd = fn
	var base := verts.size()
	verts.append(a)
	verts.append(b)
	verts.append(c)
	verts.append(d)
	norms.append(na)
	norms.append(nb)
	norms.append(nc)
	norms.append(nd)
	cols.append(ca)
	cols.append(cb)
	cols.append(cc)
	cols.append(cd)
	uvs.append(_uv(a, fn))
	uvs.append(_uv(b, fn))
	uvs.append(_uv(c, fn))
	uvs.append(_uv(d, fn))
	idx.append(base)
	idx.append(base + 1)
	idx.append(base + 2)
	idx.append(base)
	idx.append(base + 2)
	idx.append(base + 3)

## Quad with explicit UVs (used for the chain-link fence).
func quad_uv(a: Vector3, b: Vector3, c: Vector3, d: Vector3, col: Color, ua: Vector2, ub: Vector2, uc: Vector2, ud: Vector2) -> void:
	if _has_xf:
		a = _b * a + _o
		b = _b * b + _o
		c = _b * c + _o
		d = _b * d + _o
	var fn: Vector3 = (c - a).cross(b - a)
	if fn.length_squared() < 1e-12:
		return
	fn = fn.normalized()
	var base := verts.size()
	verts.append(a)
	verts.append(b)
	verts.append(c)
	verts.append(d)
	for i in 4:
		norms.append(fn)
		cols.append(col)
	uvs.append(ua)
	uvs.append(ub)
	uvs.append(uc)
	uvs.append(ud)
	idx.append(base)
	idx.append(base + 1)
	idx.append(base + 2)
	idx.append(base)
	idx.append(base + 2)
	idx.append(base + 3)

func _uv(p: Vector3, n: Vector3) -> Vector2:
	var ax := absf(n.x)
	var ay := absf(n.y)
	var az := absf(n.z)
	if ay >= ax and ay >= az:
		return Vector2(p.x, p.z) * uv_scale
	if ax >= az:
		return Vector2(p.z, -p.y) * uv_scale
	return Vector2(p.x, -p.y) * uv_scale

## Axis-aligned (in local space) box. mask bit i == draw face i (see FACE_N).
func box(c: Vector3, s: Vector3, col: Color, mask := 63) -> void:
	var h := s * 0.5
	for f in 6:
		if (mask & (1 << f)) == 0:
			continue
		var n: Vector3 = FACE_N[f]
		var u: Vector3 = FACE_U[f]
		var v: Vector3 = FACE_V[f]
		var hu := absf(u.x * h.x + u.y * h.y + u.z * h.z)
		var hv := absf(v.x * h.x + v.y * h.y + v.z * h.z)
		var hn := absf(n.x * h.x + n.y * h.y + n.z * h.z)
		var fc := c + n * hn
		var k: float = FACE_SHADE[f]
		var top := sh(col, k)
		var bot := top
		if f >= 2 and s.y > 0.25:
			bot = sh(col, k * ao)
		var tl := fc - u * hu + v * hv
		var tr := fc + u * hu + v * hv
		var br := fc + u * hu - v * hv
		var bl := fc - u * hu - v * hv
		quad(tl, tr, br, bl, top, top, bot, bot)

## Box with explicit per-face colour for the top face (e.g. mattress tops) – convenience wrapper.
func box2(c: Vector3, s: Vector3, side: Color, top: Color) -> void:
	box(c, s, side, 0b111100 | 0b000010)
	box(c, s, top, 0b000001)

## Lat-long ellipsoid with smooth normals.
func sphere(c: Vector3, r: Vector3, col: Color, segs := 8, rings := 6, shade_bottom := 0.78) -> void:
	for i in rings:
		var p0 := PI * float(i) / rings
		var p1 := PI * float(i + 1) / rings
		var k0 := lerpf(1.0, shade_bottom, float(i) / rings)
		var k1 := lerpf(1.0, shade_bottom, float(i + 1) / rings)
		for j in segs:
			var t0 := TAU * float(j) / segs
			var t1 := TAU * float(j + 1) / segs
			var n00 := Vector3(sin(p0) * cos(t0), cos(p0), sin(p0) * sin(t0))
			var n01 := Vector3(sin(p0) * cos(t1), cos(p0), sin(p0) * sin(t1))
			var n10 := Vector3(sin(p1) * cos(t0), cos(p1), sin(p1) * sin(t0))
			var n11 := Vector3(sin(p1) * cos(t1), cos(p1), sin(p1) * sin(t1))
			var sn00 := (n00 / r).normalized()
			var sn01 := (n01 / r).normalized()
			var sn10 := (n10 / r).normalized()
			var sn11 := (n11 / r).normalized()
			var c0 := sh(col, k0)
			var c1 := sh(col, k1)
			# A=(i,j) B=(i,j+1) C=(i+1,j) D=(i+1,j+1); front order = B,A,C,D with outward hint
			quad(c + n01 * r, c + n00 * r, c + n10 * r, c + n11 * r, c0, c0, c1, c1,
				n00 + n01 + n10 + n11, sn01, sn00, sn10, sn11)

## Cylinder / cone along an axis (0 = X, 1 = Y, 2 = Z).
func prism(c: Vector3, radius: float, length: float, axis: int, col: Color, segs := 8, caps := true, smooth := true, radius2 := -1.0) -> void:
	var r2 := radius if radius2 < 0.0 else radius2
	var ax := Vector3.ZERO
	ax[axis] = 1.0
	var h := ax * length * 0.5
	for k in segs:
		var a0 := TAU * float(k) / segs
		var a1 := TAU * float(k + 1) / segs
		var d0 := _ring_dir(axis, a0)
		var d1 := _ring_dir(axis, a1)
		var p0 := c - h + d0 * radius
		var p1 := c - h + d1 * radius
		var q0 := c + h + d0 * r2
		var q1 := c + h + d1 * r2
		var mid := d0 + d1
		var shade := 0.72 + 0.28 * clampf(mid.normalized().dot(Vector3(0.3, 0.8, 0.5)) * 0.5 + 0.5, 0.0, 1.0)
		var cc := sh(col, shade)
		var cb := sh(col, shade * 0.8)
		if smooth:
			quad(p0, q0, q1, p1, cb, cc, cc, cb, mid, d0, d0, d1, d1)
		else:
			quad(p0, q0, q1, p1, cb, cc, cc, cb, mid)
		if caps:
			var top_c := sh(col, 1.0)
			var bot_c := sh(col, 0.55)
			# top cap fan as quads (degenerate quad: center duplicated)
			quad(c + h, q0, q1, c + h, top_c, top_c, top_c, top_c, ax)
			quad(c - h, p1, p0, c - h, bot_c, bot_c, bot_c, bot_c, -ax)

func _ring_dir(axis: int, a: float) -> Vector3:
	match axis:
		0: return Vector3(0, cos(a), sin(a))
		1: return Vector3(cos(a), 0, sin(a))
	return Vector3(cos(a), sin(a), 0)

## Triangle pair spanning two points as a thin beam with square section (rails, wires, posts at an angle).
func beam(p0: Vector3, p1: Vector3, thick: float, col: Color) -> void:
	var d := p1 - p0
	var len := d.length()
	if len < 0.001:
		return
	var mid := (p0 + p1) * 0.5
	var fwd := d / len
	var up := Vector3.UP if absf(fwd.y) < 0.95 else Vector3.RIGHT
	var right := fwd.cross(up).normalized()
	var upv := right.cross(fwd).normalized()
	var hl := len * 0.5
	var ht := thick * 0.5
	# 8 corners
	var corners: Array = []
	for sx in [-1.0, 1.0]:
		for sy in [-1.0, 1.0]:
			for sz in [-1.0, 1.0]:
				corners.append(mid + right * ht * sx + upv * ht * sy + fwd * hl * sz)
	# faces by corner indices (bit0=z, bit1=y, bit2=x)
	var faces: Array = [[0, 1, 3, 2], [4, 6, 7, 5], [0, 4, 5, 1], [2, 3, 7, 6], [0, 2, 6, 4], [1, 5, 7, 3]]
	for f in faces:
		var a: Vector3 = corners[f[0]]
		var b: Vector3 = corners[f[1]]
		var c: Vector3 = corners[f[2]]
		var d2: Vector3 = corners[f[3]]
		var fc := (a + b + c + d2) * 0.25
		var hint := fc - mid
		quad(a, b, c, d2, col, col, col, col, hint)

# ------------------------------------------------------------------ output
func commit() -> ArrayMesh:
	if verts.is_empty():
		return null
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = norms
	arrays[Mesh.ARRAY_COLOR] = cols
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = idx
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return m
