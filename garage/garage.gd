class_name Garage
extends CanvasLayer
## Гараж: выбор деталей, масса, центр масс, приговор мастера, осмотр машины мышью.
## Любая деталь встаёт на любую раму: гараж не запрещает, а показывает, чем это кончится.
## Машина стоит на старте на обычной физике, поэтому подвеска проседает по-настоящему.

signal changed(build: BuildData)
signal drive_pressed
signal route_chosen(index: int)
signal reset_pressed

const FRAMES: Array[FrameData] = [
	preload("res://data/frames/tuktuk.tres"),
	preload("res://data/frames/jeep.tres"),
	preload("res://data/frames/apc.tres"),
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
	preload("res://data/engines/diesel.tres"),
]
const PLOUGHS: Array[PloughData] = [
	preload("res://data/ploughs/wedge.tres"),
	preload("res://data/ploughs/spikes.tres"),
	preload("res://data/ploughs/scoop.tres"),
]
const PART_SOUNDS := {        # свойство сборки -> звук установки; остальные - garage/part
	"frame": "garage/frame", "engine": "garage/engine", "plough": "garage/plough",
	"front_wheel": "garage/wheel", "middle_wheel": "garage/wheel", "rear_wheel": "garage/wheel",
}
const RESET := "Начать сначала"
const ORBIT_SPEED := 0.008
const ZOOM_RANGE := Vector2(4.0, 11.0)

@onready var _routes: HBoxContainer = %Routes
@onready var _presets: HBoxContainer = %Presets
@onready var _rows: GridContainer = %Rows
@onready var _note: Label = %Note
@onready var _stats: Label = %Stats
@onready var _verdict: Label = %Verdict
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
var _buttons: Array = [] # [кнопка, свойство, значение, надпись, надпись с ценой, подсказка]; у осей значение - бит
var _row_nodes := {}      # свойство -> [подпись, строка]
var _angle := Vector2(-2.5, 0.35) # поворот вокруг машины и высота, рад
var _distance := 6.5

func _ready() -> void:
	# Третьим идёт начало надписи некупленной детали: цена встаёт на место массы.
	_add_row("Рама", "frame", FRAMES.map(func(f): return ["%s\n%d ящ." % [f.title, f.capacity()], f, f.title + "\n%d жет."]))
	for axle in [["Передние", "front_wheel"], ["Средние", "middle_wheel"], ["Задние", "rear_wheel"]]:
		_add_row(axle[0], axle[1], WHEELS.map(func(w): return [w.title, w, w.title + " · %d"]))
	for row in [["Ведущие", "drive"], ["Рулевые", "steering"]]:
		_add_row(row[0], row[1], [["Перед", BuildData.Axle.FRONT, "Перед · %d"], ["Середина", BuildData.Axle.MIDDLE, "Серед. · %d"], ["Зад", BuildData.Axle.REAR, "Зад · %d"]])
	_add_row("Мотор", "engine", ENGINES.map(func(e): return ["%s\n%d кг" % [e.title, e.mass], e, e.title + "\n%d жет."]))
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

## Сделать ось ведущей (рулевой) или обычной. Последнюю отключить нельзя: без неё машина не поедет.
func toggle_axle(property: String, axle: int) -> void:
	if build.axles_of(property) == axle:
		Sound.play("garage/denied")
		_apply()
		return
	set_option(property, build.axles_of(property) ^ axle)

## Сменить деталь. На новую раму переезжает всё, что стояло на старой.
func _put(target: BuildData, property: String, value: Variant) -> void:
	if property == "frame":
		target.move_to(value)
	else:
		target.set(property, value)

## Сборка, которая получится, если нажать кнопку.
func _trial(item: Array) -> BuildData:
	var trial: BuildData = build.duplicate()
	var value: Variant = item[2]
	if _is_axle(item[1]):
		value = build.axles_of(item[1]) ^ value
		if value == 0:
			return trial
	_put(trial, item[1], value)
	return trial

func _is_axle(property: String) -> bool:
	return property in ["drive", "steering"]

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
	for item in _buttons:
		var on: bool = build.axles_of(item[1]) & item[2] != 0 if _is_axle(item[1]) else _equal(build.get(item[1]), item[2])
		item[0].set_pressed_no_signal(on)
		if _is_axle(item[1]):
			item[0].visible = item[2] & build.frame.axle_mask() != 0
	for node in _row_nodes["middle_wheel"]:
		node.visible = build.has_middle()
	_verdict.text = "Мастер: " + Master.new(Blueprint.new(build), _boxes()).verdict()
	if career:
		career.keep(build)
	else:
		BuildStore.save_build(build)
	_show_prices()
	changed.emit(build)

