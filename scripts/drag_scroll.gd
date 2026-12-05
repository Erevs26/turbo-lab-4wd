extends Node
## Scorrimento col dito (o col mouse) per ogni ScrollContainer, anche sopra pulsanti e schede:
## da sole le liste scorrono solo con la rotella o trascinando negli spazi vuoti.
## Superata una piccola soglia il gesto diventa uno scorrimento e il pulsante sotto il dito non scatta;
## lasciando la lista continua per un attimo per inerzia. Game lo aggiunge da solo a ogni lista.

const DEAD := 12.0          # pixel prima che un tocco diventi uno scorrimento
const FRICTION := 5.0       # quanto in fretta si ferma l'inerzia

var sc: ScrollContainer
var _down := false
var _drag := false
var _axis := 1              # 0 = orizzontale, 1 = verticale
var _start := Vector2.ZERO
var _from := Vector2.ZERO
var _last := Vector2.ZERO
var _last_ms := 0
var _vel := 0.0
var _synth := false


func _ready() -> void:
	sc = get_parent() as ScrollContainer
	set_process(false)


func _can(axis: int) -> bool:
	if axis == 1:
		if sc.vertical_scroll_mode == ScrollContainer.SCROLL_MODE_DISABLED:
			return false
		var vb := sc.get_v_scroll_bar()
		return vb.max_value - vb.page > 1.0
	if sc.horizontal_scroll_mode == ScrollContainer.SCROLL_MODE_DISABLED:
		return false
	var hb := sc.get_h_scroll_bar()
	return hb.max_value - hb.page > 1.0


func _inside(p: Vector2) -> bool:
	var local := sc.get_global_transform_with_canvas().affine_inverse() * p
	return Rect2(Vector2.ZERO, sc.size).has_point(local)


func _scroll_now() -> Vector2:
	return Vector2(sc.scroll_horizontal, sc.scroll_vertical)


func _set_scroll(axis: int, value: float) -> void:
	if axis == 1:
		sc.scroll_vertical = int(round(value))
	else:
		sc.scroll_horizontal = int(round(value))


func _input(e: InputEvent) -> void:
	if _synth or sc == null or not sc.is_visible_in_tree():
		return
	if e is InputEventMouseButton:
		var mb := e as InputEventMouseButton
		if mb.button_index != MOUSE_BUTTON_LEFT:
			return
		if mb.pressed:
			_down = _inside(mb.position)
			_drag = false
			_vel = 0.0
			set_process(false)
			_start = mb.position
			_last = mb.position
			_last_ms = Time.get_ticks_msec()
			_from = _scroll_now()
		elif _down:
			_down = false
			if _drag:
				_drag = false
				get_viewport().set_input_as_handled()
				_push_far.call_deferred(true)
				if absf(_vel) > 60.0:
					set_process(true)
	elif e is InputEventMouseMotion and _down:
		var mm := e as InputEventMouseMotion
		if mm.button_mask & MOUSE_BUTTON_MASK_LEFT == 0:
			_down = false
			_drag = false
			return
		var d := mm.position - _start
		if not _drag:
			if d.length() < DEAD:
				return
			var axis := 1 if absf(d.y) >= absf(d.x) else 0
			if not _can(axis) or not _owns_pointer():
				_down = false          # gesto non per questa lista (magari per quella esterna)
				return
			_axis = axis
			_drag = true
			_from = _scroll_now()
			_start = mm.position
			_push_far.call_deferred(false)
		var now := Time.get_ticks_msec()
		var step := (mm.position - _last)[_axis]
		var dt := maxf(0.001, (now - _last_ms) / 1000.0)
		_vel = clampf(lerpf(_vel, -step / dt, 0.4), -4000.0, 4000.0)
		_last = mm.position
		_last_ms = now
		_set_scroll(_axis, _from[_axis] - (mm.position - _start)[_axis])
		get_viewport().set_input_as_handled()


## Il dito è su questa lista e non su qualcosa che le sta sopra (un velo, un'altra finestra).
func _owns_pointer() -> bool:
	var h := get_viewport().gui_get_hovered_control()
	return h == null or h == sc or sc.is_ancestor_of(h)


## Il pulsante premuto all'inizio del gesto non deve scattare: il tocco gli "esce" di dosso e lo
## si lascia lontano da lui. Gli eventi finti partono dopo quello vero (non dentro _input).
func _push_far(release: bool) -> void:
	_synth = true
	var far := Vector2(-100000, -100000)
	var ev: InputEvent
	if release:
		var r := InputEventMouseButton.new()
		r.button_index = MOUSE_BUTTON_LEFT
		r.pressed = false
		r.position = far
		r.global_position = far
		ev = r
	else:
		var m := InputEventMouseMotion.new()
		m.position = far
		m.global_position = far
		m.button_mask = MOUSE_BUTTON_MASK_LEFT
		ev = m
	get_viewport().push_input(ev)
	_synth = false


func _process(delta: float) -> void:
	_vel *= exp(-FRICTION * delta)
	if absf(_vel) < 20.0 or _down:
		set_process(false)
		return
	var before := _scroll_now()[_axis]
	_set_scroll(_axis, before + _vel * delta)
	if is_equal_approx(_scroll_now()[_axis], before):
		set_process(false)          # arrivato in fondo
