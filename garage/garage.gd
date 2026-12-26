class_name Garage
extends CanvasLayer
## Гараж: выбор деталей, масса, центр масс, осмотр машины мышью.
## Машина стоит на старте на обычной физике, поэтому подвеска проседает по-настоящему.

signal changed(build: BuildData)
signal drive_pressed
signal route_chosen(index: int)
signal reset_pressed

const FRAMES: Array[FrameData] = [
	preload("res://data/frames/short.tres"),
	preload("res://data/frames/wide_light.tres"),
	preload("res://data/frames/long_heavy.tres"),
]
const WHEELS: Array[WheelData] = [
	preload("res://data/wheels/moto.tres"),
	preload("res://data/wheels/car.tres"),
	preload("res://data/wheels/jeep.tres"),
]
const ENGINES: Array[EngineData] = [
	preload("res://data/engines/moto.tres"),
	preload("res://data/engines/car.tres"),
	preload("res://data/engines/jeep.tres"),
]
const LAYOUTS: Array[LayoutData] = [
	preload("res://data/layouts/flat.tres"),
	preload("res://data/layouts/cube.tres"),
	preload("res://data/layouts/high.tres"),
	preload("res://data/layouts/split.tres"),
]
const PLOUGHS: Array[PloughData] = [
	preload("res://data/ploughs/wedge.tres"),
	preload("res://data/ploughs/spikes.tres"),
	preload("res://data/ploughs/scoop.tres"),
]
const PART_SOUNDS := {        # свойство сборки -> звук установки; остальные - garage/part
	"frame": "garage/frame", "engine": "garage/engine", "plough": "garage/plough",
	"wheel_count": "garage/wheel", "front_wheel": "garage/wheel", "middle_wheel": "garage/wheel", "rear_wheel": "garage/wheel",
}
const RESET := "Начать сначала"
const ORBIT_SPEED := 0.008
const ZOOM_RANGE := Vector2(4.0, 10.0)

@onready var _routes: HBoxContainer = %Routes
@onready var _presets: HBoxContainer = %Presets
@onready var _rows: GridContainer = %Rows
@onready var _note: Label = %Note
@onready var _stats: Label = %Stats
@onready var _money: Label = %Money
@onready var _drive: Button = %Drive
@onready var _revert: Button = %Revert
@onready var _reset: Button = %Reset
@onready var _camera: Camera3D = %OrbitCamera
@onready var _marker: Node3D = %CenterMarker
@onready var _marker_line: MeshInstance3D = %CenterLine

var build: BuildData
var career: Career           # карта доставки: детали покупаются; на других картах пусто
var aboard := 0              # ящиков взято в посёлке, должны влезть в кузов
var _vehicle: Vehicle
var _preset_builds: Array[BuildData] = []
var _buttons: Array = [] # [кнопка, свойство, значение, надпись, надпись с ценой]
var _row_nodes := {}      # свойство -> [подпись, строка]
var _angle := Vector2(-2.5, 0.35) # поворот вокруг машины и высота, рад
var _distance := 6.0

func _ready() -> void:
	# Третьим идёт начало надписи некупленной детали: цена встаёт на место массы.
	_add_row("Рама", "frame", FRAMES.map(func(f): return ["%s\n%d кг" % [_short(f.title), f.mass], f, _short(f.title) + "\n%d жет."]))
	_add_row("Колёса", "wheel_count", [["3", 3], ["4", 4, "4 · %d жет."], ["6", 6, "6 · %d жет."]])
	for axle in [["Передние", "front_wheel"], ["Средние", "middle_wheel"], ["Задние", "rear_wheel"]]:
		_add_row(axle[0], axle[1], WHEELS.map(func(w): return [w.title, w, w.title + " · %d"]))
	_add_row("Ведущие", "drive", [["Перед", BuildData.Axles.FRONT], ["Зад", BuildData.Axles.REAR],
		["Все\n+%d кг" % BuildData.AWD_MASS, BuildData.Axles.ALL, "Все\n%d жет."]])
	_add_row("Рулевые", "steering", [["Перед", BuildData.Steering.FRONT], ["Перед и зад", BuildData.Steering.FRONT_AND_REAR, "Все · %d жет."]])
	_add_row("Мотор", "engine", ENGINES.map(func(e): return ["%s\n%d кг" % [e.title, e.mass], e, e.title + "\n%d жет."]))
	_add_row("Укладка", "layout", LAYOUTS.map(func(l): return [l.title, l, l.title + "\n%d жет."]))
	_add_row("Место груза", "cargo_place", [["Спереди", BuildData.CargoPlace.FRONT], ["В центре", BuildData.CargoPlace.CENTER],
		["Сзади", BuildData.CargoPlace.REAR]])
	_add_row("Навеска", "plough", [["Нет", null]] + PLOUGHS.map(func(p): return ["%s\n%d кг" % [p.title, p.mass], p, p.title + "\n%d жет."]))
	_drive.pressed.connect(_on_drive)
	_revert.pressed.connect(func():
		Sound.play("ui/back")
		choose(career.build))
	_reset.pressed.connect(_on_reset)

