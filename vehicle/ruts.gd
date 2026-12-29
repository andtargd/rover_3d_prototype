class_name Ruts
extends RefCounted
## Колея, которую машина оставила в песке или болоте. Обратно по ней можно выехать, вперёд она не помогает:
## иначе передние колёса прокладывали бы дорогу задним и не вязнул бы никто.

const MARGIN := 0.8          # м: на столько колея шире машины с каждой стороны
const STEP := 0.5            # м: чаще колею не продавливаем
const AHEAD := 4.0           # м: за такую точку впереди колея тянет машину

## Поверхность колеи. Не preload: при загрузке игры он срабатывает раньше, чем готов скрипт поверхности, и числа пропадают.
var ground: SurfaceData = load("res://data/surfaces/rut.tres")
var way := Vector2.ZERO      # куда машина едет или пробует тронуться, единичный вектор; ноль - стоит
var _cells := {}             # клетка 1 м -> [куда здесь ехали, середина колеи]
var _last := {}              # ось -> где продавлено в последний раз

## Бывает ли здесь колея. Обочина тоже считается: иначе завязшая машина упиралась бы в откос дороги.
static func fits(surface: SurfaceData) -> bool:
	return surface.is_soft() or surface == Track.ROADSIDE

## Продавить колею под осью. width - ширина машины.
func press(axle: int, at: Vector3, width: float) -> void:
	var here := Vector2(at.x, at.z)
	if way == Vector2.ZERO or _last.get(axle, Vector2.INF).distance_to(here) < STEP or leads(at, way):
		return
	_last[axle] = here
	var mark := [way, here]
	var reach := width / 2.0 + MARGIN
	for x in range(floori(here.x - reach), ceili(here.x + reach) + 1):
		for z in range(floori(here.y - reach), ceili(here.y + reach) + 1):
			var cell := Vector2i(x, z)
			# Встречную колею не затирает: по ней ещё выезжать.
			if here.distance_to(cell) <= reach and (not _cells.has(cell) or _cells[cell][0].dot(way) >= 0.0):
				_cells[cell] = mark

## Есть ли здесь колея, по которой можно ехать в эту сторону: она продавлена навстречу.
func leads(at: Vector3, toward: Vector2) -> bool:
	var mark: Array = _cells.get(_cell(at), [])
	return not mark.is_empty() and mark[0].dot(toward) < 0.0

## Точка, к которой колея ведёт отсюда, на extra метров дальше обычного. Спрашивать, только если leads().
func goal(at: Vector3, extra: float) -> Vector2:
	var mark: Array = _cells[_cell(at)]
	return mark[1] - mark[0] * (AHEAD + extra)

func _cell(at: Vector3) -> Vector2i:
	return Vector2i(roundi(at.x), roundi(at.z))
