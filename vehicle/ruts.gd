class_name Ruts
extends RefCounted
## Колея, которую машина оставила в песке или болоте. Обратно по ней можно выехать, вперёд она не помогает:
## иначе передние колёса прокладывали бы дорогу задним и не вязнул бы никто.
## Дальше keep метров от машины колею забывают, и вид её (Furrows) стирается там же: невидимая колея машину не тянет.

const MARGIN := 0.8          # м: на столько колея шире машины с каждой стороны
const STEP := 0.5            # м: чаще колею не продавливаем
const AHEAD := 4.0           # м: за такую точку впереди колея тянет машину
const CHUNK := 10            # м: колея забывается такими квадратами

static var keep := 160       # м: радиус вокруг машины, в котором колея хранится; кратен CHUNK, меняется в читах (F1)

## Поверхность колеи. Не preload: при загрузке игры он срабатывает раньше, чем готов скрипт поверхности, и числа пропадают.
var ground: SurfaceData = load("res://data/surfaces/rut.tres")
var towed := false           # лебёдка тянет машину: колёса не зарываются, песок и болото держат как колея
var way := Vector2.ZERO      # куда машина едет или пробует тронуться, единичный вектор; ноль - стоит
var _chunks := {}            # квадрат CHUNK -> {клетка 1 м -> [куда здесь ехали, середина колеи, когда затянется]}
var _middle := Vector2i(1 << 20, 0) # квадрат, вокруг которого хранится колея
var _clock := 0.0            # с: стоячая машина его не двигает, иначе болото затянуло бы колею, пока она буксует
var _last := {}              # ось -> где продавлено в последний раз

## Бывает ли здесь колея. Обочина тоже считается: иначе завязшая машина упиралась бы в откос дороги.
static func fits(surface: SurfaceData) -> bool:
	return surface.is_soft() or surface == Track.ROADSIDE

## Какие квадраты хранятся, когда машина здесь.
static func window(here: Vector2) -> Rect2i:
	@warning_ignore("integer_division")
	var reach := keep / CHUNK
	return Rect2i(Vector2i((here / CHUNK).round()) - Vector2i.ONE * reach, Vector2i.ONE * reach * 2)

static func chunk_of(at: Vector3) -> Vector2i:
	return Vector2i(floori(at.x / CHUNK), floori(at.z / CHUNK))

## Машина здесь: далёкую колею забыть. driven - сколько секунд она ехала с прошлого раза.
func follow(at: Vector3, driven: float) -> void:
	_clock += driven
	var here := Vector2(at.x, at.z)
	var middle := Vector2i((here / CHUNK).round())
	if middle != _middle:
		_middle = middle
		trim(here)

func trim(here: Vector2) -> void:
	var kept := window(here)
	for chunk: Vector2i in _chunks.keys():
		if not kept.has_point(chunk):
			_chunks.erase(chunk)

## Продавить колею под осью. width - ширина машины, heal - за сколько секунд езды она затянется, 0 - останется.
func press(axle: int, at: Vector3, width: float, heal := 0.0) -> void:
	var here := Vector2(at.x, at.z)
	if way == Vector2.ZERO or _last.get(axle, Vector2.INF).distance_to(here) < STEP or leads(at, way):
		return
	_last[axle] = here
	var mark := [way, here, _clock + heal if heal > 0.0 else INF]
	var reach := width / 2.0 + MARGIN
	for x in range(floori(here.x - reach), ceili(here.x + reach) + 1):
		for z in range(floori(here.y - reach), ceili(here.y + reach) + 1):
			var cell := Vector2i(x, z)
			# Встречную колею не затирает: по ней ещё выезжать.
			if here.distance_to(cell) > reach:
				continue
			var old := _mark(cell)
			if old.is_empty() or old[0].dot(way) >= 0.0:
				var chunk := chunk_of(Vector3(x, 0, z))
				if not _chunks.has(chunk):
					_chunks[chunk] = {}
				_chunks[chunk][cell] = mark

## Есть ли здесь колея, по которой можно ехать в эту сторону: она продавлена навстречу.
func leads(at: Vector3, toward: Vector2) -> bool:
	var mark := _mark(_cell(at))
	return not mark.is_empty() and mark[0].dot(toward) < 0.0

## Точка, к которой колея ведёт отсюда, на extra метров дальше обычного. Спрашивать, только если leads().
func goal(at: Vector3, extra: float) -> Vector2:
	var mark := _mark(_cell(at))
	return mark[1] - mark[0] * (AHEAD + extra)

func _mark(cell: Vector2i) -> Array:
	var cells: Dictionary = _chunks.get(chunk_of(Vector3(cell.x, 0, cell.y)), {})
	var mark: Array = cells.get(cell, [])
	return mark if not mark.is_empty() and mark[2] > _clock else []

func _cell(at: Vector3) -> Vector2i:
	return Vector2i(roundi(at.x), roundi(at.z))
