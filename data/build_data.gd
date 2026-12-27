class_name BuildData
extends Resource
## Сборка: рама и детали на ней. Любая деталь встаёт на любую раму; чем это кончится, считает Blueprint.
## Без колёс или мотора это голая рама: в гараже она стоит на козлах, ехать на ней нельзя.

enum Axle { FRONT = 1, MIDDLE = 2, REAR = 4 } # биты: ведущими и рулевыми могут быть любые оси

const AXLES_2: Array[String] = ["front_wheel", "rear_wheel"]
const AXLES_3: Array[String] = ["front_wheel", "middle_wheel", "rear_wheel"]
const SHAFT_MASS := 40.0     # цепь или вал к каждой оси, которую рама сама не вела, кг

@export var title := ""
@export var character := ""
@export var frame: FrameData
@export var bay: BayData
## Колёса каждой оси; средняя есть только у трёхосных машин.
@export var front_wheel: WheelData
@export var middle_wheel: WheelData
@export var rear_wheel: WheelData
## Поставлена третья ось. Действует, только если у рамы есть под неё место (пикап).
@export var third_axle := false
@export var engine: EngineData
@export_flags("Перед:1", "Середина:2", "Зад:4") var drive := 4
@export_flags("Перед:1", "Середина:2", "Зад:4") var steering := 1
## Навеска спереди; пусто - без неё.
@export var plough: PloughData

## Оси машины спереди назад: родные и добавленная.
func axles() -> Array[AxleData]:
	var list := frame.axles.duplicate()
	if has_extra():
		list.insert(1, frame.spare_axle)
	return list

func has_extra() -> bool:
	return third_axle and frame.spare_axle != null

## Биты осей, которые есть у машины.
func axle_mask() -> int:
	return 7 if has_middle() else 5

## Свойства с колёсами осей спереди назад.
func axle_slots() -> Array[String]:
	return AXLES_3 if has_middle() else AXLES_2

func axle_wheels() -> Array[WheelData]:
	var list: Array[WheelData] = []
	for slot in axle_slots():
		list.append(get(slot))
	return list

## Чего не хватает, чтобы поехать: свойства колёс и мотора.
func empty_slots() -> Array[String]:
	var list: Array[String] = []
	for slot in axle_slots() + (["engine"] as Array[String]):
		if not get(slot):
			list.append(slot)
	return list

func is_whole() -> bool:
	return empty_slots().is_empty()

## Для чертежа голой рамы: на пустых местах стоят невесомые колёса родного размера и родной мотор.
func filled() -> BuildData:
	if is_whole():
		return self
	var copy: BuildData = duplicate()
	for slot in empty_slots():
		if slot == "engine":
			copy.engine = frame.own_engine
		else:
			var blank := WheelData.new()
			blank.radius = frame.design_radius
			blank.mass = 0.0
			copy.set(slot, blank)
	return copy

## Голая рама с родными отсеком, приводом и рулём: такой её продают.
static func bare(of: FrameData) -> BuildData:
	var build := BuildData.new()
	build.move_to(of)
	return build

## Занять пустые места деталями другой машины; навеска переезжает с ними.
func fill_from(donor: BuildData) -> void:
	for slot in empty_slots():
		var part: Resource = donor.get(slot)
		set(slot, part if part else donor.rear_wheel)
	if not plough:
		plough = donor.plough

func wheel_count() -> int:
	return axles().reduce(func(sum, axle): return sum + axle.wheel_count(), 0)

func has_middle() -> bool:
	return frame.axles.size() == 3 or has_extra()

## Оси, которые есть у машины, из drive или steering.
func axles_of(property: String) -> int:
	return get(property) & axle_mask()

## Из них те, что рама сама не вела или не поворачивала: их подключают цепью, валом или тягами.
func foreign(property: String) -> int:
	return axles_of(property) & ~frame.own(property)

## Число осей в маске.
static func count(mask: int) -> int:
	return (mask & 1) + (mask >> 1 & 1) + (mask >> 2 & 1)

## Переставить всё на другую раму. Купленные отдельно детали остаются, а родные привод и отсек
## сменяются родными новой рамы.
func move_to(next: FrameData) -> void:
	var from := frame
	var old := {}
	for property: String in ["drive", "steering"]:
		old[property] = axles_of(property) if from else 0
	var all := axle_mask() if from else 0
	if not from or not has_middle():
		middle_wheel = rear_wheel
	if not frame or bay == frame.own_bay:
		bay = next.own_bay
	frame = next
	for property: String in old:
		if not from or old[property] == from.own(property):
			set(property, next.own(property))
		elif old[property] == all:
			set(property, axle_mask())
		elif not axles_of(property):
			set(property, next.own(property))

## Поставить или снять третью ось. Если вела или рулила только она, это возвращается родным осям.
func set_third_axle(on: bool) -> void:
	third_axle = on
	for property: String in ["drive", "steering"]:
		if not axles_of(property):
			set(property, frame.own(property))

## Та же машина; навеска не в счёт: с ней готовая сборка остаётся собой.
func same_as(other: BuildData) -> bool:
	return frame == other.frame and bay == other.bay and has_extra() == other.has_extra() and axle_wheels() == other.axle_wheels() and engine == other.engine \
		and axles_of("drive") == other.axles_of("drive") and axles_of("steering") == other.axles_of("steering")

## Копия с другой навеской: готовые сборки меняются на ходу, а навеска остаётся.
func with_plough(other: PloughData) -> BuildData:
	var copy: BuildData = duplicate()
	copy.plough = other
	return copy

## Сколько ящиков можно увезти в доставке.
func capacity() -> int:
	return bay.capacity()

## Масса машины без груза.
func dry_mass() -> float:
	var sum := frame.mass + frame.body.mass + bay.mass + (engine.mass if engine else 0.0)
	var list := axles()
	var on_axles := axle_wheels()
	for i in list.size():
		sum += list[i].mass + (on_axles[i].mass * list[i].wheel_count() * list[i].tyres() if on_axles[i] else 0.0)
	return sum + SHAFT_MASS * count(foreign("drive")) + (plough.mass if plough else 0.0)
