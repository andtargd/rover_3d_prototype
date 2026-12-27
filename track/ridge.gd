@tool
class_name Ridge
extends Node3D
## Скальная гряда с щелью: проходит только машина уже щели. Дорога идёт вдоль -Z узла, гряда тянется вбок.
## Стены щели прямые, без сдвигов: пролезет ли машина, решает её ширина, а не поворотливость.

## Ширина щели, м. 1,7 - тук-тук, кей-трак, седан; 2,1 - все, кроме автобуса и БТРа.
@export var gap := 1.7
## Длина щели, м.
@export var depth := 7.0
## На сколько гряда тянется в каждую сторону, м.
@export var wings := 24.0

const THICK := 3.0           # м, толщина стены щели
const FUNNEL := 3.4          # м, скосы у въезда: направляют нос в щель
const FUNNEL_TURN := 0.5     # рад
const STONE := Color("80503a")

## Построить на готовом рельефе. На чужие дороги камни не ставятся.
func build(track: RouteMap) -> void:
	var random := RandomNumberGenerator.new()
	random.seed = hash(name)
	for side: float in [-1.0, 1.0]:
		_rock(track, Vector3(side * (gap + THICK) / 2.0, 0, 0), Vector3(THICK, 3.2, depth), 0.0, STONE)
		for end: float in [-1.0, 1.0]:
			var corner := Vector3(side * gap / 2.0, 0, end * depth / 2.0)
			var way := Vector3(side * sin(FUNNEL_TURN), 0, end * cos(FUNNEL_TURN))
			var out := Vector3(side * cos(FUNNEL_TURN), 0, -end * sin(FUNNEL_TURN))
			_rock(track, corner + way * FUNNEL / 2.0 + out * 0.6, Vector3(1.2, 1.6, FUNNEL), side * end * FUNNEL_TURN, STONE.lightened(0.06))
		var at := gap / 2.0 + THICK
		while at < wings:
			var size := Vector3(random.randf_range(4.0, 6.0), random.randf_range(3.2, 5.5), random.randf_range(3.5, 6.0))
			var spot := Vector3(side * (at + size.x / 2.0 - 0.8), 0, random.randf_range(-1.0, 1.0))
			at += size.x - 1.6
			if track.is_clear(to_global(spot), 2.2):
				_rock(track, spot, size, random.randf_range(-0.15, 0.15), STONE.darkened(random.randf_range(0.0, 0.2)))

func _rock(track: Track, at: Vector3, size: Vector3, turn: float, color: Color) -> void:
	var rock := Rock.new()
	rock.size = size
	rock.color = color
	var place := to_global(at)
	add_child(rock)
	rock.global_position = Vector3(place.x, track.ground(place.x, place.z) - 0.1, place.z)
	rock.rotation.y = turn
