extends Control
## Banco del cablaggio: vista dall'alto del telaio, componenti con morsetti, cavi da trascinare.

const BL = preload("res://scripts/build_logic.gd")

signal wires_changed

const TERM_R := 13.0
const BOX_SIZE := {
	"batteria": Vector2(180, 92), "scheda": Vector2(210, 96), "chip": Vector2(200, 96),
	"motore": Vector2(130, 86), "interruttore": Vector2(120, 82), "sensore": Vector2(150, 86),
}

var build: Dictionary
var highlight: Array = []   # chiavi dei morsetti da evidenziare
var smoke: Array = []       # agganci che fanno fumo
var boxes := {}             # aggancio -> Rect2
var term_pos := {}          # chiave -> Vector2
var drag_from := ""
var drag_pos := Vector2.ZERO
var selected_wire := -1
var t := 0.0
var hover_key := ""
var _press_pos := Vector2.ZERO


func setup(p_build: Dictionary) -> void:
	build = p_build
	_layout()
	queue_redraw()


func _process(delta: float) -> void:
	t += delta
	if visible and (not highlight.is_empty() or not smoke.is_empty() or drag_from != ""):
		queue_redraw()


func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED and build:
		_layout()


func _to_screen(x: float, z: float) -> Vector2:
	var ch := BL.chassis(build)
	var L := float(ch.get("length", 1.5))
	var sc := minf((size.x - 60) / (L + 0.25), (size.y - 40) / 1.35)
	return size * 0.5 + Vector2(z, x) * sc


func _scale() -> float:
	var ch := BL.chassis(build)
	var L := float(ch.get("length", 1.5))
	return minf((size.x - 60) / (L + 0.25), (size.y - 40) / 1.35)


func _layout() -> void:
	boxes.clear()
	term_pos.clear()
	if build.is_empty() or BL.chassis(build).is_empty():
		return
	var md := BL.mounts_def(build)
	var keys := []
	for m in build["mounts"]:
		if m == "chassis":
			continue
		var p := BL.part(build["mounts"][m])
		if p.get("terms", []).is_empty():
			continue
		var pos: Array = md[m]["pos"]
		var c := _to_screen(pos[0], pos[2])
		var bs: Vector2 = BOX_SIZE.get(p["cat"], Vector2(120, 64))
		boxes[m] = Rect2(c - bs * 0.5, bs)
		keys.append(m)
	# separa i riquadri che si sovrappongono
	for it in 12:
		for i in keys.size():
			for j in range(i + 1, keys.size()):
				var a: Rect2 = boxes[keys[i]]
				var b: Rect2 = boxes[keys[j]]
				var ga := a.grow(10)
				if ga.intersects(b):
					var d := (b.get_center() - a.get_center())
					if d.length() < 1.0:
						d = Vector2(0, 1)
					var push := d.normalized() * 8.0
					boxes[keys[i]] = Rect2(a.position - push, a.size)
					boxes[keys[j]] = Rect2(b.position + push, b.size)
	for m in keys:
		var r: Rect2 = boxes[m]
		r.position = r.position.clamp(Vector2(4, 4), size - r.size - Vector2(4, 4))
		boxes[m] = r
		var p := BL.part(build["mounts"][m])
		var terms: Array = p["terms"]
		for i in terms.size():
			var x := r.position.x + r.size.x * (i + 0.5) / terms.size()
			term_pos[m + "." + terms[i]["id"]] = Vector2(x, r.position.y + r.size.y - 20)


func kind_color(kind: String) -> Color:
	match kind:
		"bat_p", "vin", "vcc", "v5":
			return Color("e53935")
		"gnd":
			return Color("212121")
		"sig_in", "sig_out", "sens_in", "sens_out":
			return Color("fdd835")
		"m_out_p", "m_out_n", "motor_p", "motor_n":
			return Color("1e88e5")
		"sw":
			return Color("ff8a1f")
	return Color.GRAY


func wire_color(a: String, b: String) -> Color:
	var ka := BL.term_kind(build, a)
	var kb := BL.term_kind(build, b)
	if ka == "gnd" or kb == "gnd":
		return Color("1a1a1a")
	for k in [ka, kb]:
		if k in ["bat_p", "vin", "vcc", "v5"]:
			return Color("e53935")
	for k in [ka, kb]:
		if k in ["m_out_p", "m_out_n", "motor_p", "motor_n"]:
			return Color("1e88e5")
	for k in [ka, kb]:
		if k in ["sig_in", "sig_out", "sens_in", "sens_out"]:
			return Color("fdd835")
	return Color("e53935")


func _bezier(a: Vector2, b: Vector2) -> PackedVector2Array:
	var pts := PackedVector2Array()
	var sag := minf(a.distance_to(b) * 0.35, 90.0)
	var c1 := a + Vector2(0, sag)
	var c2 := b + Vector2(0, sag)
	for i in 21:
		var u := i / 20.0
		var p := a * pow(1 - u, 3) + c1 * 3 * pow(1 - u, 2) * u + c2 * 3 * (1 - u) * u * u + b * pow(u, 3)
		pts.append(p)
	return pts


