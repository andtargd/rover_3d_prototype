class_name BuildData
extends Resource

enum Axles { FRONT, REAR, ALL }
enum Steering { FRONT, FRONT_AND_REAR }
enum CargoPlace { FRONT, CENTER, REAR }

const AWD_MASS := 40.0      # раздатка и валы полного привода, кг

@export var title := ""
@export var character := ""
@export var frame: FrameData
## Колёса каждой оси; средняя есть только у шестиколёсной.
@export var front_wheel: WheelData
@export var middle_wheel: WheelData
@export var rear_wheel: WheelData
@export var engine: EngineData
@export_enum("3:3", "4:4", "6:6") var wheel_count := 4
@export var drive := Axles.REAR
@export var steering := Steering.FRONT
@export var cargo_place := CargoPlace.CENTER
@export var layout: LayoutData
## Навеска спереди; пусто - без неё.
@export var plough: PloughData

const WHEEL_SPACE := 0.02    # зазор между соседними колёсами, м

## Колёса осей спереди назад.
func axle_wheels() -> Array[WheelData]:
	if wheel_count == 6:
		return [front_wheel, middle_wheel, rear_wheel]
	return [front_wheel, rear_wheel]

## Средний радиус по осям: от него высота рамы. Сама рама стоит ровно, маленькие колёса опущены ниже.
func ride_radius() -> float:
	return axle_wheels().reduce(func(sum, wheel): return sum + wheel.radius, 0.0) / axle_wheels().size()

## Самое тесное место между соседними осями шестиколёсной машины, м.
func _tight_pair() -> float:
	return middle_wheel.radius + maxf(front_wheel.radius, rear_wheel.radius) + WHEEL_SPACE

## Отступ крайних осей от концов рамы: шесть колёс при нужде сдвигают их к самому краю.
func axle_inset() -> float:
	if wheel_count == 6:
		return clampf(frame.length / 2.0 - _tight_pair(), 0.0, 0.2)
	return 0.2

## Почему сборка невозможна; пустая строка - всё в порядке.
func problem() -> String:
	if wheel_count == 6 and frame.length / 2.0 - axle_inset() < _tight_pair() - 0.001:
		return "Два колеса джипа подряд не помещаются на короткую раму"
	return ""

## Та же машина; навеска не в счёт: с ней готовая сборка остаётся собой.
func same_as(other: BuildData) -> bool:
	return frame == other.frame and axle_wheels() == other.axle_wheels() and engine == other.engine \
		and wheel_count == other.wheel_count and drive == other.drive and steering == other.steering \
		and layout == other.layout and (cargo_place == other.cargo_place or not layout.movable)

## Копия с другой навеской: готовые сборки меняются на ходу, а навеска остаётся.
func with_plough(other: PloughData) -> BuildData:
	var copy: BuildData = duplicate()
	copy.plough = other
	return copy

## Сколько ящиков можно увезти в доставке.
func capacity() -> int:
	return layout.capacity(frame)

## Масса машины без груза.
func dry_mass() -> float:
	var wheels_mass := 0.0
	var axles := axle_wheels()
	for i in axles.size():
		wheels_mass += axles[i].mass * (1 if wheel_count == 3 and i == 0 else 2)
	return frame.mass + engine.mass + wheels_mass + (AWD_MASS if drive == Axles.ALL else 0.0) \
		+ (plough.mass if plough else 0.0)
