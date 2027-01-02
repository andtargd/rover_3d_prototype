class_name Garage
extends CanvasLayer
## Гараж-свалка: сверху силуэты рам, посередине машина, справа полка с деталями для выбранного места или сборки.
## Любая деталь встаёт на любую раму: гараж не запрещает, а показывает, чем это кончится.
## Собранная машина стоит на обычной физике, поэтому подвеска проседает по-настоящему. Новая рама - голая, на козлах.

signal changed(build: BuildData)
signal drive_pressed
signal route_chosen(index: int)
signal reset_pressed

const VEHICLE := preload("res://vehicle/vehicle.tscn")
const FRAMES: Array[FrameData] = [
	preload("res://data/frames/tuktuk.tres"),
	preload("res://data/frames/kei.tres"),
	preload("res://data/frames/sedan.tres"),
	preload("res://data/frames/muscle.tres"),
	preload("res://data/frames/jeep.tres"),
	preload("res://data/frames/buggy.tres"),
	preload("res://data/frames/pickup.tres"),
	preload("res://data/frames/bus.tres"),
	preload("res://data/frames/apc.tres"),
]
const BAYS: Array[BayData] = [
	preload("res://data/bays/tuktuk.tres"),
	preload("res://data/bays/kei.tres"),
	preload("res://data/bays/sedan.tres"),
	preload("res://data/bays/muscle.tres"),
	preload("res://data/bays/jeep.tres"),
	preload("res://data/bays/buggy.tres"),
	preload("res://data/bays/pickup.tres"),
	preload("res://data/bays/bus.tres"),
	preload("res://data/bays/apc.tres"),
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
const ZOOM_RANGE := Vector2(4.0, 13.0)
const CLICK := 6.0           # пикселей: мышь сдвинулась меньше - это нажатие, а не поворот
const PANEL := 380.0         # ширина полки
const VIEW_DROP := 34.0      # пикселей: на столько машина ниже середины экрана из-за силуэтов
const BETTER := Color("9bd66f")
const WORSE := Color("ff8f66")
const PLAIN := Color("fff0d9")

@onready var _routes: HBoxContainer = %Routes
@onready var _strip: FrameStrip = %Frames
@onready var _places: Places = %Places
@onready var _panel: Control = %Panel
@onready var _side: VBoxContainer = %Side
@onready var _preview: PanelContainer = %Preview
@onready var _changes: RichTextLabel = %Changes
@onready var _note: Label = %Note
@onready var _stats: Label = %Stats
@onready var _verdict: Label = %Verdict
@onready var _money: Label = %Money
@onready var _drive: Button = %Drive
@onready var _revert: Button = %Revert
@onready var _fit: Button = %Fit
@onready var _reset: Button = %Reset
@onready var _camera: Camera3D = %OrbitCamera
@onready var _marker: Node3D = %CenterMarker
@onready var _marker_line: MeshInstance3D = %CenterLine

var build: BuildData
var career: Career           # карта доставки: детали покупаются; на других картах пусто
var tows := false            # на этой карте есть телеги: мастер говорит, какой подъём машина с ними возьмёт
var aboard := 0              # ящиков взято в посёлке, должны влезть в кузов
var shelf := Shelf.new()     # полка открытого места
var saved := SavedBuilds.new()
var _yard := Yard.new()
var _vehicle: Vehicle
var _preset_builds: Array[BuildData] = []
var _donor: BuildData        # последняя собранная машина: с неё детали переезжают на голую раму
var _as_is := true           # сборку взяли целиком и ещё не трогали: машину, собранную на этой раме раньше, она не вытесняет
var _place := ""             # открытое место
var _installed := ""         # куда только что поставили деталь: оттуда летят искры
var _angle := Vector2(-2.5, 0.35) # поворот камеры относительно машины и высота, рад
var _distance := 6.5
var _length := 0.0
var _top_speed := ""         # строка о максимальной скорости: считается один раз на сборку
var _dragged := 0.0          # сколько пикселей мышь прошла с нажатой кнопкой

func _ready() -> void:
	add_child(_yard)
	_yard.hide()
	_strip.setup(FRAMES)
	_strip.picked.connect(pick_frame)
	_places.chosen.connect(open_place)
	for box: Control in [shelf, saved]:
		box.size_flags_vertical = Control.SIZE_EXPAND_FILL
		_side.add_child(box)
		_side.move_child(box, 0)
	shelf.hide()
	shelf.picked.connect(set_option)
	shelf.axle_toggled.connect(toggle_axle)
	shelf.hovered.connect(_show_changes)
	shelf.closed.connect(open_place.bind(""))
	saved.save_pressed.connect(save_as)
	saved.own_pressed.connect(choose)
	saved.erase_pressed.connect(erase)
	saved.preset_pressed.connect(func(i): choose_preset(_preset_builds[i]))
	_drive.pressed.connect(_on_drive)
	_fit.pressed.connect(fit_out)
	_revert.pressed.connect(func():
		Sound.play("ui/back")
		choose(career.build))
	_reset.pressed.connect(_on_reset)

## Кнопки выбора маршрута.
func set_routes(titles: Array, current: int) -> void:
	if _routes.get_child_count() == 0:
		for i in titles.size():
			var button := Button.new()
			button.text = titles[i]
			button.toggle_mode = true
			button.focus_mode = Control.FOCUS_NONE # стрелки, пробел и Tab остаются игре
			button.add_theme_font_size_override("font_size", 13)
			button.pressed.connect(func(): route_chosen.emit(i))
			_routes.add_child(button)
	for i in titles.size():
		(_routes.get_child(i) as Button).set_pressed_no_signal(i == current)

func open(start_build: BuildData, presets: Array[BuildData]) -> void:
	if _preset_builds.is_empty():
		_preset_builds = presets
		saved.set_presets(presets)
	show()
	_yard.show()
	_camera.current = true
	choose(start_build)

func close() -> void:
	hide()
	_yard.hide()
	_marker.hide()

## Жетоны или детали прибавились не здесь: показать новые цены.
func refresh() -> void:
	_apply()

## Взять сборку целиком. Правки идут в копию, готовые сборки не портятся.
func choose(source: BuildData) -> void:
	build = source.duplicate()
	_as_is = true
	_apply()

## Готовая сборка с той навеской, что уже стоит.
func choose_preset(source: BuildData) -> void:
	choose(source.with_plough(build.plough))

## Выкатить раму: та, на которой уже собирали, возвращается прежней машиной, новая стоит на козлах голой.
func pick_frame(frame: FrameData) -> void:
	if frame == build.frame:
		return
	Sound.play(PART_SOUNDS["frame"])
	_installed = "frame"
	var before := _book().of(frame)
	choose(before if before else BuildData.bare(frame))

## Поставить на голую раму детали, снятые с прошлой машины.
func fit_out() -> void:
	if build.is_whole() or not _donor:
		return
	Sound.play("garage/wheel")
	Sound.play("garage/engine")
	_installed = "engine"
	build.fill_from(_donor)
	_as_is = false
	_apply()

func set_option(property: String, value: Variant) -> void:
	if not _equal(_current(property), value):
		Sound.play(PART_SOUNDS.get(property, "garage/part"))
		_installed = property
	_put(build, property, value)
	_as_is = false
	_apply()

## Сделать ось ведущей (рулевой) или обычной. Последнюю отключить нельзя: без неё машина не поедет.
func toggle_axle(property: String, axle: int) -> void:
	if build.axles_of(property) == axle:
		Sound.play("garage/denied")
		_apply()
		return
	set_option(property, build.axles_of(property) ^ axle)

## Открыть полку этого места; пустая строка - вернуться к сборкам.
func open_place(slot: String) -> void:
	_place = slot
	_places.selected = slot
	shelf.visible = slot != ""
	saved.visible = slot == ""
	_show_changes({})
	_fill_shelf()

## Места на машине, к которым есть полки. Среднее есть и там, где третью ось ещё только можно поставить.
func places() -> Array:
	var middle: Array = ["middle_wheel"] if build.has_middle() or build.frame.spare_axle else []
	return ["front_wheel"] + middle + ["rear_wheel", "engine", "bay", "plough"]

## Запомнить машину под именем.
func save_as(title: String) -> void:
	if not build.is_whole() or not BuildStore.book().put(title, build):
		Sound.play("garage/denied")
		return
	Sound.play("garage/part")
	_apply()
	_write_free()

func erase(own: BuildData) -> void:
	Sound.play("ui/back")
	BuildStore.book().named.erase(own)
	_apply()
	_write_free()

## Своё имя хранится вместе со сборкой свободных карт, а в доставке та сейчас не на экране: её не трогаем.
func _write_free() -> void:
	if career:
		BuildStore.save_build(BuildStore.load_build(_preset_builds[0]))

## Машины по рамам: в доставке - из купленных деталей.
func _book() -> BuildBook:
	return career.book if career else BuildStore.book()

## Сменить деталь. На новую раму переезжает всё, что стояло на старой.
func _put(target: BuildData, property: String, value: Variant) -> void:
	if property == "frame":
		target.move_to(value)
	elif property == "middle_wheel" and target.frame.spare_axle: # вместе с колёсами ставится сама ось
		if value:
			target.middle_wheel = value
		target.set_third_axle(value != null)
	else:
		target.set(property, value)

## Сборка, которая получится, если нажать кнопку.
func _trial(property: String, value: Variant) -> BuildData:
	var trial: BuildData = build.duplicate()
	if _is_axle(property):
		value = build.axles_of(property) ^ value
		if value == 0:
			return trial
	_put(trial, property, value)
	return trial

## Что сейчас стоит. Средних колёс нет, пока нет третьей оси.
func _current(property: String) -> Variant:
	return null if property == "middle_wheel" and not build.has_middle() else build.get(property)

func _is_axle(property: String) -> bool:
	return property in ["drive", "steering"]

func show_vehicle(vehicle: Vehicle) -> void:
	var length := vehicle.plan.reach + vehicle.plan.back
	if length != _length: # длинную машину видно целиком
		_distance = clampf(4.4 + length * 0.95, ZOOM_RANGE.x, ZOOM_RANGE.y)
	_length = length
	_vehicle = vehicle
	if not visible:
		return
	_strip.shoot(_preset_builds, vehicle.track)
	_yard.arrange(vehicle)
	_places.setup(vehicle, build)
	_places.caption(_captions())
	if _place and _place not in places(): # у этой рамы такого места нет
		open_place("")
	if _installed:
		_spark(_installed)
	_installed = ""

func _spark(property: String) -> void:
	var spots := _places.centers(property)
	if property == "drive" or property == "steering":
		spots = _places.centers(_place)
	if property == "frame" or spots.is_empty():
		spots = [Vector3.ZERO]
	# Искры видны с той стороны, откуда смотрит камера.
	spots.sort_custom(func(a, b): return _camera.global_position.distance_to(_vehicle.to_global(a)) < _camera.global_position.distance_to(_vehicle.to_global(b)))
	_yard.spark(_vehicle.to_global(spots[0]))

## Подписи мест: что где стоит.
func _captions() -> Dictionary:
	var list := {}
	for slot: String in places():
		var part: Resource = _current(slot)
		if slot.ends_with("_wheel"):
			var axle: int = {"front_wheel": 1, "middle_wheel": 2, "rear_wheel": 4}[slot]
			var marks := ""
			if part:
				marks = (", ведёт" if build.axles_of("drive") & axle else "") + (", рулит" if build.axles_of("steering") & axle else "")
			list[slot] = (str(part.title) if part else ("Третья ось" if _places.need(slot) == Places.Need.SPARE else "Нужны колёса")) + marks
		elif slot == "engine":
			list[slot] = "Мотор: %s" % part.title.to_lower() if part and part.title != "V8" else ("Мотор: V8" if part else "Нужен мотор")
		elif slot == "bay":
			list[slot] = "Отсек: %d ящ." % part.capacity()
		else:
			list[slot] = str(part.title) if part else "Навеска"
	return list

func _apply() -> void:
	build.title = "Своя сборка"
	build.character = "собрана в гараже"
	for known: BuildData in BuildStore.book().named + _preset_builds:
		if build.same_as(known):
			build.title = known.title
			build.character = known.character
	if build.is_whole():
		_donor = build.duplicate()
		var master := Master.new(Blueprint.new(build), _boxes())
		_verdict.text = "Мастер: " + master.verdict() + (" %s." % master.towing() if tows else "")
		_top_speed = "Максимальная скорость %d км/ч с %d %s" % [roundi(master.top_speed()), master.boxes,
			"ящиком" if master.boxes % 10 == 1 and master.boxes % 100 != 11 else "ящиками"]
		if not career or career.cost(build) == 0:
			if not _as_is or not _book().of(build.frame):
				_book().remember(build)
	else:
		_verdict.text = "Мастер: Голая рама на козлах. Поставь то, что обведено пунктиром."
	if career:
		career.keep(build)
	else:
		BuildStore.save_build(build)
	_show_prices()
	changed.emit(build) # main ставит новую машину и зовёт show_vehicle
	saved.refresh(build, _preset_builds, BuildStore.book())
	_show_changes({})
	_fill_shelf()

## Сколько ящиков учитывает мастер: взятые в посёлке, иначе четыре.
func _boxes() -> int:
	return aboard if aboard else Vehicle.RACE_BOXES

# Полка

func _fill_shelf() -> void:
	if not _place:
		return
	var options: Array = []
	var toggles: Array = []
	match _place:
		"engine": options = ENGINES
		"bay": options = BAYS
		"plough": options = [null] + PLOUGHS
		_:
			options = ([null] if _place == "middle_wheel" and build.frame.spare_axle else []) + WHEELS
			if _current(_place) or _place != "middle_wheel" or not build.frame.spare_axle:
				var axle: int = {"front_wheel": 1, "middle_wheel": 2, "rear_wheel": 4}[_place]
				toggles = [["drive", "Ведущая"], ["steering", "Рулевая"]].map(func(kind):
					return _priced({property = kind[0], value = axle, title = kind[1], on = build.axles_of(kind[0]) & axle != 0}))
	var now := Master.new(Blueprint.new(build), _boxes())
	shelf.fill(_place, options.map(func(part): return _card(part, now)), toggles)

func _card(part: Resource, now: Master) -> Dictionary:
	var on: bool = _equal(_current(_place), part)
	var next := now if on else Master.new(Blueprint.new(_trial(_place, part)), _boxes())
	var fitting := next.fitting(_place, now) if part else ([] as Array[String])
	var note := ""
	if fitting:
		note = fitting[0]
	elif part is PloughData:
		note = "Просвет %d см" % roundi(next.plan.plough_clearance() * 100.0)
	elif part is BayData:
		note = "Зомби груз %s" % _reach(part)
	elif part is WheelData:
		note = "Входит в арку" if next.plan.wheel_x(next.plan.build.axle_slots().find(_place)) else "Входит в вилку"
	elif part is EngineData:
		note = "Входит в своё место"
	elif part == null:
		note = "Рама без третьей оси" if _place == "middle_wheel" else "Нос свободен"
	return _priced({property = _place, value = part, title = part.title if part else "Нет", info = _info(part), note = note, foreign = not fitting.is_empty(), on = on})

func _priced(item: Dictionary) -> Dictionary:
	item.price = _price(item.property, item.value)
	item.dear = career != null and item.price > career.money
	return item

func _info(part: Resource) -> String:
	if part is WheelData:
		return ("радиус %.2f м, %d кг" % [part.radius, part.mass]).replace(".", ",")
	if part is EngineData:
		return "%d кВт, %d кг" % [roundi(part.power / 1000.0), part.mass]
	if part is BayData:
		return "%d ящ., %d кг" % [part.capacity(), part.mass]
	return "%d кг" % part.mass if part else ""

func _reach(bay: BayData) -> String:
	return "не достают" if not bay.open else ("достают через окна, вдвое реже" if bay.windows else ("с крыши достают вдвое реже" if bay.rack else "достают"))

## Что за деталь, как она встанет и что изменится в машине.
func hint(item: Dictionary) -> String:
	var property: String = item.property
	var part: Variant = item.value
	var lines: Array[String] = []
	if part is PloughData:
		lines.append(part.note)
	elif part is EngineData:
		lines.append("Тяга %d Н" % part.max_force)
	elif part is BayData:
		lines.append("Зомби груз %s" % _reach(part))
	if item.price and property == "bay":
		lines.append("Продаётся вместе с рамой: %d жет." % item.price)
	if property == "middle_wheel" and build.frame.spare_axle and part:
		lines.append("Третья ось под кузовом: %d кг с мостом" % (build.frame.spare_axle.mass + part.mass * 2.0))
	var now := Master.new(Blueprint.new(build), _boxes())
	if item.on and _is_axle(property) and build.axles_of(property) == part:
		lines.append("Последняя %s ось: сначала включи другую" % ("ведущая" if property == "drive" else "рулевая"))
	elif not item.on or _is_axle(property):
		var trial := _trial(property, part)
		var next := Master.new(Blueprint.new(trial), _boxes())
		lines.append_array(next.fitting(property, now))
		if build.is_whole():
			lines.append_array(next.changes(now))
		elif trial.is_whole():
			lines.append("Соберётся: " + next.verdict())
	else:
		lines.append_array(now.fitting(property))
	return "\n".join(lines) if lines else ("Уже стоит" if item.on else ("Поездку не меняет" if build.is_whole() else "Встаёт на своё место"))

## Подсказка слева от полки, на высоте карточки.
func _show_changes(item: Dictionary) -> void:
	_preview.visible = not item.is_empty()
	if item.is_empty():
		return
	var lines := Array(hint(item).split("\n")).map(func(line: String):
		var tone := Master.tone(line)
		return Shelf.painted(line, PLAIN if tone == 0 else (BETTER if tone > 0 else WORSE), 12))
	_changes.text = "\n".join(lines)
	_preview.reset_size()
	var card: Rect2 = item.button.get_global_rect()
	_preview.position = Vector2(_panel.get_global_rect().position.x - _preview.size.x - 8.0, card.position.y)
	_keep_preview_inside.call_deferred() # высота текста известна только после раскладки

func _keep_preview_inside() -> void:
	_preview.reset_size()
	_preview.position.y = minf(_preview.position.y, _places.size.y - _preview.size.y - 12.0)

# Жетоны

## Можно ли ехать: машина собрана, всё куплено и взятый груз помещается.
func can_drive() -> bool:
	return build.is_whole() and (not career or (career.cost(build) == 0 and aboard <= build.capacity()))

## Сколько ещё платить за деталь; 0 - куплена или бесплатна.
func _price(property: String, value: Variant) -> int:
	if not career:
		return 0
	if _is_axle(property):
		return 0 if value & build.frame.own(property) else career.price(property, Career.EXTRA)
	var price := career.price(property, value)
	if property == "middle_wheel" and value and build.frame.spare_axle:
		price += career.price("axle", Career.EXTRA)
	return price

func _show_prices() -> void:
	_money.visible = career != null
	_reset.visible = career != null
	_reset.text = RESET
	var notes := {}
	for frame in FRAMES:
		var price := _price("frame", frame)
		notes[frame] = [("%d жет." % price) if price else ("%d кг" % (frame.mass + frame.body.mass)), price == 0]
	_strip.refresh(build.frame, notes)
	var cost := career.cost(build) if career else 0
	_revert.visible = cost > 0
	_fit.visible = not build.is_whole() and _donor != null
	_drive.text = "Ехать"
	_drive.disabled = false
	_note.hide()
	if career:
		_money.text = "Жетоны: %d · %s" % [career.money, career.goal()]
	if cost > 0:
		var part := career.next_part(build)
		_drive.disabled = part[2] > career.money
		_drive.text = "%s: не хватает %d" % [_capital(part[3]), part[2] - career.money] if _drive.disabled else "Купить: %s, %d" % [part[3], part[2]]
		_note.text = "Чтобы поехать, нужны: " + ", ".join(career.missing(build).map(func(i): return "%s %d" % [Career.UPGRADES[i][3], Career.UPGRADES[i][2]]))
		_note.show()
	elif not build.is_whole():
		_drive.disabled = true
		_drive.text = "Не хватает: " + ("мотора" if build.empty_slots() == ["engine"] else ("колёс" if build.engine else "колёс и мотора"))
	elif career and aboard > build.capacity():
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

# Вид

func _process(_delta: float) -> void:
	if not visible or not is_instance_valid(_vehicle):
		return
	var bare := _vehicle.on_stands()
	var center := _vehicle.loaded_center()
	if bare:
		_stats.text = "%s, без колёс и мотора это %d кг\nШирина рамы %.2f м, длина %.2f м\nОтсек на %d ящиков" % [build.frame.title,
			roundi(build.dry_mass()), build.frame.width, build.frame.length(), build.capacity()]
	else:
		var load_text := "с грузом" if _vehicle.cargo.count() > 0 else "без груза"
		_stats.text = "%s, %s %d кг, мотор %d кВт\n%s · В доставке до %d ящиков\nЦентр масс: %.2f м над землёй, %s\nШирина %.2f м, длина %.2f м, просвет %.2f м" % [
			build.frame.title if build.title == "Своя сборка" else build.title, load_text, roundi(_vehicle.total_mass()), roundi(build.engine.power / 1000.0), _top_speed, build.capacity(),
			_vehicle.rest_height(center), _along(center.z), _vehicle.full_width(), _vehicle.plan.reach + _vehicle.plan.back, _vehicle.plan.clearance()]
	_stats.text = _stats.text.replace(".", ",")

	# Шар в центре масс и отвес до земли видны сквозь машину.
	_marker.visible = not bare
	_marker.global_position = _vehicle.to_global(center)
	var drop := _vehicle.rest_height(center)
	_marker_line.scale.y = maxf(drop, 0.01)
	_marker_line.position.y = -drop / 2.0

	var pivot := _vehicle.global_position + Vector3.UP * 0.4
	var flat := cos(_angle.y) * _distance
	var turn := _angle.x + _vehicle.global_rotation.y
	var screen := _places.size
	# Машина стоит посередине свободного места: левее полки и ниже силуэтов.
	var pixel := 2.0 * _distance * tan(deg_to_rad(_camera.fov) / 2.0) / screen.y
	_camera.h_offset = (PANEL + 12.0) / 2.0 * pixel
	_camera.v_offset = VIEW_DROP * pixel
	_camera.look_at_from_position(pivot + Vector3(sin(turn) * flat, sin(_angle.y) * _distance, cos(turn) * flat), pivot)
	_yard.clear_view(_camera, pivot)
	var top := _strip.get_global_rect().end.y + 12.0
	_places.area = Rect2(12.0, top, screen.x - PANEL - 36.0, maxf(_verdict.position.y - top - 6.0, 60.0))
	_places.follow(_camera)

func _along(z: float) -> String:
	var cm := roundi(absf(z) * 100.0)
	return "посередине" if cm < 2 else "%d см %s середины" % [cm, "позади" if z > 0.0 else "впереди"]

func _unhandled_input(event: InputEvent) -> void:
	if not visible:
		return
	if event is InputEventMouseMotion:
		if event.button_mask & (MOUSE_BUTTON_MASK_LEFT | MOUSE_BUTTON_MASK_RIGHT):
			_dragged += event.relative.length()
			_angle.x = wrapf(_angle.x - event.relative.x * ORBIT_SPEED, -PI, PI)
			_angle.y = clampf(_angle.y + event.relative.y * ORBIT_SPEED, 0.05, 1.45)
		else:
			_places.hover(event.position)
	elif event is InputEventMouseButton:
		if event.pressed:
			saved.name_line.release_focus()
			_dragged = 0.0
			if event.button_index == MOUSE_BUTTON_WHEEL_UP:
				_distance = maxf(_distance - 0.4, ZOOM_RANGE.x)
			elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
				_distance = minf(_distance + 0.4, ZOOM_RANGE.y)
		elif event.button_index == MOUSE_BUTTON_LEFT and _dragged < CLICK:
			var slot := _places.at(event.position)
			if slot:
				Sound.play("ui/click")
			open_place(slot)

func _capital(text: String) -> String:
	return text.left(1).to_upper() + text.substr(1)