func _wire_mid(w: Array) -> Vector2:
	if not term_pos.has(w[0]) or not term_pos.has(w[1]):
		return Vector2(-999, -999)
	var pts := _bezier(term_pos[w[0]], term_pos[w[1]])
	return pts[10]


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color("10243a"))
	# griglia
	var g := 0.0
	while g < size.x:
		draw_line(Vector2(g, 0), Vector2(g, size.y), Color(1, 1, 1, 0.04))
		g += 24.0
	g = 0.0
	while g < size.y:
		draw_line(Vector2(0, g), Vector2(size.x, g), Color(1, 1, 1, 0.04))
		g += 24.0
	var font := ThemeDB.fallback_font
	if build.is_empty() or BL.chassis(build).is_empty():
		draw_string(font, Vector2(0, size.y * 0.5), "Monta prima telaio e componenti", HORIZONTAL_ALIGNMENT_CENTER, size.x, 22, Color(1, 1, 1, 0.6))
		return
	# sagoma del telaio
	var ch := BL.chassis(build)
	var outline := PackedVector2Array()
	for p in ch["outline"]:
		outline.append(_to_screen(p[0], p[1]))
	outline.append(outline[0])
	draw_polyline(outline, Color(1, 1, 1, 0.25), 2.0)
	var sc := _scale()
	for m in ["wheel_fl", "wheel_fr", "wheel_rl", "wheel_rr"]:
		var wp: Array = ch["mounts"][m]["pos"]
		var c := _to_screen(wp[0], wp[2])
		draw_rect(Rect2(c - Vector2(0.13, 0.05) * sc, Vector2(0.26, 0.1) * sc), Color(1, 1, 1, 0.12))
	draw_string(font, _to_screen(0, -float(ch["length"]) * 0.5) + Vector2(-60, -8), "◄ AVANTI", HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color(1, 1, 1, 0.4))

	# componenti
	for m in boxes:
		var r: Rect2 = boxes[m]
		var p := BL.part(build["mounts"][m])
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color(p.get("color", "445566")).darkened(0.35)
		sb.border_color = Color(1, 1, 1, 0.35)
		sb.set_border_width_all(2)
		sb.set_corner_radius_all(8)
		draw_style_box(sb, r)
		draw_string(font, r.position + Vector2(8, 20), p["name"], HORIZONTAL_ALIGNMENT_LEFT, r.size.x - 12, 14, Color.WHITE)
	# cavi
	var wires: Array = build["wires"]
	for i in wires.size():
		var w: Array = wires[i]
		if not term_pos.has(w[0]) or not term_pos.has(w[1]):
			continue
		var pts := _bezier(term_pos[w[0]], term_pos[w[1]])
		var col := wire_color(w[0], w[1])
		draw_polyline(pts, Color(1, 1, 1, 0.5) if col.v < 0.2 else Color(0, 0, 0, 0.5), 8.0, true)
		draw_polyline(pts, col, 5.0, true)
		var mid := pts[10]
		if i == selected_wire:
			draw_circle(mid, 14, Color("e53935"))
			draw_string(font, mid + Vector2(-14, 6), "✕", HORIZONTAL_ALIGNMENT_CENTER, 28, 18, Color.WHITE)
		else:
			draw_circle(mid, 6, col.lightened(0.3))
	# morsetti
	for key in term_pos:
		var pos: Vector2 = term_pos[key]
		var kind := BL.term_kind(build, key)
		var parts: PackedStringArray = key.split(".")
		var tname := ""
		for tt in BL.part(build["mounts"][parts[0]])["terms"]:
			if tt["id"] == parts[1]:
				tname = tt["name"]
		if highlight.has(key):
			var pulse := 0.5 + 0.5 * sin(t * 6.0)
			draw_circle(pos, TERM_R + 6 + pulse * 5, Color(1, 0.85, 0.2, 0.35))
		draw_circle(pos, TERM_R, Color("cfd8dc"))
		draw_circle(pos, TERM_R - 4, kind_color(kind))
		draw_string(font, pos + Vector2(-30, -TERM_R - 3), tname, HORIZONTAL_ALIGNMENT_CENTER, 60, 13, Color.WHITE)
	# cavo in trascinamento
	if drag_from != "" and term_pos.has(drag_from):
		var pts := _bezier(term_pos[drag_from], drag_pos)
		draw_polyline(pts, kind_color(BL.term_kind(build, drag_from)), 5.0, true)
	# fumo
	for m in smoke:
		if not boxes.has(m):
			continue
		var r: Rect2 = boxes[m]
		for k in 6:
			var ph := fmod(t * 0.6 + k / 6.0, 1.0)
			var c := r.get_center() + Vector2(sin(k * 2.1 + t) * 20.0, -ph * 70.0 - 10.0)
			draw_circle(c, 10.0 + ph * 18.0, Color(0.6, 0.6, 0.6, 0.55 * (1.0 - ph)))


func _term_at(p: Vector2) -> String:
	var best := ""
	var bd := TERM_R + 12.0
	for key in term_pos:
		var d: float = p.distance_to(term_pos[key])
		if d < bd:
			bd = d
			best = key
	return best


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			_press_pos = event.position
			var k := _term_at(event.position)
			if k != "":
				drag_from = k
				drag_pos = event.position
				selected_wire = -1
		else:
			if drag_from != "":
				var k := _term_at(event.position)
				if k != "" and k != drag_from:
					_add_wire(drag_from, k)
				drag_from = ""
				queue_redraw()
			elif event.position.distance_to(_press_pos) < 12.0:
				_tap_wire(event.position)
		accept_event()
	elif event is InputEventMouseMotion and drag_from != "":
		drag_pos = event.position
		queue_redraw()
		accept_event()


func _add_wire(a: String, b: String) -> void:
	for w in build["wires"]:
		if (w[0] == a and w[1] == b) or (w[0] == b and w[1] == a):
			return
	build["wires"].append([a, b])
	wires_changed.emit()
	queue_redraw()


func _tap_wire(p: Vector2) -> void:
	var wires: Array = build["wires"]
	for i in wires.size():
		if p.distance_to(_wire_mid(wires[i])) < 18.0:
			if selected_wire == i:
				wires.remove_at(i)
				selected_wire = -1
				wires_changed.emit()
			else:
				selected_wire = i
			queue_redraw()
			return
	selected_wire = -1
	queue_redraw()
