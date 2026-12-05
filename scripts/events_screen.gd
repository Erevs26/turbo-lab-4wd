extends Control
## Schermata EVENTI: gare con una regola speciale (per ora SUPER PESO, limite 500 g).
## Aprendo un evento si entra nelle sue regole: il garage e l'officina usano il nuovo limite
## finché non si torna al menu.

const Events = preload("res://scripts/events.gd")
const BL = preload("res://scripts/build_logic.gd")
const UI = preload("res://scripts/ui_kit.gd")
const GI = preload("res://scripts/garage_icons.gd")

const INK := Color("1f2d3d")
const MUTED := Color("6b7a8c")

var ev: Dictionary


func _ready() -> void:
	theme = Game.get_light_theme()
	ev = Events.EVENTS[0]
	Events.enter(ev["id"])
	var bg := ColorRect.new()
	bg.color = Color("eef1f5")
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	var margin := MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 14)
	add_child(margin)
	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 12)
	margin.add_child(root)

	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 14)
	root.add_child(top)
	top.add_child(UI.home_button(52))
	var title := Label.new()
	title.text = "EVENTI"
	title.add_theme_font_size_override("font_size", 30)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(title)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 14)
	row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_child(row)

	# ---- l'evento
	var card := EventCard.new()
	card.ev = ev
	card.won = Game.events_won.has(ev["id"])
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.size_flags_stretch_ratio = 1.6
	row.add_child(card)

	# ---- la tua macchina con le regole dell'evento
	var side := PanelContainer.new()
	side.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(side)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	side.add_child(v)
	var h1 := Label.new()
	h1.text = "LA TUA MACCHINA"
	h1.add_theme_font_size_override("font_size", 15)
	h1.add_theme_color_override("font_color", Color("2a6fb0"))
	v.add_child(h1)
	var r := BL.ready_info(Game.build)
	var wt := 0.0
	if not BL.chassis(Game.build).is_empty():
		wt = float(BL.compute(Game.build)["weight"])
	var wbar := WeightBar.new()
	wbar.weight = wt
	wbar.limit = BL.weight_limit()
	v.add_child(wbar)
	var st := Label.new()
	st.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	st.add_theme_font_size_override("font_size", 17)
	if r["ready"]:
		st.text = "Pronta per l'evento!"
		st.add_theme_color_override("font_color", Color("1f9d4a"))
	elif not r["missing"].is_empty():
		st.text = "Da finire: mancano " + ", ".join(r["missing"]) + "."
		st.add_theme_color_override("font_color", Color("d43c3c"))
	elif r["overweight"]:
		st.text = "Troppo pesante anche per questo evento."
		st.add_theme_color_override("font_color", Color("d43c3c"))
	else:
		st.text = "Il circuito ha un problema: sistemalo in officina."
		st.add_theme_color_override("font_color", Color("d43c3c"))
	v.add_child(st)
	var tip := Label.new()
	tip.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	tip.add_theme_font_size_override("font_size", 14)
	tip.add_theme_color_override("font_color", MUTED)
	tip.text = "In garage e in officina vale il limite dell'evento finché non torni al menu. Pezzi pesanti messi in basso danno stabilità: provali!"
	v.add_child(tip)
	var sp := Control.new()
	sp.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(sp)
	var prep := Button.new()
	prep.text = "PREPARA IN GARAGE"
	prep.theme_type_variation = "CatButton"
	prep.custom_minimum_size = Vector2(0, 56)
	prep.pressed.connect(func(): Game.go("res://scenes/garage.tscn"))
	v.add_child(prep)
	var go := Button.new()
	go.text = "CORRI ►"
	go.custom_minimum_size = Vector2(0, 64)
	go.add_theme_font_size_override("font_size", 24)
	go.disabled = not r["ready"]
	go.pressed.connect(func(): Events.start(ev["id"]))
	v.add_child(go)


