class_name Shelf
extends VBoxContainer
## Полка с деталями для одного места машины. Погасших карточек нет: чужая деталь подписана тем, что с ней будет.

signal picked(property: String, value: Variant)
signal axle_toggled(property: String, axle: int)
signal hovered(item: Dictionary)   # пусто - курсор ушёл
signal closed

const CARD_HEIGHT := 46
const NOTE := Color("ffcc66")
const FAINT := Color("c9b49c")
const DEAR := Color("b58a5c")      # не хватает жетонов
const TITLES := {
	"front_wheel": "Передняя ось", "middle_wheel": "Средняя ось", "rear_wheel": "Задняя ось",
	"engine": "Мотор", "bay": "Грузовой отсек", "plough": "Нос: навеска",
}

var place := ""
var items: Array[Dictionary] = []  # {button, property, value, on}; у «ведущей» и «рулевой» value - бит оси

## cards: [{value, title, info, note, price, dear, on}], toggles: [{property, value, title, price, dear, on}].
func fill(slot: String, cards: Array, toggles: Array) -> void:
	var scroll := 0
	if place == slot and get_child_count() > 0:
		scroll = (get_child(-1) as ScrollContainer).scroll_vertical
	place = slot
	items.clear()
	for child in get_children():
		remove_child(child)
		child.queue_free()
	_add_header()
	if toggles:
		var row := HBoxContainer.new()
		add_child(row)
		for toggle: Dictionary in toggles:
			row.add_child(_toggle(toggle))
	var area := ScrollContainer.new()
	area.size_flags_vertical = Control.SIZE_EXPAND_FILL
	area.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	add_child(area)
	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", 3)
	area.add_child(list)
	for card: Dictionary in cards:
		list.add_child(_card(card))
	area.set_deferred("scroll_vertical", scroll)

func _add_header() -> void:
	var row := HBoxContainer.new()
	add_child(row)
	var title := Label.new()
	title.text = TITLES[place]
	title.add_theme_font_size_override("font_size", 19)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(title)
	var close := Button.new()
	close.text = "К сборкам"
	close.focus_mode = Control.FOCUS_NONE
	close.add_theme_font_size_override("font_size", 13)
	close.pressed.connect(func(): closed.emit())
	row.add_child(close)

func _toggle(data: Dictionary) -> Button:
	var button := Button.new()
	button.toggle_mode = true
	button.button_pressed = data.on
	button.focus_mode = Control.FOCUS_NONE
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.text = data.title + (" · %d" % data.price if data.price else "")
	if data.price:
		button.add_theme_color_override("font_color", DEAR if data.dear else NOTE)
	button.pressed.connect(func(): axle_toggled.emit(data.property, data.value))
	_watch(button, data)
	return button

func _card(data: Dictionary) -> Button:
	var button := Button.new()
	button.focus_mode = Control.FOCUS_NONE
	button.custom_minimum_size.y = CARD_HEIGHT
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if data.on:
		for state in ["normal", "hover", "pressed"]:
			button.add_theme_stylebox_override(state, _frame_box())
	button.pressed.connect(func(): picked.emit(data.property, data.value))
	_watch(button, data)
	var row := HBoxContainer.new()
	row.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, 4)
	row.add_theme_constant_override("separation", 8)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	button.add_child(row)
	var icon := PartIcon.new(data.value)
	icon.custom_minimum_size.y = CARD_HEIGHT - 8
	row.add_child(icon)
	var text := VBoxContainer.new()
	text.add_theme_constant_override("separation", -3)
	text.alignment = BoxContainer.ALIGNMENT_CENTER
	text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	text.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(text)
	var top := HBoxContainer.new()
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	text.add_child(top)
	top.add_child(_label(data.title, 15, Color("fff0d9")))
	top.add_child(_label(data.info, 12, FAINT))
	var mark := "стоит" if data.on else (str(data.price) if data.price else "")
	if mark:
		var right := _label(mark, 14, FAINT if data.on else (DEAR if data.dear else NOTE))
		right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		right.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		top.add_child(right)
	if data.note:
		var note := RichTextLabel.new()
		note.bbcode_enabled = true
		note.fit_content = true
		note.scroll_active = false
		note.autowrap_mode = TextServer.AUTOWRAP_OFF
		note.mouse_filter = Control.MOUSE_FILTER_IGNORE
		note.add_theme_font_size_override("normal_font_size", 12)
		note.text = painted(data.note, NOTE if data.foreign else FAINT, 10)
		text.add_child(note)
	return button

func _label(text: String, font_size: int, color: Color) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.size_flags_vertical = Control.SIZE_FILL
	return label

func _watch(button: Button, data: Dictionary) -> void:
	data.button = button
	items.append(data)
	button.mouse_entered.connect(func(): hovered.emit(data))
	button.mouse_exited.connect(func(): hovered.emit({}))

## Цветная строка для RichTextLabel. Стрелки - картинками: во встроенном шрифте их нет, и в браузере вышли бы квадратики.
static func painted(line: String, color: Color, tall: int) -> String:
	for arrow: Array in [["↑", "up"], ["↓", "down"], ["→", "right"]]:
		line = line.replace(arrow[0], "[img height=%d color=#%s]res://ui/arrow_%s.svg[/img]" % [tall, color.to_html(false), arrow[1]])
	return "[color=#%s]%s[/color]" % [color.to_html(false), line]

static func _frame_box() -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = Color("4d3420")
	box.border_color = Color("f2ad52")
	box.set_border_width_all(2)
	box.set_corner_radius_all(4)
	return box