## Кнопки выбора маршрута.
func set_routes(titles: Array, current: int) -> void:
	if _routes.get_child_count() == 0:
		for i in titles.size():
			var button := _button(titles[i])
			button.add_theme_font_size_override("font_size", 13) # шесть карт в ряд
			button.pressed.connect(func(): route_chosen.emit(i))
			_routes.add_child(button)
	for i in titles.size():
		(_routes.get_child(i) as Button).set_pressed_no_signal(i == current)

func open(start_build: BuildData, presets: Array[BuildData]) -> void:
	if _preset_builds.is_empty():
		_preset_builds = presets
		for i in presets.size():
			var button := _button("%d  %s" % [i + 1, presets[i].title])
			button.pressed.connect(choose_preset.bind(presets[i]))
			_presets.add_child(button)
	show()
	_camera.current = true
	choose(start_build)

func close() -> void:
	hide()
	_marker.hide()

## Взять сборку целиком. Правки идут в копию, готовые сборки не портятся.
func choose(source: BuildData) -> void:
	build = source.duplicate()
	_apply()

## Готовая сборка с той навеской, что уже стоит.
func choose_preset(source: BuildData) -> void:
	choose(source.with_plough(build.plough))

func set_option(property: String, value: Variant) -> void:
	if not _equal(build.get(property), value):
		Sound.play(PART_SOUNDS.get(property, "garage/part"))
	_put(build, property, value)
	_apply()

## Сменить деталь. Новая рама или шесть колёс могут не принять среднюю ось: тогда на ней самое большое из влезающих колёс.
func _put(target: BuildData, property: String, value: Variant) -> void:
	target.set(property, value)
	if property not in ["wheel_count", "frame"]:
		return
	for i in range(WHEELS.size() - 1, -1, -1):
		if target.problem().is_empty():
			return
		if not career or career.price("wheel", WHEELS[i]) == 0:
			target.middle_wheel = WHEELS[i]

func show_vehicle(vehicle: Vehicle) -> void:
	_vehicle = vehicle

func _apply() -> void:
	build.title = "Своя сборка"
	build.character = "собрана в гараже"
	for i in _preset_builds.size():
		var same := build.same_as(_preset_builds[i])
		(_presets.get_child(i) as Button).set_pressed_no_signal(same)
		if same:
			build.title = _preset_builds[i].title
			build.character = _preset_builds[i].character
	_note.text = ""
	_note.hide()
	for item in _buttons:
		var trial: BuildData = build.duplicate()
		_put(trial, item[1], item[2])
		var problem := trial.problem()
		item[0].disabled = not problem.is_empty() or (item[1] == "cargo_place" and not build.layout.movable)
		item[0].set_pressed_no_signal(_equal(build.get(item[1]), item[2]))
		if problem:
			_note.text = problem
			_note.show()
	for node in _row_nodes["middle_wheel"]:
		node.visible = build.wheel_count == 6
	if career:
		career.keep(build)
	else:
		BuildStore.save_build(build)
	_show_prices()
	changed.emit(build)

## Можно ли ехать: всё куплено и взятый груз помещается.
func can_drive() -> bool:
	return not career or (career.cost(build) == 0 and aboard <= build.capacity())

func _show_prices() -> void:
	%MoneyRow.visible = career != null
	_reset.text = RESET
	for item in _buttons:
		var price := career.price(item[1], item[2]) if career else 0
		item[0].text = item[4] % price if price else item[3]
		if item[1] == "layout" and not price:
			item[0].text += "\n%d ящ." % item[2].capacity(build.frame)
		if price:
			item[0].add_theme_color_override("font_color", Color("ffcc66") if price <= career.money else Color("b58a5c"))
		else:
			item[0].remove_theme_color_override("font_color")
	var cost := career.cost(build) if career else 0
	_revert.visible = cost > 0
	_drive.text = "Ехать"
	_drive.disabled = false
	if not career:
		return
	_money.text = "Жетоны: %d\n%s" % [career.money, career.goal()]
	if cost > 0:
		_drive.disabled = cost > career.money
		_drive.text = "Не хватает %d" % (cost - career.money) if _drive.disabled else "Купить за %d" % cost
	elif aboard > build.capacity():
		_drive.disabled = true
		_drive.text = "Груз не влезет: %d ящ." % aboard