## Сколько ящиков учитывает мастер: взятые в посёлке, иначе четыре.
func _boxes() -> int:
	return aboard if aboard else Vehicle.RACE_BOXES

## Подсказка: что за деталь, как она встанет и что изменится в машине. Считается, когда курсор навели на кнопку.
func _hint(item: Array) -> String:
	var on: bool = item[0].button_pressed
	var now := Master.new(Blueprint.new(build), _boxes())
	var lines: Array[String] = []
	if item[5]:
		lines.append(item[5])
	if on and _is_axle(item[1]) and build.axles_of(item[1]) == item[2]:
		lines.append("Последняя %s ось: сначала включи другую" % ("ведущая" if item[1] == "drive" else "рулевая"))
	elif not on or _is_axle(item[1]):
		var next := Master.new(Blueprint.new(_trial(item)), _boxes())
		lines.append_array(next.fitting(item[1]))
		lines.append_array(next.changes(now))
	elif item[1] != "frame":
		lines.append_array(now.fitting(item[1]))
	return "\n".join(lines) if lines else "Уже стоит"

## Можно ли ехать: всё куплено и взятый груз помещается.
func can_drive() -> bool:
	return not career or (career.cost(build) == 0 and aboard <= build.capacity())

func _show_prices() -> void:
	%MoneyRow.visible = career != null
	_reset.text = RESET
	for item in _buttons:
		var price := 0
		if career and not _is_axle(item[1]):
			price = career.price(item[1], item[2])
		elif career and not item[2] & build.frame.own(item[1]):
			price = career.price(item[1], Career.EXTRA)
		item[0].text = item[4] % price if price else item[3]
		if price:
			item[0].add_theme_color_override("font_color", Color("ffcc66") if price <= career.money else Color("b58a5c"))
		else:
			item[0].remove_theme_color_override("font_color")
	var cost := career.cost(build) if career else 0
	_revert.visible = cost > 0
	_drive.text = "Ехать"
	_drive.disabled = false
	_note.hide()
	if not career:
		return
	_money.text = "Жетоны: %d\n%s" % [career.money, career.goal()]
	if cost > 0:
		var part := career.next_part(build)
		_drive.disabled = part[2] > career.money
		_drive.text = "%s: не хватает %d" % [_capital(part[3]), part[2] - career.money] if _drive.disabled else "Купить: %s, %d" % [part[3], part[2]]
		_note.text = "Чтобы поехать, нужны: " + ", ".join(career.missing(build).map(func(i): return "%s %d" % [Career.UPGRADES[i][3], Career.UPGRADES[i][2]]))
		_note.show()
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
	_stats.text = "%s, %s %d кг, мотор %d кВт\nВ доставке до %d ящиков\nЦентр масс: %.2f м над землёй, %s\nШирина %.2f м, длина %.2f м, просвет %.2f м" % [
		build.frame.title if build.title == "Своя сборка" else build.title, load_text, roundi(_vehicle.total_mass()), roundi(build.engine.power / 1000.0), build.capacity(),
		_vehicle.rest_height(center), _along(center.z), _vehicle.full_width(), _vehicle.plan.reach + _vehicle.plan.back, _vehicle.plan.clearance()]
	_stats.text = _stats.text.replace(".", ",")

	# Шар в центре масс и отвес до земли видны сквозь машину.
	_marker.visible = true
	_marker.global_position = _vehicle.to_global(center)
	var drop := _vehicle.rest_height(center)
	_marker_line.scale.y = drop
	_marker_line.position.y = -drop / 2.0

	var pivot := _vehicle.global_position + Vector3.UP * 0.4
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
		button.pressed.connect((toggle_axle if _is_axle(property) else set_option).bind(property, option[1]))
		var hint := ""
		if option[1] is PloughData:
			hint = option[1].note
		elif option[1] is WheelData:
			hint = ("Радиус %.2f м, %d кг" % [option[1].radius, option[1].mass]).replace(".", ",")
			button.add_theme_font_size_override("font_size", 14)
		elif option[1] is EngineData:
			hint = "%d кВт, тяга %d Н" % [roundi(option[1].power / 1000.0), option[1].max_force]
		row.add_child(button)
		var item := [button, property, option[1], option[0], option[2] if option.size() > 2 else "", hint]
		_buttons.append(item)
		button.tooltip_text = " " # пустую подсказку Godot не показывает вовсе
		button.mouse_entered.connect(func(): button.tooltip_text = _hint(item))

func _capital(text: String) -> String:
	return text.left(1).to_upper() + text.substr(1)

func _button(text: String) -> Button:
	var button := Button.new()
	button.text = text
	button.toggle_mode = true
	button.focus_mode = Control.FOCUS_NONE # стрелки, пробел и Tab остаются игре
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return button
