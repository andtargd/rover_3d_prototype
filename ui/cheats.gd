extends CanvasLayer
## Читы для проверки игры, клавиша F1: жетоны, все детали, ремонт, бессмертие, зомби, дальность колеи, прыжок в посёлок.
## Только в отладочном запуске (из редактора): в выпущенной сборке клавиша молчит.
## Окно ничего не меняет само, всё делает main.gd.

signal money_pressed(amount: int)
signal parts_pressed
signal repair_pressed
signal immortal_toggled(on: bool)
signal zombies_pressed
signal ruts_chosen(keep: int)
signal town_pressed(town: Settlement)
signal closed

const GIFTS := [500, 5000, 50000]
const RUTS := [40, 80, 160, 320] # м, кратно Ruts.CHUNK; дальняя карта следов одного размера, поэтому чем дальше, тем она грубее

var immortal := false        # переживает смену машины: main передаёт его каждой новой
var _money := Label.new()
var _repair := Button.new()
var _zombies := Button.new()
var _towns := HBoxContainer.new()
var _towns_title := Label.new()

func _ready() -> void:
	layer = 4 # поверх карты
	hide()
	var back := ColorRect.new() # заодно не пускает мышь к окнам под ним
	back.color = Color(0, 0, 0, 0.45)
	back.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(back)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.theme = preload("res://ui/theme.tres")
	add_child(center)
	var panel := PanelContainer.new()
	center.add_child(panel)
	var list := VBoxContainer.new()
	list.custom_minimum_size.x = 460
	list.add_theme_constant_override("separation", 10)
	panel.add_child(list)

	var title := Label.new()
	title.text = "Читы"
	title.add_theme_font_size_override("font_size", 22)
	list.add_child(title)
	list.add_child(_money)
	var gifts := HBoxContainer.new()
	list.add_child(gifts)
	for amount: int in GIFTS:
		gifts.add_child(_button(Button.new(), "+%d" % amount, func(): money_pressed.emit(amount)))
	list.add_child(_button(Button.new(), "Открыть все детали", func(): parts_pressed.emit()))
	list.add_child(HSeparator.new())
	list.add_child(_button(_repair, "Починить машину", func(): repair_pressed.emit()))
	var shield := _button(Button.new(), "Бессмертная машина: выключено", func(): pass)
	shield.toggle_mode = true
	shield.toggled.connect(func(on: bool):
		immortal = on
		shield.text = "Бессмертная машина: %s" % ("включено" if on else "выключено")
		immortal_toggled.emit(on))
	list.add_child(shield)
	list.add_child(_button(_zombies, "Убить всех зомби", func(): zombies_pressed.emit()))
	var far_title := Label.new()
	far_title.text = "Колея видна и тянет машину, м вокруг неё:"
	list.add_child(far_title)
	var far := HBoxContainer.new()
	list.add_child(far)
	var one := ButtonGroup.new()
	for keep: int in RUTS:
		var choice := _button(Button.new(), str(keep), func(): ruts_chosen.emit(keep))
		choice.toggle_mode = true
		choice.button_group = one
		choice.set_pressed_no_signal(keep == Ruts.keep)
		far.add_child(choice)
	_towns_title.text = "Перенестись вместе с грузом:"
	list.add_child(_towns_title)
	list.add_child(_towns)
	list.add_child(HSeparator.new())
	list.add_child(_button(Button.new(), "Закрыть (F1)", close))

## towns - куда можно перенестись, driving - идёт заезд: в гараже чинить и убивать некого.
func open(career: Career, towns: Array[Settlement], driving: bool) -> void:
	refresh(career)
	_repair.disabled = not driving
	_zombies.disabled = not driving
	for child in _towns.get_children():
		_towns.remove_child(child)
		child.queue_free()
	_towns.visible = driving and not towns.is_empty()
	_towns_title.visible = _towns.visible
	if _towns.visible:
		for town in towns:
			_towns.add_child(_button(Button.new(), town.title, func(): town_pressed.emit(town)))
	show()

func refresh(career: Career) -> void:
	_money.text = "Жетоны: %d · %s" % [career.money, career.goal()]

func close() -> void:
	hide()
	closed.emit()

func _button(button: Button, text: String, action: Callable) -> Button:
	button.text = text
	button.focus_mode = Control.FOCUS_NONE # пробел и Tab остаются игре
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.custom_minimum_size.y = 34
	button.pressed.connect(action)
	return button
