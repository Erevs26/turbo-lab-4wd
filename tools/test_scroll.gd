extends SceneTree
## Prova: trascinare col dito (o col mouse) su una lista di pulsanti deve farla scorrere
## senza premere il pulsante; un tocco fermo invece lo preme.
## godot --headless -s tools/test_scroll.gd

var presses := 0


func _init() -> void:
	_run.call_deferred()


func _run() -> void:
	root.content_scale_mode = Window.CONTENT_SCALE_MODE_DISABLED   # senza schermo la finestra è 64x64
	root.size = Vector2i(1280, 720)
	await create_timer(0.6).timeout   # aspetta che sparisca il velo dei cambi schermata
	var sc := ScrollContainer.new()
	sc.position = Vector2(100, 100)
	sc.size = Vector2(400, 400)
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	root.add_child(sc)
	var v := VBoxContainer.new()
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.add_child(v)
	for i in 20:
		var b := Button.new()
		b.text = "pulsante %d" % i
		b.custom_minimum_size = Vector2(0, 100)
		b.pressed.connect(func(): presses += 1)
		v.add_child(b)
	for i in 4:
		await process_frame
	# trascina dal basso verso l'alto
	await _drag(Vector2(300, 450), Vector2(300, 200))
	for i in 3:
		await process_frame
	var dragged_scroll := sc.scroll_vertical
	var dragged_presses := presses
	await create_timer(1.5).timeout     # finisce l'inerzia
	# tocco fermo
	await _drag(Vector2(300, 300), Vector2(300, 302))
	for i in 3:
		await process_frame
	print("SCROLL dopo il trascinamento: %d (deve essere > 150)" % dragged_scroll)
	print("PRESSIONI dopo il trascinamento: %d (deve essere 0)" % dragged_presses)
	print("PRESSIONI dopo il tocco: %d (deve essere 1)" % (presses - dragged_presses))
	var ok := dragged_scroll > 150 and dragged_presses == 0 and presses - dragged_presses == 1
	print("ESITO: ", "OK" if ok else "FALLITO")
	quit(0 if ok else 1)


func _drag(a: Vector2, b: Vector2) -> void:
	var e := InputEventMouseButton.new()
	e.button_index = MOUSE_BUTTON_LEFT
	e.pressed = true
	e.position = a
	e.global_position = a
	e.button_mask = MOUSE_BUTTON_MASK_LEFT
	_send(e)
	await process_frame
	var steps := 10
	for i in range(1, steps + 1):
		var m := InputEventMouseMotion.new()
		var p := a.lerp(b, float(i) / steps)
		m.position = p
		m.global_position = p
		m.relative = (b - a) / steps
		m.button_mask = MOUSE_BUTTON_MASK_LEFT
		_send(m)
		await process_frame
	var r := InputEventMouseButton.new()
	r.button_index = MOUSE_BUTTON_LEFT
	r.pressed = false
	r.position = b
	r.global_position = b
	_send(r)
	await process_frame


func _send(e: InputEvent) -> void:
	root.push_input(e)