func _on_drive() -> void:
	if career and career.cost(build) > 0:
		career.buy(build)
		Sound.play("garage/buy")
		_apply()
	else:
		drive_pressed.emit()

## Второе нажатие подряд стирает прогресс.
func _on_reset() -> void:
	if _reset.text == RESET:
		_reset.text = "Стереть всё?"
		Sound.play("ui/warning")
		return
	Sound.play("garage/reset")
	reset_pressed.emit()

func _equal(a: Variant, b: Variant) -> bool:
	return typeof(a) == typeof(b) and a == b

func _process(_delta: float) -> void:
	if not visible or not is_instance_valid(_vehicle):
		return
	var center := _vehicle.loaded_center()
	var load_text := "с грузом" if _vehicle.cargo.count() > 0 else "без груза"
	_stats.text = "%s, %s %d кг, мотор %d кВт\nВ доставке до %d ящиков\nЦентр масс: %.2f м над землёй, %s\nШирина по колёсам: %.2f м" % [
		build.title, load_text, roundi(_vehicle.total_mass()), roundi(build.engine.power / 1000.0), build.capacity(), _vehicle.rest_height(center.y), _along(center.z), _vehicle.full_width()]
	_stats.text = _stats.text.replace(".", ",")

	# Шар в центре масс и отвес до земли видны сквозь машину.
	_marker.visible = true
	_marker.global_position = _vehicle.to_global(center)
	var drop := _vehicle.rest_height(center.y)
	_marker_line.scale.y = drop
	_marker_line.position.y = -drop / 2.0

	var pivot := _vehicle.global_position + Vector3.UP * 0.2
	var flat := cos(_angle.y) * _distance
	_camera.look_at_from_position(pivot + Vector3(sin(_angle.x) * flat, sin(_angle.y) * _distance, cos(_angle.x) * flat), pivot)

func _along(z: float) -> String:
	var cm := roundi(absf(z) * 100.0)
	return "посередине" if cm < 2 else "%d см %s середины" % [cm, "позади" if z > 0.0 else "впереди"]

func _unhandled_input(event: InputEvent) -> void:
	if not visible:
		return
	if event is InputEventMouseMotion and event.button_mask & (MOUSE_BUTTON_MASK_LEFT | MOUSE_BUTTON_MASK_RIGHT):
		_angle.x = wrapf(_angle.x - event.relative.x * ORBIT_SPEED, -PI, PI)
		_angle.y = clampf(_angle.y + event.relative.y * ORBIT_SPEED, 0.05, 1.45)
	elif event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP:
			_distance = maxf(_distance - 0.4, ZOOM_RANGE.x)
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_distance = minf(_distance + 0.4, ZOOM_RANGE.y)

func _add_row(title: String, property: String, options: Array) -> void:
	var label := Label.new()
	label.text = title
	_rows.add_child(label)
	var row := HBoxContainer.new()
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_rows.add_child(row)
	_row_nodes[property] = [label, row]
	for option in options:
		var button := _button(option[0])
		button.pressed.connect(set_option.bind(property, option[1]))
		if option[1] is PloughData or option[1] is LayoutData:
			button.tooltip_text = option[1].note
		elif option[1] is WheelData:
			button.tooltip_text = ("Радиус %.2f м, %d кг" % [option[1].radius, option[1].mass]).replace(".", ",")
			button.add_theme_font_size_override("font_size", 14)
		elif option[1] is EngineData:
			button.tooltip_text = "%d кВт, тяга %d Н" % [roundi(option[1].power / 1000.0), option[1].max_force]
		row.add_child(button)
		_buttons.append([button, property, option[1], option[0], option[2] if option.size() > 2 else ""])

## «Широкая облегчённая» -> «Широкая».
func _short(title: String) -> String:
	return title.get_slice(" ", 0)

func _button(text: String) -> Button:
	var button := Button.new()
	button.text = text
	button.toggle_mode = true
	button.focus_mode = Control.FOCUS_NONE # стрелки, пробел и Tab остаются игре
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return button
