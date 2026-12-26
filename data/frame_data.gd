class_name FrameData
extends Resource
## Рама - основа машины: размер, оси, место мотора и груза. Концепт: docs/frames.md.
## Высоты считаются от земли, когда на раме стоят колёса радиуса design_radius; с другими машина выше или ниже.
## z: 0 - середина базы, нос смотрит в минус.

@export var title := ""
@export var width := 1.8
## Края машины без навески, м.
@export var nose := -1.9
@export var tail := 2.0
@export var design_radius := 0.55
## Масса одной рамы: корпус, отсек, мотор и колёса считаются отдельно.
@export var mass := 250.0
@export var center := Vector3(0, 0.6, 0)
## Сопротивление воздуха, Н/(м/с)²: вместе с мощностью задаёт максимальную скорость.
@export var air_drag := 3.0
## На скорости руль ограничен таким боковым ускорением, м/с²: узкую машину берегут от опрокидывания.
@export var turn_accel := 7.5
## Водитель отклоняется против крена, Н·м: лёгкой узкой машине это заметно помогает устоять.
@export var balance := 0.0
## Оси спереди назад.
@export var axles: Array[AxleData] = []
## Просвет под рамой на колёсах design_radius, м.
@export var clearance := 0.5
@export_group("Родное")
## Самый большой мотор, под который сделаны место и подвеска. Больший торчит, меньший болтается.
@export var own_engine: EngineData
## Оси, которые рама ведёт и поворачивает без переделок.
@export_flags("Перед:1", "Середина:2", "Зад:4") var own_drive := 4
@export_flags("Перед:1", "Середина:2", "Зад:4") var own_steering := 1
@export_group("Места")
## Середина места мотора: высота от земли и z.
@export var engine_at := Vector3(0, 0.8, -1.2)
## Мотор стоит под отсеком: большой поднимает платформу с грузом.
@export var engine_below := false
## Ящиков в ряд, рядов вдоль машины, ярусов.
@export var grid := Vector3i(2, 2, 2)
## Пол отсека: высота и z середины.
@export var bed_height := 0.9
@export var bed_z := 1.2
## Где висят зомби: z мест на каждом борту и x мест сзади.
@export var side_grips: Array[float] = [0.0]
@export var rear_grips: Array[float] = [-0.4, 0.4]
@export_group("Базовые детали")
@export var body: BodyData
@export var bay: BayData

const HUB_Y := -0.08         # высота ступицы на ровном месте в координатах машины
const STEP := 0.48           # м между центрами соседних ящиков
const PLAY := 0.08           # м, зазор ящиков в отсеке

func length() -> float:
	return tail - nose

## Биты осей, которые есть у рамы: BuildData.Axle.
func axle_mask() -> int:
	return 7 if axles.size() == 3 else 5

## Родные ведущие или рулевые оси.
func own(property: String) -> int:
	return own_drive if property == "drive" else own_steering

func capacity() -> int:
	return grid.x * grid.y * grid.z

## Внутренний размер отсека: ширина и длина, м.
func bed_size() -> Vector2:
	return Vector2(grid.x, grid.y) * STEP + Vector2.ONE * PLAY

## Высота от земли -> y в координатах машины.
func level(height: float) -> float:
	return height - design_radius + HUB_Y

## Места одного яруса (x, z). Первыми идут ближние к середине отсека, чтобы неполный груз не перевешивал.
func slots() -> Array[Vector2]:
	var order := range(grid.y)
	order.sort_custom(func(a, b):
		var far_a := absf(a - (grid.y - 1) / 2.0)
		var far_b := absf(b - (grid.y - 1) / 2.0)
		return a < b if is_equal_approx(far_a, far_b) else far_a < far_b)
	var list: Array[Vector2] = []
	for row in order:
		for column in grid.x:
			list.append(Vector2((column - (grid.x - 1) / 2.0) * STEP, bed_z + (row - (grid.y - 1) / 2.0) * STEP))
	return list