## Peso della macchina rispetto al limite dell'evento (e al vecchio limite di 200 g).
class WeightBar extends Control:
	const Catalog = preload("res://scripts/catalog.gd")
	var weight := 0.0
	var limit := 500.0

	func _init() -> void:
		custom_minimum_size = Vector2(0, 74)

	func _draw() -> void:
		var f := ThemeDB.fallback_font
		GI.draw_icon(self, "weight", Vector2(16, 22), 13.0, Color("2a6fb0"), Color.WHITE)
		draw_string(f, Vector2(40, 30), "%d g" % roundi(weight), HORIZONTAL_ALIGNMENT_LEFT, -1, 24, INK)
		draw_string(f, Vector2(40, 30), "limite %d g" % roundi(limit), HORIZONTAL_ALIGNMENT_RIGHT, size.x - 44, 15, MUTED)
		var r := Rect2(4, 44, size.x - 8, 14)
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color("e6ebf0")
		sb.set_corner_radius_all(7)
		draw_style_box(sb, r)
		var over := weight > limit
		draw_rect(Rect2(r.position, Vector2(r.size.x * clampf(weight / limit, 0.0, 1.0), r.size.y)), Color("d43c3c") if over else Color("2a6fb0"))
		# il limite normale, per confronto
		var nx := r.position.x + r.size.x * Catalog.WEIGHT_LIMIT / limit
		draw_line(Vector2(nx, r.position.y - 4), Vector2(nx, r.end.y + 4), INK, 2.0)
		draw_string(f, Vector2(nx - 60, r.end.y + 16), "di solito %d g" % int(Catalog.WEIGHT_LIMIT), HORIZONTAL_ALIGNMENT_CENTER, 120, 12, MUTED)


## Il cartellone dell'evento: colore, icona, nome, regola, spiegazione e premio.
class EventCard extends Control:
	var ev := {}
	var won := false

	func _draw() -> void:
		var f := ThemeDB.fallback_font
		var col := Color(str(ev.get("color", "17a589")))
		var sb := StyleBoxFlat.new()
		sb.bg_color = col
		sb.set_corner_radius_all(22)
		sb.shadow_color = Color(0, 0, 0, 0.18)
		sb.shadow_size = 8
		sb.shadow_offset = Vector2(0, 4)
		draw_style_box(sb, Rect2(Vector2.ZERO, size))
		# righe diagonali
		for i in 14:
			var x := size.x * 0.5 + i * 34.0
			draw_line(Vector2(x, 0), Vector2(x - 120, size.y), Color(1, 1, 1, 0.05), 14.0)
		# icona grande
		var c := Vector2(size.x - 110, 110)
		draw_circle(c, 78, Color(0, 0, 0, 0.16))
		GI.draw_icon(self, str(ev.get("icon", "weight")), c, 50.0, Color.WHITE, col)
		var x0 := 32.0
		draw_string(f, Vector2(x0, 54), "EVENTO SPECIALE", HORIZONTAL_ALIGNMENT_LEFT, -1, 16, Color(1, 1, 1, 0.75))
		draw_string_outline(f, Vector2(x0, 104), ev.get("name", ""), HORIZONTAL_ALIGNMENT_LEFT, -1, 46, 6, Color(0, 0, 0, 0.3))
		draw_string(f, Vector2(x0, 104), ev.get("name", ""), HORIZONTAL_ALIGNMENT_LEFT, -1, 46, Color.WHITE)
		# la regola in un'etichetta
		var rule: String = ev.get("rule", "")
		var rw := f.get_string_size(rule, HORIZONTAL_ALIGNMENT_LEFT, -1, 19).x + 28
		var rr := Rect2(x0, 124, rw, 40)
		var rb := StyleBoxFlat.new()
		rb.bg_color = Color(1, 1, 1, 0.95)
		rb.set_corner_radius_all(20)
		draw_style_box(rb, rr)
		draw_string(f, rr.position + Vector2(14, 27), rule, HORIZONTAL_ALIGNMENT_LEFT, -1, 19, col.darkened(0.35))
		draw_multiline_string(f, Vector2(x0, 200), ev.get("desc", ""), HORIZONTAL_ALIGNMENT_LEFT, size.x - x0 * 2, 18, -1, Color(1, 1, 1, 0.95))
		# premio
		var py := size.y - 40
		var prize := ("Premio già vinto: puoi rigiocare quando vuoi" if won else "Arriva primo: premio speciale di %d crediti" % int(ev.get("reward", 0)))
		draw_string(f, Vector2(x0, py), "🏆  " + prize, HORIZONTAL_ALIGNMENT_LEFT, size.x - x0 * 2, 18, Color("ffe08a"))
		draw_string(f, Vector2(x0, py - 30), "Pista: una a sorpresa tra quelle che hai aperto", HORIZONTAL_ALIGNMENT_LEFT, size.x - x0 * 2, 15, Color(1, 1, 1, 0.75))
