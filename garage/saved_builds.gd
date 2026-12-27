class_name SavedBuilds
extends VBoxContainer
## Сборки: сохранить машину под своим именем, взять свою или готовую. Показана, пока не выбрано место на машине.

signal save_pressed(title: String)
signal own_pressed(build: BuildData)
signal erase_pressed(build: BuildData)
signal preset_pressed(index: int)

var name_line: LineEdit
var _own: VBoxContainer
var _own_title: Label
var _presets: GridContainer
var _sure: BuildData         # эту сборку сотрёт второе нажатие подряд

func _init() -> void:
	add_theme_constant_override("separation", 6)
	_title("Сборки", 19)
	var tip := _title("Нажми на место на машине: откроется полка с деталями.", 13)
	tip.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	tip.add_theme_color_override("font_color", Shelf.FAINT)
	_title("Готовые", 14)
	_presets = GridContainer.new()
	_presets.columns = 3
	add_child(_presets)
	_own_title = _title("Свои", 14)
	var row := HBoxContainer.new()
	add_child(row)
	name_line = LineEdit.new()
	name_line.max_length = BuildBook.NAME_LENGTH
	name_line.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_line.add_theme_font_size_override("font_size", 14)
	name_line.text_submitted.connect(func(_text): _save())
	name_line.gui_input.connect(_on_name_input)
	row.add_child(name_line)
	var save := _button("Сохранить")
	save.pressed.connect(_save)
	row.add_child(save)
	var area := ScrollContainer.new()
	area.size_flags_vertical = Control.SIZE_EXPAND_FILL
	area.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	add_child(area)
	_own = VBoxContainer.new()
	_own.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_own.add_theme_constant_override("separation", 3)
	area.add_child(_own)

func set_presets(presets: Array[BuildData]) -> void:
	for i in presets.size():
		var button := _button("%d  %s" % [i + 1, presets[i].title])
		button.alignment = HORIZONTAL_ALIGNMENT_LEFT
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.tooltip_text = presets[i].character
		button.toggle_mode = true
		button.pressed.connect(func(): preset_pressed.emit(i))
		_presets.add_child(button)

func refresh(current: BuildData, presets: Array[BuildData], book: BuildBook) -> void:
	for i in presets.size():
		(_presets.get_child(i) as Button).set_pressed_no_signal(current.same_as(presets[i]))
	name_line.placeholder_text = book.free_name(current.frame)
	for child in _own.get_children():
		_own.remove_child(child)
		child.queue_free()
	for build in book.named:
		var row := HBoxContainer.new()
		_own.add_child(row)
		var take := _button(build.title)
		take.alignment = HORIZONTAL_ALIGNMENT_LEFT
		take.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		take.clip_text = true
		take.toggle_mode = true
		take.button_pressed = current.same_as(build) and current.plough == build.plough
		take.tooltip_text = describe(build)
		take.pressed.connect(func(): own_pressed.emit(build))
		row.add_child(take)
		var erase := _button("Точно?" if _sure == build else "Стереть")
		erase.pressed.connect(_on_erase.bind(build, erase))
		row.add_child(erase)

## «Тук-тук, отсек джипа...»: из чего собрана.
static func describe(build: BuildData) -> String:
	var wheels: Array[String] = []
	for wheel in build.axle_wheels():
		if wheel.title not in wheels:
			wheels.append(wheel.title)
	return "Рама: %s\nОтсек: %s, ящиков %d\nКолёса: %s\nМотор: %s\nНавеска: %s" % [build.frame.title, build.bay.title, build.capacity(),
		", ".join(wheels), build.engine.title, build.plough.title if build.plough else "нет"]

func _on_erase(build: BuildData, button: Button) -> void:
	if _sure != build:
		_sure = build
		button.text = "Точно?"
		Sound.play("ui/warning")
		return
	_sure = null
	erase_pressed.emit(build)

func _save() -> void:
	var title := name_line.text.strip_edges()
	save_pressed.emit(title if title else name_line.placeholder_text)
	name_line.clear()
	name_line.release_focus()

## Tab и Esc в строке имени отпускают её, а не выезжают из гаража.
func _on_name_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and event.physical_keycode in [KEY_TAB, KEY_ESCAPE]:
		name_line.release_focus()
		name_line.accept_event()

func _title(text: String, font_size: int) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", font_size)
	add_child(label)
	return label

func _button(text: String) -> Button:
	var button := Button.new()
	button.text = text
	button.focus_mode = Control.FOCUS_NONE # стрелки, пробел и Tab остаются игре
	button.add_theme_font_size_override("font_size", 13)
	return button
