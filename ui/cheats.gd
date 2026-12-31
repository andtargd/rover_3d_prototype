extends CanvasLayer
## Читы для проверки игры, клавиша F1 или Ё: жетоны, все детали, ремонт, бессмертие, зомби, дальность колеи, крюк-кошка и её тяга, прыжок в посёлок.
## Работает в отладочном запуске (из редактора) и в браузере. В выпущенной сборке для компьютера клавиша молчит.
## Окно ничего не меняет само, всё делает main.gd.

signal money_pressed(amount: int)
signal parts_pressed
signal repair_pressed
signal immortal_toggled(on: bool)
signal zombies_pressed
signal ruts_chosen(keep: int)
signal hook_toggled(on: bool)
signal winch_changed(force: float, speed: float)
signal town_pressed(town: Settlement)
signal closed

const GIFTS := [500, 5000, 50000]
const RUTS := [40, 80, 160, 320] # м, кратно Ruts.CHUNK; дальняя карта следов одного размера, поэтому чем дальше, тем она грубее

const FORCES := Vector2(0.1, 3.0) # тяга лебёдки, в весах машины с грузом
const SPEEDS := Vector2(1.0, 15.0) # м/с

var immortal := false        # переживает смену машины: main передаёт его каждой новой
var _money := Label.new()
var _repair := Button.new()
var _zombies := Button.new()
var _towns := HBoxContainer.new()
var _towns_title := Label.new()
var _hook := Button.new()
var _winch := VBoxContainer.new() # ползунки: видны, только когда крюк включён
var _force := HSlider.new()
var _force_title := Label.new()
var _speed := HSlider.new()
var _speed_title := Label.new()
var _usual := Button.new()
var _usual_winch := Vector2.ZERO # сила и скорость, с которыми крюк сделан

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
	list.add_child(HSeparator.new())
	var hook_row := HBoxContainer.new()
	list.add_child(hook_row)
	hook_row.add_child(_button(_hook, "", func(): pass))
	_hook.toggle_mode = true
	_hook.toggled.connect(func(on: bool):
		_name_winch()
		hook_toggled.emit(on))
	list.add_child(_winch)
	_add_slider(_winch, _force, _force_title, FORCES, 0.05)
	_add_slider(_winch, _speed, _speed_title, SPEEDS, 0.5)
	hook_row.add_child(_button(_usual, "Обычная тяга", func():
		_force.value = _usual_winch.x
		_speed.value = _usual_winch.y))
	list.add_child(HSeparator.new())
	_towns_title.text = "Перенестись вместе с грузом:"
	list.add_child(_towns_title)
	list.add_child(_towns)
	list.add_child(HSeparator.new())
	list.add_child(_button(Button.new(), "Закрыть (F1 или Ё)", close))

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

## Показать, включён ли крюк, и поставить ползунки так, как он тянет сейчас.
func show_winch(grapple: Node3D) -> void:
	_hook.set_pressed_no_signal(grapple.enabled)
	_usual_winch = Vector2(grapple.WINCH_FORCE, grapple.WINCH_SPEED)
	_force.set_value_no_signal(grapple.winch_force)
	_speed.set_value_no_signal(grapple.winch_speed)
	_name_winch()

func _name_winch() -> void:
	_hook.text = "Крюк-кошка: %s" % ("включена" if _hook.button_pressed else "выключена")
	_winch.visible = _hook.button_pressed
	_usual.visible = _hook.button_pressed
	_force_title.text = ("Сила крюка: %.2f веса машины" % _force.value).replace(".", ",")
	_speed_title.text = ("Скорость крюка: до %.1f м/с" % _speed.value).replace(".", ",")
	_usual.disabled = Vector2(_force.value, _speed.value).is_equal_approx(_usual_winch)

func _add_slider(list: VBoxContainer, slider: HSlider, title: Label, limits: Vector2, step: float) -> void:
	var row := HBoxContainer.new() # в одну строку: окно и так почти во всю высоту экрана
	list.add_child(row)
	title.custom_minimum_size.x = 250
	row.add_child(title)
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	slider.min_value = limits.x
	slider.max_value = limits.y
	slider.step = step
	slider.focus_mode = Control.FOCUS_NONE
	slider.value_changed.connect(func(_value: float):
		_name_winch()
		winch_changed.emit(_force.value, _speed.value))
	row.add_child(slider)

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
