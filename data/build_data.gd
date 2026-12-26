class_name BuildData
extends Resource
## Сборка: рама и детали на ней. Любая деталь встаёт на любую раму; чем это кончится, считает Blueprint.

enum Axle { FRONT = 1, MIDDLE = 2, REAR = 4 } # биты: ведущими и рулевыми могут быть любые оси

const AXLES_2: Array[String] = ["front_wheel", "rear_wheel"]
const AXLES_3: Array[String] = ["front_wheel", "middle_wheel", "rear_wheel"]
const SHAFT_MASS := 40.0     # цепь или вал к каждой оси, которую рама сама не вела, кг

@export var title := ""
@export var character := ""
@export var frame: FrameData
## Колёса каждой оси; средняя есть только у трёхосных рам.
@export var front_wheel: WheelData
@export var middle_wheel: WheelData
@export var rear_wheel: WheelData
@export var engine: EngineData
@export_flags("Перед:1", "Середина:2", "Зад:4") var drive := 4
@export_flags("Перед:1", "Середина:2", "Зад:4") var steering := 1
## Навеска спереди; пусто - без неё.
@export var plough: PloughData

## Свойства с колёсами осей спереди назад.
func axle_slots() -> Array[String]:
	return AXLES_3 if has_middle() else AXLES_2

func axle_wheels() -> Array[WheelData]:
	var list: Array[WheelData] = []
	for slot in axle_slots():
		list.append(get(slot))
	return list

func wheel_count() -> int:
	return frame.axles.reduce(func(sum, axle): return sum + axle.wheel_count(), 0)

func has_middle() -> bool:
	return frame.axles.size() == 3

## Оси, которые есть у рамы, из drive или steering.
func axles_of(property: String) -> int:
	return get(property) & frame.axle_mask()

## Из них те, что рама сама не вела или не поворачивала: их подключают цепью, валом или тягами.
func foreign(property: String) -> int:
	return axles_of(property) & ~frame.own(property)

## Число осей в маске.
static func count(mask: int) -> int:
	return (mask & 1) + (mask >> 1 & 1) + (mask >> 2 & 1)

## Переставить всё на другую раму. Детали остаются, родной привод становится родным приводом новой рамы.
func move_to(next: FrameData) -> void:
	if next.axles.size() == 3 and not (frame and has_middle()):
		middle_wheel = rear_wheel
	for property: String in ["drive", "steering"]:
		if not frame or axles_of(property) == frame.own(property):
			set(property, next.own(property))
		elif axles_of(property) == frame.axle_mask():
			set(property, next.axle_mask())
		elif not get(property) & next.axle_mask():
			set(property, next.own(property))
	frame = next

## Та же машина; навеска не в счёт: с ней готовая сборка остаётся собой.
func same_as(other: BuildData) -> bool:
	return frame == other.frame and axle_wheels() == other.axle_wheels() and engine == other.engine \
		and axles_of("drive") == other.axles_of("drive") and axles_of("steering") == other.axles_of("steering")

## Копия с другой навеской: готовые сборки меняются на ходу, а навеска остаётся.
func with_plough(other: PloughData) -> BuildData:
	var copy: BuildData = duplicate()
	copy.plough = other
	return copy

## Сколько ящиков можно увезти в доставке.
func capacity() -> int:
	return frame.capacity()

## Масса машины без груза.
func dry_mass() -> float:
	var sum := frame.mass + frame.body.mass + frame.bay.mass + engine.mass
	for i in frame.axles.size():
		sum += axle_wheels()[i].mass * frame.axles[i].wheel_count()
	return sum + SHAFT_MASS * count(foreign("drive")) + (plough.mass if plough else 0.0)
