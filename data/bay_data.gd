class_name BayData
extends Resource
## Грузовой отсек: сколько ящиков входит, что их держит и достанут ли их зомби. Базовый идёт с рамой
## и встаёт на любую другую. z - от середины отсека, y - от пола. Имя файла то же, что у родной рамы.

const STEP := 0.48           # м между центрами соседних ящиков
const PLAY := 0.08           # м, зазор ящиков в отсеке
const THICK := 0.08          # м, толщина борта

@export var title := ""
@export var mass := 30.0
@export var color := Color("6b3a22")
## Ящиков в ряд, рядов вдоль машины, ярусов.
@export var grid := Vector3i(2, 2, 2)
## Второй пол над кабиной (решётка на крыше седана): ящиков в ряд и рядов, один ярус. Ноль - его нет.
@export var rack := Vector2i.ZERO
## Середина решётки относительно середины отсека, z.
@export var rack_z := 0.0
## Ширина снаружи, если стены стоят дальше сетки ящиков (салон автобуса), м.
@export var shell := 0.0
## Высота центра масс отсека над его полом, м.
@export var center := 0.0
## Высота борта, м.
@export var wall := 0.24
## Могут ли зомби вытащить ящик.
@export var open := true
## Тянуться неудобно (окна салона): ящики пропадают вдвое реже. С решётки на крыше - так же.
@export var windows := false
## Где висят зомби: z мест на каждом борту и x мест сзади.
@export var side_grips: Array[float] = []
@export var rear_grips: Array[float] = [-0.4, 0.4]

func capacity() -> int:
	return grid.x * grid.y * grid.z + rack.x * rack.y

## Ящиков в одном ярусе на полу.
func tier() -> int:
	return grid.x * grid.y

## Внутренний размер: ширина и длина, м.
func size() -> Vector2:
	return Vector2(grid.x, grid.y) * STEP + Vector2.ONE * PLAY

## Размер по бортам снаружи.
func outside() -> Vector2:
	var out := size() + Vector2.ONE * THICK * 2.0
	return Vector2(maxf(out.x, shell), out.y)

## Внутренний размер решётки над кабиной.
func rack_size() -> Vector2:
	return Vector2(rack) * STEP + Vector2.ONE * PLAY

## Места одного яруса на полу (x, z).
func slots() -> Array[Vector2]:
	return _places(Vector2i(grid.x, grid.y))

func rack_slots() -> Array[Vector2]:
	return _places(rack)

## Насколько первые count ящиков лежат в стороне от середины отсека, z.
func load_z(count: int) -> float:
	var places := slots()
	var sum := 0.0
	for i in count:
		sum += places[i % places.size()].y
	return sum / count

## Первыми идут ближние к середине, чтобы неполный груз не перевешивал.
static func _places(area: Vector2i) -> Array[Vector2]:
	var order := range(area.y)
	order.sort_custom(func(a, b):
		var far_a := absf(a - (area.y - 1) / 2.0)
		var far_b := absf(b - (area.y - 1) / 2.0)
		return a < b if is_equal_approx(far_a, far_b) else far_a < far_b)
	var list: Array[Vector2] = []
	for row in order:
		for column in area.x:
			list.append(Vector2((column - (area.x - 1) / 2.0) * STEP, (row - (area.y - 1) / 2.0) * STEP))
	return list
